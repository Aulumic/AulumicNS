unit AuDeemphasis;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS - AuDeemphasis
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  De-emphasis for recordings made with the 50 / 15 microsecond pre-emphasis
  of the Compact Disc: the treble was raised before the samples were made,
  and playing them means lowering it again along the curve

      H(s) = (1 + s x 15 us) / (1 + s x 50 us)

  which is 0 dB at the bottom, -0.37 dB at 1 kHz, -4.53 dB at 5 kHz,
  -9.49 dB at 20 kHz and -10.46 dB far above.

  The filter. One second-order section, made for the stream's sample rate.
  The textbook ways from the analogue curve to a digital filter are too
  coarse at the Compact Disc's rate (the bilinear transform is 0.9 dB off at
  20 kHz, matched poles 0.4 dB), so the section is fitted: the squared
  level of a second-order section is a ratio of two quadratics in cos(w),
  and five levels of the curve - at the bottom and at four frequencies up to
  20 kHz, or up to 45 % of the sample rate where that is lower - give its
  five numbers by one set of linear equations. Each quadratic is then
  taken apart into the half that lies inside the unit circle, which makes
  the section stable and minimum phase, as the analogue filter is. Up to
  that top frequency the level follows the curve within 0.01 dB at every
  rate from 32 kHz up (0.005 dB at 44.1 kHz, less than 0.0001 dB from
  88.2 kHz up) and within 0.02 dB at the lower rates; the phase is that of the analogue filter but for a time
  shift of about two microseconds, the same in every channel. A constant
  level goes through unchanged.

  Should the fit fail at some rate (it does not at any rate tried), a
  first-order section with matched poles stands in.

  TDeemphasis runs it on interleaved doubles, each channel with its own
  memory. Reads of any size give the same samples.
  =============================================================================}

interface

uses
  SysUtils, Math;

const
  DEEMPH_T_POLE = 50.0e-6;        // the two time constants of the curve, seconds
  DEEMPH_T_ZERO = 15.0e-6;
  DEEMPH_MAX_CHANNELS = 8;

type
  // y[n] = b0 x[n] + b1 x[n-1] + b2 x[n-2] - a1 y[n-1] - a2 y[n-2]
  TDeemphCoeffs = record
    b0, b1, b2, a1, a2: Double;
    Fitted: Boolean;              // False: the first-order section that stands in
  end;

  TDeemphasis = class
  private
    FRate: Integer;
    FChannels: Integer;
    FC: TDeemphCoeffs;
    FS1, FS2: array[0..DEEMPH_MAX_CHANNELS - 1] of Double;
    // no memory yet: the first frame is taken as the level the music had
    // all along (a start from zero would dip for a few samples)
    FFresh: Boolean;
    procedure Prime(const AFirst: array of Double);
  public
    constructor Create(ARate, AChannels: Integer);
    // Forgets the samples that went through; the next frame is taken as the
    // level the music had before it
    procedure Reset;
    // AFrames frames of interleaved samples, changed in place
    procedure Process(ASamples: PDouble; AFrames: Integer);
    // The same for samples in single precision (the memory stays double)
    procedure ProcessSingles(ASamples: PSingle; AFrames: Integer);
    // Goes on where AOther stopped: its memory, when it works at the same
    // rate with as many channels (else nothing is taken)
    procedure TakeMemoryOf(AOther: TDeemphasis);
    property Rate: Integer read FRate;
    property Channels: Integer read FChannels;
    property Coeffs: TDeemphCoeffs read FC;
  end;

// The curve: the level of the analogue de-emphasis at a frequency, in dB (0 or less)
function DeemphasisCurveDB(AFreq: Double): Double;
// Its phase at that frequency, in radians (0 or less)
function DeemphasisCurvePhase(AFreq: Double): Double;
// What pre-emphasis multiplies a tone of that frequency by (1 or more)
function PreEmphasisGain(AFreq: Double): Double;
// The highest frequency the filter for a sample rate is fitted up to
function DeemphasisFitTop(ARate: Integer): Double;
// The filter for a sample rate
function DesignDeemphasis(ARate: Integer): TDeemphCoeffs;
// Level in dB and phase in radians of such a filter at a frequency
function DeemphasisFilterDB(const AC: TDeemphCoeffs; ARate: Integer; AFreq: Double): Double;
function DeemphasisFilterPhase(const AC: TDeemphCoeffs; ARate: Integer; AFreq: Double): Double;

implementation

const
  ANTI_DENORMAL = 1.0e-20;        // keeps the memory of a filter that runs out in silence away from subnormal numbers
  FIT_TOP_HZ = 20000.0;
  FIT_TOP_OF_RATE = 0.4535;       // 20 kHz at 44.1 kHz
  // where the curve is met, as parts of the top frequency (and at 0 Hz)
  FIT_POINTS: array[1..4] of Double = (0.30, 0.62, 0.88, 1.0);

function CurveSquared(AFreq: Double): Double;
var
  W: Double;
begin
  W := 2.0 * Pi * AFreq;
  Result := (1.0 + Sqr(W * DEEMPH_T_ZERO)) / (1.0 + Sqr(W * DEEMPH_T_POLE));
end;

function DeemphasisCurveDB(AFreq: Double): Double;
begin
  Result := 10.0 * Log10(CurveSquared(AFreq));
end;

function DeemphasisCurvePhase(AFreq: Double): Double;
begin
  Result := ArcTan(2.0 * Pi * AFreq * DEEMPH_T_ZERO) - ArcTan(2.0 * Pi * AFreq * DEEMPH_T_POLE);
end;

function PreEmphasisGain(AFreq: Double): Double;
begin
  Result := 1.0 / Sqrt(CurveSquared(AFreq));
end;

function DeemphasisFitTop(ARate: Integer): Double;
begin
  Result := FIT_TOP_OF_RATE * ARate;
  if Result > FIT_TOP_HZ then Result := FIT_TOP_HZ;
end;

{ Five equations in five unknowns, by elimination with the largest element as
  the pivot. A holds the rows one after the other; the answer comes back in B. }
function SolveFive(var A: array of Double; var B: array of Double): Boolean;
const
  N = 5;
var
  I, J, K, P: Integer;
  T, M: Double;
begin
  Result := False;
  for I := 0 to N - 1 do
  begin
    P := I;
    for J := I + 1 to N - 1 do
      if Abs(A[J * N + I]) > Abs(A[P * N + I]) then P := J;
    if Abs(A[P * N + I]) < 1.0e-280 then Exit;
    if P <> I then
    begin
      for K := 0 to N - 1 do
      begin
        T := A[I * N + K]; A[I * N + K] := A[P * N + K]; A[P * N + K] := T;
      end;
      T := B[I]; B[I] := B[P]; B[P] := T;
    end;
    for J := I + 1 to N - 1 do
    begin
      M := A[J * N + I] / A[I * N + I];
      for K := I to N - 1 do
        A[J * N + K] := A[J * N + K] - M * A[I * N + K];
      B[J] := B[J] - M * B[I];
    end;
  end;
  for I := N - 1 downto 0 do
  begin
    T := B[I];
    for K := I + 1 to N - 1 do
      T := T - A[I * N + K] * B[K];
    B[I] := T / A[I * N + I];
  end;
  Result := True;
end;

{ The quadratic q0 + q1 c + q2 c^2 in c = cos(w) is, but for a factor, the
  squared size of 1 + u1 z^-1 + u2 z^-2 on the unit circle. Each root c of
  the quadratic stands for a pair of roots r and 1 / r in z with
  (r + 1 / r) / 2 = c; the one inside the circle is taken. False when a root
  lies on the circle or the quadratic is none. }
function InsideHalf(Q0, Q1, Q2: Double; out U1, U2: Double): Boolean;
var
  D, M: Double;
  CRe, CIm, RRe, RIm: array[0..1] of Double;
  SRe, SIm, XRe, XIm: Double;
  K: Integer;
begin
  Result := False;
  U1 := 0.0;
  U2 := 0.0;
  if Abs(Q2) < 1.0e-280 then Exit;
  D := Q1 * Q1 - 4.0 * Q2 * Q0;
  if D >= 0.0 then
  begin
    CRe[0] := (-Q1 + Sqrt(D)) / (2.0 * Q2); CIm[0] := 0.0;
    CRe[1] := (-Q1 - Sqrt(D)) / (2.0 * Q2); CIm[1] := 0.0;
  end
  else
  begin
    CRe[0] := -Q1 / (2.0 * Q2); CIm[0] := Sqrt(-D) / (2.0 * Q2);
    CRe[1] := CRe[0];           CIm[1] := -CIm[0];
  end;
  for K := 0 to 1 do
  begin
    if (CIm[K] = 0.0) and (Abs(CRe[K]) <= 1.0) then Exit;
    // r = c - sqrt(c^2 - 1), or with the other sign where that one lies outside
    XRe := Sqr(CRe[K]) - Sqr(CIm[K]) - 1.0;
    XIm := 2.0 * CRe[K] * CIm[K];
    M := Sqrt(Sqr(XRe) + Sqr(XIm));
    SRe := Sqrt(Max(0.0, (M + XRe) / 2.0));
    SIm := Sqrt(Max(0.0, (M - XRe) / 2.0));
    if XIm < 0.0 then SIm := -SIm;
    RRe[K] := CRe[K] - SRe;
    RIm[K] := CIm[K] - SIm;
    if Sqr(RRe[K]) + Sqr(RIm[K]) > 1.0 then
    begin
      RRe[K] := CRe[K] + SRe;
      RIm[K] := CIm[K] + SIm;
    end;
    if Sqr(RRe[K]) + Sqr(RIm[K]) >= 1.0 then Exit;
  end;
  // (1 - r0 z^-1) (1 - r1 z^-1); the roots are real or each other's mirror
  U1 := -(RRe[0] + RRe[1]);
  U2 := RRe[0] * RRe[1] - RIm[0] * RIm[1];
  Result := True;
end;

function Usable(const AC: TDeemphCoeffs): Boolean;
begin
  Result := not (IsNan(AC.b0) or IsInfinite(AC.b0) or IsNan(AC.b1) or IsNan(AC.b2) or IsNan(AC.a1) or IsNan(AC.a2)) and
            (Abs(AC.a2) < 1.0) and (Abs(AC.a1) < 1.0 + AC.a2) and (AC.b0 > 0.0);
end;

function FittedSection(ARate: Integer; out AC: TDeemphCoeffs): Boolean;
var
  A: array[0..24] of Double;
  B: array[0..4] of Double;
  I: Integer;
  F, C, M, Top, B1, B2, A1, A2, Sum: Double;
begin
  Result := False;
  AC := Default(TDeemphCoeffs);
  Top := DeemphasisFitTop(ARate);
  for I := 0 to 4 do
  begin
    if I = 0 then F := 0.0 else F := Top * FIT_POINTS[I];
    C := Cos(2.0 * Pi * F / ARate);
    M := CurveSquared(F);
    // n0 + n1 c + n2 c^2 = M (1 + d1 c + d2 c^2)
    A[I * 5 + 0] := 1.0;
    A[I * 5 + 1] := C;
    A[I * 5 + 2] := C * C;
    A[I * 5 + 3] := -M * C;
    A[I * 5 + 4] := -M * C * C;
    B[I] := M;
  end;
  if not SolveFive(A, B) then Exit;
  if not InsideHalf(B[0], B[1], B[2], B1, B2) then Exit;
  if not InsideHalf(1.0, B[3], B[4], A1, A2) then Exit;
  Sum := 1.0 + B1 + B2;
  if Abs(Sum) < 1.0e-12 then Exit;
  // a constant level goes through unchanged
  AC.b0 := (1.0 + A1 + A2) / Sum;
  AC.b1 := AC.b0 * B1;
  AC.b2 := AC.b0 * B2;
  AC.a1 := A1;
  AC.a2 := A2;
  AC.Fitted := True;
  Result := Usable(AC);
end;

function MatchedSection(ARate: Integer): TDeemphCoeffs;
var
  P, Z: Double;
begin
  Result := Default(TDeemphCoeffs);
  P := Exp(-1.0 / (DEEMPH_T_POLE * ARate));
  Z := Exp(-1.0 / (DEEMPH_T_ZERO * ARate));
  Result.b0 := (1.0 - P) / (1.0 - Z);
  Result.b1 := -Z * Result.b0;
  Result.a1 := -P;
end;

function DesignDeemphasis(ARate: Integer): TDeemphCoeffs;
begin
  if ARate < 1 then ARate := 1;
  if not FittedSection(ARate, Result) then
    Result := MatchedSection(ARate);
end;

procedure Response(const AC: TDeemphCoeffs; ARate: Integer; AFreq: Double; out ANr, ANi, ADr, ADi: Double);
var
  W: Double;
begin
  W := 2.0 * Pi * AFreq / ARate;
  ANr := AC.b0 + AC.b1 * Cos(W) + AC.b2 * Cos(2.0 * W);
  ANi := -AC.b1 * Sin(W) - AC.b2 * Sin(2.0 * W);
  ADr := 1.0 + AC.a1 * Cos(W) + AC.a2 * Cos(2.0 * W);
  ADi := -AC.a1 * Sin(W) - AC.a2 * Sin(2.0 * W);
end;

function DeemphasisFilterDB(const AC: TDeemphCoeffs; ARate: Integer; AFreq: Double): Double;
var
  Nr, Ni, Dr, Di: Double;
begin
  Response(AC, ARate, AFreq, Nr, Ni, Dr, Di);
  Result := 10.0 * Log10((Nr * Nr + Ni * Ni) / (Dr * Dr + Di * Di));
end;

function DeemphasisFilterPhase(const AC: TDeemphCoeffs; ARate: Integer; AFreq: Double): Double;
var
  Nr, Ni, Dr, Di: Double;
begin
  Response(AC, ARate, AFreq, Nr, Ni, Dr, Di);
  Result := ArcTan2(Ni, Nr) - ArcTan2(Di, Dr);
end;

{ TDeemphasis }

constructor TDeemphasis.Create(ARate, AChannels: Integer);
begin
  inherited Create;
  if AChannels < 1 then AChannels := 1;
  if AChannels > DEEMPH_MAX_CHANNELS then AChannels := DEEMPH_MAX_CHANNELS;
  FRate := ARate;
  FChannels := AChannels;
  FC := DesignDeemphasis(ARate);
  Reset;
end;

procedure TDeemphasis.Reset;
var
  I: Integer;
begin
  for I := 0 to DEEMPH_MAX_CHANNELS - 1 do
  begin
    FS1[I] := 0.0;
    FS2[I] := 0.0;
  end;
  FFresh := True;
end;

{ the memory of a steady level X (the filter passes it as it is):
  S2 = (b2 - a2) X, S1 = (b1 - a1) X + S2 }
procedure TDeemphasis.Prime(const AFirst: array of Double);
var
  Ch: Integer;
begin
  for Ch := 0 to FChannels - 1 do
  begin
    FS2[Ch] := (FC.b2 - FC.a2) * AFirst[Ch];
    FS1[Ch] := (FC.b1 - FC.a1) * AFirst[Ch] + FS2[Ch];
  end;
  FFresh := False;
end;

procedure TDeemphasis.Process(ASamples: PDouble; AFrames: Integer);
var
  Ch, I: Integer;
  P: PDouble;
  X, Y, S1, S2, B0, B1, B2, A1, A2: Double;
  First: array[0..DEEMPH_MAX_CHANNELS - 1] of Double;
begin
  if (ASamples = nil) or (AFrames <= 0) then Exit;
  if FFresh then
  begin
    FillChar(First, SizeOf(First), 0);
    for Ch := 0 to FChannels - 1 do First[Ch] := ASamples[Ch];
    Prime(First);
  end;
  B0 := FC.b0; B1 := FC.b1; B2 := FC.b2; A1 := FC.a1; A2 := FC.a2;
  for Ch := 0 to FChannels - 1 do
  begin
    S1 := FS1[Ch];
    S2 := FS2[Ch];
    P := ASamples + Ch;
    for I := 0 to AFrames - 1 do
    begin
      X := P^;
      Y := B0 * X + S1;
      S1 := B1 * X - A1 * Y + S2;
      S2 := B2 * X - A2 * Y + ANTI_DENORMAL;
      P^ := Y;
      Inc(P, FChannels);
    end;
    FS1[Ch] := S1;
    FS2[Ch] := S2;
  end;
end;

procedure TDeemphasis.ProcessSingles(ASamples: PSingle; AFrames: Integer);
var
  Ch, I: Integer;
  P: PSingle;
  X, Y, S1, S2, B0, B1, B2, A1, A2: Double;
  First: array[0..DEEMPH_MAX_CHANNELS - 1] of Double;
begin
  if (ASamples = nil) or (AFrames <= 0) then Exit;
  if FFresh then
  begin
    FillChar(First, SizeOf(First), 0);
    for Ch := 0 to FChannels - 1 do First[Ch] := ASamples[Ch];
    Prime(First);
  end;
  B0 := FC.b0; B1 := FC.b1; B2 := FC.b2; A1 := FC.a1; A2 := FC.a2;
  for Ch := 0 to FChannels - 1 do
  begin
    S1 := FS1[Ch];
    S2 := FS2[Ch];
    P := ASamples + Ch;
    for I := 0 to AFrames - 1 do
    begin
      X := P^;
      Y := B0 * X + S1;
      S1 := B1 * X - A1 * Y + S2;
      S2 := B2 * X - A2 * Y + ANTI_DENORMAL;
      P^ := Y;
      Inc(P, FChannels);
    end;
    FS1[Ch] := S1;
    FS2[Ch] := S2;
  end;
end;

procedure TDeemphasis.TakeMemoryOf(AOther: TDeemphasis);
var
  I: Integer;
begin
  if (AOther = nil) or (AOther = Self) or (AOther.FRate <> FRate) or (AOther.FChannels <> FChannels) then Exit;
  for I := 0 to DEEMPH_MAX_CHANNELS - 1 do
  begin
    FS1[I] := AOther.FS1[I];
    FS2[I] := AOther.FS2[I];
  end;
  FFresh := AOther.FFresh;
end;

end.
