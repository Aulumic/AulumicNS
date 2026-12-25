unit TestRefused;

{ ==============================================================================
  Aulumic Converter tests - TestRefused
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Sources of a kind that is not decoded: an AAC file of the high efficiency
  kind and a Monkey's Audio file made before version 3.99. The conversion
  fails with the message that names the kind, and no new file is left.

  The two sources exist in memory only (the engine's file hooks answer for
  names that begin with mem:\); the targets lie in a scratch folder.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ACConvert;

type
  TTestRefused = class(TTestCase)
  private
    FDir: string;
    FRes: TConvertResult;
    procedure Refused(const ASource: string; ATarget: TConvertTarget; const AMessage: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AHighEfficiencyAacFileIsRefusedByName;
    procedure AnApeFileOfAnOlderVersionIsRefusedByName;
    procedure ADamagedFileIsConvertedAndSaysSo;
    procedure AFileThatIsCutOffSaysSo;
  end;

implementation

uses
  base64, AuAudioTypes, uAppStrings, ACWriters, ACFlacWriter, ACJobs;

{$I ..\..\Tests\ApeFixtures.inc}

const
  MEM = 'mem:\';

type
  TBitsOut = record
    Data: TBytes;
    Acc, N: Integer;
  end;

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

procedure AddMem(const AName: string; const AData: TBytes);
begin
  MemNames.Add(AName);
  SetLength(MemData, MemNames.Count);
  MemData[MemNames.Count - 1] := AData;
end;

// ACount bits of AValue, the highest first; whole bytes go into Data
procedure PutBits(var W: TBitsOut; AValue, ACount: Integer);
var
  I: Integer;
begin
  for I := ACount - 1 downto 0 do
  begin
    W.Acc := (W.Acc shl 1) or ((AValue shr I) and 1);
    Inc(W.N);
    if W.N = 8 then
    begin
      SetLength(W.Data, Length(W.Data) + 1);
      W.Data[High(W.Data)] := Byte(W.Acc);
      W.Acc := 0;
      W.N := 0;
    end;
  end;
end;

// One frame of a raw .aac file: a single channel that holds nothing and a
// filling element that carries the description of the high efficiency kinds
function HighEfficiencyFrame: TBytes;
var
  W: TBitsOut;
  Len: Integer;
begin
  W := Default(TBitsOut);
  PutBits(W, 0, 3);      // a single channel
  PutBits(W, 0, 4);      // its tag
  PutBits(W, 100, 8);    // global gain
  PutBits(W, 0, 1);      // reserved
  PutBits(W, 0, 2);      // one long window
  PutBits(W, 0, 1);      // sine
  PutBits(W, 0, 6);      // no bands
  PutBits(W, 0, 1);      // no prediction
  PutBits(W, 0, 1);      // no pulses
  PutBits(W, 0, 1);      // no tone shaping
  PutBits(W, 0, 1);      // no gain control
  PutBits(W, 6, 3);      // a filling element
  PutBits(W, 2, 4);      //   of two bytes
  PutBits(W, 13, 4);     //   the high efficiency description
  PutBits(W, 0, 12);
  PutBits(W, 7, 3);      // the end of the frame
  PutBits(W, 0, 7);      // to a whole byte
  Len := 7 + Length(W.Data);
  Result := nil;
  SetLength(Result, Len);
  Result[0] := $FF;
  Result[1] := $F1;
  Result[2] := Byte((1 shl 6) or (7 shl 2));     // AAC-LC in the header, 22.05 kHz, one channel
  Result[3] := Byte((1 shl 6) or ((Len shr 11) and 3));
  Result[4] := Byte((Len shr 3) and $FF);
  Result[5] := Byte(((Len and 7) shl 5) or $1F);
  Result[6] := $FC;
  Move(W.Data[0], Result[7], Length(W.Data));
end;

function HighEfficiencyFile: TBytes;
var
  F: TBytes;
  I: Integer;
begin
  F := HighEfficiencyFrame;
  Result := nil;
  SetLength(Result, 40 * Length(F));
  for I := 0 to 39 do Move(F[0], Result[I * Length(F)], Length(F));
end;

// a file of the present kind whose head says version 3.97
function OldApeFile: TBytes;
var
  S: string;
begin
  S := DecodeStringBase64(APE_D16_2000_B64);
  Result := nil;
  SetLength(Result, Length(S));
  Move(S[1], Result[0], Length(S));
  Result[4] := Byte(3970 and $FF);
  Result[5] := Byte(3970 shr 8);
end;

procedure TTestRefused.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir) + 'ACRefused_' + IntToStr(GetProcessID) + '\';
  ForceDirectories(FDir);
  MemNames := TStringList.Create;
  MemNames.CaseSensitive := False;
  MemData := nil;
  AuOpenFileHook := @MemOpen;
  AuFileExistsHook := @MemExists;
end;

procedure TTestRefused.TearDown;
var
  SR: TSearchRec;
begin
  AuOpenFileHook := nil;
  AuFileExistsHook := nil;
  FreeAndNil(MemNames);
  MemData := nil;
  if FindFirst(FDir + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Attr and faDirectory) = 0 then DeleteFile(FDir + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

procedure TTestRefused.Refused(const ASource: string; ATarget: TConvertTarget; const AMessage: string);
var
  SR: TSearchRec;
  Left: Integer;
  Opt: TConvertOptions;
begin
  Opt := DefaultConvertOptions;
  Opt.Target := ATarget;
  AssertFalse('Not converted', ConvertFile(ASource, FDir + 'new' + TargetExtension(ATarget), Opt, nil, FRes));
  AssertTrue('The source is what failed', FRes.Status = csSourceFailed);
  AssertEquals('The message names the kind', AMessage, FRes.Message);
  Left := 0;
  if FindFirst(FDir + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Attr and faDirectory) = 0 then Inc(Left);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  AssertEquals('No file is left', 0, Left);
end;

procedure TTestRefused.AHighEfficiencyAacFileIsRefusedByName;
begin
  AddMem(MEM + 'he.aac', HighEfficiencyFile);
  Refused(MEM + 'he.aac', ctFlac, ERR_DECODE_AAC_HE);
  Refused(MEM + 'he.aac', ctWav, ERR_DECODE_AAC_HE);
end;

procedure TTestRefused.AnApeFileOfAnOlderVersionIsRefusedByName;
begin
  AddMem(MEM + 'old.ape', OldApeFile);
  Refused(MEM + 'old.ape', ctFlac, ERR_DECODE_APE_OLD);
  Refused(MEM + 'old.ape', ctDsf, ERR_DECODE_APE_OLD);
end;

{ Four seconds of noise and sine as a FLAC or WAV file, in memory }
function SoundFile(AFlac: Boolean): TBytes;
const
  FRAMES = 4 * 44100;
var
  M: TMemoryStream;
  W: TPcmWriter;
  Buf: array of SmallInt;
  I: Integer;
  Seed: Int64;
begin
  Buf := nil;
  SetLength(Buf, FRAMES * 2);
  Seed := 4711;
  for I := 0 to High(Buf) do
  begin
    Seed := (Seed * 48271) mod 2147483647;
    Buf[I] := Round(8000 * Sin(I * 0.03)) + Integer(Seed mod 2000) - 1000;
  end;
  M := TMemoryStream.Create;
  try
    if AFlac then W := TFlacWriter.Create(M, 44100, 2, 16, 5, FRAMES)
    else W := TWavWriter.Create(M, 44100, 2, 16, 3, FRAMES * 4);
    try
      W.Write(@Buf[0], FRAMES * 4);
      W.Finish;
    finally
      W.Free;
    end;
    Result := nil;
    SetLength(Result, M.Size);
    Move(M.Memory^, Result[0], M.Size);
  finally
    M.Free;
  end;
end;

{ What the file holds behind the damage is still wanted: it is converted, and
  nobody is told that all is well }
procedure TTestRefused.ADamagedFileIsConvertedAndSaysSo;
var
  D: TBytes;
  I: Integer;
  Opt: TConvertOptions;
  S: TJobSettings;
  Job: TConvertJob;
  F: TJobFile;
  Lines: TStringList;
begin
  AddMem(MEM + 'good.flac', SoundFile(True));
  D := SoundFile(True);
  for I := Length(D) div 2 to Length(D) div 2 + 20 do D[I] := D[I] xor $5A;
  AddMem(MEM + 'bad.flac', D);
  Opt := DefaultConvertOptions;
  Opt.Target := ctWav;
  AssertTrue(FRes.Message, ConvertFile(MEM + 'good.flac', FDir + 'good.wav', Opt, nil, FRes));
  AssertFalse('a whole file', SourceNotWhole(FRes));
  AssertTrue(FRes.Message, ConvertFile(MEM + 'bad.flac', FDir + 'bad.wav', Opt, nil, FRes));
  AssertEquals('damaged parts', 1, FRes.DamagedParts);
  AssertEquals('its length is kept', 4 * 44100, FRes.Frames);
  { resampled, it goes through a stream }
  Opt.SampleRate := 48000;
  AssertTrue(FRes.Message, ConvertFile(MEM + 'bad.flac', FDir + 'bad48.wav', Opt, nil, FRes));
  AssertEquals('damaged parts', 1, FRes.DamagedParts);
  F := Default(TJobFile);
  F.State := jsDone;
  F.Res := FRes;
  AssertEquals('the original is damaged: a part of it is silence in the new file', JobFileNote(F));
  { a job says it at its end, and first in its report }
  S := DefaultJobSettings;
  S.Place := opFolder;
  S.Folder := FDir;
  S.Options.Target := ctAiff;
  Job := TConvertJob.Create([MEM + 'good.flac', MEM + 'bad.flac'], S);
  Lines := TStringList.Create;
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals(2, Job.Counts.Done);
    AssertTrue(Job.Summary, Pos(', 1 made from a damaged original.', Job.Summary) > 0);
    Job.Report(Lines);
    AssertEquals('CONVERTED, BUT THE ORIGINAL IS DAMAGED (1)', Lines[0]);
    AssertEquals(MEM + 'bad.flac', Lines[1]);
  finally
    Lines.Free;
    Job.Free;
  end;
end;

procedure TTestRefused.AFileThatIsCutOffSaysSo;
var
  D: TBytes;
  Opt: TConvertOptions;
  F: TJobFile;
  I: Integer;
begin
  Opt := DefaultConvertOptions;
  Opt.Target := ctAiff;
  { a download that broke off: a quarter is missing }
  for I := 0 to 1 do
  begin
    D := SoundFile(I = 0);
    SetLength(D, Length(D) div 4 * 3);
    if I = 0 then AddMem(MEM + 'cut.flac', D) else AddMem(MEM + 'cut.wav', D);
  end;
  AssertTrue(FRes.Message, ConvertFile(MEM + 'cut.flac', FDir + 'a.aiff', Opt, nil, FRes));
  AssertEquals('FLAC', 1.0, FRes.MissingSeconds, 0.2);
  AssertTrue(FRes.Message, ConvertFile(MEM + 'cut.wav', FDir + 'b.aiff', Opt, nil, FRes));
  AssertEquals('WAV', 1.0, FRes.MissingSeconds, 0.01);
  AddMem(MEM + 'whole.wav', SoundFile(False));
  AssertTrue(FRes.Message, ConvertFile(MEM + 'whole.wav', FDir + 'c.aiff', Opt, nil, FRes));
  AssertFalse('a whole file', SourceNotWhole(FRes));
  F := Default(TJobFile);
  F.State := jsDone;
  F.Res.MissingSeconds := 1.0;
  AssertEquals('the original is cut off: about 1 second of it is missing', JobFileNote(F));
  F.Res.MissingSeconds := 12.4;
  AssertEquals('the original is cut off: about 12 seconds of it is missing', JobFileNote(F));
  F.Res.MissingSeconds := 125;
  AssertEquals('the original is cut off: about 2:05 of it is missing', JobFileNote(F));
end;

initialization
  RegisterTest(TTestRefused);

end.