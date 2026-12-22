unit TestDeemphasis;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS tests - TestDeemphasis
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  De-emphasis (AuDeemphasis): the curve has the values of its formula; the
  filter follows it at every sample rate and is stable at any; tones raised
  by the pre-emphasis come out level; a constant level goes through; reads
  of any size give the same samples; every channel has its own memory;
  Reset; silence after music; and the samples of a fixed signal are held.

  The mark (TTestPreEmphasisMark): a track is known as recorded with
  pre-emphasis from the FLAGS line of its track in a cue sheet - beside the
  file or inside it - and from the tag PRE_EMPHASIS or PRE-EMPHASIS of a
  Vorbis comment or an ID3 tag.
  =============================================================================}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, AuDeemphasis;

type
  TTestDeemphasis = class(TTestCase)
  published
    procedure TheCurveHasTheValuesOfItsFormula;
    procedure TheFilterFollowsTheCurveAtEveryRate;
    procedure TheFilterIsStableAtAnyRate;
    procedure RaisedTonesComeOutLevel;
    procedure AConstantLevelGoesThrough;
    procedure ReadsOfAnySizeGiveTheSameSamples;
    procedure EveryChannelHasItsOwnMemory;
    procedure ResetForgetsWhatWentThrough;
    procedure SilenceAfterMusicDiesAway;
    procedure TheSamplesStayAsTheyAre;
    procedure APeakIsHardlyRaised;
    procedure AFilterGoesOnWhereAnotherStopped;
    procedure SinglesGiveTheSamplesOfDoubles;
    procedure AFreshFilterStartsAtTheLevelOfItsFirstSample;
  end;

  TTestPreEmphasisMark = class(TTestCase)
  private
    FDir: string;
    procedure FlacWithTag(const AFile, AName, AValue: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheFlagsLineMarksItsTrack;
    procedure TheTagNamesAndValues;
    procedure ATagOfAFlacFileMarksIt;
    procedure ATxxxFrameOfAnId3TagMarksIt;
    procedure ATrackOfACueSheetKnowsItsFlag;
    procedure ASheetInsideAFileMarksItsTracks;
    procedure ATagOfTheWholeFileMarksEveryCueTrack;
    procedure AMarkBehindManyFieldsIsFound;
    procedure ACueFlagCountsWhenTheTagsCannotBeRead;
  end;

implementation

uses
  ALCueSheet, AuAudioTypes, ALMetadata, AudioTag, baseTag, tag_vorbis, TestHelpers;

type
  TDoubles = array of Double;

const
  RATES: array[0..11] of Integer = (32000, 44100, 48000, 64000, 88200, 96000, 176400, 192000, 352800, 384000, 705600, 768000);
  LOW_RATES: array[0..5] of Integer = (8000, 11025, 12000, 16000, 22050, 24000);

{ a signal that is the same in every run: a few tones and a little noise }
function Signal(AFrames, AChannels, ARate: Integer): TDoubles;
var
  I, Ch: Integer;
  Seed: Cardinal;
  V: Double;
begin
  Result := nil;
  SetLength(Result, AFrames * AChannels);
  Seed := 12345;
  for I := 0 to AFrames - 1 do
    for Ch := 0 to AChannels - 1 do
    begin
      {$push}{$R-}{$Q-}
      Seed := Seed * 1664525 + 1013904223;
      {$pop}
      V := 0.3 * Sin(2.0 * Pi * (440.0 + 310.0 * Ch) * I / ARate) +
           0.2 * Sin(2.0 * Pi * (6000.0 + 1700.0 * Ch) * I / ARate) +
           0.1 * ((Seed shr 8) / 8388608.0 - 1.0);
      Result[I * AChannels + Ch] := V;
    end;
end;

function HashOf(const A: TDoubles): QWord;
var
  I: Integer;
  P: PByte;
begin
  Result := QWord($CBF29CE484222325);
  P := PByte(@A[0]);
  {$push}{$R-}{$Q-}
  for I := 0 to Length(A) * SizeOf(Double) - 1 do
  begin
    Result := (Result xor P[I]) * QWord($100000001B3);
  end;
  {$pop}
end;

{ size of a tone of AFreq in the last second of A (one channel), by its two
  products with a sine and a cosine over whole periods }
function ToneSize(const A: TDoubles; ARate: Integer; AFreq: Double): Double;
var
  I, First: Integer;
  S, C, W: Double;
begin
  S := 0.0; C := 0.0;
  First := Length(A) - ARate;
  for I := First to High(A) do
  begin
    W := 2.0 * Pi * AFreq * I / ARate;
    S := S + A[I] * Sin(W);
    C := C + A[I] * Cos(W);
  end;
  Result := 2.0 * Sqrt(S * S + C * C) / ARate;
end;

procedure TTestDeemphasis.TheCurveHasTheValuesOfItsFormula;
begin
  AssertEquals('0 Hz', 0.0, DeemphasisCurveDB(0), 1e-12);
  AssertEquals('1 kHz', -0.370, DeemphasisCurveDB(1000), 0.001);
  AssertEquals('5 kHz', -4.529, DeemphasisCurveDB(5000), 0.001);
  AssertEquals('10 kHz', -7.602, DeemphasisCurveDB(10000), 0.001);
  AssertEquals('20 kHz', -9.489, DeemphasisCurveDB(20000), 0.001);
  AssertEquals('far above: 20 log (15 / 50)', 20.0 * Log10(15.0 / 50.0), DeemphasisCurveDB(1.0e9), 0.001);
  // the two corners: 3183 Hz is 3 dB down but for the zero's small part, 10610 Hz lies 3 dB above the floor but for the pole's
  AssertEquals('corner of the pole', -10.0 * Log10(2.0) + 10.0 * Log10(1.0 + Sqr(15.0 / 50.0)), DeemphasisCurveDB(1.0 / (2.0 * Pi * 50.0e-6)), 1e-6);
  AssertEquals('pre-emphasis is the curve upside down', -DeemphasisCurveDB(8000), 20.0 * Log10(PreEmphasisGain(8000)), 1e-9);
  AssertTrue('the phase lags', DeemphasisCurvePhase(5000) < 0);
  AssertEquals('phase at 5 kHz', (ArcTan(2 * Pi * 5000 * 15e-6) - ArcTan(2 * Pi * 5000 * 50e-6)), DeemphasisCurvePhase(5000), 1e-12);
end;

procedure TTestDeemphasis.TheFilterFollowsTheCurveAtEveryRate;

  procedure Check(ARate: Integer; ALimit: Double);
  var
    C: TDeemphCoeffs;
    F, E, Worst, Top: Double;
  begin
    C := DesignDeemphasis(ARate);
    AssertTrue(Format('%d Hz: the fitted section', [ARate]), C.Fitted);
    Top := DeemphasisFitTop(ARate);
    Worst := 0.0;
    F := 5.0;
    while F <= Top do
    begin
      E := Abs(DeemphasisFilterDB(C, ARate, F) - DeemphasisCurveDB(F));
      if E > Worst then Worst := E;
      F := F * 1.005;
    end;
    AssertTrue(Format('%d Hz: %.5f dB off the curve, allowed %.5f', [ARate, Worst, ALimit]), Worst <= ALimit);
  end;

var
  I: Integer;
begin
  AssertEquals('fitted up to 20 kHz at 44.1 kHz', 19999.35, DeemphasisFitTop(44100), 0.01);
  AssertEquals('and at higher rates', 20000.0, DeemphasisFitTop(96000), 1e-9);
  AssertEquals('lower where the rate is lower', 0.4535 * 22050, DeemphasisFitTop(22050), 1e-6);
  for I := 0 to High(RATES) do
    if RATES[I] >= 88200 then Check(RATES[I], 0.0001)
    else Check(RATES[I], 0.01);
  // rates no pre-emphasised recording has: a little coarser
  for I := 0 to High(LOW_RATES) do
    Check(LOW_RATES[I], 0.02);
end;

procedure TTestDeemphasis.TheFilterIsStableAtAnyRate;

  procedure Check(ARate: Integer);
  var
    C: TDeemphCoeffs;
    D: TDeemphasis;
    A: TDoubles;
    I: Integer;
  begin
    C := DesignDeemphasis(ARate);
    AssertTrue(Format('%d: poles inside the circle', [ARate]), (Abs(C.a2) < 1.0) and (Abs(C.a1) < 1.0 + C.a2));
    AssertEquals(Format('%d: a constant level', [ARate]), 1.0, (C.b0 + C.b1 + C.b2) / (1.0 + C.a1 + C.a2), 1e-9);
    // an impulse dies away
    SetLength(A, 20000);
    for I := 0 to High(A) do A[I] := 0.0;
    A[1] := 1.0;       // (the first sample is the level the filter takes as its past)
    D := TDeemphasis.Create(ARate, 1);
    try
      D.Process(@A[0], Length(A));
    finally
      D.Free;
    end;
    for I := 0 to High(A) do
      AssertTrue(Format('%d: sample %d is a number within bounds', [ARate, I]), Abs(A[I]) <= 2.0);
  end;

var
  I: Integer;
begin
  for I := 0 to High(RATES) do Check(RATES[I]);
  for I := 0 to High(LOW_RATES) do Check(LOW_RATES[I]);
  Check(1);
  Check(100);
  Check(1000);
  Check(4000);
  Check(2822400);
  Check(0);
  Check(-5);
end;

procedure TTestDeemphasis.RaisedTonesComeOutLevel;
const
  TONES: array[0..8] of Integer = (30, 200, 1000, 3183, 5000, 10000, 15000, 18000, 19900);
  TEST_RATES: array[0..3] of Integer = (44100, 48000, 96000, 192000);
var
  R, T, I, Rate: Integer;
  A: TDoubles;
  D: TDeemphasis;
  Got, Limit: Double;
begin
  for R := 0 to High(TEST_RATES) do
  begin
    Rate := TEST_RATES[R];
    if Rate >= 88200 then Limit := 0.0002 else Limit := 0.01;
    for T := 0 to High(TONES) do
    begin
      SetLength(A, 2 * Rate);
      for I := 0 to High(A) do
        A[I] := 0.25 * PreEmphasisGain(TONES[T]) * Sin(2.0 * Pi * TONES[T] * I / Rate);
      D := TDeemphasis.Create(Rate, 1);
      try
        D.Process(@A[0], Length(A));
      finally
        D.Free;
      end;
      Got := 20.0 * Log10(ToneSize(A, Rate, TONES[T]) / 0.25);
      AssertTrue(Format('%d Hz at %d Hz: %.5f dB', [TONES[T], Rate, Got]), Abs(Got) <= Limit);
    end;
  end;
end;

procedure TTestDeemphasis.AConstantLevelGoesThrough;
var
  A: TDoubles;
  D: TDeemphasis;
  I: Integer;
begin
  SetLength(A, 44100);
  for I := 0 to High(A) do A[I] := 0.5;
  D := TDeemphasis.Create(44100, 1);
  try
    D.Process(@A[0], Length(A));
  finally
    D.Free;
  end;
  AssertEquals('settled', 0.5, A[High(A)], 1e-12);
  AssertTrue('and never above it on the way', MaxValue(A) <= 0.5 + 1e-12);
end;

procedure TTestDeemphasis.ReadsOfAnySizeGiveTheSameSamples;
const
  FRAMES = 30000;
  SIZES: array[0..6] of Integer = (1, 7, 480, 3, 4096, 1, 1023);
var
  Whole, Parts: TDoubles;
  D: TDeemphasis;
  Pos, N, K: Integer;
begin
  Whole := Signal(FRAMES, 2, 44100);
  Parts := Copy(Whole);
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@Whole[0], FRAMES);
  finally
    D.Free;
  end;
  D := TDeemphasis.Create(44100, 2);
  try
    Pos := 0; K := 0;
    while Pos < FRAMES do
    begin
      N := Min(SIZES[K mod Length(SIZES)], FRAMES - Pos);
      D.Process(@Parts[Pos * 2], N);
      Inc(Pos, N);
      Inc(K);
    end;
    D.Process(nil, 10);
    D.Process(@Parts[0], 0);
  finally
    D.Free;
  end;
  AssertTrue('bit for bit', CompareMem(@Whole[0], @Parts[0], Length(Whole) * SizeOf(Double)));
end;

procedure TTestDeemphasis.EveryChannelHasItsOwnMemory;
const
  FRAMES = 5000;
var
  Ch, I, N: Integer;
  All, Together, One: TDoubles;
  D: TDeemphasis;
begin
  for N := 2 to DEEMPH_MAX_CHANNELS do
  begin
    All := Signal(FRAMES, N, 48000);
    Together := Copy(All);
    D := TDeemphasis.Create(48000, N);
    try
      AssertEquals('channels', N, D.Channels);
      D.Process(@Together[0], FRAMES);
    finally
      D.Free;
    end;
    // each channel alone gives what it gave among the others
    for Ch := 0 to N - 1 do
    begin
      SetLength(One, FRAMES);
      for I := 0 to FRAMES - 1 do One[I] := All[I * N + Ch];
      D := TDeemphasis.Create(48000, 1);
      try
        D.Process(@One[0], FRAMES);
      finally
        D.Free;
      end;
      for I := 0 to FRAMES - 1 do
        if Together[I * N + Ch] <> One[I] then
          Fail(Format('%d channels: channel %d differs at frame %d', [N, Ch, I]));
    end;
  end;
  D := TDeemphasis.Create(48000, 100);
  try
    AssertEquals('no more than it has room for', DEEMPH_MAX_CHANNELS, D.Channels);
  finally
    D.Free;
  end;
  D := TDeemphasis.Create(48000, 0);
  try
    AssertEquals('at least one', 1, D.Channels);
  finally
    D.Free;
  end;
end;

procedure TTestDeemphasis.ResetForgetsWhatWentThrough;
var
  A, B: TDoubles;
  D: TDeemphasis;
begin
  A := Signal(2000, 2, 44100);
  B := Copy(A);
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@A[0], 2000);
    A := Copy(B);
    D.Process(@A[0], 2000);
    AssertFalse('what went before is heard in what follows', CompareMem(@A[0], @B[0], 16 * SizeOf(Double)));
    D.Reset;
    A := Copy(B);
    D.Process(@A[0], 2000);
  finally
    D.Free;
  end;
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@B[0], 2000);
  finally
    D.Free;
  end;
  AssertTrue('after Reset as a new one', CompareMem(@A[0], @B[0], Length(A) * SizeOf(Double)));
end;

procedure TTestDeemphasis.SilenceAfterMusicDiesAway;
var
  A: TDoubles;
  D: TDeemphasis;
  I: Integer;
begin
  A := Signal(44100, 1, 44100);
  D := TDeemphasis.Create(44100, 1);
  try
    D.Process(@A[0], Length(A));
    for I := 0 to High(A) do A[I] := 0.0;
    D.Process(@A[0], Length(A));
  finally
    D.Free;
  end;
  // far below one step of 32 bits (4.7e-10), and no subnormal number
  for I := 2000 to High(A) do
    if (Abs(A[I]) > 1.0e-15) or ((A[I] <> 0.0) and (Abs(A[I]) < 1.0e-300)) then
      Fail(Format('sample %d after the music: %g', [I, A[I]]));
end;

procedure TTestDeemphasis.TheSamplesStayAsTheyAre;
var
  A: TDoubles;
  D: TDeemphasis;
begin
  A := Signal(20000, 2, 44100);
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@A[0], 20000);
  finally
    D.Free;
  end;
  AssertEquals('the samples of the fixed signal at 44.1 kHz', 'B5F50973D7B6AC41', IntToHex(HashOf(A), 16));
  A := Signal(20000, 2, 96000);
  D := TDeemphasis.Create(96000, 2);
  try
    D.Process(@A[0], 20000);
  finally
    D.Free;
  end;
  AssertEquals('and at 96 kHz', '71AB70A0B5230AC9', IntToHex(HashOf(A), 16));
end;


{ The filter lowers every tone, but the highest sample may come out a little
  above the highest that went in: by no more than the sum of the sizes of its
  impulse response says. }
procedure TTestDeemphasis.APeakIsHardlyRaised;
var
  R, I: Integer;
  A: TDoubles;
  D: TDeemphasis;
  Sum: Double;
begin
  for R := 0 to High(RATES) do
  begin
    A := nil;
    SetLength(A, 4000);
    for I := 0 to High(A) do A[I] := 0.0;
    A[1] := 1.0;       // (the first sample is the level the filter takes as its past)
    D := TDeemphasis.Create(RATES[R], 1);
    try
      D.Process(@A[0], Length(A));
    finally
      D.Free;
    end;
    Sum := 0.0;
    for I := 0 to High(A) do Sum := Sum + Abs(A[I]);
    AssertTrue(Format('%d Hz: a peak grows by a factor of %.4f at most', [RATES[R], Sum]), Sum <= 1.08);
  end;
end;

procedure TTestDeemphasis.AFilterGoesOnWhereAnotherStopped;
const
  FRAMES = 6000;
  CUT = 2500;
var
  Whole, Parts: TDoubles;
  A, B: TDeemphasis;
begin
  Whole := Signal(FRAMES, 2, 44100);
  Parts := Copy(Whole);
  A := TDeemphasis.Create(44100, 2);
  try
    A.Process(@Whole[0], FRAMES);
  finally
    A.Free;
  end;
  A := TDeemphasis.Create(44100, 2);
  B := TDeemphasis.Create(44100, 2);
  try
    A.Process(@Parts[0], CUT);
    B.TakeMemoryOf(A);
    B.Process(@Parts[CUT * 2], FRAMES - CUT);
  finally
    A.Free;
    B.Free;
  end;
  AssertTrue('as one filter over all of it', CompareMem(@Whole[0], @Parts[0], Length(Whole) * SizeOf(Double)));

  // a filter at another rate or with other channels has nothing to give
  Parts := Signal(FRAMES, 2, 44100);
  A := TDeemphasis.Create(48000, 2);
  B := TDeemphasis.Create(44100, 2);
  try
    A.Process(@Parts[0], CUT);
    B.TakeMemoryOf(A);
    B.TakeMemoryOf(nil);
    Parts := Signal(FRAMES, 2, 44100);
    B.Process(@Parts[0], FRAMES);
  finally
    A.Free;
    B.Free;
  end;
  AssertTrue('nothing taken from another rate', CompareMem(@Whole[0], @Parts[0], Length(Whole) * SizeOf(Double)));
end;

procedure TTestDeemphasis.SinglesGiveTheSamplesOfDoubles;
const
  FRAMES = 5000;
var
  Dbl: TDoubles;
  Sng: array of Single;
  D: TDeemphasis;
  I: Integer;
begin
  Dbl := Signal(FRAMES, 2, 44100);
  Sng := nil;
  SetLength(Sng, Length(Dbl));
  for I := 0 to High(Dbl) do
  begin
    Sng[I] := Dbl[I];
    Dbl[I] := Sng[I];     // the same values in both
  end;
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@Dbl[0], FRAMES);
  finally
    D.Free;
  end;
  D := TDeemphasis.Create(44100, 2);
  try
    D.ProcessSingles(@Sng[0], 1000);
    D.ProcessSingles(@Sng[2000], FRAMES - 1000);
    D.ProcessSingles(nil, 5);
  finally
    D.Free;
  end;
  for I := 0 to High(Dbl) do
    if Sng[I] <> Single(Dbl[I]) then
      Fail(Format('sample %d: %g, expected %g', [I, Sng[I], Single(Dbl[I])]));
end;

{ a filter without memory (new, after Reset, after a track without one) starts
  as if the music had been at its first sample all along: a steady level
  comes out as it is from the first sample on, with no dip }
procedure TTestDeemphasis.AFreshFilterStartsAtTheLevelOfItsFirstSample;
var
  R, I: Integer;
  A: TDoubles;
  D: TDeemphasis;
  S: array of Single;
begin
  for R := 0 to High(RATES) do
  begin
    A := nil;
    SetLength(A, 400);
    for I := 0 to 199 do
    begin
      A[I * 2] := 0.5;
      A[I * 2 + 1] := -0.25;
    end;
    D := TDeemphasis.Create(RATES[R], 2);
    try
      D.Process(@A[0], 200);
      for I := 0 to 199 do
      begin
        if Abs(A[I * 2] - 0.5) > 1e-9 then
          Fail(Format('%d Hz: left sample %d is %.6f (b0 %.4f)', [RATES[R], I, A[I * 2], D.Coeffs.b0]));
        if Abs(A[I * 2 + 1] + 0.25) > 1e-9 then
          Fail(Format('%d Hz: right sample %d is %.6f', [RATES[R], I, A[I * 2 + 1]]));
      end;
      { after Reset: from the new first sample }
      D.Reset;
      for I := 0 to 199 do A[I * 2] := -0.75;
      D.Process(@A[0], 200);
      AssertEquals(Format('%d Hz: after Reset', [RATES[R]]), -0.75, A[0], 1e-9);
    finally
      D.Free;
    end;
    { the same in single precision }
    S := nil;
    SetLength(S, 20);
    for I := 0 to 19 do S[I] := 0.5;
    D := TDeemphasis.Create(RATES[R], 1);
    try
      D.ProcessSingles(@S[0], 20);
      AssertEquals(Format('%d Hz: singles', [RATES[R]]), 0.5, S[0], 1e-6);
    finally
      D.Free;
    end;
  end;
end;

{ TTestPreEmphasisMark }

const
  // three tracks in a file of ten seconds; the second is marked
  MARK_SHEET =
    'TITLE "An Early Disc"'#13#10 +
    'FILE "Album.wav" WAVE'#13#10 +
    '  TRACK 01 AUDIO'#13#10 +
    '    TITLE "One"'#13#10 +
    '    FLAGS DCP'#13#10 +
    '    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10 +
    '    TITLE "Two"'#13#10 +
    '    FLAGS DCP PRE'#13#10 +
    '    INDEX 01 00:03:00'#13#10 +
    '  TRACK 03 AUDIO'#13#10 +
    '    TITLE "Three"'#13#10 +
    '    INDEX 01 00:07:00'#13#10;

procedure TTestPreEmphasisMark.SetUp;
begin
  ForgetCueSheets;
  CueFilesEnabled := True;
  FDir := CreateTestDir;
end;

procedure TTestPreEmphasisMark.TearDown;
begin
  ForgetCueSheets;
  RemoveTestDir(FDir);
end;

{ a tag with more fields than the reader looks at for the rest: the mark at
  its end (where a tag editor adds it) is found all the same }
procedure TTestPreEmphasisMark.AMarkBehindManyFieldsIsFound;
var
  R: TTagReader;
  F: string;
  I: Integer;
begin
  F := FDir + 'many.flac';
  WritePatternFlac(F, 4096);
  R := GetFileTagsObject(F);
  try
    R.Tags.SetFrameValue('TITLE', 'A Title', TVorbisFrame);
    for I := 1 to 300 do
      R.Tags.SetFrameValue(Format('FIELD%d', [I]), 'x', TVorbisFrame);
    R.Tags.SetFrameValue('PRE_EMPHASIS', '1', TVorbisFrame);
    AssertTrue(R.UpdateFile);
  finally
    R.Free;
  end;
  AssertTrue('marked', ReadTrackTextTags(F).PreEmphasis);
  AssertTrue('also for the editor', ReadTrackMetadata(F, False, False, True).PreEmphasis);
end;

{ a cue track's own FLAGS PRE marks it also when its music file is damaged,
  whatever its kind. (A reader that gives up before the sheet is read takes
  the flag from the sheet too: TakeCueFlag; none of these kinds reaches it.) }
procedure TTestPreEmphasisMark.ACueFlagCountsWhenTheTagsCannotBeRead;
const
  EXTS: array[0..5] of string = ('flac', 'wav', 'ape', 'm4a', 'ogg', 'wma');
var
  S: TFileStream;
  Cue, Name: string;
  B: TBytes;
  I, K: Integer;
begin
  B := nil;
  SetLength(B, 4096);
  for I := 0 to High(B) do B[I] := Byte(I * 7 + 3);
  for K := 0 to High(EXTS) do
  begin
  Name := 'Album' + IntToStr(K) + '.' + EXTS[K];
  S := TFileStream.Create(FDir + Name, fmCreate);
  try
    S.WriteBuffer(B[0], Length(B));
  finally
    S.Free;
  end;
  Cue := 'FILE "' + Name + '" WAVE'#13#10'  TRACK 01 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    INDEX 01 00:01:00'#13#10;
  S := TFileStream.Create(FDir + 'Album' + IntToStr(K) + '.cue', fmCreate);
  try
    S.WriteBuffer(Cue[1], Length(Cue));
  finally
    S.Free;
  end;
  ForgetCueSheets;
  CueFilesEnabled := True;
  AssertTrue(EXTS[K] + ': track 1', ReadTrackTextTags(CueTrackPath(FDir + Name, 1)).PreEmphasis);
  AssertFalse(EXTS[K] + ': track 2', ReadTrackTextTags(CueTrackPath(FDir + Name, 2)).PreEmphasis);
  end;
  ForgetCueSheets;
end;

procedure TTestPreEmphasisMark.FlacWithTag(const AFile, AName, AValue: string);
var
  R: TTagReader;
begin
  WritePatternFlac(AFile, 4096);
  R := GetFileTagsObject(AFile);
  try
    R.Tags.SetFrameValue('TITLE', 'A Title', TVorbisFrame);
    if AName <> '' then
      R.Tags.SetFrameValue(AName, AValue, TVorbisFrame);
    AssertTrue(AFile + ': saved', R.UpdateFile);
  finally
    R.Free;
  end;
end;

procedure TTestPreEmphasisMark.TheFlagsLineMarksItsTrack;
var
  S: TCueSheet;
begin
  S := ParseCueText(MARK_SHEET);
  AssertEquals(3, Length(S.Files[0].Tracks));
  AssertFalse('other flags are no mark', S.Files[0].Tracks[0].PreEmphasis);
  AssertTrue('PRE among the flags', S.Files[0].Tracks[1].PreEmphasis);
  AssertFalse('no flags line', S.Files[0].Tracks[2].PreEmphasis);
  // small letters, PRE alone, PRE first
  S := ParseCueText('FILE "a.wav" WAVE'#10'TRACK 01 AUDIO'#10'flags pre'#10'INDEX 01 00:00:00'#10 +
    'TRACK 02 AUDIO'#10'FLAGS PRE 4CH'#10'INDEX 01 00:05:00'#10 +
    'TRACK 03 AUDIO'#10'FLAGS PREX'#10'INDEX 01 00:06:00'#10 +
    'TRACK 04 AUDIO'#10'FLAGS'#10'INDEX 01 00:07:00'#10);
  AssertTrue(S.Files[0].Tracks[0].PreEmphasis);
  AssertTrue(S.Files[0].Tracks[1].PreEmphasis);
  AssertFalse('a word that only begins with PRE', S.Files[0].Tracks[2].PreEmphasis);
  AssertFalse('an empty flags line', S.Files[0].Tracks[3].PreEmphasis);
  // a flags line in front of any track marks nothing, and nothing goes wrong
  S := ParseCueText('FLAGS PRE'#10'FILE "a.wav" WAVE'#10'FLAGS PRE'#10'TRACK 01 AUDIO'#10'INDEX 01 00:00:00'#10 +
    'TRACK 02 AUDIO'#10'INDEX 01 00:05:00'#10);
  AssertFalse(S.Files[0].Tracks[0].PreEmphasis);
  AssertFalse(S.Files[0].Tracks[1].PreEmphasis);
end;

procedure TTestPreEmphasisMark.TheTagNamesAndValues;
begin
  AssertTrue(IsPreEmphasisTag('PRE_EMPHASIS'));
  AssertTrue(IsPreEmphasisTag('pre-emphasis'));
  AssertTrue(IsPreEmphasisTag(' Pre_Emphasis '));
  AssertFalse(IsPreEmphasisTag('PREEMPHASIS'));
  AssertFalse(IsPreEmphasisTag('EMPHASIS'));
  AssertFalse(IsPreEmphasisTag(''));
  AssertTrue(PreEmphasisTagSaysYes('1'));
  AssertTrue(PreEmphasisTagSaysYes('on'));
  AssertTrue(PreEmphasisTagSaysYes('Yes'));
  AssertTrue(PreEmphasisTagSaysYes(' TRUE '));
  AssertFalse(PreEmphasisTagSaysYes('0'));
  AssertFalse(PreEmphasisTagSaysYes('no'));
  AssertFalse(PreEmphasisTagSaysYes('off'));
  AssertFalse(PreEmphasisTagSaysYes(''));
  AssertFalse(PreEmphasisTagSaysYes('10'));
end;

procedure TTestPreEmphasisMark.ATagOfAFlacFileMarksIt;
const
  NAMES: array[0..5] of string = ('PRE_EMPHASIS', 'PRE-EMPHASIS', 'pre_emphasis', 'PRE_EMPHASIS', 'PRE_EMPHASIS', 'PRE-EMPHASIS');
  VALUES: array[0..5] of string = ('1', 'yes', 'On', '0', 'no', 'true');
  MARKED: array[0..5] of Boolean = (True, True, True, False, False, True);
var
  I: Integer;
  F: string;
  M: TAudioMetadata;
begin
  F := FDir + 'plain.flac';
  FlacWithTag(F, '', '');
  M := ReadTrackMetadata(F, False);
  AssertTrue(M.ReadOk);
  AssertFalse('a file without the tag', M.PreEmphasis);
  for I := 0 to High(NAMES) do
  begin
    F := FDir + Format('t%d.flac', [I]);
    FlacWithTag(F, NAMES[I], VALUES[I]);
    M := ReadTrackMetadata(F, False);
    AssertTrue(M.ReadOk);
    AssertEquals('A Title', M.Title);
    AssertEquals(NAMES[I] + '=' + VALUES[I], MARKED[I], M.PreEmphasis);
    // the reader of the play thread sees the same
    AssertEquals(NAMES[I] + '=' + VALUES[I] + ', text only', MARKED[I], ReadTrackTextTags(F).PreEmphasis);
  end;
end;

procedure TTestPreEmphasisMark.ATxxxFrameOfAnId3TagMarksIt;
var
  F: string;
begin
  F := FDir + 'a.wav';
  WriteTestWav(F);
  AddWavId3Tag(F, ['TIT2', 'A Title', 'TXXX', 'PRE_EMPHASIS'#0'1']);
  AssertEquals('A Title', ReadTrackMetadata(F, False).Title);
  AssertTrue('TXXX PRE_EMPHASIS = 1', ReadTrackMetadata(F, False).PreEmphasis);
  AssertTrue('text only', ReadTrackTextTags(F).PreEmphasis);
  F := FDir + 'b.wav';
  WriteTestWav(F);
  AddWavId3Tag(F, ['TIT2', 'A Title', 'TXXX', 'Pre-Emphasis'#0'yes']);
  AssertTrue('TXXX Pre-Emphasis = yes', ReadTrackMetadata(F, False).PreEmphasis);
  F := FDir + 'c.wav';
  WriteTestWav(F);
  AddWavId3Tag(F, ['TIT2', 'A Title', 'TXXX', 'PRE_EMPHASIS'#0'0', 'TXXX', 'OTHER'#0'1']);
  AssertFalse('a tag that says no, beside another frame that says 1', ReadTrackMetadata(F, False).PreEmphasis);
  F := FDir + 'd.wav';
  WriteTestWav(F);
  AddWavId3Tag(F, ['TIT2', 'PRE_EMPHASIS', 'TPE1', '1']);
  AssertFalse('the words in other fields are no mark', ReadTrackMetadata(F, False).PreEmphasis);
  F := FDir + 'e.dsf';
  WriteTestDsf(F, 8192);
  AddDsfId3Tag(F, ['TIT2', 'A Title', 'TXXX', 'PRE_EMPHASIS'#0'1']);
  AssertTrue('the same frame in a DSF file', ReadTrackMetadata(F, False).PreEmphasis);
end;

procedure TTestPreEmphasisMark.ATrackOfACueSheetKnowsItsFlag;
var
  F: string;
begin
  F := FDir + 'Album.wav';
  WriteTestWav(F, 441000);
  WriteFileBytes(FDir + 'Album.cue', BytesOf(MARK_SHEET));
  AssertEquals('One', ReadTrackMetadata(CueTrackPath(F, 1), False).Title);
  AssertFalse('track 1', ReadTrackMetadata(CueTrackPath(F, 1), False).PreEmphasis);
  AssertTrue('track 2', ReadTrackMetadata(CueTrackPath(F, 2), False).PreEmphasis);
  AssertTrue('track 2, text only', ReadTrackTextTags(CueTrackPath(F, 2)).PreEmphasis);
  AssertFalse('track 3', ReadTrackMetadata(CueTrackPath(F, 3), False).PreEmphasis);
end;

procedure TTestPreEmphasisMark.ASheetInsideAFileMarksItsTracks;
var
  F: string;
  R: TTagReader;
begin
  F := FDir + 'Image.flac';
  WritePatternFlac(F, 441000);
  R := GetFileTagsObject(F);
  try
    R.Tags.SetFrameValue('CUESHEET', StringReplace(MARK_SHEET, 'Album.wav', 'Image.wav', []), TVorbisFrame);
    AssertTrue(R.UpdateFile);
  finally
    R.Free;
  end;
  AssertEquals('Two', ReadTrackMetadata(CueTrackPath(F, 2), False).Title);
  AssertTrue('track 2', ReadTrackMetadata(CueTrackPath(F, 2), False).PreEmphasis);
  AssertFalse('track 3', ReadTrackMetadata(CueTrackPath(F, 3), False).PreEmphasis);
end;

{ a tag on the whole file of a cue image: when the sheet marks tracks itself
  (a FLAGS line with PRE), the sheet alone decides; when it marks none, the
  tag marks every track }
procedure TTestPreEmphasisMark.ATagOfTheWholeFileMarksEveryCueTrack;

  procedure MakeImage(const AFile, ASheet: string);
  var
    R: TTagReader;
  begin
    WritePatternFlac(AFile, 441000);
    R := GetFileTagsObject(AFile);
    try
      R.Tags.SetFrameValue('PRE_EMPHASIS', '1', TVorbisFrame);
      R.Tags.SetFrameValue('CUESHEET', ASheet, TVorbisFrame);
      AssertTrue(R.UpdateFile);
    finally
      R.Free;
    end;
  end;

var
  F, G: string;
begin
  F := FDir + 'Image.flac';
  MakeImage(F, StringReplace(MARK_SHEET, 'Album.wav', 'Image.wav', []));
  AssertFalse('the sheet marks track 2 only: track 1 is not marked',
    ReadTrackMetadata(CueTrackPath(F, 1), False).PreEmphasis);
  AssertFalse('nor for the play thread', ReadTrackTextTags(CueTrackPath(F, 1)).PreEmphasis);
  AssertTrue('track 2', ReadTrackMetadata(CueTrackPath(F, 2), False).PreEmphasis);
  AssertTrue('track 2 for the play thread', ReadTrackTextTags(CueTrackPath(F, 2)).PreEmphasis);
  { a sheet that marks no track: the tag of the file marks them all }
  G := FDir + 'Plain.flac';
  MakeImage(G, StringReplace(StringReplace(MARK_SHEET, 'Album.wav', 'Plain.wav', []), ' PRE', '', [rfReplaceAll]));
  AssertTrue('track 1 by the tag', ReadTrackMetadata(CueTrackPath(G, 1), False).PreEmphasis);
  AssertTrue('track 2 by the tag', ReadTrackMetadata(CueTrackPath(G, 2), False).PreEmphasis);
  AssertTrue('track 1 by the tag for the play thread', ReadTrackTextTags(CueTrackPath(G, 1)).PreEmphasis);
end;

initialization
  RegisterTest(TTestDeemphasis);
  RegisterTest(TTestPreEmphasisMark);

end.
