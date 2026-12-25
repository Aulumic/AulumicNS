unit TestDeemph;

{ ==============================================================================
  Aulumic Converter tests - TestDeemph
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The mark of a recording made with pre-emphasis in a conversion: the
  converter never undoes the pre-emphasis, so a marked file is converted
  unchanged and its mark goes into the new file - also when no tags are
  copied, and a cue track's FLAGS line becomes a tag; a DSD file that becomes
  PCM leaves its mark behind; a marked file is no stream of its own; the check
  of a new file fails one whose mark is not as it should be.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, ACConvert, ACWriters;

type
  TSamples = array of Integer;     // 24 bit, the channels in turn

  TTestConverterDeemphasis = class(TTestCase)
  private
    FDir: string;
    FOpt: TConvertOptions;
    function Music(AFrames: Integer): TSamples;
    procedure WriteWav(const AName: string; const ASamples: TSamples; AFirst, AFrames: Integer);
    procedure Mark(const AName: string);
    function Decode(const AName: string): TBytes;
    function Marked(const AName: string): Boolean;
    function HasLevelTags(const AName: string): Boolean;
    procedure CheckSame(const AMsg: string; const AGot: TBytes; const AWant: TSamples);
    procedure Convert(const AFrom, ATo: string; out ARes: TConvertResult);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AMarkedFileIsConvertedUnchangedWithItsMark;
    procedure AFileWithoutTheMarkIsNotTouched;
    procedure ACueTracksFlagBecomesATag;
    procedure WithoutItsTagsAMarkedFileStillGetsTheMark;
    procedure ADsdFileThatBecomesPcmLeavesItsMark;
    procedure AMarkedFileIsNoStreamOfItsOwn;
    procedure ANewFileMustReadWithTheMarkItShouldHave;
  end;

implementation

uses
  AuAudioTypes, AudioTag, basetag, tag_id3v2, ACTags, ALReaders, ALSourceFactory, ALCueSheet, ALMetadata;

procedure DeleteTree(const ADir: string);
var
  SR: TSearchRec;
begin
  if FindFirst(ADir + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then
      begin
        DeleteTree(ADir + SR.Name + PathDelim);
        RemoveDir(ADir + SR.Name);
      end
      else
        DeleteFile(ADir + SR.Name);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TTestConverterDeemphasis.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-deemph-' +
    IntToStr(GetProcessID) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir + 'whole');
  ForgetCueSheets;
  FOpt := DefaultConvertOptions;
  FOpt.IfExists := ieReplace;
end;

procedure TTestConverterDeemphasis.TearDown;
begin
  DeleteTree(FDir);
  RemoveDir(FDir);
  ForgetCueSheets;
end;

{ treble that the filter lowers, and a tone it leaves }
function TTestConverterDeemphasis.Music(AFrames: Integer): TSamples;
var
  I, C: Integer;
begin
  Result := nil;
  SetLength(Result, AFrames * 2);
  for I := 0 to AFrames - 1 do
    for C := 0 to 1 do
      Result[I * 2 + C] := Round(8388607 * (0.3 * Sin(2 * Pi * 997 * I / 44100 + C) +
        0.3 * Sin(2 * Pi * 12003 * I / 44100 + 2 * C)));
end;

procedure TTestConverterDeemphasis.WriteWav(const AName: string; const ASamples: TSamples; AFirst, AFrames: Integer);
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I, V: Integer;
begin
  Buf := nil;
  SetLength(Buf, AFrames * 6);
  for I := 0 to AFrames * 2 - 1 do
  begin
    V := ASamples[AFirst * 2 + I];
    Buf[I * 3] := V and $FF;
    Buf[I * 3 + 1] := (V shr 8) and $FF;
    Buf[I * 3 + 2] := (V shr 16) and $FF;
  end;
  ForceDirectories(ExtractFilePath(FDir + AName));
  F := TFileStream.Create(FDir + AName, fmCreate);
  try
    W := TWavWriter.Create(F, 44100, 2, 24, 0, Length(Buf));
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

{ the tag of a recording made with pre-emphasis, and a ReplayGain value }
procedure TTestConverterDeemphasis.Mark(const AName: string);
var
  R: TTagReader;
  T: TID3Tags;

  procedure Frame(const AId, AValue: string);
  var
    F: TID3Frame;
  begin
    F := TID3Frame.Create(AId);
    F.Tagger := T;
    F.AsString := AValue;
    T.Add(F);
  end;

begin
  R := GetFileTagsObject(FDir + AName);
  try
    T := R.Tags as TID3Tags;
    T.Version := 3;
    Frame('TIT2', 'A Title');
    Frame('TALB', 'An Album');
    Frame('TXXX', 'PRE_EMPHASIS'#0'1');
    Frame('TXXX', 'REPLAYGAIN_TRACK_GAIN'#0'-3.00 dB');
    AssertTrue('the source of the test is tagged: ' + R.LastUpdateError, R.UpdateFile);
  finally
    R.Free;
  end;
end;

function TTestConverterDeemphasis.Decode(const AName: string): TBytes;
var
  Src: TAudioSource;
  Buf: array[0..65535] of Byte;
  Got, Len, Unit_: Integer;
begin
  Result := nil;
  Src := CreatePcmFileSource(FDir + AName);
  AssertNotNull('a file the decoders know: ' + AName, Src);
  try
    Unit_ := Src.GetChannels * (Src.GetBitsPerSample div 8);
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

function TTestConverterDeemphasis.Marked(const AName: string): Boolean;
begin
  Result := ReadTrackTextTags(FDir + AName).PreEmphasis;
end;

function TTestConverterDeemphasis.HasLevelTags(const AName: string): Boolean;
begin
  Result := Pos('REPLAYGAIN_TRACK_GAIN', UpperCase(ReadTrackMetadata(FDir + AName, False, False, True).AllTags)) > 0;
end;

{ AGot: the 24-bit samples of a decoded file, AWant those of the source }
procedure TTestConverterDeemphasis.CheckSame(const AMsg: string; const AGot: TBytes; const AWant: TSamples);
var
  I: Integer;
begin
  AssertEquals(AMsg + ': the length', Length(AWant) * 3, Length(AGot));
  for I := 0 to High(AWant) do
    if (AGot[I * 3] or (AGot[I * 3 + 1] shl 8) or (ShortInt(AGot[I * 3 + 2]) * 65536)) <> AWant[I] then
      Fail(Format('%s: sample %d changed', [AMsg, I]));
end;

procedure TTestConverterDeemphasis.Convert(const AFrom, ATo: string; out ARes: TConvertResult);
begin
  ARes := Default(TConvertResult);
  AssertTrue(AFrom + ': ' + ARes.Message, ConvertFile(FDir + AFrom, FDir + ATo, FOpt, nil, ARes));
end;

procedure TTestConverterDeemphasis.AMarkedFileIsConvertedUnchangedWithItsMark;
var
  M: TSamples;
  R: TConvertResult;
begin
  M := Music(30000);
  WriteWav('in.wav', M, 0, 30000);
  Mark('in.wav');
  AssertTrue('the source is marked', Marked('in.wav'));
  FOpt.Target := ctFlac;
  Convert('in.wav', 'out.flac', R);
  CheckSame('FLAC', Decode('out.flac'), M);
  AssertTrue('the new file is marked', Marked('out.flac'));
  AssertTrue('and keeps its ReplayGain value', HasLevelTags('out.flac'));
  { an ID3 tag copied frame for frame, and an APE tag }
  FOpt.Target := ctWav;
  Convert('in.wav', 'out.wav', R);
  CheckSame('WAV', Decode('out.wav'), M);
  AssertTrue('a WAV file too', Marked('out.wav'));
  FOpt.Target := ctApe;
  Convert('in.wav', 'out.ape', R);
  AssertTrue('an APE file too', Marked('out.ape'));
end;

procedure TTestConverterDeemphasis.AFileWithoutTheMarkIsNotTouched;
var
  M: TSamples;
  R: TConvertResult;
begin
  M := Music(20000);
  WriteWav('in.wav', M, 0, 20000);
  Convert('in.wav', 'out.wav', R);
  CheckSame('WAV', Decode('out.wav'), M);
  AssertFalse(Marked('out.wav'));
  FOpt.Target := ctFlac;
  Convert('in.wav', 'out.flac', R);
  AssertFalse(Marked('out.flac'));
end;

procedure TTestConverterDeemphasis.ACueTracksFlagBecomesATag;
var
  M: TSamples;
  Cue: string;
  F: TFileStream;
  R: TConvertResult;
begin
  M := Music(132300);
  WriteWav('Album.wav', M, 0, 132300);
  Cue := 'FILE "Album.wav" WAVE'#13#10'  TRACK 01 AUDIO'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    FLAGS PRE'#13#10'    INDEX 01 00:01:00'#13#10;
  F := TFileStream.Create(FDir + 'Album.cue', fmCreate);
  try
    F.WriteBuffer(Cue[1], Length(Cue));
  finally
    F.Free;
  end;
  ForgetCueSheets;
  FOpt.Target := ctFlac;
  R := Default(TConvertResult);
  AssertTrue(R.Message, ConvertFile(CueTrackPath(FDir + 'Album.wav', 2), FDir + 'o2.flac', FOpt, nil, R));
  AssertTrue('the flag of track 2 is a tag of its file', Marked('o2.flac'));
  AssertTrue(R.Message, ConvertFile(CueTrackPath(FDir + 'Album.wav', 1), FDir + 'o1.flac', FOpt, nil, R));
  AssertFalse('track 1 has none', Marked('o1.flac'));
  FOpt.Target := ctWav;
  AssertTrue(R.Message, ConvertFile(CueTrackPath(FDir + 'Album.wav', 2), FDir + 'o2.wav', FOpt, nil, R));
  AssertTrue('a WAV file of track 2 too', Marked('o2.wav'));
end;

{ Copy tags off: a marked file gets a tag with the mark alone (its sound still
  has the pre-emphasis), an unmarked one gets none }
procedure TTestConverterDeemphasis.WithoutItsTagsAMarkedFileStillGetsTheMark;
const
  TARGETS: array[0..3] of TConvertTarget = (ctFlac, ctWav, ctApe, ctAlac);
  EXTS: array[0..3] of string = ('.flac', '.wav', '.ape', '.m4a');
var
  M: TSamples;
  R: TConvertResult;
  I: Integer;
begin
  M := Music(10000);
  WriteWav('marked.wav', M, 0, 10000);
  Mark('marked.wav');
  WriteWav('plain.wav', M, 0, 10000);
  FOpt.CopyTags := False;
  for I := 0 to High(TARGETS) do
  begin
    FOpt.Target := TARGETS[I];
    Convert('marked.wav', 'm' + EXTS[I], R);
    AssertTrue(EXTS[I] + ': marked', Marked('m' + EXTS[I]));
    AssertEquals(EXTS[I] + ': nothing else of the tag', '', ReadTrackTextTags(FDir + 'm' + EXTS[I]).Album);
    AssertFalse(EXTS[I] + ': no ReplayGain value', HasLevelTags('m' + EXTS[I]));
    Convert('plain.wav', 'p' + EXTS[I], R);
    AssertFalse(EXTS[I] + ': the plain one is not', Marked('p' + EXTS[I]));
  end;
end;

{ a DSD file is never de-emphasised by a player: its PCM copy must not carry
  the mark, a DSD copy keeps it }
procedure TTestConverterDeemphasis.ADsdFileThatBecomesPcmLeavesItsMark;
var
  M: TSamples;
  R: TConvertResult;
begin
  M := Music(20000);
  WriteWav('in.wav', M, 0, 20000);
  Mark('in.wav');
  FOpt.Target := ctDsf;
  FOpt.DsdRate := 64;
  Convert('in.wav', 'marked.dsf', R);
  AssertTrue('the DSF file of the test is marked', Marked('marked.dsf'));
  Convert('marked.dsf', 'copy.dsf', R);
  AssertTrue('a DSD copy keeps it', Marked('copy.dsf'));
  FOpt.DsdRate := 0;
  FOpt.Target := ctFlac;
  Convert('marked.dsf', 'pcm.flac', R);
  AssertFalse('its PCM copy is not marked', Marked('pcm.flac'));
  FOpt.Target := ctWav;
  Convert('marked.dsf', 'pcm.wav', R);
  AssertFalse('nor a WAV copy', Marked('pcm.wav'));
  FOpt.CopyTags := False;
  FOpt.Target := ctFlac;
  Convert('marked.dsf', 'bare.flac', R);
  AssertFalse('nor one without tags', Marked('bare.flac'));
end;

procedure TTestConverterDeemphasis.AMarkedFileIsNoStreamOfItsOwn;
var
  M: TSamples;
begin
  M := Music(10000);
  WriteWav('marked.wav', M, 0, 10000);
  Mark('marked.wav');
  AssertEquals('converted on its own', '', StreamKey(FDir + 'marked.wav', FOpt));
  AssertEquals('', OpenedStreamKey(FDir + 'marked.wav', FOpt));
end;

{ the check of a new file: a mark that should be there and is not, or the
  other way round, fails it }
procedure TTestConverterDeemphasis.ANewFileMustReadWithTheMarkItShouldHave;
var
  M: TSamples;
  Tags: TNewTags;
  What: string;
begin
  M := Music(5000);
  WriteWav('plain.wav', M, 0, 5000);
  WriteWav('marked.wav', M, 0, 5000);
  Mark('marked.wav');
  Tags := Default(TNewTags);
  Tags.Present := True;
  AssertTrue('unmarked as expected', TagsAsExpected(FDir + 'plain.wav', Tags, What));
  Tags.Marked := True;
  AssertFalse('a mark that is missing', TagsAsExpected(FDir + 'plain.wav', Tags, What));
  AssertEquals('the pre-emphasis mark', What);
  AssertTrue('marked as expected', TagsAsExpected(FDir + 'marked.wav', Tags, What));
  Tags.Marked := False;
  AssertFalse('a mark that should have gone', TagsAsExpected(FDir + 'marked.wav', Tags, What));
end;

initialization
  RegisterTest(TTestConverterDeemphasis);

end.
