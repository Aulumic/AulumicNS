unit TestAlbumRun;

{ ==============================================================================
  Aulumic Converter tests - TestAlbumRun
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The tracks of an album converted each by itself (ACConvert.TAlbumRun): the
  new files are those ConvertAlbum makes of the album as one stream, but for the
  last bit of a sample here and there; what clips is lowered by the same value;
  whatever order the tracks are converted in, and by however many threads, the
  files are the same bytes.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, ACConvert, ACWriters;

type
  TDoubles = array of Double;     // the channels in turn, 1 = full scale

  TTestAlbumRun = class(TTestCase)
  private
    FDir: string;
    FOpt: TConvertOptions;
    FOne, FRes: TConvertResults;  // of the one stream, and of the tracks by themselves
    FPasses: Integer;             // how often the tracks were converted
    FWholeUsed: Boolean;
    FStopAfter, FCalls: Integer;
    function Watch(AStage: TConvertStage; AFraction: Double): Boolean;
    function Music(AFrames, AChannels, ARate: Integer): TDoubles;
    procedure WriteWav(const AName: string; const ASamples: TDoubles; AFirst, AFrames, AChannels, ARate, ABits: Integer);
    procedure WritePieces(const ALengths: array of Integer; AChannels, ARate, ABits: Integer);
    function Decode(const AName: string; out ABits: Integer): TBytes;
    procedure DoRun(ARun: TAlbumRun; ABackwards: Boolean; AThreads: Integer = 0);
    procedure Both(const ANames: array of string; const AExt: string);
    procedure Compare(const AWhat: string; ACount: Integer; const AExt: string; AMostOff: Integer = 1);
    function Names(ACount: Integer): TStringArray;
    function FilesLeft: Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheFilesAreThoseOfTheOneStream;
    procedure PutTogetherTheyAreTheRecording;
    procedure ShortTracksHearSeveralBeforeThem;
    procedure TheTracksOfACueSheet;
    procedure OneChannelAndSix;
    procedure DsdFilesBecomePcm;
    procedure TheOrderAndTheThreadsChangeNoByte;
    procedure ClippingIsPreventedByOneValue;
    procedure ClippingIsCountedTrackByTrack;
    procedure ATrackThatIsThereIsHeardAndLeft;
    procedure ATrackThatFailsFailsAlone;
    procedure SongsOfDifferentAlbumsDoNotBelongTogether;
    procedure ATrackThatCannotBeWrittenIsStillMeasured;
    procedure ATrackNextToOneThatIsGoneSaysSo;
    procedure CancellingLeavesNoFile;
    procedure AFileShorterThanItSaysMakesItOneStream;
    procedure ATrackNobodyConvertedGetsNoFile;
    procedure WhatIsNoRunIsRefused;
  end;

implementation

uses
  AuAudioTypes, ALReaders, ALSourceFactory, ALCueSheet, audiotag, basetag, ACJobs;

const
  MEM = 'mem:\';

var
  MemNames: TStringList = nil;
  MemData: array of TBytes;

function IsMemName(const AName: string): Boolean;
begin
  Result := SameText(Copy(AName, 1, Length(MEM)), MEM);
end;

function MemOpen(const AFileName: string; AMode: Word; out AStream: TStream): Boolean;
var
  I: Integer;
  M: TMemoryStream;
begin
  AStream := nil;
  Result := IsMemName(AFileName);
  if not Result then Exit;
  I := MemNames.IndexOf(AFileName);
  if I < 0 then raise EFOpenError.Create('No such file: ' + AFileName);
  M := TMemoryStream.Create;
  M.WriteBuffer(MemData[I][0], Length(MemData[I]));
  M.Position := 0;
  AStream := M;
end;

function MemExists(const AFileName: string; out AExists: Boolean): Boolean;
begin
  Result := IsMemName(AFileName);
  AExists := Result and (MemNames.IndexOf(AFileName) >= 0);
end;

procedure DeleteTree(const ADir: string);
var
  SR: TSearchRec;
  D: string;
begin
  D := IncludeTrailingPathDelimiter(ADir);
  if not DirectoryExists(D) then Exit;
  if FindFirst(D + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then DeleteTree(D + SR.Name)
      else DeleteFile(D + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(ExcludeTrailingPathDelimiter(D));
end;

type
  { converts the tracks of a run that no other thread took }
  TRunThread = class(TThread)
  private
    FRun: TAlbumRun;
    FTaken: PLongInt;
  protected
    procedure Execute; override;
  public
    constructor Create(ARun: TAlbumRun; ATaken: PLongInt);
  end;

constructor TRunThread.Create(ARun: TAlbumRun; ATaken: PLongInt);
begin
  FRun := ARun;
  FTaken := ATaken;
  inherited Create(False);
end;

procedure TRunThread.Execute;
var
  I: Integer;
begin
  repeat
    I := InterlockedIncrement(FTaken^) - 1;
    if I >= FRun.Count then Exit;
    if FRun.NeedsWork(I) then FRun.ConvertTrack(I, nil);
  until False;
end;

{ TTestAlbumRun }

procedure TTestAlbumRun.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-run-' +
    IntToStr(GetProcessID) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir);
  ForgetCueSheets;
  FOpt := DefaultConvertOptions;
  FOpt.IfExists := ieReplace;
  FOne := nil;
  FRes := nil;
  FPasses := 0;
  FCalls := 0;
  FStopAfter := MaxInt;
  FWholeUsed := False;
  MemNames := TStringList.Create;
  MemData := nil;
  AuOpenFileHook := @MemOpen;
  AuFileExistsHook := @MemExists;
end;

procedure TTestAlbumRun.TearDown;
begin
  AuOpenFileHook := nil;
  AuFileExistsHook := nil;
  FreeAndNil(MemNames);
  MemData := nil;
  DeleteTree(FDir);
  ForgetCueSheets;
end;

function TTestAlbumRun.Watch(AStage: TConvertStage; AFraction: Double): Boolean;
begin
  Inc(FCalls);
  Result := FCalls <= FStopAfter;
end;

{ Tones, noise and a level that is not zero: whatever a track misses of what
  was in front of it shows }
function TTestAlbumRun.Music(AFrames, AChannels, ARate: Integer): TDoubles;
var
  I, C: Integer;
  Seed: Cardinal;
begin
  Result := nil;
  SetLength(Result, AFrames * AChannels);
  Seed := 12345;
  for I := 0 to AFrames - 1 do
    for C := 0 to AChannels - 1 do
    begin
      {$push}{$R-}{$Q-}
      Seed := Seed * 1103515245 + 12345;
      {$pop}
      Result[I * AChannels + C] := 0.3 * Sin(2 * Pi * 997 * I / ARate + C) +
        0.1 * Sin(2 * Pi * 31.7 * I / ARate + 2 * C) + 0.02 * (C + 1) + 0.1 * ((Seed shr 8) / 8388608 - 1);
    end;
end;

procedure TTestAlbumRun.WriteWav(const AName: string; const ASamples: TDoubles; AFirst, AFrames, AChannels, ARate,
  ABits: Integer);
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I, K, V, Wide: Integer;
begin
  Buf := nil;
  Wide := ABits div 8;
  SetLength(Buf, AFrames * AChannels * Wide);
  for I := 0 to AFrames * AChannels - 1 do
  begin
    V := Round(ASamples[AFirst * AChannels + I] * ((Int64(1) shl (ABits - 1)) - 1));
    for K := 0 to Wide - 1 do
    begin
      Buf[I * Wide + K] := V and $FF;
      V := SarLongint(V, 8);
    end;
  end;
  ForceDirectories(ExtractFilePath(FDir + AName));
  F := TFileStream.Create(FDir + AName, fmCreate);
  try
    W := TWavWriter.Create(F, ARate, AChannels, ABits, UsualChannelMask(AChannels), Length(Buf));
    try
      W.Write(@Buf[0], Length(Buf));
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
end;

{ t1.wav, t2.wav ... : one piece of music cut into these lengths }
procedure TTestAlbumRun.WritePieces(const ALengths: array of Integer; AChannels, ARate, ABits: Integer);
var
  I, At: Integer;
  M: TDoubles;
begin
  At := 0;
  for I := 0 to High(ALengths) do Inc(At, ALengths[I]);
  M := Music(At, AChannels, ARate);
  At := 0;
  for I := 0 to High(ALengths) do
  begin
    WriteWav(Format('t%d.wav', [I + 1]), M, At, ALengths[I], AChannels, ARate, ABits);
    Inc(At, ALengths[I]);
  end;
end;

function TTestAlbumRun.Decode(const AName: string; out ABits: Integer): TBytes;
var
  Src: TAudioSource;
  Buf: array[0..65535] of Byte;
  Got, Len, Unit_: Integer;
begin
  Result := nil;
  ABits := 0;
  Src := CreatePcmFileSource(FDir + AName);
  AssertNotNull('a file the decoders know: ' + AName, Src);
  try
    ABits := Src.GetBitsPerSample;
    Unit_ := Src.GetChannels * (ABits div 8);
    Len := 0;
    repeat
      Got := Src.ReadData(@Buf[0], SizeOf(Buf) - SizeOf(Buf) mod Unit_);
      if Got <= 0 then Break;
      SetLength(Result, Len + Got);
      Move(Buf[0], Result[Len], Got);
      Inc(Len, Got);
    until False;
  finally
    Src.Free;
  end;
end;

function TTestAlbumRun.Names(ACount: Integer): TStringArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do Result[I] := FDir + Format('t%d.wav', [I + 1]);
end;

function TTestAlbumRun.FilesLeft: Integer;
var
  SR: TSearchRec;
begin
  Result := 0;
  if FindFirst(FDir + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Attr and faDirectory) = 0 then Inc(Result);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
end;

{ all steps of a run, by this thread or by several }
procedure TTestAlbumRun.DoRun(ARun: TAlbumRun; ABackwards: Boolean; AThreads: Integer);
var
  I, K: Integer;
  Step: TRunStep;
  Taken: LongInt;
  Threads: array of TRunThread;

  procedure All;
  var
    J: Integer;
  begin
    Taken := 0;
    SetLength(Threads, AThreads);
    for J := 0 to AThreads - 1 do Threads[J] := TRunThread.Create(ARun, @Taken);
    for J := 0 to AThreads - 1 do
    begin
      Threads[J].WaitFor;
      Threads[J].Free;
    end;
  end;

begin
  Threads := nil;
  FPasses := 0;
  FWholeUsed := False;
  Step := rsAgain;
  repeat
    case Step of
      rsAgain:
        begin
          Inc(FPasses);
          if AThreads > 0 then All
          else
            for I := 0 to ARun.Count - 1 do
            begin
              if ABackwards then K := ARun.Count - 1 - I else K := I;
              if ARun.NeedsWork(K) then ARun.ConvertTrack(K, @Watch);
            end;
        end;
      rsWhole:
        begin
          FWholeUsed := True;
          ARun.ConvertWhole(@Watch);
        end;
    end;
    Step := ARun.Next;
  until Step = rsEnd;
  FRes := nil;
  SetLength(FRes, ARun.Count);
  for I := 0 to ARun.Count - 1 do FRes[I] := ARun.ResultOf(I);
end;

{ The sources as one stream into a1, a2 ... and each by itself into b1, b2 ... }
procedure TTestAlbumRun.Both(const ANames: array of string; const AExt: string);
var
  A, B: TStringArray;
  I: Integer;
  Album: TAlbumRun;
begin
  A := nil;
  B := nil;
  SetLength(A, Length(ANames));
  SetLength(B, Length(ANames));
  for I := 0 to High(ANames) do
  begin
    A[I] := FDir + Format('a%d%s', [I + 1, AExt]);
    B[I] := FDir + Format('b%d%s', [I + 1, AExt]);
  end;
  AssertEquals('they are one stream', Length(ANames), AlbumRunLength(ANames, 0, FOpt));
  AssertEquals('all as one stream', Length(ANames), ConvertAlbum(ANames, A, FOpt, nil, FOne));
  Album := OpenAlbumRun(ANames, B, FOpt);
  AssertNotNull('a run', Album);
  try
    DoRun(Album, True);
  finally
    Album.Free;
  end;
end;

{ a1 .. an against b1 .. bn }
procedure TTestAlbumRun.Compare(const AWhat: string; ACount: Integer; const AExt: string; AMostOff: Integer);
var
  I, K, N, BitsA, BitsB, Wide, Off, Most, Other, Samples: Integer;
  A, B: TBytes;

  function SampleOf(const ABytes: TBytes; AIndex: Integer): Int64;
  var
    J: Integer;
  begin
    Result := ShortInt(ABytes[AIndex * Wide + Wide - 1]);
    for J := Wide - 2 downto 0 do Result := Result * 256 + ABytes[AIndex * Wide + J];
  end;

begin
  Other := 0;
  Samples := 0;
  for I := 1 to ACount do
  begin
    AssertTrue(Format('%s: track %d of the one stream: %s', [AWhat, I, FOne[I - 1].Message]), FOne[I - 1].Status = csDone);
    AssertTrue(Format('%s: track %d: %s', [AWhat, I, FRes[I - 1].Message]), FRes[I - 1].Status = csDone);
    AssertEquals(Format('%s: frames of track %d', [AWhat, I]), FOne[I - 1].Frames, FRes[I - 1].Frames);
    A := Decode(Format('a%d%s', [I, AExt]), BitsA);
    B := Decode(Format('b%d%s', [I, AExt]), BitsB);
    AssertEquals(AWhat + ': bits', BitsA, BitsB);
    AssertEquals(Format('%s: length of track %d', [AWhat, I]), Length(A), Length(B));
    Wide := BitsA div 8;
    N := Length(A) div Wide;
    Most := 0;
    for K := 0 to N - 1 do
    begin
      Off := Integer(Abs(SampleOf(A, K) - SampleOf(B, K)));
      if Off > 0 then Inc(Other);
      if Off > Most then
      begin
        Most := Off;
        if Most > AMostOff then
          Fail(Format('%s: track %d, sample %d of %d is %d steps off', [AWhat, I, K, N, Off]));
      end;
    end;
    Inc(Samples, N);
  end;
  AssertTrue(Format('%s: %d of %d samples differ', [AWhat, Other, Samples]), Other <= Samples div 1000 + 2);
end;

procedure TTestAlbumRun.TheFilesAreThoseOfTheOneStream;
type
  TTry = record
    FromRate, FromBits, ToRate, ToBits: Integer;
    Target: TConvertTarget;
  end;
const
  TRIES: array[0..9] of TTry = (
    (FromRate: 44100; FromBits: 16; ToRate: 96000; ToBits: 24; Target: ctFlac),
    (FromRate: 44100; FromBits: 24; ToRate: 48000; ToBits: 24; Target: ctWav),
    (FromRate: 44100; FromBits: 24; ToRate: 88200; ToBits: 16; Target: ctWav),
    (FromRate: 96000; FromBits: 24; ToRate: 44100; ToBits: 16; Target: ctAiff),
    (FromRate: 48000; FromBits: 16; ToRate: 44100; ToBits: 24; Target: ctApe),
    (FromRate: 192000; FromBits: 24; ToRate: 48000; ToBits: 24; Target: ctAlac),
    (FromRate: 88200; FromBits: 24; ToRate: 44100; ToBits: 16; Target: ctFlac),
    (FromRate: 44100; FromBits: 16; ToRate: 192000; ToBits: 24; Target: ctWav),
    (FromRate: 32000; FromBits: 16; ToRate: 44100; ToBits: 16; Target: ctFlac),
    (FromRate: 48000; FromBits: 24; ToRate: 768000; ToBits: 24; Target: ctWav));
var
  I, Phase: Integer;
begin
  for I := 0 to High(TRIES) do
    with TRIES[I] do
    begin
      Phase := I mod 3;
      WritePieces([FromRate * 5 div 2 + 17, FromRate * 11 div 4 + 1, FromRate * 3 + 7, FromRate * 7 div 3], 2, FromRate,
        FromBits);
      FOpt.SampleRate := ToRate;
      FOpt.Bits := ToBits;
      FOpt.Target := Target;
      FOpt.Resampler.UpsamplePhase := Phase;
      FOpt.Resampler.DownsamplePhase := Phase;
      Both(Names(4), TargetExtension(Target));
      Compare(Format('%d / %d to %d / %d, phase %d', [FromRate, FromBits, ToRate, ToBits, Phase]), 4, TargetExtension(Target));
      AssertTrue('part of an album', FRes[1].Joined and FRes[1].Resampled);
      AssertEquals('its rate', ToRate, FRes[1].OutRate);
      AssertEquals('converted once', 1, FPasses);
      AssertFalse('track by track', FWholeUsed);
    end;
end;

{ A recording without gaps, cut into tracks: the new files put end to end have
  its length to the sample and its samples, also where the tracks meet }
procedure TTestAlbumRun.PutTogetherTheyAreTheRecording;
const
  CUTS: array[0..4] of Integer = (100001, 33333, 120007, 4410, 90000);
  RATES: array[0..3] of Integer = (48000, 88200, 96000, 32000);
var
  M: TDoubles;
  One, Part, All_: TBytes;
  T: TStringArray;
  Album: TAlbumRun;
  R: TConvertResult;
  I, K, N, Bits, Off, Other: Integer;

  function Sample24(const ABytes: TBytes; AIndex: Integer): Integer;
  begin
    Result := ShortInt(ABytes[AIndex * 3 + 2]) * 65536 + ABytes[AIndex * 3 + 1] * 256 + ABytes[AIndex * 3];
  end;

begin
  R := Default(TConvertResult);
  N := 0;
  for I := 0 to High(CUTS) do Inc(N, CUTS[I]);
  M := Music(N, 2, 44100);
  WriteWav('whole\in.wav', M, 0, N, 2, 44100, 24);
  WritePieces(CUTS, 2, 44100, 24);
  T := nil;
  SetLength(T, Length(CUTS));
  for I := 0 to High(CUTS) do T[I] := FDir + Format('b%d.wav', [I + 1]);
  for K := 0 to High(RATES) do
  begin
    FOpt.SampleRate := RATES[K];
    AssertTrue(R.Message, ConvertFile(FDir + 'whole\in.wav', FDir + 'whole\out.wav', FOpt, nil, R));
    One := Decode('whole\out.wav', Bits);
    Album := OpenAlbumRun(Names(Length(CUTS)), T, FOpt);
    try
      DoRun(Album, False);
    finally
      Album.Free;
    end;
    All_ := nil;
    for I := 0 to High(CUTS) do
    begin
      AssertTrue(FRes[I].Message, FRes[I].Status = csDone);
      Part := Decode(Format('b%d.wav', [I + 1]), Bits);
      N := Length(All_);
      SetLength(All_, N + Length(Part));
      Move(Part[0], All_[N], Length(Part));
    end;
    AssertEquals('24 bit', 24, Bits);
    AssertEquals(Format('the length at %d', [RATES[K]]), Length(One), Length(All_));
    Other := 0;
    for I := 0 to Length(One) div 3 - 1 do
    begin
      Off := Abs(Sample24(One, I) - Sample24(All_, I));
      if Off > 0 then Inc(Other);
      if Off > 1 then Fail(Format('%d Hz, sample %d is %d steps off', [RATES[K], I, Off]));
    end;
    AssertTrue(Format('%d Hz: %d samples differ', [RATES[K], Other]), Other <= Length(One) div 3000);
  end;
end;

procedure TTestAlbumRun.ShortTracksHearSeveralBeforeThem;
begin
  WritePieces([30000, 11, 5000, 1, 90001, 4411, 3, 200, 60000, 77], 2, 44100, 24);
  FOpt.SampleRate := 48000;
  Both(Names(10), '.wav');
  Compare('short tracks', 10, '.wav');
  FOpt.SampleRate := 176400;
  Both(Names(10), '.wav');
  Compare('short tracks, raised', 10, '.wav');
end;

procedure TTestAlbumRun.TheTracksOfACueSheet;
var
  M: TDoubles;
  Cue: string;
  F: TFileStream;
  S: TStringArray;
  I: Integer;
begin
  M := Music(44100 * 12, 2, 44100);
  WriteWav('Album.wav', M, 0, 44100 * 12, 2, 44100, 16);
  Cue := 'FILE "Album.wav" WAVE'#13#10'  TRACK 01 AUDIO'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    INDEX 01 00:03:10'#13#10'  TRACK 03 AUDIO'#13#10'    INDEX 01 00:06:33'#13#10 +
    '  TRACK 04 AUDIO'#13#10'    INDEX 01 00:09:01'#13#10;
  F := TFileStream.Create(FDir + 'Album.cue', fmCreate);
  try
    F.WriteBuffer(Cue[1], Length(Cue));
  finally
    F.Free;
  end;
  ForgetCueSheets;
  S := nil;
  SetLength(S, 4);
  for I := 0 to 3 do S[I] := CueTrackPath(FDir + 'Album.wav', I + 1);
  FOpt.SampleRate := 48000;
  FOpt.Target := ctFlac;
  Both(S, '.flac');
  Compare('a cue sheet', 4, '.flac');
end;

procedure TTestAlbumRun.OneChannelAndSix;
begin
  WritePieces([70001, 120000, 99999], 1, 44100, 16);
  FOpt.SampleRate := 96000;
  Both(Names(3), '.wav');
  Compare('one channel', 3, '.wav');
  AssertEquals('one stays one', 1, FRes[1].OutChannels);
  WritePieces([70001, 120000, 99999], 6, 48000, 24);
  FOpt.SampleRate := 44100;
  Both(Names(3), '.wav');
  Compare('six channels', 3, '.wav');
end;

procedure TTestAlbumRun.DsdFilesBecomePcm;
const
  RATES: array[0..3] of Integer = (0, 44100, 48000, 176400);
var
  S, T: TStringArray;
  I: Integer;
begin
  { the DSD files are one stream themselves, and none ends at a whole sample of
    the PCM files }
  WritePieces([44100 * 3 + 5, 44100 * 5 + 3, 44100 * 4 + 1], 2, 44100, 24);
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  for I := 0 to 2 do T[I] := FDir + Format('d%d.dsf', [I + 1]);
  FOpt.Target := ctDsf;
  AssertEquals('three DSD files', 3, ConvertAlbum(S, T, FOpt, nil, FOne));
  for I := 0 to High(RATES) do
  begin
    FOpt.Target := ctWav;
    FOpt.SampleRate := RATES[I];
    FOpt.Bits := 24;
    if RATES[I] = 44100 then FOpt.Bits := 16;
    Both(T, '.wav');
    Compare(Format('DSD to %d', [RATES[I]]), 3, '.wav');
  end;
end;

procedure TTestAlbumRun.TheOrderAndTheThreadsChangeNoByte;
var
  S, T: TStringArray;
  First: array of TBytes;
  B: TBytes;
  Way, I, Bits: Integer;
  Album: TAlbumRun;
begin
  WritePieces([50000, 70001, 44100, 33, 90000, 100001], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  FOpt.Bits := 24;
  S := Names(6);
  T := nil;
  SetLength(T, 6);
  First := nil;
  SetLength(First, 6);
  for I := 0 to 5 do T[I] := FDir + Format('b%d.wav', [I + 1]);
  for Way := 0 to 2 do
  begin
    Album := OpenAlbumRun(S, T, FOpt);
    try
      DoRun(Album, Way = 1, IfThen(Way = 2, 4, 0));
    finally
      Album.Free;
    end;
    for I := 0 to 5 do
    begin
      AssertTrue(FRes[I].Message, FRes[I].Status = csDone);
      B := Decode(Format('b%d.wav', [I + 1]), Bits);
      if Way = 0 then First[I] := B
      else
        AssertTrue(Format('track %d, way %d', [I + 1, Way]),
          (Length(B) = Length(First[I])) and CompareMem(@B[0], @First[I][0], Length(B)));
    end;
  end;
  AssertEquals('nothing but the sources and the new files', 12, FilesLeft);
end;

procedure TTestAlbumRun.ClippingIsPreventedByOneValue;
var
  M: TDoubles;
  I: Integer;
  Top: Double;
begin
  M := Music(44100 * 9, 2, 44100);
  { the second of three tracks is a square wave near full scale }
  for I := 44100 * 3 to 44100 * 6 - 1 do
  begin
    M[I * 2] := IfThen((I and 2) = 0, 0.99, -0.99);
    M[I * 2 + 1] := M[I * 2];
  end;
  for I := 0 to 2 do WriteWav(Format('t%d.wav', [I + 1]), M, 44100 * 3 * I, 44100 * 3, 2, 44100, 24);
  FOpt.SampleRate := 88200;
  Both(Names(3), '.wav');
  AssertEquals('converted twice', 2, FPasses);
  for I := 0 to 2 do
  begin
    AssertTrue('lowered', FRes[I].LoweredDB < -2.5);
    AssertEquals('by the value of the one stream', FOne[I].LoweredDB, FRes[I].LoweredDB, 1e-6);
    AssertEquals('nothing cut off', 0, FRes[I].ClippedSamples);
  end;
  Compare('lowered', 3, '.wav');
  Top := Max(FRes[0].PeakDB, Max(FRes[1].PeakDB, FRes[2].PeakDB));
  AssertEquals('the highest level of all', FOne[0].PeakDB, Top, 1e-6);
  AssertTrue('each track has a level of its own', FRes[2].PeakDB < FRes[1].PeakDB - 1);
end;

procedure TTestAlbumRun.ClippingIsCountedTrackByTrack;
var
  M: TDoubles;
  I: Integer;
  All_: Int64;
begin
  M := Music(44100 * 9, 2, 44100);
  for I := 44100 * 3 to 44100 * 6 - 1 do
  begin
    M[I * 2] := IfThen((I and 2) = 0, 0.99, -0.99);
    M[I * 2 + 1] := M[I * 2];
  end;
  for I := 0 to 2 do WriteWav(Format('t%d.wav', [I + 1]), M, 44100 * 3 * I, 44100 * 3, 2, 44100, 24);
  FOpt.SampleRate := 88200;
  FOpt.PreventClipping := False;
  Both(Names(3), '.wav');
  AssertEquals('converted once', 1, FPasses);
  Compare('clipped', 3, '.wav');
  All_ := 0;
  for I := 0 to 2 do Inc(All_, FRes[I].ClippedSamples);
  AssertTrue('the loud track', FRes[1].Clipped and (FRes[1].ClippedSamples > 10000));
  AssertTrue(Format('hardly any in the others (%d, %d)', [FRes[0].ClippedSamples, FRes[2].ClippedSamples]),
    FRes[0].ClippedSamples + FRes[2].ClippedSamples < 200);
  AssertEquals('together those of the one stream', FOne[0].ClippedSamples, All_);
end;

procedure TTestAlbumRun.ATrackThatIsThereIsHeardAndLeft;
var
  M: TDoubles;
  S, T: TStringArray;
  Was: TBytes;
  Now_: TBytes;
  I, Bits: Integer;
  Album: TAlbumRun;
begin
  M := Music(44100 * 9, 2, 44100);
  { the track that is there already is the loud one: its level counts }
  for I := 44100 * 3 to 44100 * 6 - 1 do
  begin
    M[I * 2] := IfThen((I and 2) = 0, 0.99, -0.99);
    M[I * 2 + 1] := M[I * 2];
  end;
  for I := 0 to 2 do WriteWav(Format('t%d.wav', [I + 1]), M, 44100 * 3 * I, 44100 * 3, 2, 44100, 24);
  FOpt.SampleRate := 88200;
  Both(Names(3), '.wav');
  Was := Decode('b3.wav', Bits);
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  T[0] := FDir + 'b1.wav';
  T[1] := '';
  T[2] := FDir + 'c3.wav';
  FOpt.IfExists := ieLeave;
  Album := OpenAlbumRun(S, T, FOpt);
  try
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertTrue('left: its name is taken', FRes[0].Status = csTargetExists);
  AssertTrue('left: no name', FRes[1].Status = csTargetExists);
  AssertTrue(FRes[2].Message, FRes[2].Status = csDone);
  AssertEquals('lowered as with all of them', FOne[2].LoweredDB, FRes[2].LoweredDB, 1e-6);
  Now_ := Decode('c3.wav', Bits);
  AssertTrue('the same file', (Length(Was) = Length(Now_)) and CompareMem(@Was[0], @Now_[0], Length(Was)));
end;

procedure TTestAlbumRun.ATrackThatFailsFailsAlone;
var
  S, T: TStringArray;
  Album: TAlbumRun;
  I: Integer;
begin
  WritePieces([50000, 70001, 44100], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  for I := 0 to 2 do T[I] := FDir + Format('b%d.wav', [I + 1]);
  { a folder that cannot be made: a file has its name }
  T[1] := FDir + 't1.wav\b2.wav';
  Album := OpenAlbumRun(S, T, FOpt);
  try
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertTrue('the first', FRes[0].Status = csDone);
  AssertTrue('the second failed', FRes[1].Status = csWriteFailed);
  AssertTrue('and says why', FRes[1].Message <> '');
  AssertTrue('the third', FRes[2].Status = csDone);
  AssertEquals('three sources, two new files', 5, FilesLeft);
end;

{ the loudest track, made later, has the level of the others }
procedure TTestAlbumRun.ATrackThatCannotBeWrittenIsStillMeasured;
var
  M: TDoubles;
  S, T: TStringArray;
  Album: TAlbumRun;
  I: Integer;
  Level: Double;
begin
  M := Music(44100 * 6, 2, 44100);
  for I := 44100 * 2 to 44100 * 4 - 1 do
  begin
    M[I * 2] := IfThen((I and 2) = 0, 0.99, -0.99);
    M[I * 2 + 1] := M[I * 2];
  end;
  for I := 0 to 2 do WriteWav(Format('t%d.wav', [I + 1]), M, I * 88200, 88200, 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  for I := 0 to 2 do T[I] := FDir + Format('b%d.wav', [I + 1]);
  T[1] := FDir + 't1.wav\b2.wav';
  Album := OpenAlbumRun(S, T, FOpt);
  try
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertTrue('the loud one failed', FRes[1].Status = csWriteFailed);
  AssertTrue('the others are done', (FRes[0].Status = csDone) and (FRes[2].Status = csDone));
  Level := FRes[0].LoweredDB;
  AssertTrue('and lowered for it', Level < -0.5);
  { its turn }
  T[0] := '';
  T[1] := FDir + 'b2.wav';
  T[2] := '';
  Album := OpenAlbumRun(S, T, FOpt);
  try
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertTrue('now it is there', FRes[1].Status = csDone);
  AssertEquals('with the level of the others', Level, FRes[1].LoweredDB, 1e-9);
end;

{ its own file is fine: the report names the other one }
procedure TTestAlbumRun.ATrackNextToOneThatIsGoneSaysSo;
var
  S: TStringArray;
  Album: TAlbumRun;
begin
  WritePieces([50000, 70001, 44100], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(3);
  Album := OpenAlbumRun(S, [FDir + 'b1.wav', FDir + 'b2.wav', FDir + 'b3.wav'], FOpt);
  try
    AssertTrue(DeleteFile(S[2]));
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertEquals('The track next to it, "t3.wav", can''t be read. The file isn''t there any more.', FRes[1].Message);
  AssertEquals('the one that is gone', 'The file isn''t there any more.', FRes[2].Message);
end;

{ a folder of songs from everywhere: one that clips leaves the others alone }
procedure TTestAlbumRun.SongsOfDifferentAlbumsDoNotBelongTogether;

  procedure SetAlbum(const AFile, AAlbum: string);
  var
    R: TTagReader;
    C: TCommonTags;
  begin
    R := GetFileTagsObject(AFile);
    try
      C := Default(TCommonTags);
      C.Title := 'A song';
      C.Album := AAlbum;
      R.SetCommonTags(C);
      AssertTrue('tagged: ' + R.LastUpdateError, R.UpdateFile);
    finally
      R.Free;
    end;
  end;

var
  M: TDoubles;
  S: TStringArray;
  I: Integer;
  Job: TConvertJob;
  JobSet: TJobSettings;
begin
  WritePieces([50000, 70001, 44100, 30000, 30000], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(5);
  SetAlbum(S[0], 'One');
  SetAlbum(S[1], ' ONE');
  SetAlbum(S[3], 'Two');
  SetAlbum(S[4], 'Two');
  AssertEquals('one name, and a track without', 3, AlbumRunLength(S, 0, FOpt));
  AssertEquals('another album', 2, AlbumRunLength(S, 3, FOpt));
  AssertEquals('nothing behind it', 1, AlbumRunLength(S, 4, FOpt));

  M := Music(44100 * 3, 2, 44100);
  for I := 44100 to 44100 * 2 - 1 do
  begin
    M[I * 2] := IfThen((I and 2) = 0, 0.99, -0.99);
    M[I * 2 + 1] := M[I * 2];
  end;
  for I := 0 to 2 do WriteWav(Format('t%d.wav', [I + 1]), M, I * 44100, 44100, 2, 44100, 16);
  S := Names(3);
  for I := 0 to 2 do SetAlbum(S[I], Format('Album %d', [I]));
  JobSet := DefaultJobSettings;
  JobSet.Options := FOpt;
  JobSet.Place := opSubFolder;
  JobSet.SubFolder := 'new';
  JobSet.Threads := 3;
  Job := TConvertJob.Create(S, JobSet);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals('all made', 3, Job.Counts.Done);
    AssertTrue('the loud song is lowered', Job.FileAt(1).Res.LoweredDB < -0.5);
    AssertEquals('the one before it is not', 0.0, Job.FileAt(0).Res.LoweredDB);
    AssertEquals('nor the one behind it', 0.0, Job.FileAt(2).Res.LoweredDB);
    AssertFalse('and is no part of an album', Job.FileAt(0).Res.Joined);
  finally
    Job.Free;
  end;
end;

procedure TTestAlbumRun.CancellingLeavesNoFile;
var
  S, T: TStringArray;
  Album: TAlbumRun;
  I: Integer;
begin
  WritePieces([50000, 70001, 44100], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  for I := 0 to 2 do T[I] := FDir + Format('b%d.wav', [I + 1]);
  FStopAfter := 10;
  Album := OpenAlbumRun(S, T, FOpt);
  try
    DoRun(Album, False);
    AssertFalse('no work is left', Album.NeedsWork(2));
  finally
    Album.Free;
  end;
  for I := 0 to 2 do AssertTrue('cancelled', FRes[I].Status = csCancelled);
  AssertEquals('only the sources are there', 3, FilesLeft);
  { the names are free again }
  FStopAfter := MaxInt;
  FOpt.IfExists := ieLeave;
  AssertEquals('all three', 3, ConvertAlbum(S, T, FOpt, nil, FRes));
end;

{ A FLAC file that says how long it is and ends before: the tracks behind it
  begin earlier in the stream than they were planned to }
procedure TTestAlbumRun.AFileShorterThanItSaysMakesItOneStream;
var
  S, T: TStringArray;
  I, K, Bits: Integer;
  F: TFileStream;
  B, A: TBytes;
  Album: TAlbumRun;
  Job: TConvertJob;
  JobSet: TJobSettings;
begin
  WritePieces([50000, 170001, 44100], 2, 44100, 16);
  S := Names(3);
  T := nil;
  SetLength(T, 3);
  for I := 0 to 2 do T[I] := FDir + Format('f%d.flac', [I + 1]);
  FOpt.Target := ctFlac;
  FOpt.SampleRate := 0;
  AssertEquals('three FLAC files', 3, ConvertAlbum(S, T, FOpt, nil, FRes));
  for I := 0 to 2 do
  begin
    B := nil;
    F := TFileStream.Create(T[I], fmOpenRead);
    try
      SetLength(B, F.Size);
      F.ReadBuffer(B[0], Length(B));
    finally
      F.Free;
    end;
    { cut off in memory only }
    if I = 1 then SetLength(B, Length(B) div 2);
    MemNames.Add(MEM + ExtractFileName(T[I]));
    SetLength(MemData, MemNames.Count);
    MemData[MemNames.Count - 1] := B;
    S[I] := MEM + ExtractFileName(T[I]);
    T[I] := FDir + Format('a%d.wav', [I + 1]);
  end;
  FOpt.Target := ctWav;
  FOpt.SampleRate := 96000;
  AssertEquals('all as one stream', 3, ConvertAlbum(S, T, FOpt, nil, FOne));
  for I := 0 to 2 do T[I] := FDir + Format('b%d.wav', [I + 1]);
  Album := OpenAlbumRun(S, T, FOpt);
  AssertNotNull('a run', Album);
  try
    DoRun(Album, False);
  finally
    Album.Free;
  end;
  AssertTrue('made as one stream', FWholeUsed);
  for I := 0 to 2 do
  begin
    AssertTrue(FRes[I].Message, FRes[I].Status = csDone);
    A := Decode(Format('a%d.wav', [I + 1]), Bits);
    B := Decode(Format('b%d.wav', [I + 1]), K);
    AssertTrue('the same bytes', (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A)));
  end;
  AssertTrue('it says that sound is missing', FRes[1].MissingSeconds > 0);

  { and so does a job with several threads }
  JobSet := DefaultJobSettings;
  JobSet.Options := FOpt;
  JobSet.Place := opFolder;
  JobSet.Folder := FDir + 'job';
  JobSet.Threads := 3;
  Job := TConvertJob.Create(S, JobSet);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals(Job.Summary, 3, Job.Counts.Done);
    AssertEquals('one of them was not whole', 1, Job.Counts.NotWhole);
    for I := 0 to 2 do
    begin
      A := Decode(Format('a%d.wav', [I + 1]), Bits);
      B := Decode(Copy(Job.FileAt(I).Target, Length(FDir) + 1, MaxInt), K);
      AssertTrue('the same bytes from the job', (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A)));
    end;
  finally
    Job.Free;
  end;
end;

{ A track nobody converted gets no name, and the album ends all the same }
procedure TTestAlbumRun.ATrackNobodyConvertedGetsNoFile;
var
  S: TStringArray;
  Album: TAlbumRun;
begin
  WritePieces([50000, 70001], 2, 44100, 16);
  FOpt.SampleRate := 96000;
  S := Names(2);
  Album := OpenAlbumRun(S, [FDir + 'b1.wav', FDir + 'b2.wav'], FOpt);
  try
    Album.ConvertTrack(0, nil);
    AssertTrue('the end', Album.Next = rsEnd);
    AssertTrue('the first is done', Album.ResultOf(0).Status = csDone);
    AssertTrue('the second is not', Album.ResultOf(1).Status = csCancelled);
  finally
    Album.Free;
  end;
  AssertEquals('the sources and the first', 3, FilesLeft);
end;

procedure TTestAlbumRun.WhatIsNoRunIsRefused;
var
  S: TStringArray;
begin
  WritePieces([50000, 70001], 2, 44100, 16);
  S := Names(2);
  FOpt.SampleRate := 96000;
  AssertNull('one file', OpenAlbumRun([S[0]], [FDir + 'b1.wav'], FOpt));
  AssertNull('a file that is not there', OpenAlbumRun([S[0], FDir + 'no.wav'], [FDir + 'b1.wav', FDir + 'b2.wav'], FOpt));
  FOpt.SampleRate := 0;
  AssertNull('nothing is resampled', OpenAlbumRun(S, [FDir + 'b1.wav', FDir + 'b2.wav'], FOpt));
  FOpt.Target := ctDsf;
  AssertNull('DSD', OpenAlbumRun(S, [FDir + 'b1.dsf', FDir + 'b2.dsf'], FOpt));
end;

initialization
  RegisterTest(TTestAlbumRun);

end.
