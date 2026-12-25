unit TestKeep;

{ ==============================================================================
  Aulumic Converter tests - TestKeep
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Files that have the wanted format already (they stay, or are copied byte for
  byte), covers and booklets that go along with an album, and the estimate of
  the room the new files need.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ACConvert, ACJobs, ACExtras, ACRoom, ACSourceInfo, ACWriters;

type

  { TTestKeep }

  TTestKeep = class(TTestCase)
  private
    FDir: string;
    FSet: TJobSettings;
    FAsked: Integer;
    procedure Sound(const AName: string; ATarget: TConvertTarget = ctWav; ASeconds: Integer = 1; ARate: Integer = 44100;
      ABits: Integer = 16; ANoise: Boolean = False);
    procedure Put(const AName, AText: string);
    function Get(const AName: string): string;
    function Make(const ANames: array of string): TConvertJob;
    { every file below a folder, by name }
    function Below(const AFolder: string): string;
    { the plan for these files of the list, as if each had a new file in ANew }
    function Plan(const ANames: array of string; const ANew: string; const ARoot: string = ''): string;
    function StopAtOnce: Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AFileOfTheFormatStays;
    procedure InAnotherFolderItIsCopied;
    procedure ItIsConvertedAgainWhenThatIsAsked;
    procedure OnlyTheSameRateAndDepthCount;
    procedure ACopyIsRefusedForTheSameReasons;
    procedure ACopyCanBeStopped;
    procedure CoversAndBookletsGoAlong;
    procedure TheCoversWaitForTheLastFile;
    procedure OnlyAWholeAlbumTakesThemAlong;
    procedure ACoverThatIsThereStays;
    procedure DiscFoldersTakeThoseAroundThem;
    procedure AFolderFullOfPicturesIsNoAlbum;
    procedure ACancelledJobCopiesNoCovers;
    procedure TheRoomIsThatOfTheNewFiles;
    procedure ADriveIsAskedForItsRoom;
    procedure AFileThatWasNotOpenedYetCountsToo;
    procedure FilesAreLookedForWithATimeLimit;
    procedure AFolderWithALongNameIsMade;
    procedure AFileThatWasChangedGetsANewName;
    procedure OnlyTheAlbumsOfThisJobGetTheirCovers;
    procedure TheCoversAloneAreAJobToo;
    procedure FoldersOfThePersonAreNoAlbum;
    procedure ThousandsOfSourcesAreNamedAtOnce;
    procedure AFullPathAsksNoDrive;
  end;

implementation

uses
  Windows, FileUtil, base64, AuAudioTypes, uAudioUtils, ALCueSheet, ACTags;

{$I ..\..\Tests\AacFixtures.inc}

const
  { a file that is written byte for byte or not at all }
  PICTURE = #$FF#$D8'not a real picture'#$FF#$D9;

procedure DeleteTree(const ADir: string);
begin
  if DirectoryExists(ADir) then DeleteDirectory(ADir, False);
end;

function Quiet(const APath: string): string;
begin
  Result := StringReplace(APath, '\', '/', [rfReplaceAll]);
end;

procedure TTestKeep.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-keep-' +
    IntToStr(GetProcessID) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir);
  ForgetCueSheets;
  FSet := DefaultJobSettings;
  FSet.Options.Target := ctFlac;
  FSet.KeepSame := True;
  FSet.CopyExtras := True;
  FSet.Place := opFolder;
  FSet.Folder := FDir + 'out';
  FSet.Threads := 4;
  FAsked := 0;
end;

procedure TTestKeep.TearDown;
begin
  DeleteTree(FDir);
  ForgetCueSheets;
end;

{ a tone of so many seconds in this format }
procedure TTestKeep.Sound(const AName: string; ATarget: TConvertTarget; ASeconds, ARate, ABits: Integer; ANoise: Boolean);
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I, C, V, At_, B: Integer;
  Name: string;
  Opt: TConvertOptions;
  Res: TConvertResult;
begin
  Name := AName;
  if ATarget <> ctWav then Name := 'made.wav';
  B := ABits div 8;
  Buf := nil;
  SetLength(Buf, ASeconds * ARate * 2 * B);
  RandSeed := 7;
  At_ := 0;
  for I := 0 to ASeconds * ARate - 1 do
    for C := 0 to 1 do
    begin
      V := Round(12000 * Sin(2 * Pi * 440 * I / ARate + C));
      if ANoise then V := Random(24000) - 12000;
      if B = 3 then
      begin
        V := V * 256 + Random(256);
        Buf[At_] := V and $FF;
        Buf[At_ + 1] := (V shr 8) and $FF;
        Buf[At_ + 2] := (V shr 16) and $FF;
      end
      else
      begin
        Buf[At_] := V and $FF;
        Buf[At_ + 1] := (V shr 8) and $FF;
      end;
      Inc(At_, B);
    end;
  ForceDirectories(ExtractFilePath(FDir + Name));
  F := TFileStream.Create(FDir + Name, fmCreate);
  try
    W := TWavWriter.Create(F, ARate, 2, ABits, 0, Length(Buf));
    try
      W.Write(@Buf[0], Length(Buf));
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
  if ATarget = ctWav then Exit;
  Opt := DefaultConvertOptions;
  Opt.Target := ATarget;
  AssertTrue('a file to begin with', ConvertFile(FDir + Name, FDir + AName, Opt, nil, Res));
  SysUtils.DeleteFile(FDir + Name);
end;

procedure TTestKeep.Put(const AName, AText: string);
var
  F: TFileStream;
begin
  ForceDirectories(ExtractFilePath(FDir + AName));
  F := TFileStream.Create(FDir + AName, fmCreate);
  try
    F.WriteBuffer(AText[1], Length(AText));
  finally
    F.Free;
  end;
end;

function TTestKeep.Get(const AName: string): string;
var
  F: TFileStream;
begin
  Result := '';
  F := TFileStream.Create(FDir + AName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

function TTestKeep.Make(const ANames: array of string): TConvertJob;
var
  Items: TJobItems;
  Paths: array of string;
  I: Integer;
begin
  Paths := nil;
  Items := nil;
  SetLength(Paths, Length(ANames));
  SetLength(Items, Length(ANames));
  for I := 0 to High(ANames) do Paths[I] := FDir + ANames[I];
  for I := 0 to High(ANames) do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := Paths[I];
    Items[I].Root := RootOf(Paths);
  end;
  Result := TConvertJob.CreateItems(Items, FSet);
  Result.Start;
  Result.WaitFor;
end;

function TTestKeep.Below(const AFolder: string): string;
var
  L: TStringList;

  procedure Look(const ADir, AShown: string);
  var
    SR: TSearchRec;
  begin
    if SysUtils.FindFirst(ADir + '*', faAnyFile, SR) = 0 then
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if SR.Attr and faDirectory <> 0 then Look(ADir + SR.Name + '\', AShown + SR.Name + '/')
        else L.Add(AShown + SR.Name);
      until SysUtils.FindNext(SR) <> 0;
    SysUtils.FindClose(SR);
  end;

begin
  L := TStringList.Create;
  try
    Look(FDir + AFolder + '\', '');
    L.Sort;
    L.LineBreak := ' ';
    Result := Trim(L.Text);
  finally
    L.Free;
  end;
end;

function TTestKeep.Plan(const ANames: array of string; const ANew: string; const ARoot: string): string;
var
  Made: array of TMadeFile;
  E: TExtraFiles;
  L: TStringList;
  I: Integer;
begin
  Made := nil;
  SetLength(Made, Length(ANames));
  for I := 0 to High(ANames) do
  begin
    Made[I].Source := FDir + ANames[I];
    Made[I].Target := FDir + ANew + '\' + ExtractFileName(ANames[I]);
    if ARoot <> '' then Made[I].Target := FDir + ARoot + '\' + ANames[I];
  end;
  if ARoot <> '' then E := PlanExtras(Made, FDir + ARoot) else E := PlanExtras(Made, '');
  L := TStringList.Create;
  try
    for I := 0 to High(E) do
      if E[I].Target = '' then L.Add('none of ' + Quiet(Copy(E[I].Source, Length(FDir) + 1, MaxInt)))
      else L.Add(Quiet(Copy(E[I].Source, Length(FDir) + 1, MaxInt)) + '>' + Quiet(Copy(E[I].Target, Length(FDir) + 1, MaxInt)));
    L.Sort;
    L.LineBreak := ' ';
    Result := Trim(L.Text);
  finally
    L.Free;
  end;
end;

function TTestKeep.StopAtOnce: Boolean;
begin
  Inc(FAsked);
  Result := True;
end;

procedure TTestKeep.AFileOfTheFormatStays;
var
  Job: TConvertJob;
  Before: string;
  L: TStringList;
begin
  Sound('A\01.flac', ctFlac);
  Sound('A\02.wav');
  Put('A\cover.jpg', PICTURE);
  Before := Get('A\01.flac');
  FSet.Place := opBeside;
  L := TStringList.Create;
  Job := Make(['A\01.flac', 'A\02.wav']);
  try
    AssertEquals('kept', Ord(jsSame), Ord(Job.FileAt(0).State));
    AssertEquals('no new file is named', '', Job.FileAt(0).Target);
    AssertEquals('converted', Ord(jsDone), Ord(Job.FileAt(1).State));
    AssertEquals('one new file, no cover twice', '01.flac 02.flac 02.wav cover.jpg', Below('A'));
    AssertEquals('not touched', Before, Get('A\01.flac'));
    AssertTrue(Job.Summary, Pos('1 file converted and checked in ', Job.Summary) = 1);
    AssertTrue(Job.Summary, Pos(', 1 kept as it is.', Job.Summary) > 0);
    Job.Report(L);
    AssertTrue('the report names it', L.IndexOf('KEPT AS THEY ARE: THEY HAVE THE WANTED FORMAT (1)') > 0);
  finally
    Job.Free;
    L.Free;
  end;
  Job := Make(['A\01.flac', 'A\02.flac']);
  try
    AssertEquals('Nothing to convert: all 2 files have the wanted format already.', Job.Summary);
    AssertEquals('all of the job', 1.0, Job.Progress);
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.InAnotherFolderItIsCopied;
var
  Job: TConvertJob;
  Old: TDateTime;
  H: THandle;
begin
  Sound('A\01.flac', ctFlac);
  Sound('A\02.wav');
  Old := EncodeDate(2019, 5, 4) + EncodeTime(12, 30, 20, 0);
  H := FileOpen(FDir + 'A\01.flac', fmOpenReadWrite);
  FileSetDate(H, DateTimeToFileDate(Old));
  FileClose(H);
  Job := Make(['A\01.flac', 'A\02.wav']);
  try
    AssertEquals('done', 2, Job.Counts.Done);
    AssertEquals('one of them copied', 1, Job.Counts.Copied);
    AssertTrue(Job.FileAt(0).Res.Unchanged);
    AssertFalse(Job.FileAt(1).Res.Unchanged);
    AssertEquals('A/01.flac A/02.flac', Below('out'));
    AssertEquals('byte for byte', Get('A\01.flac'), Get('out\A\01.flac'));
    AssertEquals('with its date', DateTimeToFileDate(Old), FileAge(FDir + 'out\A\01.flac'));
    AssertTrue(Job.Summary, Pos(', 1 copied unchanged.', Job.Summary) > 0);
  finally
    Job.Free;
  end;
  { one that is there already }
  Put('out\A\01.flac', 'mine');
  Job := Make(['A\01.flac']);
  try
    AssertEquals('skipped', Ord(jsLeft), Ord(Job.FileAt(0).State));
    AssertEquals('mine', Get('out\A\01.flac'));
  finally
    Job.Free;
  end;
  FSet.Options.IfExists := ieReplace;
  Job := Make(['A\01.flac']);
  try
    AssertEquals('replaced', Get('A\01.flac'), Get('out\A\01.flac'));
    AssertTrue(Job.Summary, Pos('1 file copied unchanged and checked in ', Job.Summary) = 1);
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.ItIsConvertedAgainWhenThatIsAsked;
var
  Job: TConvertJob;
begin
  Sound('A\01.flac', ctFlac);
  FSet.KeepSame := False;
  FSet.Options.FlacLevel := 0;
  Job := Make(['A\01.flac']);
  try
    AssertEquals(Ord(jsDone), Ord(Job.FileAt(0).State));
    AssertFalse('made anew', Job.FileAt(0).Res.Unchanged);
    AssertTrue('at another level', Get('A\01.flac') <> Get('out\A\01.flac'));
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.OnlyTheSameRateAndDepthCount;
var
  Opt: TConvertOptions;
  Aac: RawByteString;

  function Has(const AName: string): Boolean;
  begin
    Result := HasTheFormat(FDir + AName, ReadStreamFacts(FDir + AName), Opt);
  end;

begin
  Sound('cd.flac', ctFlac);
  Sound('hires.flac', ctFlac, 1, 96000, 24);
  Sound('hires.wav', ctWav, 1, 96000, 24);
  Sound('cd.aiff', ctAiff);
  Sound('cd.ape', ctApe);
  Sound('cd.m4a', ctAlac);
  Aac := DecodeStringBase64(AAC_FIXA_B64);
  Put('aac.m4a', Aac);
  Sound('one.dsf', ctDsf);
  Opt := DefaultConvertOptions;
  Opt.Target := ctFlac;
  AssertTrue('a FLAC file is one', Has('cd.flac') and Has('hires.flac'));
  AssertFalse('a WAV file is none', Has('hires.wav'));
  Opt.Bits := 16;
  AssertTrue('16 bit is 16 bit', Has('cd.flac'));
  AssertFalse('24 bit is not', Has('hires.flac'));
  Opt.Bits := 24;
  AssertFalse('16 bit is not 24', Has('cd.flac'));
  Opt.Bits := 0;
  Opt.SampleRate := 48000;
  AssertFalse('another rate', Has('cd.flac'));
  Opt.RateAtMost := True;
  AssertTrue('under the limit', Has('cd.flac'));
  AssertFalse('over it', Has('hires.flac'));
  Opt := DefaultConvertOptions;
  Opt.Target := ctWav;
  AssertTrue(Has('hires.wav'));
  AssertFalse(Has('cd.aiff'));
  Opt.Target := ctAiff;
  AssertTrue(Has('cd.aiff'));
  Opt.Target := ctApe;
  AssertTrue(Has('cd.ape'));
  Opt.Target := ctAlac;
  AssertTrue('Apple Lossless', Has('cd.m4a'));
  AssertTrue('the other file is AAC', ReadStreamFacts(FDir + 'aac.m4a').Lossy);
  AssertFalse('AAC has the ending, not the format', Has('aac.m4a'));
  Opt.Target := ctDsf;
  AssertTrue('the bits of a DSD file', Has('one.dsf'));
  Opt.DsdRate := 128;
  AssertFalse('at another DSD rate', Has('one.dsf'));
  { a track of a cue sheet is a part of a file }
  Opt := DefaultConvertOptions;
  Opt.Target := ctFlac;
  AssertFalse('a cue track', HasTheFormat(CueTrackPath(FDir + 'cd.flac', 1), ReadStreamFacts(FDir + 'cd.flac'), Opt));
  AssertFalse('a file that is not there', Has('gone.flac'));
end;

procedure TTestKeep.ACopyIsRefusedForTheSameReasons;
var
  Res: TConvertResult;
  H: THandle;
begin
  Put('a.pdf', PICTURE);
  Put('b.pdf', 'mine');
  AssertFalse('nothing to copy', CopyUnchanged(FDir + 'gone.pdf', FDir + 'x\c.pdf', ieLeave, nil, Res));
  AssertEquals('The file isn''t there any more.', Res.Message);
  AssertFalse('there is no folder for nothing', DirectoryExists(FDir + 'x'));
  AssertFalse('onto itself', CopyUnchanged(FDir + 'a.pdf', FDir + 'a.pdf', ieReplace, nil, Res));
  AssertEquals(Ord(csRefused), Ord(Res.Status));
  AssertFalse('one is there', CopyUnchanged(FDir + 'a.pdf', FDir + 'b.pdf', ieLeave, nil, Res));
  AssertEquals(Ord(csTargetExists), Ord(Res.Status));
  AssertEquals('mine', Get('b.pdf'));
  AssertTrue('both kept', CopyUnchanged(FDir + 'a.pdf', FDir + 'b.pdf', ieNumber, nil, Res));
  AssertEquals(FDir + 'b (2).pdf', Res.TargetFile);
  { an original of the list is never replaced }
  ProtectSources([FDir + 'b.pdf']);
  try
    AssertTrue(CopyUnchanged(FDir + 'a.pdf', FDir + 'b.pdf', ieReplace, nil, Res));
    AssertEquals(FDir + 'b (3).pdf', Res.TargetFile);
    AssertEquals('mine', Get('b.pdf'));
  finally
    UnprotectSources([FDir + 'b.pdf']);
  end;
  { one that another program has open }
  H := FileOpen(FDir + 'b.pdf', fmOpenRead or fmShareDenyWrite);
  try
    AssertFalse('in use', CopyUnchanged(FDir + 'a.pdf', FDir + 'b.pdf', ieReplace, nil, Res));
    AssertEquals(Ord(csTargetInUse), Ord(Res.Status));
  finally
    FileClose(H);
  end;
  AssertEquals('no half file is left', 'a.pdf b (2).pdf b (3).pdf b.pdf', Below('.'));
end;

type
  TStopper = class
    Left: Integer;
    Stage: TConvertStage;
    function Tell(AStage: TConvertStage; AFraction: Double): Boolean;
  end;

function TStopper.Tell(AStage: TConvertStage; AFraction: Double): Boolean;
begin
  if AStage = Stage then Dec(Left);
  Result := Left > 0;
end;

procedure TTestKeep.ACopyCanBeStopped;
var
  Res: TConvertResult;
  Stop: TStopper;
  St: TConvertStage;
begin
  Put('a.pdf', StringOfChar('x', 5 * 1024 * 1024));
  Stop := TStopper.Create;
  try
    for St in [cgConvert, cgCheck] do
    begin
      Stop.Stage := St;
      Stop.Left := 3;
      AssertFalse(CopyUnchanged(FDir + 'a.pdf', FDir + 'x\a.pdf', ieLeave, @Stop.Tell, Res));
      AssertEquals(Ord(csCancelled), Ord(Res.Status));
      AssertEquals('nothing is left', '', Below('x'));
    end;
  finally
    Stop.Free;
  end;
end;

procedure TTestKeep.CoversAndBookletsGoAlong;
var
  Job: TConvertJob;
  Copied, Bad: Integer;
  L: TStringList;
begin
  Sound('A\01.wav');
  Sound('A\02.wav');
  Put('A\Cover.JPG', PICTURE);
  Put('A\booklet.pdf', 'pages');
  Put('A\notes.txt', 'text');
  Put('A\AlbumArtSmall.jpg', PICTURE);
  FileSetAttr(FDir + 'A\AlbumArtSmall.jpg', faHidden);
  Put('A\Scans\1.png', PICTURE);
  Put('A\Scans\Back\2.png', PICTURE);
  { a folder with music in it is an album of its own }
  Sound('A\Live\x.wav');
  Put('A\Live\live.jpg', PICTURE);
  Job := Make(['A\01.wav', 'A\02.wav']);
  L := TStringList.Create;
  try
    AssertEquals('A/01.flac A/02.flac A/booklet.pdf A/Cover.JPG A/Scans/1.png A/Scans/Back/2.png', Below('out'));
    AssertEquals(PICTURE, Get('out\A\Cover.JPG'));
    Job.ExtraCounts(Copied, Bad);
    AssertEquals(4, Copied);
    AssertEquals(0, Bad);
    AssertTrue(Job.Summary, Pos(' 4 covers and booklets copied.', Job.Summary) > 0);
    Job.Report(L);
    AssertTrue('the report names them', L.IndexOf('COVERS AND BOOKLETS (4)') > 0);
    AssertTrue(L.IndexOf(FDir + 'out\A\booklet.pdf') > 0);
  finally
    L.Free;
    Job.Free;
  end;
  { a new folder in the album: what it holds is not copied into itself }
  FSet.Place := opSubFolder;
  FSet.SubFolder := 'New';
  Job := Make(['A\01.wav', 'A\02.wav']);
  try
    AssertEquals('01.flac 02.flac booklet.pdf Cover.JPG Scans/1.png Scans/Back/2.png', Below('A\New'));
  finally
    Job.Free;
  end;
  Job := Make(['A\01.wav', 'A\02.wav']);
  try
    AssertEquals('nor at a second time', '01.flac 02.flac booklet.pdf Cover.JPG Scans/1.png Scans/Back/2.png', Below('A\New'));
  finally
    Job.Free;
  end;
  { switched off }
  FSet.CopyExtras := False;
  FSet.SubFolder := 'Other';
  Job := Make(['A\01.wav', 'A\02.wav']);
  try
    AssertEquals('01.flac 02.flac', Below('A\Other'));
  finally
    Job.Free;
  end;
end;

{ a short file and a long one on two threads: whoever is ready first must not
  go for the covers while the other album is still being made }
procedure TTestKeep.TheCoversWaitForTheLastFile;
var
  Job: TConvertJob;
begin
  Sound('A\01.wav');
  Sound('B\01.wav', ctWav, 20);
  Put('A\a.jpg', PICTURE);
  Put('B\b.jpg', PICTURE);
  FSet.Threads := 2;
  Job := Make(['A\01.wav', 'B\01.wav']);
  try
    AssertEquals('A/01.flac A/a.jpg B/01.flac B/b.jpg', Below('out'));
    AssertFalse(Job.CopyingExtras);
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.OnlyAWholeAlbumTakesThemAlong;
begin
  Put('A\01.wav', 'x');
  Put('A\02.wav', 'x');
  Put('A\03.~.tmp.wav', 'x');
  Put('A\cover.jpg', PICTURE);
  AssertEquals('one song alone', '', Plan(['A\01.wav'], 'out'));
  AssertEquals('all of them', 'A/cover.jpg>out/cover.jpg', Plan(['A\01.wav', 'A\02.wav'], 'out'));
  AssertEquals('the folder itself', '', Plan(['A\01.wav', 'A\02.wav'], 'A'));
  AssertEquals('capitals', 'a/cover.jpg>out/cover.jpg', Plan(['a\01.WAV', 'A\02.wav'], 'out'));
  { a folder with music somewhere in it gives nothing, whatever comes first }
  Put('A\More\1.png', PICTURE);
  Put('A\More\Aaa\2.png', PICTURE);
  Put('A\More\Deep\x.wav', 'x');
  AssertEquals('A/cover.jpg>out/cover.jpg', Plan(['A\01.wav', 'A\02.wav'], 'out'));
  { an album in one file with its cue sheet }
  Put('B\all.flac', 'x');
  Put('B\cover.jpg', PICTURE);
  AssertEquals('tracks of a cue sheet', 'B/cover.jpg>out/cover.jpg',
    Plan([CueTrackPath('B\all.flac', 1), CueTrackPath('B\all.flac', 2)], 'out'));
end;

procedure TTestKeep.ACoverThatIsThereStays;
var
  Job: TConvertJob;
  Copied, Bad: Integer;
begin
  Sound('A\01.wav');
  Put('A\cover.jpg', PICTURE);
  Put('out\A\cover.jpg', 'mine');
  FSet.Options.IfExists := ieReplace;
  Job := Make(['A\01.wav']);
  try
    AssertEquals('mine', Get('out\A\cover.jpg'));
    Job.ExtraCounts(Copied, Bad);
    AssertEquals('nothing copied, nothing wrong', 0, Copied + Bad);
    AssertEquals('A/01.flac A/cover.jpg', Below('out'));
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.DiscFoldersTakeThoseAroundThem;
begin
  Put('Box\CD1\01.wav', 'x');
  Put('Box\CD2\01.wav', 'x');
  Put('Box\CD1\disc.jpg', PICTURE);
  Put('Box\cover.jpg', PICTURE);
  Put('Box\Scans\1.png', PICTURE);
  AssertEquals('every disc', 'Box/CD1/disc.jpg>out/Box/CD1/disc.jpg Box/cover.jpg>out/Box/cover.jpg ' +
    'Box/Scans/1.png>out/Box/Scans/1.png', Plan(['Box\CD1\01.wav', 'Box\CD2\01.wav'], '', 'out'));
  AssertEquals('one disc of two', 'Box/CD1/disc.jpg>out/Box/CD1/disc.jpg', Plan(['Box\CD1\01.wav'], '', 'out'));
  { folders that are no discs }
  Put('Artist\One\01.wav', 'x');
  Put('Artist\Two\01.wav', 'x');
  Put('Artist\photo.jpg', PICTURE);
  AssertEquals('', Plan(['Artist\One\01.wav', 'Artist\Two\01.wav'], '', 'out'));
  { a disc whose folder is the new folder itself has nothing around it there }
  AssertEquals('Box/CD1/disc.jpg>out/disc.jpg', Plan(['Box\CD1\01.wav', 'Box\CD2\01.wav'], 'out'));
end;

procedure TTestKeep.AFolderFullOfPicturesIsNoAlbum;
var
  I: Integer;
  Made: array[0..0] of TMadeFile;
begin
  Put('A\01.wav', 'x');
  for I := 1 to EXTRAS_MAX do Put(Format('A\%d.jpg', [I]), PICTURE);
  AssertEquals('as many as that', EXTRAS_MAX, Length(Plan(['A\01.wav'], 'out').Split([' '])));
  Put('A\more.jpg', PICTURE);
  AssertEquals('none of A/', Plan(['A\01.wav'], 'out'));
  AssertTrue('the top of a drive', IsNoAlbum('C:\') and IsNoAlbum('C:'));
  AssertTrue('the folder of a person', IsNoAlbum(SysUtils.GetEnvironmentVariable('USERPROFILE') + '\'));
  AssertFalse(IsNoAlbum(FDir));
  { asked to stop, no folder is listed }
  Made[0].Source := FDir + 'A\01.wav';
  Made[0].Target := FDir + 'out\01.wav';
  AssertEquals(0, Length(PlanExtras(Made, '', @StopAtOnce)));
  AssertTrue(FAsked > 0);
end;

procedure TTestKeep.ACancelledJobCopiesNoCovers;
var
  Items: TJobItems;
  Job: TConvertJob;
begin
  Sound('A\01.wav', ctWav, 20);
  Put('A\cover.jpg', PICTURE);
  Items := nil;
  SetLength(Items, 1);
  Items[0] := Default(TJobItem);
  Items[0].Source := FDir + 'A\01.wav';
  Items[0].Root := FDir;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    Job.Start;
    Job.Cancel;
    Job.WaitFor;
    AssertEquals('nothing at all', '', Below('out'));
  finally
    Job.Free;
  end;
end;

procedure TTestKeep.TheRoomIsThatOfTheNewFiles;
var
  Store: TSourceInfoStore;

  procedure Look(const ASource: string; ATarget: TConvertTarget; AMost: Double; ARate: Integer = 0; ABits: Integer = 0);
  var
    Opt: TConvertOptions;
    Res: TConvertResult;
    Info: TSourceInfo;
    Until_: QWord;
    Guess, Real_: Int64;
    What: string;
  begin
    Store.Want(FDir + ASource);
    Until_ := GetTickCount64 + 5000;
    while (not Store.Get(FDir + ASource, Info)) and (GetTickCount64 < Until_) do Sleep(5);
    Opt := DefaultConvertOptions;
    Opt.Target := ATarget;
    Opt.SampleRate := ARate;
    Opt.Bits := ABits;
    AssertTrue(ConvertFile(FDir + ASource, FDir + 'new' + TargetExtension(ATarget), Opt, nil, Res));
    Guess := NewFileBytes(ReadStreamFacts(FDir + ASource), Info, Opt, True, False);
    Real_ := FileSize(FDir + 'new' + TargetExtension(ATarget));
    What := Format('%s -> %s %d/%d: %d for %d', [ASource, TargetExtension(ATarget), ABits, ARate, Guess, Real_]);
    AssertTrue(What, (Guess < Real_ * AMost) and (Guess > Real_ / AMost));
    SysUtils.DeleteFile(FDir + 'new' + TargetExtension(ATarget));
    AssertEquals(What + ': the same before the file was opened', Guess,
      NewFileBytes(FactsOfInfo(Info), Info, Opt, True, False));
    AssertEquals('one that goes along as it is', FileSize(FDir + ASource),
      NewFileBytes(ReadStreamFacts(FDir + ASource), Info, Opt, True, True));
  end;

begin
  Sound('cd.wav', ctWav, 4);
  Sound('hires.wav', ctWav, 3, 96000, 24);
  Sound('noise.flac', ctFlac, 4, 44100, 16, True);
  Sound('noise.wav', ctWav, 4, 44100, 16, True);
  Sound('one.dsf', ctDsf, 4);
  Store := TSourceInfoStore.Create;
  try
    { what does not compress is known }
    Look('cd.wav', ctWav, 1.01);
    Look('cd.wav', ctAiff, 1.01, 96000, 24);
    Look('hires.wav', ctWav, 1.01, 48000, 16);
    Look('cd.wav', ctDsf, 1.05);
    Look('one.dsf', ctDsf, 1.05);
    Look('one.dsf', ctWav, 1.05);
    { music that was compressed before goes by what that gave }
    Look('noise.flac', ctFlac, 1.05);
    Look('noise.flac', ctAlac, 1.1);
    Look('noise.flac', ctFlac, 1.25, 0, 24);
    { and else by what is usual }
    Look('noise.wav', ctFlac, 1.6);
  finally
    Store.Free;
  end;
end;

{ a letter no drive has }
function NoDrive: string;
var
  C: Char;
begin
  Result := '';
  for C := 'Z' downto 'D' do
    if GetDriveType(PChar(C + ':\')) = DRIVE_NO_ROOT_DIR then Exit(C + ':');
end;

procedure TTestKeep.ADriveIsAskedForItsRoom;
begin
  AssertTrue('this drive', FreeRoomIn(FDir) > 0);
  AssertTrue('a folder that is not there yet', FreeRoomIn(FDir + 'a\b\c') > 0);
  AssertEquals('no folder', -1, FreeRoomIn(''));
  AssertEquals('a share that is not there is not answered for by another drive', -1,
    FreeRoomIn('\\127.0.0.1\aulumic no such share\Music\x'));
  AssertEquals('nor a drive that is not there', -1, FreeRoomIn(NoDrive + '\Music'));
  AssertEquals('drive D:', DriveText('d:\Music\x'));
  AssertEquals('\\nas\music', DriveText('\\nas\music\x'));
  AssertEquals('850 MB', RoomText(Int64(850) * 1024 * 1024));
  AssertEquals('1' + DefaultFormatSettings.DecimalSeparator + '5 GB', RoomText(Int64(1536) * 1024 * 1024));
  AssertEquals('42 GB', RoomText(Int64(42) * 1024 * 1024 * 1024 + 9));
end;

procedure TTestKeep.AFileThatWasNotOpenedYetCountsToo;
begin
  AssertEquals(0, BytesTogether([]));
  AssertEquals('nothing is known', 0, BytesTogether([SIZE_NOT_KNOWN, SIZE_NOT_KNOWN]));
  AssertEquals(30, BytesTogether([10, 20]));
  AssertEquals('the others are taken for the average', 60, BytesTogether([10, SIZE_NOT_KNOWN, 20, SIZE_NOT_KNOWN]));
  AssertEquals('a file that cannot be converted needs none', 30, BytesTogether([10, 0, 20]));
end;

procedure TTestKeep.FilesAreLookedForWithATimeLimit;
var
  Paths: TStringArray;
  There: TBooleanArray;
  Until_: QWord;
  I: Integer;
begin
  Put('a.txt', 'x');
  Paths := nil;
  AssertTrue('none to look for', FilesThere(Paths, There));
  SetLength(Paths, 3);
  Paths[0] := FDir + 'a.txt';
  Paths[1] := FDir + 'b.txt';
  Paths[2] := FDir + 'a.txt';
  AssertTrue(FilesThere(Paths, There));
  AssertEquals(3, Length(There));
  AssertTrue(There[0] and There[2] and not There[1]);
  { far too many for no time at all: no answer, and nothing is waited for }
  SetLength(Paths, 20000);
  for I := 0 to High(Paths) do Paths[I] := FDir + 'a.txt';
  AssertFalse('no answer in time', FilesThere(Paths, There, 0));
  AssertEquals(0, Length(There));
  { the thread that was left behind ends by itself }
  Until_ := GetTickCount64 + 10000;
  while ThreadsLeftBehind and (GetTickCount64 < Until_) do Sleep(5);
  AssertFalse(ThreadsLeftBehind);
end;

{ more than the 248 characters Windows takes for a folder }
procedure TTestKeep.AFolderWithALongNameIsMade;
var
  Long: string;
  Res: ACConvert.TConvertResult;
begin
  Sound('one.wav');
  Long := FDir + 'out\' + StringOfChar('a', 120) + '\' + StringOfChar('b', 120) + '\' + StringOfChar('c', 60) + '\';
  try
    AssertTrue('a conversion', ConvertFile(FDir + 'one.wav', Long + 'one.flac', FSet.Options, nil, Res));
    AssertTrue(FileExists(LongPath(Long + 'one.flac')));
    AssertTrue('a copy, its folder is there already: ' + Res.Message,
      CopyUnchanged(FDir + 'one.wav', Long + 'two.wav', ieLeave, nil, Res));
    AssertTrue(FileExists(LongPath(Long + 'two.wav')));
  finally
    SysUtils.DeleteFile(LongPath(Long + 'one.flac'));
    SysUtils.DeleteFile(LongPath(Long + 'two.wav'));
    RemoveDir(LongPath(ExcludeTrailingPathDelimiter(Long)));
    RemoveDir(LongPath(FDir + 'out\' + StringOfChar('a', 120) + '\' + StringOfChar('b', 120)));
  end;
end;

{ The list took it for a FLAC file of 16 bit that stays; it has become one of
  24 bit since }
procedure TTestKeep.AFileThatWasChangedGetsANewName;
var
  Items: array of TJobItem;
  Job: TConvertJob;
begin
  Sound('A\one.flac', ctFlac, 1, 44100, 24);
  FSet.Place := opBeside;
  FSet.Options.Bits := 16;
  Items := nil;
  SetLength(Items, 1);
  Items[0] := Default(TJobItem);
  Items[0].Source := FDir + 'A\one.flac';
  Items[0].Root := FDir + 'A\';
  Items[0].Same := True;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals(Job.FileAt(0).Res.Message, 1, Job.Counts.Done);
    AssertEquals('one (2).flac', ExtractFileName(Job.FileAt(0).Target));
  finally
    Job.Free;
  end;
  AssertEquals(16, ReadStreamFacts(FDir + 'A\one (2).flac').Bits);
  AssertEquals('the original is as it was', 24, ReadStreamFacts(FDir + 'A\one.flac').Bits);
end;

procedure TTestKeep.OnlyTheAlbumsOfThisJobGetTheirCovers;
var
  Items: array of TJobItem;

  procedure RunIt;
  var
    Job: TConvertJob;
    I: Integer;
  begin
    Job := TConvertJob.CreateItems(Items, FSet);
    try
      Job.Start;
      Job.WaitFor;
      for I := 0 to High(Items) do
      begin
        Items[I].Kept := True;
        Items[I].Before := Job.FileAt(I);
      end;
    finally
      Job.Free;
    end;
  end;

begin
  Sound('A\one.wav');
  Sound('B\one.wav');
  Put('A\cover.jpg', PICTURE);
  Put('B\cover.jpg', PICTURE);
  Items := nil;
  SetLength(Items, 1);
  Items[0] := Default(TJobItem);
  Items[0].Source := FDir + 'A\one.wav';
  Items[0].Root := FDir;
  RunIt;
  AssertEquals('A/cover.jpg A/one.flac', Below('out'));
  { the person takes it out, and converts another album }
  AssertTrue(SysUtils.DeleteFile(FDir + 'out\A\cover.jpg'));
  SetLength(Items, 2);
  Items[1] := Default(TJobItem);
  Items[1].Source := FDir + 'B\one.wav';
  Items[1].Root := FDir;
  RunIt;
  AssertEquals('it does not come back', 'A/one.flac B/cover.jpg B/one.flac', Below('out'));
  { unless the covers of all albums are asked for }
  FSet.AllExtras := True;
  RunIt;
  AssertEquals('A/cover.jpg A/one.flac B/cover.jpg B/one.flac', Below('out'));
end;

{ Every file was made before; the covers were not asked for then }
procedure TTestKeep.TheCoversAloneAreAJobToo;
var
  Items: array of TJobItem;

  function Say(ACancel: Boolean = False): string;
  var
    Job: TConvertJob;
  begin
    Job := TConvertJob.CreateItems(Items, FSet);
    try
      if ACancel then Job.Cancel;
      Job.Start;
      Job.WaitFor;
      Result := Job.Summary;
      AssertEquals('done with them', not ACancel, Job.ExtrasDone);
    finally
      Job.Free;
    end;
  end;

begin
  Sound('A\one.wav');
  Put('A\cover.jpg', PICTURE);
  Put('out\A\one.flac', 'mine');
  Items := nil;
  SetLength(Items, 1);
  Items[0] := Default(TJobItem);
  Items[0].Source := FDir + 'A\one.wav';
  Items[0].Root := FDir;
  Items[0].Kept := True;
  Items[0].Before.State := jsDone;
  Items[0].Before.Target := FDir + 'out\A\one.flac';
  FSet.AllExtras := True;
  AssertEquals('The files are converted already. Cancelled before all covers and booklets were copied.', Say(True));
  AssertEquals('A/one.flac', Trim(Below('out')));
  AssertEquals('The files are converted already. 1 cover or booklet copied.', Say);
  AssertEquals('A/cover.jpg A/one.flac', Below('out'));
  AssertEquals('The files are converted already. There are no covers or booklets to copy.', Say);
  AssertEquals('the music is not touched', 'mine', Get('out\A\one.flac'));
end;

procedure TTestKeep.FoldersOfThePersonAreNoAlbum;
var
  Shared: string;
begin
  Shared := SysUtils.GetEnvironmentVariable('PUBLIC');
  AssertTrue('the folders everybody shares', IsNoAlbum(Shared));
  AssertTrue(IsNoAlbum(Shared + '\Music'));
  AssertTrue(IsNoAlbum(Shared + '\Downloads\'));
  AssertTrue(IsNoAlbum(SysUtils.GetEnvironmentVariable('USERPROFILE')));
  AssertTrue('the top of a drive', IsNoAlbum('C:\'));
  AssertFalse('an album in one of them', IsNoAlbum(Shared + '\Music\An album'));
  AssertFalse(IsNoAlbum(FDir));
end;

{ A whole library in the list: Start is pressed, and the window waits for this }
procedure TTestKeep.ThousandsOfSourcesAreNamedAtOnce;
const
  FILES = 40000;
var
  Paths: array of string;
  I: Integer;
  T: QWord;
begin
  Paths := nil;
  SetLength(Paths, FILES);
  for I := 0 to High(Paths) do
    Paths[I] := Format('X:\Music\Artist %.4d\Album\%.2d.flac', [(I * 7919 mod FILES) div 10, I mod 10]);
  T := GetTickCount64;
  ProtectSources(Paths);
  UnprotectSources(Paths);
  T := GetTickCount64 - T;
  AssertTrue(Format('%d ms', [T]), T < 4000);
end;

procedure TTestKeep.AFullPathAsksNoDrive;
const
  ROUNDS = 200000;
var
  I: Integer;
  T: QWord;
begin
  AssertEquals('C:\Music\a.flac', FullPath('C:\Music\a.flac'));
  AssertEquals('\\nas\Music\a.flac', FullPath('\\nas\Music\a.flac'));
  AssertEquals('C:\', FullPath('C:\'));
  AssertEquals('a way back is worked out', 'C:\a.flac', FullPath('C:\Music\..\a.flac'));
  AssertEquals('the other stroke', 'C:\Music\a.flac', FullPath('C:/Music/a.flac'));
  AssertEquals('a stroke too many', ExpandFileName('C:\Music\\a.flac'), FullPath('C:\Music\\a.flac'));
  AssertEquals('a name alone', IncludeTrailingPathDelimiter(GetCurrentDir) + 'a.flac', FullPath('a.flac'));
  T := GetTickCount64;
  for I := 1 to ROUNDS do FullPath('C:\Music\Artist\Album\01.flac');
  T := GetTickCount64 - T;
  AssertTrue(Format('%d ms', [T]), T < 1000);
end;

initialization
  RegisterTest(TTestKeep);

end.
