unit TestSpectrum;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS tests - TestSpectrum
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The spectrum display's two halves (AuSpectrum). The analyser: a sine shows
  in its band at its level and nowhere else, at 44.1 and at 48 kHz; half the
  amplitude is 6 dB less; silence and the bands above half the rate are
  empty; what is shown falls slowly and its peak holds. The tap: every n-th
  mean of the frames is kept, n by the stream's rate; a window is handed out
  as it was written, and refused when it is gone or not yet there. Through
  the play thread: a tone that is played is found in the samples a slice of
  the meter points to, and nothing is stored while no spectrum is shown. The
  bars (TAuSpectrumBars): a bar as high as its value, its mark above it, the
  owner's background behind them, resting marks while not active; the banner
  shows the spectrum in the meter's place, 120 px or less down to 90, else the
  peak meter (and says so). The sixths of an octave of the full screen view.
  =============================================================================}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, AuSpectrum, TestPlayback;

type
  TTestSpectrum = class(TTestCase)
  private
    FAn: TSpectrumAnalyser;
    FBuf: array of Single;
    procedure Sine(AHz, AAmp, ARate: Double);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ASineShowsInItsBandAtItsLevel;
    procedure HalfTheAmplitudeIsSixDbLess;
    procedure SilenceAndBandsAboveHalfTheRateAreEmpty;
    procedure TheBarsFallSlowlyAndThePeakHolds;
    procedure TheBandsAreThirdsOfAnOctave;
    procedure TheFineBandsAreSixthsOfAnOctave;
    procedure TheTapBringsTheRateDown;
    procedure ATapBroughtDownKeepsTheLevelOfTheTreble;
    procedure AToneAboveTheBandsFoldsIntoNoBar;
    procedure TheTapHandsOutTheWindowAsked;
    procedure TheGateCountsAnewAfterAReset;
    procedure TheGateStartsWhereTheTapWasSwitchedOn;
  end;

  TTestSpectrumBars = class(TTestCase)
  published
    procedure ABarIsAsHighAsItsValue;
    procedure ASpectrumShownAgainHasNoOldBars;
    procedure TheBannerShowsTheSpectrumInItsBottomRow;
    procedure TheBannersSpectrumFollowsItsHeight;
    procedure TheBannersSpectrumGivesWayInANarrowWindow;
    procedure TheBannersLinesKeepApartAtALargerText;
  end;

  TTestSpectrumPlayback = class(TPlaybackTestBase)
  protected
    procedure TearDown; override;
  published
    procedure ATonePlayedIsFoundInTheTap;
    procedure NothingIsStoredWhileNoSpectrumIsShown;
  end;

implementation

uses
  uAppConsts, ALAudioTypes, TestHelpers, AuGfx, AuTheme, AuExtra, AuBanner;

{ TTestSpectrum }

procedure TTestSpectrum.SetUp;
begin
  FAn := TSpectrumAnalyser.Create;
  SetLength(FBuf, SPECTRUM_N);
end;

procedure TTestSpectrum.TearDown;
begin
  FAn.Free;
end;

procedure TTestSpectrum.Sine(AHz, AAmp, ARate: Double);
var
  I: Integer;
begin
  for I := 0 to SPECTRUM_N - 1 do
    FBuf[I] := AAmp * Sin(2 * Pi * AHz * I / ARate);
end;

procedure TTestSpectrum.ASineShowsInItsBandAtItsLevel;
const
  RATES: array[0..1] of Double = (44100, 48000);
  TONES: array[0..4] of Double = (63, 250, 1000, 4000, 16000);
var
  R, T, B, Own: Integer;
  Quiet: Double;
begin
  for R := 0 to High(RATES) do
    for T := 0 to High(TONES) do
    begin
      Sine(TONES[T], 1.0, RATES[R]);
      FAn.Analyse(@FBuf[0], RATES[R]);
      Own := SpectrumBandOf(TONES[T]);
      AssertTrue('The tone has a band', Own >= 0);
      AssertEquals(Format('%.0f Hz at %.0f: a sine at full scale is 0 dB', [TONES[T], RATES[R]]),
        0.0, FAn.BandDb(Own), 1.5);
      { in the bass the bands lie a few bins apart: the window's skirt
        reaches further there }
      Quiet := -45;
      if TONES[T] < 200 then Quiet := -35;
      for B := 0 to SPECTRUM_BANDS - 1 do
        if Abs(B - Own) >= 4 then
          AssertTrue(Format('%.0f Hz at %.0f: band %d (%.0f Hz) is quiet, %.1f dB',
            [TONES[T], RATES[R], B, SpectrumBandHz(B), FAn.BandDb(B)]), FAn.BandDb(B) < Quiet);
    end;
end;

procedure TTestSpectrum.HalfTheAmplitudeIsSixDbLess;
var
  B: Integer;
  Full: Double;
begin
  B := SpectrumBandOf(1000);
  Sine(1000, 1.0, 44100);
  FAn.Analyse(@FBuf[0], 44100);
  Full := FAn.BandDb(B);
  Sine(1000, 0.5, 44100);
  FAn.Analyse(@FBuf[0], 44100);
  AssertEquals(-6.02, FAn.BandDb(B) - Full, 0.05);
  FAn.Step(50);
  AssertEquals('Shown on the 60 dB scale', (SPECTRUM_RANGE_DB + FAn.BandDb(B)) / SPECTRUM_RANGE_DB,
    FAn.Level(B), 0.0001);
end;

procedure TTestSpectrum.SilenceAndBandsAboveHalfTheRateAreEmpty;
var
  I, B: Integer;
begin
  for I := 0 to SPECTRUM_N - 1 do FBuf[I] := 0;
  FAn.Analyse(@FBuf[0], 44100);
  FAn.Step(50);
  for B := 0 to SPECTRUM_BANDS - 1 do
    AssertEquals('Silence, band ' + IntToStr(B), 0.0, FAn.Level(B), 0);
  { a file of 22.05 kHz: nothing above 11 kHz, whatever the samples hold }
  for I := 0 to SPECTRUM_N - 1 do FBuf[I] := Random - 0.5;
  FAn.Analyse(@FBuf[0], 22050);
  for B := 0 to SPECTRUM_BANDS - 1 do
    if SpectrumBandHz(B) >= 11025 then
      AssertTrue('Above half the rate, band ' + IntToStr(B), FAn.BandDb(B) <= -200)
    else if SpectrumBandHz(B) >= 100 then
      AssertTrue('Noise fills band ' + IntToStr(B), FAn.BandDb(B) > -60);
  FAn.AnalyseNothing;
  AssertTrue(FAn.BandDb(10) <= -200);
  AssertTrue('A band that is not there', FAn.BandDb(SPECTRUM_BANDS) <= -200);
end;

procedure TTestSpectrum.TheBarsFallSlowlyAndThePeakHolds;
var
  B, I: Integer;
  Top: Double;
begin
  B := SpectrumBandOf(1000);
  Sine(1000, 1.0, 44100);
  FAn.Analyse(@FBuf[0], 44100);
  FAn.Step(50);
  Top := FAn.Level(B);
  AssertTrue('Up at once', Top > 0.95);
  AssertEquals('The peak is the bar', Top, FAn.Peak(B), 0.0001);
  { the tone ends }
  FAn.AnalyseNothing;
  FAn.Step(100);
  AssertEquals('A tenth of a second: a tenth of the fall of a second',
    Top - SPECTRUM_FALL_DB / SPECTRUM_RANGE_DB * 0.1, FAn.Level(B), 0.0001);
  AssertEquals('The peak holds', Top, FAn.Peak(B), 0.0001);
  for I := 1 to 5 do FAn.Step(100);
  AssertEquals('It still holds after 0.6 s', Top, FAn.Peak(B), 0.0001);
  for I := 1 to 4 do FAn.Step(100);
  AssertTrue('Then it falls', FAn.Peak(B) < Top - 0.05);
  AssertTrue('Never below the bar', FAn.Peak(B) >= FAn.Level(B));
  for I := 1 to 40 do FAn.Step(100);
  AssertEquals('The bar reaches the bottom', 0.0, FAn.Level(B), 0);
  AssertEquals('And the peak', 0.0, FAn.Peak(B), 0);
  { a new tone is up at once again }
  FAn.Analyse(@FBuf[0], 44100);
  FAn.Step(50);
  AssertEquals(Top, FAn.Level(B), 0.0001);
  FAn.Reset;
  AssertEquals(0.0, FAn.Level(B), 0);
end;

procedure TTestSpectrum.TheBandsAreThirdsOfAnOctave;
begin
  AssertEquals(20.0, SpectrumBandHz(0), 0.001);
  AssertEquals(40.0, SpectrumBandHz(3), 0.001);
  AssertEquals(20480.0, SpectrumBandHz(30), 0.1);
  AssertEquals(0, SpectrumBandOf(20));
  AssertEquals(17, SpectrumBandOf(1000));
  AssertEquals(30, SpectrumBandOf(20000));
  AssertEquals(-1, SpectrumBandOf(10));
  AssertEquals(-1, SpectrumBandOf(30000));
  AssertEquals(-1, SpectrumBandOf(0));
end;

{ the full screen view's analyser: 61 bands of a sixth of an octave, a sine
  at full scale in its own band at 0 dB, the bands three away quiet }
procedure TTestSpectrum.TheFineBandsAreSixthsOfAnOctave;
var
  Fine: TSpectrumAnalyser;
  B, Own: Integer;
begin
  Fine := TSpectrumAnalyser.Create(6);
  try
    AssertEquals(SPECTRUM_FINE_BANDS, Fine.Bands);
    AssertEquals(31, FAn.Bands);
    AssertEquals(20.0, Fine.BandHz(0), 0.001);
    AssertEquals(40.0, Fine.BandHz(6), 0.001);
    AssertEquals(20480.0, Fine.BandHz(60), 0.1);
    Sine(1000, 1.0, 44100);
    Fine.Analyse(@FBuf[0], 44100);
    Own := Round(6 * Log2(1000 / 20));
    AssertEquals('1 kHz in its sixth of an octave', 0.0, Fine.BandDb(Own), 1.5);
    { a sixth is half a third: the bands right beside it hold none of the tone }
    AssertTrue(Format('The band below is quiet: %.1f dB', [Fine.BandDb(Own - 1)]), Fine.BandDb(Own - 1) < -20);
    AssertTrue(Format('The band above is quiet: %.1f dB', [Fine.BandDb(Own + 1)]), Fine.BandDb(Own + 1) < -20);
    for B := 0 to Fine.Bands - 1 do
      if Abs(B - Own) >= 4 then
        AssertTrue(Format('Band %d (%.0f Hz) is quiet: %.1f dB', [B, Fine.BandHz(B), Fine.BandDb(B)]),
          Fine.BandDb(B) < -40);
    Fine.Step(50);
    AssertTrue('Shown at the top', Fine.Level(Own) > 0.95);
    AssertEquals('A band that is not there', 0.0, Fine.Level(61), 0);
  finally
    Fine.Free;
  end;
end;

procedure TTestSpectrum.TheTapBringsTheRateDown;
var
  Tap: TSpectrumTap;
  Got: array[0..9] of Single;
  I: Integer;
begin
  Tap := TSpectrumTap.Create;
  try
    { 352.8 kHz: one sample of every eight, at 44.1 kHz; a steady level comes
      out as it is }
    Tap.SetStreamRate(352800);
    AssertEquals(44100.0, Tap.Rate, 0.001);
    for I := 0 to 8 * 1000 - 1 do Tap.Add(0.375);
    AssertEquals(1000, Tap.WritePos);
    AssertTrue(Tap.Read(1000, 10, @Got[0]));
    for I := 0 to 9 do AssertEquals('A steady level', 0.375, Got[I], 1e-6);
    { the rates of the files: nothing is left out at 44.1 and 48 kHz }
    Tap.SetStreamRate(44100);
    AssertEquals(44100.0, Tap.Rate, 0.001);
    Tap.Add(0.25);
    AssertEquals(1001, Tap.WritePos);
    Tap.SetStreamRate(96000);
    AssertEquals(48000.0, Tap.Rate, 0.001);
    Tap.SetStreamRate(768000);
    AssertEquals(768000 / 17, Tap.Rate, 0.001);
    Tap.SetStreamRate(22050);
    AssertEquals('A low rate stays what it is', 22050.0, Tap.Rate, 0.001);
  finally
    Tap.Free;
  end;
end;

{ the samples of a stream at ARate brought down by the tap, then analysed at
  the tap's rate }
procedure TapAndAnalyse(AAn: TSpectrumAnalyser; ARate, AHz, AAmp: Double);
var
  Tap: TSpectrumTap;
  Got: array of Single;
  I, N: Integer;
begin
  Tap := TSpectrumTap.Create;
  try
    Tap.SetStreamRate(Round(ARate));
    N := Round(ARate / Tap.Rate) * (SPECTRUM_N + 2048);
    for I := 0 to N - 1 do Tap.Add(AAmp * Sin(2 * Pi * AHz * I / ARate));
    Got := nil;
    SetLength(Got, SPECTRUM_N);
    if not Tap.Read(Tap.WritePos, SPECTRUM_N, @Got[0]) then raise Exception.Create('no window');
    AAn.Analyse(@Got[0], Tap.Rate);
  finally
    Tap.Free;
  end;
end;

{ a tone of the treble in a stream of a high rate shows at the level it has
  in a stream of 44.1 or 48 kHz: what brings the rate down does not dim it }
procedure TTestSpectrum.ATapBroughtDownKeepsTheLevelOfTheTreble;
const
  RATES: array[0..3] of Integer = (96000, 192000, 352800, 705600);
  TONES: array[0..2] of Double = (8000, 12500, 18000);
var
  R, T, B, D: Integer;
  Direct: Double;
begin
  for R := 0 to High(RATES) do
    for T := 0 to High(TONES) do
    begin
      B := SpectrumBandOf(TONES[T]);
      { the same tone in a stream of the rate the tap brings it down to }
      D := 1;
      while RATES[R] div (D + 1) >= 44100 do Inc(D);
      TapAndAnalyse(FAn, RATES[R] / D, TONES[T], 0.5);
      Direct := FAn.BandDb(B);
      TapAndAnalyse(FAn, RATES[R], TONES[T], 0.5);
      AssertEquals(Format('%.0f Hz in a stream of %d Hz', [TONES[T], RATES[R]]), Direct, FAn.BandDb(B), 0.1);
    end;
end;

{ a loud tone above 22 kHz in a stream of a high rate leaves the bars empty:
  nothing of it folds down into the bands }
procedure TTestSpectrum.AToneAboveTheBandsFoldsIntoNoBar;
const
  RATES: array[0..2] of Integer = (96000, 192000, 352800);
  TONES: array[0..2] of Double = (26000, 30000, 40000);
var
  R, T, B: Integer;
begin
  for R := 0 to High(RATES) do
    for T := 0 to High(TONES) do
    begin
      TapAndAnalyse(FAn, RATES[R], TONES[T], 1.0);
      for B := 0 to SPECTRUM_BANDS - 1 do
        if FAn.BandDb(B) > -SPECTRUM_RANGE_DB then
          Fail(Format('%.0f Hz in a stream of %d Hz shows %.1f dB at %.0f Hz', [TONES[T], RATES[R], FAn.BandDb(B),
            FAn.BandHz(B)]));
    end;
end;

procedure TTestSpectrum.TheTapHandsOutTheWindowAsked;
var
  Tap: TSpectrumTap;
  Got: array of Single;
  I: Integer;
begin
  Tap := TSpectrumTap.Create;
  SetLength(Got, 4096);
  try
    Tap.SetStreamRate(44100);
    AssertFalse('Nothing written yet', Tap.Read(100, 100, @Got[0]));
    for I := 0 to 9999 do Tap.Add(I / 16384);
    AssertTrue(Tap.Read(5000, 100, @Got[0]));
    AssertEquals('The first of the window', 4900 / 16384, Got[0], 1e-6);
    AssertEquals('The last', 4999 / 16384, Got[99], 1e-6);
    AssertFalse('Beyond what is written', Tap.Read(10001, 100, @Got[0]));
    AssertTrue('Up to the newest sample', Tap.Read(10000, 4096, @Got[0]));
    AssertEquals(9999 / 16384, Got[4095], 1e-6);
    { the ring comes round: an old window is gone, a new one is there }
    for I := 10000 to 10000 + SPECTRUM_RING - 1 do Tap.Add((I and 16383) / 16384);
    AssertFalse('Gone', Tap.Read(5000, 100, @Got[0]));
    AssertTrue(Tap.Read(Tap.WritePos, 4096, @Got[0]));
    AssertEquals(((10000 + SPECTRUM_RING - 1) and 16383) / 16384, Got[4095], 1e-6);
    AssertFalse('No window of nothing', Tap.Read(Tap.WritePos, 0, @Got[0]));
    AssertFalse('No window larger than the ring', Tap.Read(Tap.WritePos, SPECTRUM_RING, @Got[0]));
  finally
    Tap.Free;
  end;
end;

{ Which windows count: the first position seen is the mark, a window counts
  once it lies wholly behind it. A new stream counts its samples from 0
  again: without a Reset no window of it would count for as long as the old
  stream had played; with one, the first position of the new stream is the
  new mark. The counts wrap. }
procedure TTestSpectrum.TheGateCountsAnewAfterAReset;
var
  G: TSpectrumGate;
  P: LongInt;
begin
  G := TSpectrumGate.Create;
  try
    { the tap comes on in the middle of a stream }
    AssertFalse('The first position is the mark', G.Allows(13000000));
    AssertFalse('Not yet a whole window behind it', G.Allows(13000000 + SPECTRUM_N - 1));
    AssertTrue('A whole window behind it', G.Allows(13000000 + SPECTRUM_N));
    AssertTrue(G.Allows(13000000 + 50000));
    { a new stream, no Reset: its positions lie far in front of the mark }
    P := 882;
    while P < 500000 do
    begin
      AssertFalse('Without a Reset the new stream never counts', G.Allows(P));
      Inc(P, 44100);
    end;
    { with one: the new stream's first position is the mark }
    G.Reset;
    AssertFalse('The new mark', G.Allows(882));
    AssertFalse(G.Allows(882 + SPECTRUM_N - 1));
    AssertTrue('A window of the new stream', G.Allows(882 + SPECTRUM_N));
    { the counts wrap: a mark just below the highest number }
    G.Reset;
    AssertFalse(G.Allows(High(LongInt) - 100));
    {$PUSH}{$Q-}{$R-}
    P := LongInt(Cardinal(High(LongInt) - 100) + Cardinal(SPECTRUM_N));
    {$POP}
    AssertTrue('Across the wrap', G.Allows(P));
  finally
    G.Free;
  end;
end;

{ Switched on at a place: a slice that was made before it (still on its way
  when the spectrum is shown again) is not a window, and does not move the
  mark }
procedure TTestSpectrum.TheGateStartsWhereTheTapWasSwitchedOn;
var
  G: TSpectrumGate;
begin
  G := TSpectrumGate.Create;
  try
    G.StartAt(50000);
    AssertFalse('A slice from before the tap was switched on', G.Allows(20000));
    AssertFalse('Nor a window behind that old slice', G.Allows(20000 + SPECTRUM_N));
    AssertFalse(G.Allows(50000 + SPECTRUM_N - 1));
    AssertTrue('A window wholly behind the switch', G.Allows(50000 + SPECTRUM_N));
    // after a Reset the first position seen is the mark again
    G.Reset;
    AssertFalse(G.Allows(300));
    AssertTrue(G.Allows(300 + SPECTRUM_N));
  finally
    G.Free;
  end;
end;

{ TTestSpectrumBars }

type
  TBackPainter = class
    Calls: Integer;
    procedure Back(Sender: TObject; G: TGfx);
  end;

const
  BACK_COLOUR = $FF102030;

procedure TBackPainter.Back(Sender: TObject; G: TGfx);
begin
  Inc(Calls);
  G.FillRect(0, 0, TAuSpectrumBars(Sender).Width, TAuSpectrumBars(Sender).Height, BACK_COLOUR);
end;

// the rows of column X that are not the background, from the bottom up
function RowsUp(B: TGfxBitmap; X: Integer): Integer;
var
  Y: Integer;
begin
  Result := 0;
  for Y := B.Height - 1 downto 0 do
    if B.Row(Y)[X] <> BACK_COLOUR then Inc(Result) else Exit;
end;

function Rendered(C: TAuSpectrumBars): TGfxBitmap;
var
  G: TGfx;
begin
  G := TGfx.CreateBitmap(C.Width, C.Height, True);
  try
    C.RenderTo(G);
    Result := G.ToBitmap;
  finally
    G.Free;
  end;
end;

{ four bands in 102 x 102 px (100 px of room for a value): 0.5 is 50 rows,
  1.0 is 100, 0 none; the mark of 0.8 above the bar of 0.3 is drawn apart
  from it; the background comes from the owner; a control not active shows
  the background alone }
procedure TTestSpectrumBars.ABarIsAsHighAsItsValue;
var
  C: TAuSpectrumBars;
  Bk: TBackPainter;
  B: TGfxBitmap;
  X, Y, Marks: Integer;
begin
  CurDpi := 96;
  C := TAuSpectrumBars.Create(nil);
  Bk := TBackPainter.Create;
  try
    C.SetBounds(0, 0, 100, 102);
    C.OnPaintBack := @Bk.Back;
    C.RestBands := 4;
    C.Active := True;
    { the third band is empty but its peak is not: no mark floats there }
    C.SetBands([0.5, 1.0, 0.0, 0.3], [0.5, 1.0, 0.6, 0.8]);
    AssertEquals(4, C.BandCount);
    B := Rendered(C);
    try
      AssertTrue('The owner painted the background', Bk.Calls > 0);
      AssertEquals('Half', 50, RowsUp(B, 12));
      AssertEquals('Full', 100, RowsUp(B, 37));
      AssertEquals('Nothing', 0, RowsUp(B, 62));
      for Y := 0 to B.Height - 1 do
        AssertEquals('No mark over an empty place', BACK_COLOUR, B.Row(Y)[62]);
      { bars and gaps on whole pixels: 25 px of room each, a bar of 18, sharp
        at both edges }
      AssertEquals('Left of the first bar', BACK_COLOUR, B.Row(B.Height - 1)[2]);
      AssertTrue('Its first pixel', B.Row(B.Height - 1)[3] <> BACK_COLOUR);
      AssertEquals('The whole bar is one colour', B.Row(B.Height - 1)[3], B.Row(B.Height - 1)[20]);
      AssertEquals('Right of it', BACK_COLOUR, B.Row(B.Height - 1)[21]);
      { the peak meter's colours by height: a bar up to half the scale is one
        colour (green); the full bar ends in another (red) above the same foot }
      AssertEquals('The half bar is green to its top', B.Row(B.Height - 1)[12], B.Row(B.Height - 49)[12]);
      AssertEquals('Every bar has the same foot', B.Row(B.Height - 1)[12], B.Row(B.Height - 1)[37]);
      AssertTrue('The full bar changes colour towards its top', B.Row(B.Height - 99)[37] <> B.Row(B.Height - 1)[37]);
      AssertTrue('Amber in between', (B.Row(B.Height - 70)[37] <> B.Row(B.Height - 1)[37]) and
        (B.Row(B.Height - 70)[37] <> B.Row(B.Height - 99)[37]));
      AssertEquals('The bar of 0.3', 30, RowsUp(B, 87));
      { the mark of 0.8: two rows near 80 above the bottom, with background below it }
      Marks := 0;
      for Y := B.Height - 1 - 82 to B.Height - 1 - 78 do
        if B.Row(Y)[87] <> BACK_COLOUR then Inc(Marks);
      AssertEquals('The mark of the peak', 2, Marks);
      AssertEquals('Between bar and mark the background', BACK_COLOUR, B.Row(B.Height - 1 - 50)[87]);
    finally
      DisposeBitmap(B);
    end;
    C.Active := False;
    { values handed in while it is off are not drawn either }
    C.SetBands([0.5, 1.0, 0.7, 0.3], [0.5, 1.0, 0.7, 0.8]);
    B := Rendered(C);
    try
      { not active: only the resting marks, 2 rows at the foot, one in each
        of the RestBands places }
      Marks := 0;
      for X := 0 to C.Width - 1 do
      begin
        AssertTrue('Not active: no more than a resting mark', RowsUp(B, X) <= 2);
        if (RowsUp(B, X) = 2) and ((X = 0) or (RowsUp(B, X - 1) = 0)) then Inc(Marks);
      end;
      AssertEquals('One mark for each place', C.RestBands, Marks);
    finally
      DisposeBitmap(B);
    end;
    { without resting marks: the background alone }
    C.RestMarks := False;
    B := Rendered(C);
    try
      for X := 0 to C.Width - 1 do
        AssertEquals('No resting mark', 0, RowsUp(B, X));
    finally
      DisposeBitmap(B);
    end;
  finally
    Bk.Free;
    C.Free;
  end;
end;

{ the bars it showed before it was hidden are not shown again: shown anew it
  starts empty (they would flash up until the next values came) }
procedure TTestSpectrumBars.ASpectrumShownAgainHasNoOldBars;
var
  C: TAuSpectrumBars;
  Bk: TBackPainter;
  B: TGfxBitmap;
  X: Integer;
begin
  CurDpi := 96;
  C := TAuSpectrumBars.Create(nil);
  Bk := TBackPainter.Create;
  try
    C.SetBounds(0, 0, 100, 102);
    C.OnPaintBack := @Bk.Back;
    C.RestBands := 4;
    C.Active := True;
    C.SetBands([0.5, 1.0, 0.7, 0.3], [0.5, 1.0, 0.7, 0.8]);
    C.Visible := False;
    C.Visible := True;
    AssertTrue('Still on', C.Active);
    B := Rendered(C);
    try
      for X := 0 to C.Width - 1 do
        AssertEquals(Format('No old bar at %d', [X]), 0, RowsUp(B, X));
    finally
      DisposeBitmap(B);
    end;
    { new values are drawn again }
    C.SetBands([0.5, 1.0, 0.7, 0.3], [0.5, 1.0, 0.7, 0.8]);
    B := Rendered(C);
    try
      AssertEquals('New values: half', 50, RowsUp(B, 12));
    finally
      DisposeBitmap(B);
    end;
  finally
    Bk.Free;
    C.Free;
  end;
end;

{ a banner with a track playing, its meter set to the spectrum }
function PlayingBanner(AWidth, AHeight: Integer): TNowPlayingBanner;
begin
  CurDpi := 96;
  Result := TNowPlayingBanner.Create(nil);
  Result.Playing := True;
  Result.Title := 'Morning Over the Bridge';
  Result.Album := 'First Light';
  Result.Genre := 'Jazz';
  Result.Meta := 'Track 1 of 8  ' + #$E2#$80#$A2 + '  1:24 / 47:18';
  Result.Codec := 'FLAC';
  Result.Resolution := '16 bit / 44.1 kHz';
  Result.Channels := 'Stereo';
  Result.RateText := 'Bit-perfect: 44.1 kHz';
  Result.Badge := bbBitPerfect;
  Result.SetArtists(['The Example Quartet']);
  Result.ShowMeter := True;
  Result.ShowSpectrum := True;
  Result.SetBounds(0, 0, AWidth, AHeight);
  Result.Changed;
end;

{ the spectrum in the bottom row: after the track line, up to the end of the
  text column, its foot on the line's; the peak meter's column is gone }
procedure TTestSpectrumBars.TheBannerShowsTheSpectrumInItsBottomRow;
var
  Bn: TNowPlayingBanner;
  MetaR: Integer;
begin
  Bn := PlayingBanner(1300, 200);
  try
    AssertTrue('The spectrum', Bn.Spectrum.Visible);
    AssertFalse('One at a time', Bn.Meter.Visible);
    AssertFalse('Not squeezed', Bn.SpectrumSqueezed);
    AssertEquals('The full screen''s fine bands', 61, Bn.Spectrum.RestBands);
    AssertEquals('Whole bars', 0, Bn.Spectrum.Width mod 61);
    { the track line's box ends on the bottom row; its letters stand on
      the baseline above the room for descenders, and so do the bars }
    AssertEquals('Its foot on the track line''s baseline',
      Bn.Height - 10 - Ceil(Bn.MetaFont.LineHeight) - 2 + Round(Bn.MetaFont.Baseline),
      Bn.Spectrum.Top + Bn.Spectrum.Height);
    AssertTrue('Above the bottom row by the room for descenders',
      Bn.Spectrum.Top + Bn.Spectrum.Height <= Bn.Height - 10 - 4);
    AssertTrue('The baseline from DirectWrite, not the estimate',
      Abs(Bn.MetaFont.Baseline - Bn.MetaFont.LineHeight * 0.75) > 0.01);
    MetaR := Bn.TextLeft + Ceil(TextWidth(Bn.Meta, Bn.MetaFont));
    AssertTrue('After the track line', Bn.Spectrum.Left >= MetaR + 12);
    AssertTrue('Before the badge', Bn.Spectrum.Left + Bn.Spectrum.Width <= Bn.BadgeRowLeft - 12);
    AssertEquals('Thin bars: 7 px each at the most', 61 * 7, Bn.Spectrum.Width);
    AssertEquals('Right after the track line, 20 px from it', MetaR + 20, Bn.Spectrum.Left);

    AssertTrue('Within the text column', Bn.Spectrum.Left + Bn.Spectrum.Width <= Bn.TextRight);
    AssertTrue('Below the text lines', Bn.Spectrum.Top >= Bn.TextBottom);
    AssertTrue('Not a sliver', Bn.Spectrum.Height >= 24);
    AssertEquals('The people line is there too', 0, Length(Bn.OverflowPeople));
    AssertFalse('No resting marks in the banner', Bn.Spectrum.RestMarks);
    Bn.ShowSpectrum := False;
    AssertTrue('The peak meter', Bn.Meter.Visible);
    AssertFalse(Bn.Spectrum.Visible);
    Bn.ShowSpectrum := True;
    Bn.ShowMeter := False;
    AssertFalse('Off: neither', Bn.Spectrum.Visible or Bn.Meter.Visible);
    AssertFalse('Off is not squeezed', Bn.SpectrumSqueezed);
  finally
    Bn.Free;
  end;
end;

{ a larger text size: the lines share the height there is, so that the last
  one does not reach into the row at the bottom (the track line, the badge);
  at the normal size they are 10 px apart whatever the height }
procedure TTestSpectrumBars.TheBannersLinesKeepApartAtALargerText;
var
  Bn: TNowPlayingBanner;
  H, P: Integer;
  F: TGfxFont;
begin
  try
    for P := 9 to 12 do
    begin
      FontScale := P / 10;
      Bn := PlayingBanner(1300, UI_TOP_PANEL_DEFAULTHEIGHT);
      try
        Bn.ShowSpectrum := False;
        { (MAX_H and more is what the splitter allows; the four lines are there
          from three quarters of it on) }
        H := 320;
        while H >= UI_TOP_PANEL_DEFAULTHEIGHT - 10 do
        begin
          Bn.SetBounds(0, 0, 1300, H);
          Bn.Changed;
          F := UIFont(16);         // (12 points, the two lower lines from the standard height on)
          if (P <= 10) and (H >= UI_TOP_PANEL_DEFAULTHEIGHT) then
            AssertEquals(Format('%d %%, %d px: as far apart as ever', [P * 10, H]),
              10, Bn.SourceRowTop(3, F) - Bn.SourceRowTop(2, F) - Ceil(F.LineHeight));
          AssertTrue(Format('%d %%, %d px: the text ends at %d, the track line begins at %d', [P * 10, H, Bn.TextBottom,
            H - 10 - Ceil(Bn.MetaFont.LineHeight) - 2]), Bn.TextBottom <= H - 10 - Ceil(Bn.MetaFont.LineHeight) - 2);
          AssertTrue(Format('%d %%, %d px: the rate line above the badge', [P * 10, H]),
            Bn.SourceRowTop(3, F) + Ceil(F.LineHeight) <= H - 10 - 24);
          AssertTrue(Format('%d %%, %d px: the lines apart', [P * 10, H]),
            Bn.SourceRowTop(3, F) - Bn.SourceRowTop(2, F) >= Ceil(F.LineHeight) + 3);
          Dec(H, 10);
        end;
      finally
        Bn.Free;
      end;
    end;
  finally
    FontScale := 1;
  end;
end;

{ a lower banner, a lower spectrum: the people line and then the genre line
  make room for it, so it stays down to a low banner; below that it is not
  shown (as the text lines that do not fit), with nothing in its place, and
  it does not come back }
procedure TTestSpectrumBars.TheBannersSpectrumFollowsItsHeight;
var
  Bn: TNowPlayingBanner;
  H, Lowest, Tallest: Integer;
  Hidden: Boolean;
begin
  Bn := PlayingBanner(1300, 200);
  try
    Lowest := 0;
    Hidden := False;
    Tallest := 0;
    H := 200;
    while H >= 60 do
    begin
      Bn.SetBounds(0, 0, 1300, H);
      if Bn.Spectrum.Visible then
      begin
        AssertFalse(Format('%d px: shown again after it went', [H]), Hidden);
        AssertTrue(Format('%d px: below the text lines', [H]), Bn.Spectrum.Top >= Bn.TextBottom + 10);
        AssertTrue(Format('%d px: not a sliver (%d)', [H, Bn.Spectrum.Height]), Bn.Spectrum.Height >= 14);
        AssertEquals(Format('%d px: its foot on the track line''s baseline', [H]),
          H - 10 - Ceil(Bn.MetaFont.LineHeight) - 2 + Round(Bn.MetaFont.Baseline), Bn.Spectrum.Top + Bn.Spectrum.Height);
        if H = 200 then Tallest := Bn.Spectrum.Height;
        AssertTrue(Format('%d px: not higher than at the default height', [H]), Bn.Spectrum.Height <= Tallest);
        Lowest := H;
      end
      else
      begin
        Hidden := True;
        AssertFalse(Format('%d px: no peak meter in its place', [H]), Bn.Meter.Visible);
        AssertFalse(Format('%d px: the window is not too narrow', [H]), Bn.SpectrumSqueezed);
      end;
      Dec(H, 5);
    end;
    AssertTrue(Format('It stays down to a low banner (gone below %d px)', [Lowest]), Lowest <= 120);
    AssertTrue('A small banner has none', Hidden);
  finally
    Bn.Free;
  end;
end;

{ from wide to narrow: never wider than before, then not shown - the menus
  can say the window is too narrow }
procedure TTestSpectrumBars.TheBannersSpectrumGivesWayInANarrowWindow;
var
  Bn: TNowPlayingBanner;
  W, Last, MetaR: Integer;
  Gone: Boolean;
begin
  Bn := PlayingBanner(1600, 200);
  try
    Last := MaxInt;
    Gone := False;
    W := 1600;
    while W >= 500 do
    begin
      Bn.SetBounds(0, 0, W, 200);
      if Bn.Spectrum.Visible then
      begin
        AssertFalse(Format('%d px: shown again after it went', [W]), Gone);
        AssertTrue(Format('%d px: not wider than before', [W]), Bn.Spectrum.Width <= Last);
        AssertTrue(Format('%d px: within the text column', [W]),
          Bn.Spectrum.Left + Bn.Spectrum.Width <= Bn.TextRight);
        AssertTrue(Format('%d px: before the badge', [W]),
          Bn.Spectrum.Left + Bn.Spectrum.Width <= Bn.BadgeRowLeft - 12);
        MetaR := Bn.TextLeft + Ceil(TextWidth(Bn.Meta, Bn.MetaFont));
        AssertTrue(Format('%d px: after the track line', [W]), Bn.Spectrum.Left >= MetaR + 12);
        AssertEquals(Format('%d px: right after the track line', [W]), MetaR + 20, Bn.Spectrum.Left);

        Last := Bn.Spectrum.Width;
      end
      else
      begin
        Gone := True;
        AssertTrue(Format('%d px: the menus can say so', [W]), Bn.SpectrumSqueezed);
        AssertFalse(Format('%d px: no peak meter in its place', [W]), Bn.Meter.Visible);
      end;
      Dec(W, 10);
    end;
    AssertTrue('A narrow window has none', Gone);
    Bn.SetBounds(0, 0, 1600, 200);
    AssertTrue('Wide again', Bn.Spectrum.Visible);
    AssertFalse(Bn.SpectrumSqueezed);
  finally
    Bn.Free;
  end;
end;

{ TTestSpectrumPlayback }

procedure TTestSpectrumPlayback.TearDown;
begin
  SpectrumTapOn := False;
  inherited TearDown;
end;

{ A tone of 1 kHz at -6 dBFS, 1.2 s, played into the memory output: the last
  slice of the meter says where the samples stood, and the samples in front
  of that place hold the tone at its level }
procedure TTestSpectrumPlayback.ATonePlayedIsFoundInTheTap;
var
  Slices: array[0..255] of TMeterSlice;
  N, B, Own: Integer;
  Buf: array of Single;
  Rate: Double;
  An: TSpectrumAnalyser;
begin
  SpectrumTapOn := True;
  WriteToneWav(FDir + 'tone.wav', 1000, -6, 1.2, 44100);
  Play(FDir + 'tone.wav');
  AssertTrue('The thread ends by itself', WaitForEnd(20000));
  CheckNoError;
  FThread.ReadMeterSlices(Slices, N);
  AssertTrue('The meter measured slices', N > 10);
  AssertTrue('A slice says where the samples stood', Slices[N - 1].TapPos > 44100);
  AssertTrue('Later slices stand further on', Slices[N - 1].TapPos > Slices[N - 2].TapPos);
  SetLength(Buf, SPECTRUM_N);
  AssertTrue('The window in front of the last slice is there',
    FThread.ReadSpectrum(Slices[N - 1].TapPos, SPECTRUM_N, @Buf[0], Rate));
  AssertEquals(44100.0, Rate, 0.001);
  An := TSpectrumAnalyser.Create;
  try
    An.Analyse(@Buf[0], Rate);
    Own := SpectrumBandOf(1000);
    AssertEquals('The tone at its level', -6.0, An.BandDb(Own), 1.5);
    for B := 0 to SPECTRUM_BANDS - 1 do
      if Abs(B - Own) >= 4 then
        AssertTrue(Format('Band %d is quiet: %.1f dB', [B, An.BandDb(B)]), An.BandDb(B) < -45);
  finally
    An.Free;
  end;
end;

procedure TTestSpectrumPlayback.NothingIsStoredWhileNoSpectrumIsShown;
var
  Slices: array[0..255] of TMeterSlice;
  N: Integer;
  Buf: array of Single;
  Rate: Double;
begin
  SpectrumTapOn := False;
  WriteToneWav(FDir + 'tone.wav', 1000, -6, 0.5, 44100);
  Play(FDir + 'tone.wav');
  AssertTrue(WaitForEnd(20000));
  CheckNoError;
  FThread.ReadMeterSlices(Slices, N);
  AssertTrue('The meter still measures', N > 5);
  AssertEquals('No sample was stored', 0, Slices[N - 1].TapPos);
  SetLength(Buf, SPECTRUM_N);
  AssertFalse(FThread.ReadSpectrum(0, SPECTRUM_N, @Buf[0], Rate));
end;

initialization
  RegisterTest(TTestSpectrum);
  RegisterTest(TTestSpectrumBars);
  RegisterTest(TTestSpectrumPlayback);

end.
