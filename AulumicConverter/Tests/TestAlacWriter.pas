unit TestAlacWriter;

{ ==============================================================================
  Aulumic Converter tests - TestAlacWriter
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The writer of Apple Lossless files: what it writes is decoded again by the
  decoder of the engine and must be the samples that went in, for every kind
  of signal and every length around a packet; the file must say what it is;
  each packet must be decoded by itself; the tags must be read back.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ACWriters, ACAlacWriter;

type
  TAlacSignal = (lsMusic, lsNoise, lsSilence, lsConstant, lsExtremes, lsSameBoth, lsFirstOnly, lsSecondOnly,
    lsSine, lsSparse, lsBursts, lsOpposite);
  TAlacBytes = array of Byte;

  TTestAlacWriter = class(TTestCase)
  private
    FDir: string;
    function Make(ASignal: TAlacSignal; AFrames, AChannels, ABits: Integer): TAlacBytes;
    function Encode(const ASound: TAlacBytes; ARate, AChannels, ABits: Integer; const AName: string;
      AChunk: Integer = 0): string;
    function Decode(const AFile: string; out ARate, AChannels, ABits: Integer): TAlacBytes;
    function SizeOfFile(const AFile: string): Int64;
    procedure RoundTrip(ASignal: TAlacSignal; AFrames, ARate, AChannels, ABits: Integer; const AWhat: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure EveryKindOfSignalComesBack;
    procedure EveryLengthAroundAPacketComesBack;
    procedure UnusualRatesComeBack;
    procedure RandomPiecesComeBack;
    procedure TheSameFileWhateverTheSizeOfTheWrites;
    procedure TheFileSaysWhatItIs;
    procedure TheTablesAddUp;
    procedure EveryPacketIsDecodedByItself;
    procedure ALargeFileHasWidePositions;
    procedure SilenceIsSmallAndNoiseHardlyGrows;
    procedure AJumpThatDecodersReadDifferentlyIsNotCoded;
    procedure MusicBecomesSmaller;
    procedure WhatAnAlacFileCannotHoldIsRefused;
    procedure AFileIsConvertedToAlac;
    procedure ThirtyTwoBitsBecomeTwentyFour;
    procedure MoreThanTwoChannelsBecomeStereo;
  end;

implementation

uses
  ALReaders, ALSourceFactory, ALMp4, ALDecAlac, ACConvert;

const
  PACKET = ALAC_PACKET_FRAMES;

{$push}{$R-}{$Q-}
function NextSeed(var ASeed: Cardinal): Cardinal;
begin
  ASeed := ASeed * 1664525 + 1013904223;
  Result := ASeed;
end;
{$pop}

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

procedure TTestAlacWriter.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-alac-' + IntToStr(GetProcessID) +
    PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir);
end;

procedure TTestAlacWriter.TearDown;
begin
  DeleteTree(FDir);
end;

function TTestAlacWriter.Make(ASignal: TAlacSignal; AFrames, AChannels, ABits: Integer): TAlacBytes;
var
  I, C, P, V, Full, Step: Integer;
  Seed: Cardinal;
  Phase: Double;
begin
  Result := nil;
  Step := ABits div 8;
  SetLength(Result, AFrames * AChannels * Step);
  Full := (1 shl (ABits - 1)) - 1;
  Seed := 54321 + Ord(ASignal);
  P := 0;
  for I := 0 to AFrames - 1 do
    for C := 0 to AChannels - 1 do
    begin
      { the two channels of the music differ, so the stereo path is used }
      Phase := I * (0.031 + 0.007 * C);
      case ASignal of
        lsMusic: V := Round(Full * (0.45 * Sin(Phase) + 0.2 * Sin(Phase * 3.7 + C) + 0.05 * Sin(Phase * 11.3))) +
                      Integer(NextSeed(Seed) shr 26) - 32;
        lsNoise: V := Integer(NextSeed(Seed) shr (32 - ABits)) - Full - 1;
        lsSilence: V := 0;
        lsConstant: V := -1234 * (C + 1);
        lsExtremes: if ((I div 7) + C) mod 2 = 0 then V := Full else V := -Full - 1;
        lsSameBoth: V := Round(Full * 0.6 * Sin(I * 0.02));
        lsFirstOnly: if C = 0 then V := Round(Full * 0.6 * Sin(I * 0.02)) else V := 0;
        lsSecondOnly: if C = 1 then V := Round(Full * 0.6 * Sin(I * 0.02)) else V := 0;
        { single values among zeros, at the depth the coded part has }
        lsSparse: if NextSeed(Seed) shr 24 = 0 then V := (Integer(NextSeed(Seed) shr 30) - 2) * (1 shl (ABits - 16))
                  else V := 0;
        { silence and full noise in turn: the mean of the code goes up and down }
        lsBursts: if (I div 500) mod 2 = 0 then V := 0 else V := Integer(NextSeed(Seed) shr (32 - ABits)) - Full - 1;
        { the difference of the channels is as large as it can be }
        lsOpposite: if (NextSeed(Seed) shr 31 = 0) xor (C = 1) then V := Full else V := -Full - 1;
      else
        V := Round(Full * 0.7 * Sin(I * 0.05));
      end;
      if V > Full then V := Full;
      if V < -Full - 1 then V := -Full - 1;
      Result[P] := V and $FF;
      Result[P + 1] := (V shr 8) and $FF;
      if Step = 3 then Result[P + 2] := (V shr 16) and $FF;
      Inc(P, Step);
    end;
end;

function TTestAlacWriter.Encode(const ASound: TAlacBytes; ARate, AChannels, ABits: Integer; const AName: string;
  AChunk: Integer): string;
var
  F: TFileStream;
  W: TAlacWriter;
  FrameBytes, Pos, Take: Integer;
begin
  Result := FDir + AName;
  FrameBytes := AChannels * (ABits div 8);
  F := TFileStream.Create(Result, fmCreate);
  try
    W := TAlacWriter.Create(F, ARate, AChannels, ABits);
    try
      if AChunk <= 0 then AChunk := 10000;
      Pos := 0;
      while Pos < Length(ASound) do
      begin
        Take := AChunk * FrameBytes;
        if Take > Length(ASound) - Pos then Take := Length(ASound) - Pos;
        W.Write(@ASound[Pos], Take);
        Inc(Pos, Take);
      end;
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
end;

function TTestAlacWriter.Decode(const AFile: string; out ARate, AChannels, ABits: Integer): TAlacBytes;
var
  Src: TAudioSource;
  Buf: array of Byte;
  Got, Len, Ask: Integer;
begin
  Result := nil;
  Src := CreatePcmFileSource(AFile);
  AssertNotNull('the decoder opens the file', Src);
  try
    ARate := Src.GetSampleRate;
    AChannels := Src.GetChannels;
    ABits := Src.GetBitsPerSample;
    Buf := nil;
    SetLength(Buf, 1 shl 20);
    Ask := Length(Buf) - Length(Buf) mod (AChannels * (ABits div 8));
    Len := 0;
    repeat
      Got := Src.ReadData(@Buf[0], Ask);
      if Got <= 0 then Break;
      SetLength(Result, Len + Got);
      Move(Buf[0], Result[Len], Got);
      Inc(Len, Got);
    until False;
    AssertEquals('no damaged packet', 0, DamagedFramesOf(Src));
  finally
    Src.Free;
  end;
end;

function TTestAlacWriter.SizeOfFile(const AFile: string): Int64;
var
  F: TFileStream;
begin
  F := TFileStream.Create(AFile, fmOpenRead);
  try
    Result := F.Size;
  finally
    F.Free;
  end;
end;

procedure TTestAlacWriter.RoundTrip(ASignal: TAlacSignal; AFrames, ARate, AChannels, ABits: Integer;
  const AWhat: string);
var
  Sound, Back: TAlacBytes;
  Name: string;
  R, C, B: Integer;
begin
  Sound := Make(ASignal, AFrames, AChannels, ABits);
  Name := Encode(Sound, ARate, AChannels, ABits, 'a.m4a');
  Back := Decode(Name, R, C, B);
  AssertEquals(AWhat + ': rate', ARate, R);
  AssertEquals(AWhat + ': channels', AChannels, C);
  AssertEquals(AWhat + ': bits', ABits, B);
  AssertEquals(AWhat + ': length', Length(Sound), Length(Back));
  AssertTrue(AWhat + ': the samples', CompareMem(@Sound[0], @Back[0], Length(Sound)));
  DeleteFile(Name);
end;

procedure TTestAlacWriter.EveryKindOfSignalComesBack;
const
  NAMES: array[TAlacSignal] of string = ('music', 'noise', 'silence', 'constant', 'extremes',
    'the same in both channels', 'the first channel only', 'the second channel only', 'sine', 'sparse', 'bursts',
    'opposite');
var
  S: TAlacSignal;
  Bits, C: Integer;
begin
  for S := Low(TAlacSignal) to High(TAlacSignal) do
    for Bits := 2 to 3 do
      for C := 1 to 2 do
        RoundTrip(S, 30000, 48000, C, Bits * 8, Format('%s, %d bit, %d channels', [NAMES[S], Bits * 8, C]));
end;

procedure TTestAlacWriter.EveryLengthAroundAPacketComesBack;
const
  LENGTHS: array[0..16] of Integer = (1, 2, 3, 4, 5, 6, 8, 9, 10, 33, PACKET - 1, PACKET, PACKET + 1, 2 * PACKET - 1,
    2 * PACKET, 10 * PACKET, 10 * PACKET + 7);
var
  I: Integer;
begin
  for I := 0 to High(LENGTHS) do
  begin
    RoundTrip(lsMusic, LENGTHS[I], 44100, 2, 16, Format('%d frames', [LENGTHS[I]]));
    RoundTrip(lsSilence, LENGTHS[I], 44100, 2, 24, Format('%d frames of silence', [LENGTHS[I]]));
    RoundTrip(lsNoise, LENGTHS[I], 44100, 1, 24, Format('%d frames of noise', [LENGTHS[I]]));
  end;
end;

procedure TTestAlacWriter.UnusualRatesComeBack;
const
  RATES: array[0..6] of Integer = (8000, 11025, 37800, 88200, 176400, 352800, 768000);
var
  I: Integer;
begin
  for I := 0 to High(RATES) do
    RoundTrip(lsMusic, 6000, RATES[I], 2, 24, Format('%d Hz', [RATES[I]]));
end;

{ Pieces of every kind and level one after the other, so the filters and the
  mean of the code meet every state }
procedure TTestAlacWriter.RandomPiecesComeBack;
var
  Sound, Back: TAlacBytes;
  Seed: Cardinal;
  Round_, I, C, P, V, Kind, Left, Level, Channels, Bytes, Last, R, Ch, B: Integer;
begin
  Seed := 777;
  for Round_ := 1 to 24 do
  begin
    Channels := 1 + Round_ mod 2;
    Bytes := 2 + (Round_ div 2) mod 2;
    Sound := nil;
    SetLength(Sound, 20000 * Channels * Bytes);
    P := 0;
    Left := 0;
    Kind := 0;
    Level := 0;
    Last := 0;
    for I := 0 to 19999 do
    begin
      if Left = 0 then
      begin
        Left := 1 + NextSeed(Seed) shr 21;
        Kind := NextSeed(Seed) shr 29;
        Level := 32 - (1 + Integer(NextSeed(Seed) shr 27) mod (Bytes * 8));
      end;
      Dec(Left);
      for C := 1 to Channels do
      begin
        case Kind of
          0, 1: V := SarLongint(Integer(NextSeed(Seed)), Level);
          2: V := 0;
          3: V := Last;
          4: V := Last + SarLongint(Integer(NextSeed(Seed)), 28);
          5: V := Round(((1 shl (Bytes * 8 - 1)) - 1) * Sin(I * 0.3 + C));
          6: V := -Last;
        else
          if NextSeed(Seed) shr 28 = 0 then V := (1 shl (Bytes * 8 - 1)) - 1 else V := -(1 shl (Bytes * 8 - 1));
        end;
        if V > (1 shl (Bytes * 8 - 1)) - 1 then V := (1 shl (Bytes * 8 - 1)) - 1;
        if V < -(1 shl (Bytes * 8 - 1)) then V := -(1 shl (Bytes * 8 - 1));
        Last := V;
        Sound[P] := V and $FF;
        Sound[P + 1] := (V shr 8) and $FF;
        if Bytes = 3 then Sound[P + 2] := (V shr 16) and $FF;
        Inc(P, Bytes);
      end;
    end;
    Back := Decode(Encode(Sound, 44100, Channels, Bytes * 8, 'r.m4a'), R, Ch, B);
    AssertEquals(Format('round %d: length', [Round_]), Length(Sound), Length(Back));
    AssertTrue(Format('round %d: the samples', [Round_]), CompareMem(@Sound[0], @Back[0], Length(Sound)));
  end;
end;

procedure TTestAlacWriter.TheSameFileWhateverTheSizeOfTheWrites;
var
  Sound: TAlacBytes;
  A, B: TMemoryStream;
begin
  Sound := Make(lsMusic, 3 * PACKET + 500, 2, 16);
  A := TMemoryStream.Create;
  B := TMemoryStream.Create;
  try
    A.LoadFromFile(Encode(Sound, 44100, 2, 16, 'big.m4a', 200000));
    B.LoadFromFile(Encode(Sound, 44100, 2, 16, 'small.m4a', 7));
    AssertEquals('the same size', A.Size, B.Size);
    AssertTrue('the same bytes', CompareMem(A.Memory, B.Memory, A.Size));
  finally
    A.Free;
    B.Free;
  end;
end;

procedure TTestAlacWriter.TheFileSaysWhatItIs;
var
  M: TMp4File;
  Cookie: TBytes;
  I: Integer;
  Largest: Cardinal;
  Next: Int64;
begin
  Encode(Make(lsMusic, 25 * PACKET + 100, 2, 24), 192000, 2, 24, 'head.m4a');
  M := TMp4File.Create(FDir + 'head.m4a');
  try
    AssertEquals('codec', 'alac', M.Codec);
    AssertEquals('channels', 2, M.Channels);
    AssertEquals('bits', 24, M.SampleSize);
    AssertEquals('time scale', 192000, M.TimeScale);
    AssertEquals('frames', Int64(25 * PACKET + 100), M.TotalFrames);
    AssertEquals('packets', 26, M.PacketCount);
    AssertEquals('no edit list', -1, M.EditStart);
    Cookie := M.Cookie;
    AssertEquals('the settings', 24, Length(Cookie));
    AssertEquals('packet length', PACKET, Integer(Cookie[2]) * 256 + Cookie[3]);
    AssertEquals('bits in the settings', 24, Cookie[5]);
    AssertEquals('channels in the settings', 2, Cookie[9]);
    AssertEquals('rate in the settings', 192000,
      Integer(Cookie[20]) shl 24 + Integer(Cookie[21]) shl 16 + Integer(Cookie[22]) shl 8 + Cookie[23]);
    { the packets lie one behind the other, from the head of the sound on }
    Largest := 0;
    Next := M.PacketOffset(0);
    for I := 0 to M.PacketCount - 1 do
    begin
      AssertEquals(Format('packet %d', [I]), Next, M.PacketOffset(I));
      Inc(Next, M.PacketSize(I));
      if M.PacketSize(I) > Largest then Largest := M.PacketSize(I);
    end;
    AssertEquals('the largest packet is named', Largest,
      Cardinal(Cookie[12]) shl 24 + Cardinal(Cookie[13]) shl 16 + Cardinal(Cookie[14]) shl 8 + Cookie[15]);
  finally
    M.Free;
  end;
end;

{ The tables as any reader takes them: the packets of all chunks are the
  packets of the file, and their durations its length }
procedure TTestAlacWriter.TheTablesAddUp;
const
  LENGTHS: array[0..5] of Integer = (100, PACKET, 9 * PACKET + 1, 10 * PACKET, 11 * PACKET, 23 * PACKET + 5);
var
  All: RawByteString;
  F: TFileStream;
  I, K, P, Entries, Chunks, Next, Packets, Frames: Integer;

  function U32(APos: Integer): Integer;
  begin
    Result := Ord(All[APos]) shl 24 + Ord(All[APos + 1]) shl 16 + Ord(All[APos + 2]) shl 8 + Ord(All[APos + 3]);
  end;

begin
  for I := 0 to High(LENGTHS) do
  begin
    Encode(Make(lsMusic, LENGTHS[I], 2, 16), 44100, 2, 16, 't.m4a');
    F := TFileStream.Create(FDir + 't.m4a', fmOpenRead);
    try
      All := '';
      SetLength(All, F.Size);
      F.ReadBuffer(All[1], F.Size);
    finally
      F.Free;
    end;
    { the description lies behind the sound: only that part is searched }
    Delete(All, 1, 44 - 8 + U32(37));
    AssertEquals('the description follows the sound', 'moov', Copy(All, 5, 4));
    AssertEquals('and is the rest of the file', Length(All), U32(1));
    Chunks := U32(Pos('stco', All) + 8);
    P := Pos('stsc', All) + 8;
    Entries := U32(P);
    Packets := 0;
    for K := 0 to Entries - 1 do
    begin
      if K < Entries - 1 then Next := U32(P + 4 + (K + 1) * 12) else Next := Chunks + 1;
      AssertTrue('the chunks go up', Next > U32(P + 4 + K * 12));
      Inc(Packets, (Next - U32(P + 4 + K * 12)) * U32(P + 8 + K * 12));
      AssertEquals('one description', 1, U32(P + 12 + K * 12));
    end;
    AssertEquals(Format('%d frames: the packets of the chunks', [LENGTHS[I]]), U32(Pos('stsz', All) + 12), Packets);
    P := Pos('stts', All) + 8;
    Frames := 0;
    Next := 0;
    for K := 0 to U32(P) - 1 do
    begin
      Inc(Next, U32(P + 4 + K * 8));
      Inc(Frames, U32(P + 4 + K * 8) * U32(P + 8 + K * 8));
    end;
    AssertEquals('the packets that have a length', Packets, Next);
    AssertEquals('the length', LENGTHS[I], Frames);
  end;
end;

procedure TTestAlacWriter.EveryPacketIsDecodedByItself;
var
  Sound: TAlacBytes;
  M: TMp4File;
  D: TAlacDecoder;
  F: TFileStream;
  Buf: TBytes;
  Chans: array of TAlacChannel;
  I, J, N, V: Integer;
begin
  Sound := Make(lsMusic, 12 * PACKET, 2, 16);
  Encode(Sound, 44100, 2, 16, 'single.m4a');
  M := TMp4File.Create(FDir + 'single.m4a');
  F := TFileStream.Create(FDir + 'single.m4a', fmOpenRead or fmShareDenyNone);
  try
    { from the last to the first, each with a decoder that has seen nothing }
    for I := M.PacketCount - 1 downto 0 do
    begin
      D := TAlacDecoder.Create(M.Cookie);
      try
        Buf := nil;
        SetLength(Buf, M.PacketSize(I));
        F.Position := M.PacketOffset(I);
        F.ReadBuffer(Buf[0], Length(Buf));
        Chans := nil;
        SetLength(Chans, 2);
        SetLength(Chans[0], PACKET);
        SetLength(Chans[1], PACKET);
        N := D.Decode(@Buf[0], Length(Buf), Chans);
        AssertEquals('samples', PACKET, N);
        for J := 0 to N - 1 do
        begin
          V := SmallInt(Word(Sound[(I * PACKET + J) * 4 + 2]) or (Word(Sound[(I * PACKET + J) * 4 + 3]) shl 8));
          if V <> Chans[1][J] then Fail(Format('packet %d, sample %d', [I, J]));
        end;
      finally
        D.Free;
      end;
    end;
  finally
    F.Free;
    M.Free;
  end;
end;

{ The form of a file above 4 GB, with a small one }
procedure TTestAlacWriter.ALargeFileHasWidePositions;
var
  Sound, Back: TAlacBytes;
  Was: Int64;
  Head: array[0..19] of Byte;
  F: TFileStream;
  R, C, B, I: Integer;
  Wide: QWord;
  M: TMp4File;
  All: RawByteString;
begin
  Sound := Make(lsMusic, 25 * PACKET, 2, 16);
  Was := AlacPlainLimit;
  AlacPlainLimit := 1000;
  try
    Encode(Sound, 44100, 2, 16, 'wide.m4a');
  finally
    AlacPlainLimit := Was;
  end;
  Back := Decode(FDir + 'wide.m4a', R, C, B);
  AssertTrue('the samples', (Length(Sound) = Length(Back)) and CompareMem(@Sound[0], @Back[0], Length(Sound)));
  F := TFileStream.Create(FDir + 'wide.m4a', fmOpenRead or fmShareDenyNone);
  M := TMp4File.Create(FDir + 'wide.m4a');
  try
    F.Position := 28;
    F.ReadBuffer(Head, 16);
    AssertEquals('the size is told in 64 bit', 1, Head[3]);
    AssertEquals('of the sound', 'mdat', Chr(Head[4]) + Chr(Head[5]) + Chr(Head[6]) + Chr(Head[7]));
    F.Position := 0;
    SetLength(All, F.Size);
    F.ReadBuffer(All[1], F.Size);
    AssertTrue('wide positions', Pos('co64', All) > 0);
    AssertTrue('and no narrow ones', Pos('stco', All) = 0);
    Wide := 0;
    for I := 8 to 15 do Wide := Wide * 256 + Head[I];
    AssertEquals('from its head to the end of the last packet',
      M.PacketOffset(M.PacketCount - 1) + M.PacketSize(M.PacketCount - 1) - 28, Int64(Wide));
  finally
    M.Free;
    F.Free;
  end;
end;

procedure TTestAlacWriter.SilenceIsSmallAndNoiseHardlyGrows;
var
  Sound: TAlacBytes;
begin
  Sound := Make(lsSilence, 100 * PACKET, 2, 16);
  AssertTrue('silence: a hundredth', SizeOfFile(Encode(Sound, 44100, 2, 16, 's.m4a')) < Length(Sound) div 100);
  { noise is stored as it is: only the heads of the packets come on top }
  Sound := Make(lsNoise, 100 * PACKET, 2, 24);
  AssertTrue('noise: hardly more than its samples',
    SizeOfFile(Encode(Sound, 44100, 2, 24, 'n.m4a')) < Length(Sound) + 100 * 12 + 1500);
end;

{ Two channels that jump by exactly 32768 after a stretch without a change:
  the one value behind a run of zeros on which decoders do not agree }
procedure TTestAlacWriter.AJumpThatDecodersReadDifferentlyIsNotCoded;
const
  FRAMES = 3 * PACKET;

  function SizeWith(AHigh: Integer): Int64;
  var
    Sound, Back: TAlacBytes;
    I, V, R, C, B: Integer;
  begin
    Sound := nil;
    SetLength(Sound, FRAMES * 4);
    for I := 0 to FRAMES * 2 - 1 do
    begin
      if (I div 800) mod 2 = 0 then V := -16384 else V := AHigh;
      Sound[2 * I] := V and $FF;
      Sound[2 * I + 1] := (V shr 8) and $FF;
    end;
    Encode(Sound, 44100, 2, 16, 'jump.m4a');
    Back := Decode(FDir + 'jump.m4a', R, C, B);
    AssertEquals(Length(Sound), Length(Back));
    AssertTrue(CompareMem(@Sound[0], @Back[0], Length(Sound)));
    Result := SizeOfFile(FDir + 'jump.m4a');
  end;

begin
  AssertTrue('a jump of 32767 is coded', SizeWith(16383) < FRAMES * 4 div 4);
  AssertTrue('one of 32768 goes in as it is', SizeWith(16384) >= FRAMES * 4);
end;

procedure TTestAlacWriter.MusicBecomesSmaller;
var
  Sound: TAlacBytes;
begin
  Sound := Make(lsMusic, 60000, 2, 16);
  AssertTrue('smaller than the samples', SizeOfFile(Encode(Sound, 44100, 2, 16, 'm.m4a')) < Length(Sound) * 3 div 4);
end;

procedure TTestAlacWriter.WhatAnAlacFileCannotHoldIsRefused;

  procedure Refused(AChannels, ABits: Integer; const AWhat: string);
  var
    M: TMemoryStream;
    W: TAlacWriter;
    Raised: Boolean;
  begin
    M := TMemoryStream.Create;
    try
      Raised := False;
      W := nil;
      try
        W := TAlacWriter.Create(M, 44100, AChannels, ABits);
      except
        on EWriterError do Raised := True;
      end;
      W.Free;
      AssertTrue(AWhat, Raised);
    finally
      M.Free;
    end;
  end;

var
  M: TMemoryStream;
  W: TAlacWriter;
  Raised: Boolean;
begin
  Refused(3, 16, 'three channels');
  Refused(0, 16, 'no channel');
  Refused(2, 8, '8 bit');
  Refused(2, 32, '32 bit');
  M := TMemoryStream.Create;
  W := TAlacWriter.Create(M, 44100, 2, 16);
  try
    Raised := False;
    try
      W.Finish;
    except
      on EWriterError do Raised := True;
    end;
    AssertTrue('no sound', Raised);
  finally
    W.Free;
    M.Free;
  end;
end;

procedure TTestAlacWriter.AFileIsConvertedToAlac;
var
  Sound, Back: TAlacBytes;
  Opt: TConvertOptions;
  Res: TConvertResult;
  R, C, B: Integer;
begin
  Res := Default(TConvertResult);
  Sound := Make(lsMusic, 90000, 2, 24);
  Encode(Sound, 88200, 2, 24, 'source.m4a');
  Opt := DefaultConvertOptions;
  Opt.Target := ctFlac;
  AssertTrue('to FLAC: ' + Res.Message, ConvertFile(FDir + 'source.m4a', FDir + 'copy.flac', Opt, nil, Res));
  Opt.Target := ctAlac;
  AssertTrue('and back: ' + Res.Message, ConvertFile(FDir + 'copy.flac', FDir + 'copy.m4a', Opt, nil, Res));
  AssertEquals('frames', 90000, Res.Frames);
  AssertFalse('nothing is rounded', Res.Dithered);
  Back := Decode(FDir + 'copy.m4a', R, C, B);
  AssertEquals('rate', 88200, R);
  AssertEquals('bits', 24, B);
  AssertTrue('the samples', (Length(Sound) = Length(Back)) and CompareMem(@Sound[0], @Back[0], Length(Sound)));
  AssertFalse('no temporary file is left', FileExists(FDir + 'copy.~.tmp.m4a'));
  { one channel stays one channel }
  Sound := Make(lsMusic, 20000, 1, 16);
  Encode(Sound, 44100, 1, 16, 'mono.m4a');
  AssertTrue('mono: ' + Res.Message, ConvertFile(FDir + 'mono.m4a', FDir + 'mono2.m4a', Opt, nil, Res));
  AssertEquals('mono: channels', 1, Res.OutChannels);
  Back := Decode(FDir + 'mono2.m4a', R, C, B);
  AssertTrue('mono: the samples', (Length(Sound) = Length(Back)) and CompareMem(@Sound[0], @Back[0], Length(Sound)));
  AssertFalse('a wrong ending is refused', ConvertFile(FDir + 'source.m4a', FDir + 'copy.alac', Opt, nil, Res));
  AssertTrue('as a refusal', Res.Status = csRefused);
end;

procedure TTestAlacWriter.ThirtyTwoBitsBecomeTwentyFour;
var
  Opt: TConvertOptions;
  Res: TConvertResult;
begin
  Res := Default(TConvertResult);
  Encode(Make(lsMusic, 20000, 2, 24), 48000, 2, 24, 'source.m4a');
  Opt := DefaultConvertOptions;
  Opt.Bits := 32;
  AssertTrue('32 bit WAV: ' + Res.Message, ConvertFile(FDir + 'source.m4a', FDir + 'wide.wav', Opt, nil, Res));
  Opt.Bits := 0;
  Opt.Target := ctAlac;
  AssertTrue('to ALAC: ' + Res.Message, ConvertFile(FDir + 'wide.wav', FDir + 'narrow.m4a', Opt, nil, Res));
  AssertEquals('24 bits', 24, Res.OutBits);
  AssertTrue('rounded with dither', Res.Dithered);
  Opt.Bits := 32;
  AssertFalse('32 bits asked for', ConvertFile(FDir + 'wide.wav', FDir + 'no.m4a', Opt, nil, Res));
  AssertTrue('is refused', Res.Status = csRefused);
end;

procedure TTestAlacWriter.MoreThanTwoChannelsBecomeStereo;
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I, C, V, P: Integer;
  Opt: TConvertOptions;
  Res: TConvertResult;
  Back: TAlacBytes;
  R, Ch, B: Integer;
begin
  Res := Default(TConvertResult);
  Buf := nil;
  SetLength(Buf, 12000 * 6 * 2);
  P := 0;
  for I := 0 to 11999 do
    for C := 0 to 5 do
    begin
      V := Round(5000 * Sin(2 * Pi * (200 + 90 * C) * I / 48000));
      Buf[P] := V and $FF;
      Buf[P + 1] := (V shr 8) and $FF;
      Inc(P, 2);
    end;
  F := TFileStream.Create(FDir + 'six.wav', fmCreate);
  try
    W := TWavWriter.Create(F, 48000, 6, 16, UsualChannelMask(6), Length(Buf));
    try
      W.Write(@Buf[0], Length(Buf));
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
  Opt := DefaultConvertOptions;
  Opt.Target := ctAlac;
  AssertTrue('converted: ' + Res.Message, ConvertFile(FDir + 'six.wav', FDir + 'two.m4a', Opt, nil, Res));
  AssertTrue('mixed', Res.Mixed);
  Back := Decode(FDir + 'two.m4a', R, Ch, B);
  AssertEquals('the file has two channels', 2, Ch);
  AssertEquals('and every frame', 12000 * 2 * (B div 8), Length(Back));
end;

initialization
  RegisterTest(TTestAlacWriter);
end.
