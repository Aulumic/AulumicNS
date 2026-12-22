{%MainUnit AudioSim.lpr}
{ ==============================================================================
  AulumicNS tools - DeemphMeasure.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  De-emphasis measured (AudioSim deemph <rate>). The reference is the
  analogue curve itself: a tone is raised by exactly what pre-emphasis
  raises it by, goes through the filter (AuDeemphasis) and must come out at
  the level it had before.

    level     per tone: what comes out against what went in before the
              raise, in dB (0 is exact), from the tone's two products with a
              sine and a cosine over one second
    phase     per tone: the filter's phase against the analogue filter's.
              Most of the difference is one time shift for all tones; the
              shift that fits best is printed, and per tone what is left
    speed     two channels, time per second of music and what that is of
              one CPU
  ============================================================================}

procedure DeemphCheck(ARate: Integer);
const
  TONES: array[0..15] of Integer = (20, 50, 100, 200, 500, 1000, 2000, 3183, 5000, 8000, 10000, 12000, 15000, 18000, 19000, 20000);
  LEVEL = 0.25;
  SPEED_SECONDS = 20;
var
  D: TDeemphasis;
  A: array of Double;
  Lev, Ph: array[0..15] of Double;
  Used: array[0..15] of Boolean;
  T, I, N: Integer;
  S, C, W, Top, Worst, WorstPh, SumFE, SumFF, Shift, Rest, Ms: Double;
  C0: TDeemphCoeffs;
  T0: QWord;
  Seed: Cardinal;
begin
  if ARate < 8000 then
  begin
    WriteLn('deemph: a sample rate of 8000 or more');
    Halt(2);
  end;
  C0 := DesignDeemphasis(ARate);
  Top := DeemphasisFitTop(ARate);
  WriteLn(Format('de-emphasis at %d Hz: b0 %.12f b1 %.12f b2 %.12f a1 %.12f a2 %.12f fitted=%d, up to %.0f Hz',
    [ARate, C0.b0, C0.b1, C0.b2, C0.a1, C0.a2, Ord(C0.Fitted), Top]));
  Worst := 0.0; SumFE := 0.0; SumFF := 0.0;
  SetLength(A, 2 * ARate);
  for T := 0 to High(TONES) do
  begin
    Used[T] := TONES[T] <= Top + 1.0;
    if not Used[T] then Continue;
    for I := 0 to High(A) do
      A[I] := LEVEL * PreEmphasisGain(TONES[T]) * Sin(2.0 * Pi * TONES[T] * I / ARate);
    D := TDeemphasis.Create(ARate, 1);
    try
      D.Process(@A[0], Length(A));
    finally
      D.Free;
    end;
    S := 0.0; C := 0.0;
    for I := ARate to High(A) do
    begin
      W := 2.0 * Pi * TONES[T] * I / ARate;
      S := S + A[I] * Sin(W);
      C := C + A[I] * Cos(W);
    end;
    Lev[T] := 20.0 * Log10(2.0 * Sqrt(S * S + C * C) / ARate / LEVEL);
    Ph[T] := ArcTan2(C, S) - DeemphasisCurvePhase(TONES[T]);
    if Abs(Lev[T]) > Abs(Worst) then Worst := Lev[T];
    SumFE := SumFE + Ph[T] * TONES[T];
    SumFF := SumFF + Sqr(Double(TONES[T]));
  end;
  // phase difference = 2 pi f x shift, fitted over the tones
  Shift := SumFE / (2.0 * Pi * SumFF);
  WorstPh := 0.0;
  WriteLn('   tone Hz   curve dB   level err dB   phase err deg   beside the shift deg');
  for T := 0 to High(TONES) do
    if Used[T] then
    begin
      Rest := (Ph[T] - 2.0 * Pi * TONES[T] * Shift) * 180.0 / Pi;
      if Abs(Rest) > Abs(WorstPh) then WorstPh := Rest;
      WriteLn(Format('%10d %10.3f %14.6f %15.3f %22.3f', [TONES[T], DeemphasisCurveDB(TONES[T]), Lev[T], Ph[T] * 180.0 / Pi, Rest]));
    end;
  // speed: two channels of noise
  N := ARate * SPEED_SECONDS;
  SetLength(A, N * 2);
  Seed := 1;
  for I := 0 to High(A) do
  begin
    {$push}{$R-}{$Q-}
    Seed := Seed * 1664525 + 1013904223;
    {$pop}
    A[I] := 0.5 * ((Seed shr 8) / 8388608.0 - 1.0);
  end;
  D := TDeemphasis.Create(ARate, 2);
  try
    T0 := GetTickCount64;
    for I := 1 to 5 do
      D.Process(@A[0], N);
    Ms := (GetTickCount64 - T0) / (5.0 * SPEED_SECONDS);
  finally
    D.Free;
  end;
  WriteLn(Format('RESULT mode=deemph rate=%d worst_level_err_db=%.6f time_shift_us=%.3f worst_phase_beside_shift_deg=%.3f ms_per_s_stereo=%.4f cpu_pct=%.3f',
    [ARate, Worst, Shift * 1.0e6, WorstPh, Ms, Ms / 10.0]));
end;
