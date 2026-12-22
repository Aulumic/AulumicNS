unit TestDeemphPlayback;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS tests - TestDeemphPlayback
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  De-emphasis in the playback chain (ALDeemphSource), through the real play
  thread into a memory output: a file marked as recorded with pre-emphasis
  comes out as its samples through the filter of AuDeemphasis, sample for
  sample; a file without the mark, and a marked one with the switch off,
  stay bit-perfect; a cue track is filtered when its own FLAGS line says so;
  marked tracks that follow each other are one run of samples; a seek
  starts the filter anew; devices of 16 and 24 bit; behind the resampler;
  a file of one channel and one of six; DSD is never filtered; the key of
  the automatic headroom.
  =============================================================================}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, TestPlayback, TestMemoryOutput, uPlaybackManager;

type
  TIntegers = array of Integer;

  TTestPlaybackDeemphasis = class(TPlaybackTestBase)
  private
    // A pattern WAV file of AFrames frames, numbered from AFirst, with the
    // tag that marks it (AMarked)
    procedure PatternWav(const AFile: string; AFrames, AFirst: Integer; AMarked: Boolean);
    // The pattern frames AFirst .. AFirst + ACount - 1 through a new filter,
    // as 32-bit samples (left, right, ...)
    function Filtered(AFirst, ACount: Integer): TIntegers;
    // AData (32-bit stereo) from frame AAt on holds AWant
    procedure CheckSamples(const AMsg: string; const AData: TBytes; AAt: Integer; const AWant: TIntegers);
  published
    procedure AMarkedFilePlaysThroughTheFilter;
    procedure AFileWithoutTheMarkIsNotTouched;
    procedure SwitchedOffAMarkedFileIsNotTouched;
    procedure ACueTrackIsFilteredWhenItsOwnFlagSaysSo;
    procedure MarkedTracksInARowAreOneRun;
    procedure AMarkedTrackFollowsAPlainOne;
    procedure ASeekStartsTheFilterAnew;
    procedure DevicesOf16And24Bit;
    procedure TheFilterWorksInFrontOfTheResampler;
    procedure AFileOfOneChannel;
    procedure MoreChannelsAreMixedAndThenFiltered;
    procedure DsdIsNeverFiltered;
    procedure TheHeadroomKeyKnowsTheFilter;
    procedure TheFiltersOwnLimitingIsReportedAsClipping;
    procedure AFrameInTwoReadsIsPutTogether;
  end;

  { through the playback manager: the setting reaches the play thread, and the
    signal info names the mark also where the filter is switched off }
  TTestDeemphasisInManager = class(TTestCase)
  private
    FManager: TPlaybackManager;
    FRecorder: TMemoryOutputRecorder;
    FDir: string;
    function PumpUntil(ADeemph, AMarked: Boolean; AMs: Cardinal): Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheSettingReachesThePlayThread;
  end;

implementation

uses
  Windows, ALAudioThread, ALSourceFactory, ALReaders, ALDeemphSource, AuDeemphasis, ALCueSheet, AuAudioTypes,
  uAudioUtils, TestHelpers;

const
  END_WAIT = 30000;
  TAG_FRAME = 'PRE_EMPHASIS'#0'1';

procedure TTestPlaybackDeemphasis.PatternWav(const AFile: string; AFrames, AFirst: Integer; AMarked: Boolean);
begin
  WritePatternWav(AFile, AFrames, 44100, AFirst);
  if AMarked then
    AddWavId3Tag(AFile, ['TIT2', 'A Title', 'TXXX', TAG_FRAME])
  else
    AddWavId3Tag(AFile, ['TIT2', 'A Title']);
end;

function TTestPlaybackDeemphasis.Filtered(AFirst, ACount: Integer): TIntegers;
var
  W: array of Double;
  D: TDeemphasis;
  I: Integer;
  V: Double;
begin
  Result := nil;
  W := nil;
  SetLength(W, ACount * 2);
  for I := 0 to ACount - 1 do
  begin
    W[I * 2] := SmallInt(PatternSample(AFirst + I, 0, 16)) * 65536.0;
    W[I * 2 + 1] := SmallInt(PatternSample(AFirst + I, 1, 16)) * 65536.0;
  end;
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@W[0], ACount);
  finally
    D.Free;
  end;
  SetLength(Result, ACount * 2);
  for I := 0 to High(Result) do
  begin
    V := W[I];
    if V > 2147483647.0 then V := 2147483647.0
    else if V < -2147483648.0 then V := -2147483648.0;
    Result[I] := Round(V);
  end;
end;

procedure TTestPlaybackDeemphasis.CheckSamples(const AMsg: string; const AData: TBytes; AAt: Integer;
  const AWant: TIntegers);
var
  I: Integer;
  Got: Integer;
begin
  AssertTrue(AMsg + ': enough was played', Length(AData) >= (AAt * 2 + Length(AWant)) * 4);
  for I := 0 to High(AWant) do
  begin
    Got := PInteger(@AData[(AAt * 2 + I) * 4])^;
    if Got <> AWant[I] then
      Fail(Format('%s: sample %d of frame %d is %d, expected %d', [AMsg, I and 1, I div 2, Got, AWant[I]]));
  end;
end;

procedure TTestPlaybackDeemphasis.AMarkedFilePlaysThroughTheFilter;
const
  FRAMES = 44100;
var
  Info: TSignalInfo;
  D: TBytes;
  Want: TIntegers;
begin
  PatternWav(FDir + 'a.wav', FRAMES, 0, True);
  FDeemph := True;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  Info := FThread.GetSignalInfo;
  AssertTrue('The signal info names the filter', Info.Deemphasis);
  AssertFalse('Not bit-perfect', Info.BitPerfect);
  AssertFalse('nor by the thread''s own word', FThread.IsBitPerfect);
  AssertEquals('The file''s own bit depth', 16, Info.SourceBits);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  D := FRecorder.Data;
  Want := Filtered(0, FRAMES);
  CheckSamples('The whole file', D, 0, Want);
  // and the samples are not those of the file
  AssertTrue('The filter changed them', Want[2000] <> SmallInt(PatternSample(1000, 0, 16)) * 65536);
end;

procedure TTestPlaybackDeemphasis.AFileWithoutTheMarkIsNotTouched;
const
  FRAMES = 22050;
var
  Info: TSignalInfo;
begin
  PatternWav(FDir + 'a.wav', FRAMES, 0, False);
  FDeemph := True;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue(FRecorder.WaitUntilHeld(5000));
  Info := FThread.GetSignalInfo;
  AssertFalse(Info.Deemphasis);
  AssertTrue('Bit-perfect', Info.BitPerfect);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  CheckPattern('The file as it is', FRecorder.Data, 32, 16, 0, 0, FRAMES);
end;

procedure TTestPlaybackDeemphasis.SwitchedOffAMarkedFileIsNotTouched;
const
  FRAMES = 22050;
begin
  PatternWav(FDir + 'a.wav', FRAMES, 0, True);
  FDeemph := False;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue(FRecorder.WaitUntilHeld(5000));
  AssertFalse(FThread.GetSignalInfo.Deemphasis);
  AssertTrue('Bit-perfect', FThread.GetSignalInfo.BitPerfect);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  CheckPattern('The file as it is', FRecorder.Data, 32, 16, 0, 0, FRAMES);
end;

procedure TTestPlaybackDeemphasis.ACueTrackIsFilteredWhenItsOwnFlagSaysSo;
const
  ALBUM_FRAMES = 441000;
  T2 = 3 * 44100;
  T3 = 7 * 44100;
var
  Album: string;
begin
  ForgetCueSheets;
  CueFilesEnabled := True;
  Album := FDir + 'Album.wav';
  WritePatternWav(Album, ALBUM_FRAMES);
  WriteFileBytes(FDir + 'Album.cue', BytesOf(
    'FILE "Album.wav" WAVE'#13#10 +
    '  TRACK 01 AUDIO'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:03:00'#13#10 +
    '  TRACK 03 AUDIO'#13#10'    INDEX 01 00:07:00'#13#10));
  FDeemph := True;
  Play(CueTrackPath(Album, 2));
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  CheckSamples('Track 2, from its first sample', FRecorder.Data, 0, Filtered(T2, T3 - T2));
  CheckSilence('Nothing of track 3', FRecorder.Data, Int64(T3 - T2) * 8, Length(FRecorder.Data));

  Restart;
  Play(CueTrackPath(Album, 1));
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  CheckPattern('Track 1 as it is', FRecorder.Data, 32, 16, 0, 0, T2);
  ForgetCueSheets;
end;

procedure TTestPlaybackDeemphasis.MarkedTracksInARowAreOneRun;
const
  FRAMES_A = 30000;
  FRAMES_B = 20000;
begin
  PatternWav(FDir + 'a.wav', FRAMES_A, 0, True);
  PatternWav(FDir + 'b.wav', FRAMES_B, FRAMES_A, True);
  FDeemph := True;
  FRecorder.HoldAfterBuffers(1);
  Play(FDir + 'a.wav');
  AssertTrue('Held after a buffer', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;
  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  // the filter went on across the change: as one file of both
  CheckSamples('Both tracks', FRecorder.Data, 0, Filtered(0, FRAMES_A + FRAMES_B));
end;

procedure TTestPlaybackDeemphasis.AMarkedTrackFollowsAPlainOne;
const
  FRAMES_A = 30000;
  FRAMES_B = 20000;
var
  D: TBytes;
begin
  PatternWav(FDir + 'a.wav', FRAMES_A, 0, False);
  PatternWav(FDir + 'b.wav', FRAMES_B, FRAMES_A, True);
  FDeemph := True;
  FRecorder.HoldAfterBuffers(1);
  Play(FDir + 'a.wav');
  AssertTrue('Held after a buffer', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;
  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  D := FRecorder.Data;
  CheckPattern('The plain track as it is', D, 32, 16, 0, 0, FRAMES_A);
  CheckSamples('The marked track through a new filter', D, FRAMES_A, Filtered(FRAMES_A, FRAMES_B));
end;

procedure TTestPlaybackDeemphasis.ASeekStartsTheFilterAnew;
const
  FRAMES = 88200;
  TARGET = FRAMES div 2;
var
  D: TBytes;
  ResetAt: Int64;
  Want: TIntegers;
begin
  PatternWav(FDir + 'a.wav', FRAMES, 0, True);
  FDeemph := True;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.Seek(0.5);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  D := FRecorder.Data;
  ResetAt := FRecorder.ResetDataPos;
  Want := Filtered(0, ResetAt div 8);
  CheckSamples('Before the seek', D, 0, Want);
  CheckSamples('From the target on, with an empty memory', D, ResetAt div 8, Filtered(TARGET, FRAMES - TARGET));
end;

procedure TTestPlaybackDeemphasis.DevicesOf16And24Bit;
const
  FRAMES = 22050;
var
  D: TBytes;
  Want: TIntegers;
  I, Got, Worst: Integer;
  Sum: Double;
begin
  PatternWav(FDir + 'a.wav', FRAMES, 0, True);
  Want := Filtered(0, FRAMES);
  FDeemph := True;

  // 16 bit: each sample within two steps of the filtered one, no bias
  FRecorder.SetDeviceBits(16, 16);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  D := FRecorder.Data;
  AssertTrue(Length(D) >= FRAMES * 4);
  Worst := 0; Sum := 0.0;
  for I := 0 to FRAMES * 2 - 1 do
  begin
    Got := PSmallInt(@D[I * 2])^;
    Sum := Sum + (Got - Want[I] / 65536.0);
    Worst := Max(Worst, Abs(Got - Round(Want[I] / 65536.0)));
  end;
  AssertTrue(Format('16 bit: %d steps off at most', [Worst]), Worst <= 2);
  AssertTrue(Format('16 bit: no bias (%.4f)', [Sum / (FRAMES * 2)]), Abs(Sum / (FRAMES * 2)) < 0.05);

  // 24 valid bits in 32: the lowest eight bits empty, within two steps of 24 bits
  Restart;
  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT));
  CheckNoError;
  D := FRecorder.Data;
  AssertTrue(Length(D) >= FRAMES * 8);
  Worst := 0;
  for I := 0 to FRAMES * 2 - 1 do
  begin
    Got := PInteger(@D[I * 4])^;
    if (Got and $FF) <> 0 then
      Fail(Format('24 in 32: sample %d has low bits', [I]));
    Worst := Max(Worst, Abs(Got div 256 - Round(Want[I] / 256.0)));
  end;
  AssertTrue(Format('24 in 32: %d steps off at most', [Worst]), Worst <= 2);
end;

procedure TTestPlaybackDeemphasis.TheFilterWorksInFrontOfTheResampler;
const
  TONE = 10000;
  OUT_RATE = 88200;

  function LevelOf(AMarked: Boolean): Double;
  var
    D: TBytes;
    I, First, N: Integer;
    S, C, W: Double;
    F: string;
  begin
    if AMarked then F := FDir + 'marked.wav' else F := FDir + 'plain.wav';
    WriteToneWav(F, TONE, -12.0, 2.0);
    if AMarked then
      AddWavId3Tag(F, ['TXXX', TAG_FRAME]);
    Restart;
    FDeemph := True;
    FResample44To := OUT_RATE;
    Play(F);
    AssertTrue('Ends', WaitForEnd(END_WAIT));
    CheckNoError;
    D := FRecorder.Data;
    N := OUT_RATE div 2;
    First := OUT_RATE;   // one second in
    AssertTrue('Enough was played', Length(D) >= (First + N) * 8);
    S := 0.0; C := 0.0;
    for I := First to First + N - 1 do
    begin
      W := 2.0 * Pi * TONE * I / OUT_RATE;
      S := S + PInteger(@D[I * 8])^ * Sin(W);
      C := C + PInteger(@D[I * 8])^ * Cos(W);
    end;
    Result := 20.0 * Log10(2.0 * Sqrt(S * S + C * C) / N / 2147483648.0);
  end;

var
  Plain, Marked: Double;
begin
  Plain := LevelOf(False);
  Marked := LevelOf(True);
  AssertEquals('The plain file plays at its level', -12.0, Plain, 0.05);
  AssertEquals('The marked one lower by the curve at 10 kHz', DeemphasisCurveDB(TONE), Marked - Plain, 0.02);
end;

function OneChannel(AFrame, AChannel, ABits: Integer): Integer;
begin
  Result := PatternSample(AFrame, 0, ABits);
end;

function SixChannels(AFrame, AChannel, ABits: Integer): Integer;
begin
  Result := SmallInt(PatternSample(AFrame * 7 + AChannel * 13, AChannel and 1, ABits)) div 4;
end;

procedure TTestPlaybackDeemphasis.AFileOfOneChannel;
const
  FRAMES = 20000;
var
  C: TPlayThreadConfig;
  S: TAudioSource;
  InRate, OutRate, I, Got: Integer;
  Buf: array of Integer;
  W: array of Double;
  D: TDeemphasis;
  F: string;
begin
  // a cue sheet marks both of its tracks; the first is read here
  ForgetCueSheets;
  CueFilesEnabled := True;
  F := FDir + 'Mono.flac';
  WriteChannelFlac(F, FRAMES * 2, 1, @OneChannel);
  WriteFileBytes(FDir + 'Mono.cue', BytesOf(
    'FILE "Mono.flac" WAVE'#13#10 +
    '  TRACK 01 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:00:34'#13#10));
  C := Default(TPlayThreadConfig);
  C.Deemphasis := True;
  S := CreateSourceFor(C, 0, nil, CueTrackPath(F, 1), InRate, OutRate);
  try
    AssertTrue('The filter is in the chain', S.FindLayer(TDeemphasisSource) <> nil);
    AssertEquals('Made stereo behind it', 2, S.GetChannels);
    AssertEquals(32, S.GetBitsPerSample);
    Buf := nil;
    SetLength(Buf, FRAMES * 2);
    Got := S.ReadData(@Buf[0], FRAMES * 8);
    AssertEquals('The track', 34 * 588 * 8, Got);
  finally
    S.Free;
  end;
  W := nil;
  SetLength(W, 34 * 588);
  for I := 0 to High(W) do W[I] := SmallInt(PatternSample(I, 0, 16)) * 65536.0;
  D := TDeemphasis.Create(44100, 1);
  try
    D.Process(@W[0], Length(W));
  finally
    D.Free;
  end;
  for I := 0 to High(W) do
  begin
    if Buf[I * 2] <> Round(W[I]) then Fail(Format('left sample %d', [I]));
    if Buf[I * 2 + 1] <> Round(W[I]) then Fail(Format('right sample %d', [I]));
  end;
  ForgetCueSheets;
end;

procedure TTestPlaybackDeemphasis.MoreChannelsAreMixedAndThenFiltered;
const
  FRAMES = 30000;
var
  C: TPlayThreadConfig;
  S, Plain: TAudioSource;
  InRate, OutRate, I, Got: Integer;
  A, B: array of Integer;
  W: array of Double;
  D: TDeemphasis;
  F: string;
begin
  ForgetCueSheets;
  CueFilesEnabled := True;
  F := FDir + 'Six.flac';
  WriteChannelFlac(F, FRAMES, 6, @SixChannels);
  WriteFileBytes(FDir + 'Six.cue', BytesOf(
    'FILE "Six.flac" WAVE'#13#10 +
    '  TRACK 01 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:00:20'#13#10));
  A := nil; B := nil;
  SetLength(A, 20 * 588 * 2);
  SetLength(B, 20 * 588 * 2);
  C := Default(TPlayThreadConfig);
  C.Deemphasis := True;
  S := CreateSourceFor(C, 0, nil, CueTrackPath(F, 1), InRate, OutRate);
  try
    AssertTrue('The mix', S.FindLayer(TDownmixSource) <> nil);
    AssertTrue('and the filter', S.FindLayer(TDeemphasisSource) <> nil);
    AssertEquals(2, S.GetChannels);
    Got := S.ReadData(@A[0], Length(A) * 4);
    AssertEquals(Length(A) * 4, Got);
  finally
    S.Free;
  end;
  // the mix alone, then through a filter of its own: the same samples
  C.Deemphasis := False;
  Plain := CreateSourceFor(C, 0, nil, CueTrackPath(F, 1), InRate, OutRate);
  try
    AssertTrue(Plain.FindLayer(TDeemphasisSource) = nil);
    Got := Plain.ReadData(@B[0], Length(B) * 4);
    AssertEquals(Length(B) * 4, Got);
  finally
    Plain.Free;
  end;
  W := nil;
  SetLength(W, Length(B));
  for I := 0 to High(B) do W[I] := B[I];
  D := TDeemphasis.Create(44100, 2);
  try
    D.Process(@W[0], Length(W) div 2);
  finally
    D.Free;
  end;
  for I := 0 to High(A) do
    if A[I] <> Round(W[I]) then Fail(Format('sample %d: %d, expected %d', [I, A[I], Round(W[I])]));
  ForgetCueSheets;
end;

procedure TTestPlaybackDeemphasis.DsdIsNeverFiltered;
var
  C: TPlayThreadConfig;
  S: TAudioSource;
  InRate, OutRate: Integer;
  F: string;
begin
  F := FDir + 'a.dsf';
  WriteTestDsf(F, 65536);
  AddDsfId3Tag(F, ['TIT2', 'A Title', 'TXXX', TAG_FRAME]);
  C := Default(TPlayThreadConfig);
  C.Deemphasis := True;
  AssertFalse('A DSD file is not asked', WantsDeemphasis(C, F));
  // converted to PCM, and sent as DSD
  S := CreateSourceFor(C, 0, nil, F, InRate, OutRate);
  try
    AssertTrue(S.FindLayer(TDeemphasisSource) = nil);
  finally
    S.Free;
  end;
  C.UseDoP := True;
  S := CreateSourceFor(C, 0, nil, F, InRate, OutRate);
  try
    AssertTrue(S.FindLayer(TDeemphasisSource) = nil);
  finally
    S.Free;
  end;
  // a marked PCM file is asked; with the switch off, or when it is not there, no
  PatternWav(FDir + 'a.wav', 1000, 0, True);
  AssertTrue(WantsDeemphasis(C, FDir + 'a.wav'));
  AssertFalse(WantsDeemphasis(C, FDir + 'gone.wav'));
  C.Deemphasis := False;
  AssertFalse(WantsDeemphasis(C, FDir + 'a.wav'));
end;

{ the key of the automatic headroom names the filter when the chain has it -
  asked of the chain, whatever the tags say }
procedure TTestPlaybackDeemphasis.TheHeadroomKeyKnowsTheFilter;
var
  C: TPlayThreadConfig;
  S: TAudioSource;
  InRate, OutRate: Integer;
  WithFilter, Without: string;
begin
  PatternWav(FDir + 'a.wav', 1000, 0, True);
  C := Default(TPlayThreadConfig);
  C.AutoHeadroom := True;
  C.Deemphasis := True;
  AssertTrue('Another chain, another key',
    HeadroomChainKey(C, FDir + 'a.wav', 44100, 44100, True) <> HeadroomChainKey(C, FDir + 'a.wav', 44100, 44100, False));
  WithFilter := CalcHeadroomKey(C, FDir + 'a.wav', 44100, 44100, True);
  Without := CalcHeadroomKey(C, FDir + 'a.wav', 44100, 44100, False);
  AssertTrue('With the filter: ' + WithFilter, Pos(HeadroomChainKey(C, FDir + 'a.wav', 44100, 44100, True), WithFilter) > 0);
  AssertTrue('Without it, though the file is marked: ' + Without,
    Pos(HeadroomChainKey(C, FDir + 'a.wav', 44100, 44100, False), Without) > 0);
  { the chain the factory builds says which }
  S := CreateSourceFor(C, 0, nil, FDir + 'a.wav', InRate, OutRate);
  try
    AssertTrue('The chain of a marked file has the filter', S.FindLayer(TDeemphasisSource) <> nil);
  finally
    S.Free;
  end;
end;

type
  { a source that hands out the samples of another in reads of an odd
    number of bytes (a frame may come in two reads) }
  TChoppySource = class(TAudioSource)
  private
    FInner: TAudioSource;
    FStep: Integer;
    FData: TBytes;      // the whole sound of the inner source
    FAt: Integer;
  public
    constructor Create(AInner: TAudioSource);
    destructor Destroy; override;
    function GetSampleRate: cardinal; override;
    function GetChannels: word; override;
    function GetBitsPerSample: word; override;
    function GetProgress: double; override;
    function GetDuration: double; override;
    function ReadData(Buffer: Pointer; BytesToRead: integer): integer; override;
    procedure Seek(Percent: double); override;
  end;

constructor TChoppySource.Create(AInner: TAudioSource);
var
  Buf: array[0..65535] of Byte;
  N: Integer;
begin
  inherited Create;
  FInner := AInner;
  FData := nil;
  repeat
    N := FInner.ReadData(@Buf[0], 65532);
    if N <= 0 then Break;
    SetLength(FData, Length(FData) + N);
    Move(Buf[0], FData[Length(FData) - N], N);
  until False;
end;

destructor TChoppySource.Destroy;
begin
  FInner.Free;
  inherited;
end;

function TChoppySource.GetSampleRate: cardinal;
begin
  Result := FInner.GetSampleRate;
end;

function TChoppySource.GetChannels: word;
begin
  Result := FInner.GetChannels;
end;

function TChoppySource.GetBitsPerSample: word;
begin
  Result := FInner.GetBitsPerSample;
end;

function TChoppySource.GetProgress: double;
begin
  Result := FInner.GetProgress;
end;

function TChoppySource.GetDuration: double;
begin
  Result := FInner.GetDuration;
end;

{ the bytes of the inner source handed out in pieces of 7, 1001 and 13 bytes
  in turn (a frame of 6 bytes comes in two reads) }
function TChoppySource.ReadData(Buffer: Pointer; BytesToRead: integer): integer;
const
  PIECES: array[0..2] of Integer = (7, 1001, 13);
var
  N: Integer;
begin
  N := PIECES[FStep mod 3];
  Inc(FStep);
  if N > BytesToRead then N := BytesToRead;
  if N > Length(FData) - FAt then N := Length(FData) - FAt;
  if N > 0 then Move(FData[FAt], Buffer^, N);
  Inc(FAt, N);
  Result := N;
end;

procedure TChoppySource.Seek(Percent: double);
begin
  FInner.Seek(Percent);
end;

{ a sample the filter takes above full scale is limited and reported, as a
  stage behind it would report its own. (From 22.05 kHz up the filter's
  answer to a single sample is positive throughout, and it cannot go above
  full scale; at 8 kHz it can, by about 1.4 %.) }
procedure TTestPlaybackDeemphasis.TheFiltersOwnLimitingIsReportedAsClipping;
const
  N = 64;
var
  H: array of Double;
  Raw: TBytes;
  I, V: Integer;
  D: TDeemphasis;
  S: TDeemphasisSource;
  Buf: array of Integer;
  Peak: Double;
begin
  { the filter's answer to a single sample, then a signal at full scale with
    the signs of that answer turned round: its last output adds every part up }
  H := nil;
  SetLength(H, N + 2);
  H[1] := 1.0;
  D := TDeemphasis.Create(8000, 1);
  try
    D.Process(@H[0], N + 2);
  finally
    D.Free;
  end;
  Raw := nil;
  SetLength(Raw, (N + 1) * 8);
  Peak := 0;
  for I := 0 to N do
  begin
    if H[N + 1 - I] < 0 then V := -2147483647 else V := 2147483647;
    if I = 0 then V := 0;
    Move(V, Raw[I * 8], 4);
    Move(V, Raw[I * 8 + 4], 4);
    Peak := Peak + Abs(H[N + 1 - I]);
  end;
  AssertTrue(Format('the signal goes above full scale (%.4f)', [Peak]), Peak > 1.001);
  WriteWavData(FDir + 'loud.wav', 8000, 32, 2, Raw);
  S := TDeemphasisSource.Create(TWavSource.Create(FDir + 'loud.wav'));
  try
    Buf := nil;
    SetLength(Buf, (N + 1) * 2);
    AssertEquals((N + 1) * 8, S.ReadData(@Buf[0], (N + 1) * 8));
    AssertTrue('Reported', S.CheckClipping);
    AssertFalse('Once', S.CheckClipping);
  finally
    S.Free;
  end;
  { a file well below full scale: nothing to report }
  PatternWav(FDir + 'quiet.wav', 4000, 0, False);
  S := TDeemphasisSource.Create(TWavSource.Create(FDir + 'quiet.wav'));
  try
    SetLength(Buf, 8000);
    S.ReadData(@Buf[0], 8000 * 4);
    AssertFalse('Nothing reported', S.CheckClipping);
  finally
    S.Free;
  end;
end;

{ a frame that comes in two reads of the base gives the samples of a read in
  whole frames }
procedure TTestPlaybackDeemphasis.AFrameInTwoReadsIsPutTogether;
const
  FRAMES = 20000;
var
  Plain, Chopped: TDeemphasisSource;
  A, B: array of Integer;
  GotA, GotB, N: Integer;
begin
  WritePatternWav(FDir + 'p.wav', FRAMES, 44100, 0, 24);
  Plain := TDeemphasisSource.Create(TWavSource.Create(FDir + 'p.wav'));
  Chopped := TDeemphasisSource.Create(TChoppySource.Create(TWavSource.Create(FDir + 'p.wav')));
  try
    A := nil;
    B := nil;
    SetLength(A, FRAMES * 2);
    SetLength(B, FRAMES * 2);
    GotA := 0;
    repeat
      N := Plain.ReadData(@A[GotA div 4], Length(A) * 4 - GotA);
      Inc(GotA, N);
    until (N <= 0) or (GotA >= Length(A) * 4);
    GotB := 0;
    repeat
      N := Chopped.ReadData(@B[GotB div 4], Math.Min(Length(B) * 4 - GotB, 4096));
      Inc(GotB, N);
    until (N <= 0) or (GotB >= Length(B) * 4);
    AssertEquals('Every frame', FRAMES * 8, GotA);
    AssertEquals('Every frame in pieces too', GotA, GotB);
    AssertTrue('The same samples', CompareMem(@A[0], @B[0], GotA));
  finally
    Plain.Free;
    Chopped.Free;
  end;
end;

{ TTestDeemphasisInManager }

procedure TTestDeemphasisInManager.SetUp;
begin
  FDir      := CreateTestDir;
  FRecorder := TMemoryOutputRecorder.Create;
  FManager  := TPlaybackManager.Create;
  FManager.Engine.OutputFactory := @FRecorder.CreateOutput;
end;

procedure TTestDeemphasisInManager.TearDown;
begin
  FreeAndNil(FManager);
  FreeAndNil(FRecorder);
  RemoveTestTree(FDir);
end;

function TTestDeemphasisInManager.PumpUntil(ADeemph, AMarked: Boolean; AMs: Cardinal): Boolean;
var
  T: QWord;
  Si: TSignalInfo;
begin
  T := GetTickCount64;
  repeat
    FManager.Update;
    Si := FManager.GetSignalInfo;
    Result := Si.Valid and (Si.Deemphasis = ADeemph) and (Si.PreEmphasisMarked = AMarked);
    if not Result then Sleep(2);
  until Result or (GetTickCount64 - T > AMs);
end;

procedure TTestDeemphasisInManager.TheSettingReachesThePlayThread;
var
  C: TManagerConfig;
begin
  WritePatternWav(FDir + 'pre.wav', 44100 * 20);
  AddWavId3Tag(FDir + 'pre.wav', ['TIT2', 'Marked', 'TXXX', TAG_FRAME]);
  C := FManager.Config;
  C.PCMBufferMs := 20;
  C.Deemphasis := True;
  FManager.Config := C;
  FManager.AddToQueue(FDir + 'pre.wav', 'Album', 1, 'Test Playlist');
  { held after a few buffers: the memory output would play the file to its
    end in a moment }
  FRecorder.HoldAfterBuffers(3);
  FManager.StartQueue(0);
  AssertTrue('Switched on: filtered and marked', PumpUntil(True, True, 8000));
  AssertFalse('Not bit-perfect', FManager.GetSignalInfo.BitPerfect);

  C.Deemphasis := False;
  FManager.Config := C;
  FRecorder.HoldAfterBuffers(1);
  FManager.RestartCurrent;
  if not PumpUntil(False, True, 8000) then
    Fail(Format('Switched off: not filtered, still marked (valid %s, filtered %s, marked %s, state %d)',
      [BoolToStr(FManager.GetSignalInfo.Valid, True), BoolToStr(FManager.GetSignalInfo.Deemphasis, True),
       BoolToStr(FManager.GetSignalInfo.PreEmphasisMarked, True), Ord(FManager.State)]));
  AssertTrue('Bit-perfect', FManager.GetSignalInfo.BitPerfect);
  FRecorder.GoOn;
  FManager.Stop;
end;

initialization
  RegisterTest(TTestPlaybackDeemphasis);
  RegisterTest(TTestDeemphasisInManager);

end.
