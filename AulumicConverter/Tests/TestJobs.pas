unit TestJobs;

{ ==============================================================================
  Aulumic Converter tests - TestJobs
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The job: where the new files go and what they are called, many files on
  several threads, an album among single files, Cancel, a file that fails,
  the report.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ACConvert, ACJobs, ACWriters, ACAlbumRows;

type
  TTestJobs = class(TTestCase)
  private
    FDir: string;
    FSet: TJobSettings;
    { ALoud: a square wave that rises above full scale when it is resampled }
    procedure WriteWav(const AName: string; AFirst, AFrames: Integer; ALoud: Boolean = False);
    { ACount files of AFrames in a folder below the test's; their paths are added to AList }
    procedure MakeFolder(const AFolder: string; ACount, AFrames: Integer; var AList: TStringArray);
    function FileBytes(const AFile: string): TBytes;
    function FilesBelow(const ADir, AMask: string): Integer;
    function RunJob(const ASources: array of string): TConvertJob;
    function Failures(AJob: TConvertJob): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ADsdAlbumIsWrittenOneTrackAfterTheOther;
    procedure AnAlbumUsesEveryCore;
    procedure AnAlbumWhoseFilesAreThereIsNotConverted;
    procedure ATrackThatFailsDoesNotFailItsAlbum;
    procedure CancelInAnAlbumLeavesNoHalfFile;
    procedure AnAlbumMadeAgainIsShown;
    procedure TheNewFilesGoBesideTheirSources;
    procedure OneFolderKeepsTheSubFolders;
    procedure AnAlbumNeverLosesItsFolder;
    procedure FoldersOfOneNameStayApart;
    procedure ADiscFolderIsKnownByItsName;
    procedure AFileThatIsKeptIsNotWritten;
    procedure ATrackMadeLaterJoinsItsAlbum;
    procedure ATrackThatIsListenedToMovesTheBar;
    procedure TheKeyOfAJobIsWhatShapesItsFiles;
    procedure SourcesThatShareNothingKeepTheirPaths;
    procedure TheSameNameTwiceIsNumbered;
    procedure ASubFolderBesideEachFile;
    procedure AFolderNameIsMadeUsable;
    procedure FilesGoIntoTheSubFolder;
    procedure ANewFileNeverTakesTheNameOfASource;
    procedure ReplaceNeverReplacesASource;
    procedure ManyFilesAreConverted;
    procedure AnAlbumStaysOneStreamAmongSingleFiles;
    procedure OneThreadAndEightGiveTheSameFiles;
    procedure AFileThatFailsDoesNotStopTheOthers;
    procedure AFileThatIsThereIsLeft;
    procedure CancelLeavesNoHalfFile;
    procedure AJobThatIsFreedWhileItRunsStops;
    procedure AJobWithoutFilesEnds;
    procedure TheReportNamesEveryFile;
    procedure TheThreadsAreFromOneToEight;
  end;

implementation

uses
  AuAudioTypes, ALCueSheet, uOSUtils;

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

procedure TTestJobs.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-jobs-' +
    IntToStr(GetProcessID) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir);
  ForgetCueSheets;
  FSet := DefaultJobSettings;
  FSet.Options.Target := ctFlac;
  FSet.Place := opFolder;
  FSet.Folder := FDir + 'out';
  FSet.Threads := 4;
end;

procedure TTestJobs.TearDown;
begin
  DeleteTree(FDir);
  ForgetCueSheets;
end;

{ stereo, 16 bit, 44.1 kHz: a piece of two tones that begins AFirst frames in }
procedure TTestJobs.WriteWav(const AName: string; AFirst, AFrames: Integer; ALoud: Boolean);
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I, C, V: Integer;
begin
  Buf := nil;
  SetLength(Buf, AFrames * 4);
  for I := 0 to AFrames - 1 do
    for C := 0 to 1 do
    begin
      if ALoud then
      begin
        if ((AFirst + I) and 2) = 0 then V := 32400 else V := -32400;
      end
      else
        V := Round(32767 * (0.4 * Sin(2 * Pi * 997 * (AFirst + I) / 44100 + C) +
          0.1 * Sin(2 * Pi * 5003 * (AFirst + I) / 44100 + 2 * C)));
      Buf[(I * 2 + C) * 2] := V and $FF;
      Buf[(I * 2 + C) * 2 + 1] := (V shr 8) and $FF;
    end;
  ForceDirectories(ExtractFilePath(FDir + AName));
  F := TFileStream.Create(FDir + AName, fmCreate);
  try
    W := TWavWriter.Create(F, 44100, 2, 16, 0, Length(Buf));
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

procedure TTestJobs.MakeFolder(const AFolder: string; ACount, AFrames: Integer; var AList: TStringArray);
var
  I: Integer;
  Name: string;
begin
  for I := 1 to ACount do
  begin
    Name := Format('%s\%.2d track.wav', [AFolder, I]);
    WriteWav(Name, (I - 1) * AFrames, AFrames);
    SetLength(AList, Length(AList) + 1);
    AList[High(AList)] := FDir + Name;
  end;
end;

function TTestJobs.FileBytes(const AFile: string): TBytes;
var
  F: TFileStream;
begin
  Result := nil;
  F := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[0], F.Size);
  finally
    F.Free;
  end;
end;

{ files below a folder whose names hold AMask ('': every file) }
function TTestJobs.FilesBelow(const ADir, AMask: string): Integer;
var
  SR: TSearchRec;
  D: string;
begin
  Result := 0;
  D := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(D + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then Inc(Result, FilesBelow(D + SR.Name, AMask))
      else if (AMask = '') or (Pos(AMask, SR.Name) > 0) then Inc(Result);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
end;

function TTestJobs.RunJob(const ASources: array of string): TConvertJob;
begin
  Result := TConvertJob.Create(ASources, FSet);
  Result.Start;
  Result.WaitFor;
end;

{ the lines of the files that failed }
function TTestJobs.Failures(AJob: TConvertJob): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to AJob.Count - 1 do
    if AJob.FileAt(I).State = jsFailed then Result := Result + ' [' + AJob.FileAt(I).Source + ': ' + JobFileNote(AJob.FileAt(I)) + ']';
end;

procedure TTestJobs.TheNewFilesGoBesideTheirSources;
var
  T: TStringArray;
begin
  FSet.Place := opBeside;
  PlanTargets(['C:\Music\A\01 One.wav', 'C:\Music\B\Two.ape', CueTrackPath('C:\Music\C\Album.flac', 3)], FSet, T);
  AssertEquals('C:\Music\A\01 One.flac', T[0]);
  AssertEquals('C:\Music\B\Two.flac', T[1]);
  AssertEquals('a track of a cue sheet goes beside its file', 'C:\Music\C\', ExtractFilePath(T[2]));
  AssertEquals('.flac', ExtractFileExt(T[2]));
  FSet.Options.Target := ctDsf;
  PlanTargets(['C:\Music\A\01 One.wav'], FSet, T);
  AssertEquals('C:\Music\A\01 One.dsf', T[0]);
end;

procedure TTestJobs.OneFolderKeepsTheSubFolders;
var
  T: TStringArray;
begin
  FSet.Folder := 'D:\New';
  PlanTargets(['C:\Music\Artist\Album 1\01.wav', 'C:\Music\Artist\Album 1\02.wav',
    'C:\Music\Artist\Album 2\CD1\01.wav', 'c:\music\artist\Single.wav'], FSet, T);
  { a folder that holds a file is the file's own: it stays }
  AssertEquals('D:\New\Artist\Album 1\01.flac', T[0]);
  AssertEquals('D:\New\Artist\Album 1\02.flac', T[1]);
  AssertEquals('D:\New\Artist\Album 2\CD1\01.flac', T[2]);
  AssertEquals('one folder has one spelling', 'D:\New\Artist\Single.flac', T[3]);
  { without that file: the folder they share is not repeated }
  PlanTargets(['C:\Music\Artist\Album 1\01.wav', 'C:\Music\Artist\Album 2\CD1\01.wav'], FSet, T);
  AssertEquals('D:\New\Album 1\01.flac', T[0]);
  AssertEquals('D:\New\Album 2\CD1\01.flac', T[1]);
  { a folder whose name begins as another's is not inside it }
  PlanTargets(['C:\Music\Album\01.wav', 'C:\Music\Album 2\01.wav'], FSet, T);
  AssertEquals('D:\New\Album\01.flac', T[0]);
  AssertEquals('D:\New\Album 2\01.flac', T[1]);
end;

procedure TTestJobs.AnAlbumNeverLosesItsFolder;
var
  T: TStringArray;
begin
  FSet.Folder := 'D:\New';
  PlanTargets(['C:\Music\Artist\Album\01.wav', 'C:\Music\Artist\Album\02.wav'], FSet, T);
  AssertEquals('an album alone', 'D:\New\Album\01.flac', T[0]);
  AssertEquals('D:\New\Album\02.flac', T[1]);
  PlanTargets(['C:\Music\Artist\Album\CD1\01.wav', 'C:\Music\Artist\Album\CD2\01.wav'], FSet, T);
  AssertEquals('of two discs', 'D:\New\Album\CD1\01.flac', T[0]);
  AssertEquals('D:\New\Album\CD2\01.flac', T[1]);
  PlanTargets(['C:\Music\Artist\Album\Disc 2\01.wav'], FSet, T);
  AssertEquals('one disc of it', 'D:\New\Album\Disc 2\01.flac', T[0]);
  PlanTargets(['C:\Music\Artist\Album\01.wav', 'C:\Music\Artist\Album\Bonus\01.wav'], FSet, T);
  AssertEquals('with a folder in it', 'D:\New\Album\01.flac', T[0]);
  AssertEquals('D:\New\Album\Bonus\01.flac', T[1]);
  PlanTargets(['C:\Song.wav'], FSet, T);
  AssertEquals('no folder to keep', 'D:\New\Song.flac', T[0]);
  PlanTargets(['C:\Album\Song.wav'], FSet, T);
  AssertEquals('D:\New\Album\Song.flac', T[0]);
  PlanTargets(['\\nas\music\Album\Song.wav'], FSet, T);
  AssertEquals('on a share', 'D:\New\Album\Song.flac', T[0]);
end;

{ two albums called Live, added one after the other }
procedure TTestJobs.FoldersOfOneNameStayApart;
var
  Items: TJobItems;
  T: TStringArray;
  I: Integer;
const
  PATHS: array[0..5] of string = ('C:\Music\One\Live\01.wav', 'C:\Music\Two\Live\01.wav', 'C:\Music\Two\Live\CD2\01.wav',
    'C:\Music\One\Live\02.wav', 'C:\Music\Three\LIVE\01.wav', 'C:\Music\Two\Studio\01.wav');
begin
  FSet.Folder := 'D:\New\';
  Items := nil;
  SetLength(Items, 6);
  for I := 0 to 5 do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := PATHS[I];
    Items[I].Root := Copy(PATHS[I], 1, Pos('LIVE', UpperCase(PATHS[I]) + 'LIVE') - 1);
  end;
  Items[5].Root := 'C:\Music\Two\';
  PlanItems(Items, FSet, T);
  AssertEquals('D:\New\Live\01.flac', T[0]);
  AssertEquals('D:\New\Live (2)\01.flac', T[1]);
  AssertEquals('its sub folder goes along', 'D:\New\Live (2)\CD2\01.flac', T[2]);
  AssertEquals('the first again', 'D:\New\Live\02.flac', T[3]);
  AssertEquals('D:\New\LIVE (3)\01.flac', T[4]);
  AssertEquals('D:\New\Studio\01.flac', T[5]);

  { the first Live is done and has left the list: the second one's next track
    goes where its others are, not into the folder of the first }
  Items[1].Kept := True;
  Items[1].Before.Target := T[1];
  Items[0] := Items[2];
  Items[2] := Items[1];
  Items[1] := Items[4];
  SetLength(Items, 3);
  PlanItems(Items, FSet, T);
  AssertEquals('beside the track that stays', 'D:\New\Live (2)\CD2\01.flac', T[0]);
  AssertEquals('the first name is free again', 'D:\New\LIVE\01.flac', T[1]);
  AssertEquals('and that track stays', 'D:\New\Live (2)\01.flac', T[2]);
  { made with another new folder: that says nothing about this one }
  FSet.Folder := 'E:\Other';
  PlanItems(Items, FSet, T);
  AssertEquals('E:\Other\Live\CD2\01.flac', T[0]);
end;

procedure TTestJobs.ADiscFolderIsKnownByItsName;
const
  YES: array[0..9] of string = ('CD1', 'cd 01', 'Disc 2', 'DISK-3', 'disc_4', 'CD #5', 'Disc 1 - Live', 'CD 2 (bonus)',
    'dvd1', ' cd.12 ');
  NO: array[0..9] of string = ('CD', 'Disc', 'Discovery', 'CD 1984', 'CDs 1', 'Album CD1', '1', 'Discipline 2', 'cd2nd', '');
var
  I: Integer;
begin
  for I := 0 to High(YES) do AssertTrue(YES[I], IsDiscFolderName(YES[I]));
  for I := 0 to High(NO) do AssertFalse(NO[I], IsDiscFolderName(NO[I]));
end;

{ three files, the second kept from an earlier job, with "Replace" chosen }
procedure TTestJobs.AFileThatIsKeptIsNotWritten;
var
  S: TStringArray;
  Items: TJobItems;
  Job: TConvertJob;
  Before: TJobFile;
  Bytes, Now_: TBytes;
  L: TStringList;
  I: Integer;
begin
  S := nil;
  MakeFolder('in\A', 3, 6000, S);
  Job := RunJob(S);
  Before := Job.FileAt(1);
  Job.Free;
  FSet.Options.IfExists := ieReplace;
  { the new file changed since: whoever writes it again is seen }
  DeleteFile(Before.Target);
  WriteWav('out\A\mark.wav', 0, 100);
  RenameFile(FDir + 'out\A\mark.wav', Before.Target);
  Bytes := FileBytes(Before.Target);
  Items := nil;
  SetLength(Items, 3);
  for I := 0 to 2 do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := S[I];
    Items[I].Root := FDir + 'in\';
  end;
  Items[1].Kept := True;
  Items[1].Before := Before;
  L := TStringList.Create;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    AssertEquals('nothing is done at the start', 0.0, Job.Progress);
    AssertEquals('two to make', 2, Job.Counts.Total);
    Job.Start;
    Job.WaitFor;
    AssertEquals('two made' + Failures(Job), 2, Job.Counts.Done);
    AssertEquals(1.0, Job.Progress);
    AssertTrue('it is shown as done', Job.FileAt(1).State = jsDone);
    AssertTrue(Job.FileAt(1).Kept);
    AssertFalse(Job.FileAt(0).Kept);
    AssertEquals(Before.Target, Job.FileAt(1).Target);
    Now_ := FileBytes(Before.Target);
    AssertEquals('not written', Length(Bytes), Length(Now_));
    AssertTrue(CompareMem(@Bytes[0], @Now_[0], Length(Bytes)));
    Job.Report(L);
    AssertEquals('a heading, two files of two lines', 5, L.Count);
    AssertEquals('CONVERTED (2)', L[0]);
    AssertTrue(L.Text, Pos('02 track', L.Text) = 0);
    AssertTrue(Job.Summary, Pos('2 files converted and checked in ', Job.Summary) = 1);
  finally
    Job.Free;
    L.Free;
  end;
  { all of them kept: a job that has nothing to do }
  for I := 0 to 2 do
  begin
    Items[I].Kept := True;
    Items[I].Before := Before;
    Items[I].Before.Target := FDir + Format('out\A\%.2d track.flac', [I + 1]);
  end;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals(0, Job.Counts.Total);
    AssertEquals(1.0, Job.Progress);
  finally
    Job.Free;
  end;
end;

{ An album that is resampled is one stream. A track of it that is made by a
  later job has the samples it would have had with the others: the kept tracks
  run through the stream, before it and behind it. }
{ three tracks stay as they are, but take as long as the one that is made }
procedure TTestJobs.ATrackThatIsListenedToMovesTheBar;
var
  S: TStringArray;
  Items: TJobItems;
  Job: TConvertJob;
  I: Integer;
  P, Before: Double;
  Between: Boolean;
begin
  S := nil;
  MakeFolder('in\A', 4, 44100 * 4, S);
  FSet.Options.SampleRate := 96000;
  FSet.Threads := 1;
  Items := nil;
  SetLength(Items, 4);
  for I := 0 to 3 do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := S[I];
    Items[I].Root := FDir + 'in\';
    Items[I].Kept := I < 3;
    Items[I].Before.State := jsDone;
    Items[I].Before.Target := FDir + Format('out\A\%d.flac', [I]);
  end;
  Before := 0;
  Between := False;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    Job.Start;
    while not Job.Finished do
    begin
      Sleep(1);
      P := Job.Progress;
      if (Job.FileAt(3).State = jsWaiting) and (P > Before) then Before := P;
      if (Job.FileAt(3).State = jsWaiting) and (Frac(P * 4) > 0.1) and (Frac(P * 4) < 0.9) then Between := True;
    end;
    Job.WaitFor;
    AssertEquals('one made' + Failures(Job), 1, Job.Counts.Done);
    AssertTrue(Format('the bar moved while the others were heard (%.2f)', [Before]), (Before > 0.3) and (Before <= 0.75));
    AssertTrue('also within a track', Between);
    AssertEquals('and is full at the end', 1.0, Job.Progress);
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.ATrackMadeLaterJoinsItsAlbum;
var
  S: TStringArray;
  Items: TJobItems;
  Job: TConvertJob;
  Whole, Again, Mark: TBytes;
  First: array[0..3] of TJobFile;
  I: Integer;
begin
  S := nil;
  MakeFolder('in\A', 4, 9001, S);
  FSet.Options.SampleRate := 96000;
  FSet.Options.IfExists := ieReplace;
  Job := RunJob(S);
  AssertEquals('done' + Failures(Job), 4, Job.Counts.Done);
  for I := 0 to 3 do First[I] := Job.FileAt(I);
  Job.Free;
  Whole := FileBytes(First[2].Target);
  DeleteFile(First[2].Target);
  { two of the kept ones changed since: whoever writes them again is seen }
  WriteWav('mark.wav', 0, 100);
  Mark := FileBytes(FDir + 'mark.wav');
  for I := 0 to 1 do
  begin
    DeleteFile(First[I * 3].Target);
    WriteWav('mark.wav', 0, 100);
    AssertTrue(RenameFile(FDir + 'mark.wav', First[I * 3].Target));
  end;
  Items := nil;
  SetLength(Items, 4);
  for I := 0 to 3 do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := S[I];
    Items[I].Root := FDir + 'in\';
    Items[I].Kept := I <> 2;
    Items[I].Before := First[I];
  end;
  Job := TConvertJob.CreateItems(Items, FSet);
  try
    Job.Start;
    Job.WaitFor;
    AssertEquals('one made' + Failures(Job), 1, Job.Counts.Done);
    AssertTrue('with the others', Job.FileAt(2).Res.Joined);
  finally
    Job.Free;
  end;
  Again := FileBytes(First[2].Target);
  AssertEquals('as long as with the others', Length(Whole), Length(Again));
  AssertTrue('the same bytes', CompareMem(@Whole[0], @Again[0], Length(Whole)));
  AssertEquals('four files and nothing else', 4, FilesBelow(FDir + 'out', ''));
  AssertEquals('the first is as it was', Length(Mark), Length(FileBytes(First[0].Target)));
  AssertEquals('the last too', Length(Mark), Length(FileBytes(First[3].Target)));
end;

procedure TTestJobs.TheKeyOfAJobIsWhatShapesItsFiles;
var
  Base: TJobSettings;
  Key: string;

  procedure Differs(const AWhat: string);
  begin
    AssertTrue(AWhat + ' makes another file', JobKeyOf(FSet) <> Key);
    FSet := Base;
  end;

  procedure Same(const AWhat: string);
  begin
    AssertEquals(AWhat + ' makes the same file', Key, JobKeyOf(FSet));
    FSet := Base;
  end;

begin
  Base := FSet;
  Key := JobKeyOf(Base);
  FSet.Options.Target := ctWav; Differs('the format');
  FSet.Options.SampleRate := 96000; Differs('the rate');
  FSet.Options.Bits := 16; Differs('the bit depth');
  FSet.Options.FlacLevel := 8; Differs('the compression');
  FSet.Options.Stereo := True; Differs('the mix');
  FSet.Options.CopyTags := False; Differs('the tags');
  FSet.Options.PreventClipping := False; Differs('clipping');
  FSet.Options.DsdGainDB := 0; Differs('the level of DSD files');
  FSet.Options.Resampler.Quality := 3; Differs('the resampler');
  FSet.Folder := FDir + 'other'; Differs('the folder');
  FSet.Place := opBeside; Differs('the place');
  FSet.KeepSame := not FSet.KeepSame; Differs('files that have the format');
  FSet.CopyExtras := not FSet.CopyExtras; Same('covers beside it');
  FSet.Options.IfExists := ieNumber; Same('an existing file');
  FSet.Threads := 1; Same('the number of threads');
  FSet.Options.DsdRate := 128; Same('the DSD rate of a FLAC file');
  FSet.Options.ApeLevel := 4000; Same('the APE level of a FLAC file');
  FSet.SubFolder := 'x'; Same('a sub folder that is not used');
  FSet.Folder := FSet.Folder + PathDelim; Same('the same folder');
  { a limit is not the rate itself }
  FSet.Options.SampleRate := 96000;
  Key := JobKeyOf(FSet);
  FSet.Options.RateAtMost := True;
  Differs('a limit');
end;

procedure TTestJobs.SourcesThatShareNothingKeepTheirPaths;
var
  T: TStringArray;
begin
  FSet.Folder := 'D:\New';
  PlanTargets(['C:\Music\A\01.wav', 'E:\More\B\01.wav', 'C:\01.wav'], FSet, T);
  AssertEquals('D:\New\C\Music\A\01.flac', T[0]);
  AssertEquals('D:\New\E\More\B\01.flac', T[1]);
  AssertEquals('D:\New\C\01.flac', T[2]);
end;

procedure TTestJobs.TheSameNameTwiceIsNumbered;
var
  T: TStringArray;
begin
  FSet.Place := opBeside;
  PlanTargets(['C:\Music\Song.wav', 'C:\Music\song.ape', 'C:\Music\SONG.aiff', 'C:\Other\Song.wav'], FSet, T);
  AssertEquals('C:\Music\Song.flac', T[0]);
  AssertEquals('C:\Music\song (2).flac', T[1]);
  AssertEquals('C:\Music\SONG (3).flac', T[2]);
  AssertEquals('another folder', 'C:\Other\Song.flac', T[3]);
end;

procedure TTestJobs.ASubFolderBesideEachFile;
var
  T: TStringArray;
begin
  FSet.Place := opSubFolder;
  FSet.SubFolder := 'FLAC files';
  PlanTargets(['C:\Music\A\01 One.wav', 'C:\Music\B\Two.ape', CueTrackPath('C:\Music\C\Album.wav', 2)], FSet, T);
  AssertEquals('C:\Music\A\FLAC files\01 One.flac', T[0]);
  AssertEquals('C:\Music\B\FLAC files\Two.flac', T[1]);
  AssertEquals('a track of a cue sheet: beside its file', 'C:\Music\C\FLAC files\', ExtractFilePath(T[2]));
  { no name: the standard one; a name that is no name is made one }
  FSet.SubFolder := '';
  PlanTargets(['C:\Music\A\01 One.wav'], FSet, T);
  AssertEquals('C:\Music\A\Converted\01 One.flac', T[0]);
  FSet.SubFolder := '..\..\Windows';
  PlanTargets(['C:\Music\A\01 One.wav'], FSet, T);
  AssertEquals('never out of the folder', 'C:\Music\A\Windows\01 One.flac', T[0]);
  { the same format: no clash with the source, so no number }
  FSet.SubFolder := 'New';
  PlanTargets(['C:\Music\A\Song.flac'], FSet, T);
  AssertEquals('C:\Music\A\New\Song.flac', T[0]);
end;

procedure TTestJobs.AFolderNameIsMadeUsable;
begin
  AssertEquals('FLAC 24-96', CleanFolderName('  FLAC 24-96  '));
  AssertEquals('ab', CleanFolderName('a\b'));
  AssertEquals('abc', CleanFolderName('a:b*c?'));
  AssertEquals('name', CleanFolderName('<name>|"'));
  AssertEquals('no dots at the end', 'new', CleanFolderName('new. . .'));
  AssertEquals('Converted', CleanFolderName(''));
  AssertEquals('Converted', CleanFolderName(' .. '));
  AssertEquals('Converted', CleanFolderName('\/'));
  AssertEquals('Für später', CleanFolderName('Für später'));
end;

procedure TTestJobs.FilesGoIntoTheSubFolder;
var
  S: TStringArray;
  Job: TConvertJob;
begin
  S := nil;
  MakeFolder('in\A', 3, 6000, S);
  MakeFolder('in\B', 2, 6000, S);
  FSet.Place := opSubFolder;
  FSet.SubFolder := 'New files';
  Job := RunJob(S);
  try
    AssertEquals('done' + Failures(Job), 5, Job.Counts.Done);
    AssertTrue(FileExists(FDir + 'in\A\New files\02 track.flac'));
    AssertTrue(FileExists(FDir + 'in\B\New files\01 track.flac'));
    AssertEquals('three sources and three new files below A', 6, FilesBelow(FDir + 'in\A', ''));
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.ANewFileNeverTakesTheNameOfASource;
var
  T: TStringArray;
begin
  FSet.Place := opBeside;
  FSet.Options.Target := ctWav;
  PlanTargets(['C:\Music\X.flac', 'C:\Music\x.WAV', 'C:\Music\Y.wav'], FSet, T);
  AssertEquals('X.wav is a source', 'C:\Music\X (2).wav', T[0]);
  AssertEquals('its own name is a source too', 'C:\Music\x (3).wav', T[1]);
  AssertEquals('C:\Music\Y (2).wav', T[2]);
  { a track of a cue sheet: its music file is the source }
  FSet.Options.Target := ctFlac;
  PlanTargets([CueTrackPath('C:\Music\Album.flac', 1), 'C:\Music\Album.wav'], FSet, T);
  AssertEquals('C:\Music\Album (2).flac', T[1]);
end;

{ X.aiff and X.wav beside each other into WAV with "Replace it": the new file
  of X.aiff must not take the place of the source X.wav }
procedure TTestJobs.ReplaceNeverReplacesASource;
var
  Job: TConvertJob;
  One: TConvertResult;
  Before, After: TBytes;
  O: TConvertOptions;
begin
  WriteWav('in\X.wav', 0, 9000);
  WriteWav('in\other.wav', 5000, 4000);
  O := DefaultConvertOptions;
  O.Target := ctAiff;
  AssertTrue(One.Message, ConvertFile(FDir + 'in\other.wav', FDir + 'in\X.aiff', O, nil, One));
  DeleteFile(FDir + 'in\other.wav');
  Before := FileBytes(FDir + 'in\X.wav');
  FSet.Place := opBeside;
  FSet.Options.Target := ctWav;
  FSet.Options.IfExists := ieReplace;
  Job := RunJob([FDir + 'in\X.aiff', FDir + 'in\X.wav']);
  try
    AssertEquals('both made' + Failures(Job), 2, Job.Counts.Done);
    After := FileBytes(FDir + 'in\X.wav');
    AssertEquals('the source has its size', Length(Before), Length(After));
    AssertTrue('the source has its bytes', CompareMem(@Before[0], @After[0], Length(Before)));
    AssertEquals('the new file of X.aiff', FDir + 'in\X (2).wav', Job.FileAt(0).Target);
    AssertEquals('its length', 4000, Job.FileAt(0).Res.Frames);
    AssertEquals('the new file of X.wav', FDir + 'in\X (3).wav', Job.FileAt(1).Target);
    AssertEquals('two sources and two new files', 4, FilesBelow(FDir + 'in', ''));
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.ManyFilesAreConverted;
var
  S: TStringArray;
  Job: TConvertJob;
  C: TJobCounts;
  I: Integer;
begin
  S := nil;
  MakeFolder('in\A', 10, 6000, S);
  MakeFolder('in\B', 10, 6000, S);
  MakeFolder('in\C\Deep', 10, 6000, S);
  Job := RunJob(S);
  try
    C := Job.Counts;
    AssertEquals('all', 30, C.Total);
    AssertEquals('done' + Failures(Job), 30, C.Done);
    AssertEquals('none waits or runs', 0, C.Waiting + C.Running);
    AssertTrue('finished', Job.Finished);
    AssertEquals('to the end', 1.0, Job.Progress);
    AssertEquals('threads', 4, Job.ThreadCount);
    for I := 0 to 29 do
    begin
      AssertTrue('its file is there: ' + Job.FileAt(I).Target, FileExists(Job.FileAt(I).Target));
      AssertEquals('its length', 6000, Job.FileAt(I).Res.Frames);
    end;
    AssertEquals('in their folders', FDir + 'out\C\Deep\03 track.flac', Job.FileAt(22).Target);
    AssertEquals('thirty new files and nothing else', 30, FilesBelow(FDir + 'out', ''));
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.AnAlbumStaysOneStreamAmongSingleFiles;
var
  S: TStringArray;
  Job: TConvertJob;
  One: TConvertResult;
  I, Len: Integer;
  A, B: TBytes;
begin
  S := nil;
  MakeFolder('in\Single 1', 1, 9000, S);
  MakeFolder('in\Album', 4, 9001, S);
  MakeFolder('in\Single 2', 1, 9000, S);
  FSet.Options.Target := ctWav;
  FSet.Options.SampleRate := 96000;
  Job := RunJob(S);
  try
    AssertEquals('done', 6, Job.Counts.Done);
    AssertFalse('a file on its own', Job.FileAt(0).Res.Joined);
    for I := 1 to 4 do AssertTrue('a track of the album', Job.FileAt(I).Res.Joined);
    AssertFalse('a file on its own', Job.FileAt(5).Res.Joined);
    { the four new files are the album as one file }
    WriteWav('whole.wav', 0, 4 * 9001);
    AssertTrue(One.Message, ConvertFile(FDir + 'whole.wav', FDir + 'whole-out.wav', FSet.Options, nil, One));
    A := FileBytes(FDir + 'whole-out.wav');
    Len := 0;
    for I := 1 to 4 do Inc(Len, Job.FileAt(I).Res.Frames);
    AssertEquals('the frames of all four', One.Frames, Int64(Len));
    { the sound of the last track ends both files }
    B := FileBytes(Job.FileAt(4).Target);
    Len := Job.FileAt(4).Res.Frames * 4;
    AssertTrue('the end of the album', CompareMem(@A[Length(A) - Len], @B[Length(B) - Len], Len));
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.OneThreadAndEightGiveTheSameFiles;
var
  S: TStringArray;
  Job: TConvertJob;
  I, Pass: Integer;
  First: array of TBytes;
  B: TBytes;
begin
  S := nil;
  MakeFolder('in\A', 5, 7000, S);
  MakeFolder('in\B', 1, 7000, S);
  MakeFolder('in\C', 6, 7003, S);
  FSet.Options.SampleRate := 48000;
  First := nil;
  SetLength(First, Length(S));
  for Pass := 0 to 1 do
  begin
    if Pass = 0 then FSet.Threads := 1 else FSet.Threads := 8;
    FSet.Folder := FDir + Format('out%d', [Pass]);
    Job := RunJob(S);
    try
      AssertEquals('done', Length(S), Job.Counts.Done);
      for I := 0 to High(S) do
      begin
        B := FileBytes(Job.FileAt(I).Target);
        if Pass = 0 then First[I] := B
        else
        begin
          AssertEquals(Format('file %d: its size', [I]), Length(First[I]), Length(B));
          AssertTrue(Format('file %d: its bytes', [I]), CompareMem(@First[I][0], @B[0], Length(B)));
        end;
      end;
    finally
      Job.Free;
    end;
  end;
end;

procedure TTestJobs.AFileThatFailsDoesNotStopTheOthers;
var
  L: TStringList;
  S: TStringArray;
  Job: TConvertJob;
  C: TJobCounts;
begin
  S := nil;
  MakeFolder('in\A', 3, 6000, S);
  SetLength(S, 6);
  S[3] := FDir + 'in\A\not there.wav';
  S[4] := FDir + 'in\nowhere\gone.flac';
  WriteWav('in\B\last.wav', 0, 6000);
  S[5] := FDir + 'in\B\last.wav';
  Job := RunJob(S);
  try
    C := Job.Counts;
    AssertEquals('done' + Failures(Job), 4, C.Done);
    AssertEquals('failed', 2, C.Failed);
    AssertTrue('the file that is not there', Job.FileAt(3).State = jsFailed);
    AssertEquals('it says why', 'The file isn''t there any more.', JobFileNote(Job.FileAt(3)));
    AssertEquals('nor is a folder', 'The file isn''t there any more.', JobFileNote(Job.FileAt(4)));
    AssertTrue('the one after it', Job.FileAt(5).State = jsDone);
    AssertEquals('four new files', 4, FilesBelow(FDir + 'out', ''));
    AssertTrue(Job.Summary, Pos('4 files converted and checked in ', Job.Summary) = 1);
    AssertTrue(Job.Summary, Pos(', 2 failed.', Job.Summary) > 0);
    { the problems come first in the report }
    L := TStringList.Create;
    try
      Job.Report(L);
      AssertEquals('FAILED (2)', L[0]);
      AssertEquals(S[3], L[1]);
      AssertEquals('    The file isn''t there any more.', L[2]);
      AssertEquals(S[4], L[3]);
      AssertEquals('', L[5]);
      AssertEquals('CONVERTED (4)', L[6]);
      AssertEquals(S[0], L[7]);
      AssertEquals('    -> ' + Job.FileAt(0).Target, L[8]);
      AssertEquals('nothing after the last file', 15, L.Count);
    finally
      L.Free;
    end;
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.AFileThatIsThereIsLeft;
var
  L: TStringList;
  S: TStringArray;
  Job: TConvertJob;
  Before: TBytes;
begin
  S := nil;
  MakeFolder('in\A', 3, 6000, S);
  Job := RunJob(S);
  Job.Free;
  Before := FileBytes(FDir + 'out\A\02 track.flac');
  DeleteFile(FDir + 'out\A\03 track.flac');
  Job := RunJob(S);
  try
    AssertEquals('one new file', 1, Job.Counts.Done);
    AssertEquals('two left', 2, Job.Counts.Left);
    AssertTrue('left', Job.FileAt(1).State = jsLeft);
    AssertTrue('made', Job.FileAt(2).State = jsDone);
    AssertEquals('as it was', Length(Before), Length(FileBytes(FDir + 'out\A\02 track.flac')));
    AssertTrue(Job.Summary, Pos(', 2 skipped.', Job.Summary) > 0);
    AssertEquals('A file with the new name exists already.', JobFileNote(Job.FileAt(1)));
    L := TStringList.Create;
    try
      Job.Report(L);
      AssertEquals('SKIPPED (2)', L[0]);
      AssertEquals(S[0], L[1]);
      AssertEquals('    -> ' + Job.FileAt(0).Target, L[2]);
      AssertEquals('    A file with the new name exists already.', L[3]);
      AssertEquals('CONVERTED (1)', L[8]);
    finally
      L.Free;
    end;
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.CancelLeavesNoHalfFile;
var
  S: TStringArray;
  Job: TConvertJob;
  C: TJobCounts;
  I, There: Integer;
begin
  S := nil;
  MakeFolder('in\A', 12, 60000, S);
  MakeFolder('in\B', 12, 60000, S);
  MakeFolder('in\C', 12, 60000, S);
  FSet.Options.SampleRate := 192000;
  FSet.Threads := 3;
  Job := TConvertJob.Create(S, FSet);
  try
    Job.Start;
    { well into the work }
    while (Job.Progress < 0.1) and not Job.Finished do Sleep(1);
    Job.Cancel;
    Job.WaitFor;
    C := Job.Counts;
    AssertTrue('cancelled', Job.Cancelled);
    AssertEquals('none waits or runs', 0, C.Waiting + C.Running);
    AssertEquals('every file is one or the other' + Failures(Job), 36, C.Done + C.Cancelled);
    AssertTrue(Format('some were not made (%d)', [C.Cancelled]), C.Cancelled > 0);
    There := 0;
    for I := 0 to 35 do
      if Job.FileAt(I).State = jsDone then
      begin
        AssertTrue('a file that is done is there', FileExists(Job.FileAt(I).Target));
        Inc(There);
      end
      else
        AssertFalse('a file that was cancelled is not', FileExists(Job.FileAt(I).Target));
    AssertEquals('nothing else in the folder', There, FilesBelow(FDir + 'out', ''));
    AssertEquals('no temporary file', 0, FilesBelow(FDir, '.~.'));
    AssertTrue(Job.Summary, Pos('Cancelled: ', Job.Summary) = 1);
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.AJobThatIsFreedWhileItRunsStops;
var
  S: TStringArray;
  Job: TConvertJob;
begin
  S := nil;
  MakeFolder('in\A', 12, 60000, S);
  FSet.Options.SampleRate := 192000;
  Job := TConvertJob.Create(S, FSet);
  Job.Start;
  while (Job.Progress < 0.05) and not Job.Finished do Sleep(1);
  Job.Free;
  AssertEquals('no temporary file', 0, FilesBelow(FDir, '.~.'));
  { one that never started }
  Job := TConvertJob.Create(S, FSet);
  AssertFalse('not finished: not started', Job.Finished);
  Job.Free;
end;

procedure TTestJobs.AJobWithoutFilesEnds;
var
  Job: TConvertJob;
begin
  Job := RunJob([]);
  try
    AssertTrue('finished', Job.Finished);
    AssertEquals(0, Job.Count);
    AssertEquals(1.0, Job.Progress);
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.TheReportNamesEveryFile;
var
  S: TStringArray;
  Job: TConvertJob;
  L: TStringList;
  I, C, V: Integer;
  Loud: string;
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
begin
  S := nil;
  MakeFolder('in\A', 2, 6000, S);
  { a file that does not fit once it is resampled }
  Loud := FDir + 'in\B\loud.wav';
  ForceDirectories(FDir + 'in\B');
  Buf := nil;
  SetLength(Buf, 20000 * 4);
  for I := 0 to 19999 do
    for C := 0 to 1 do
    begin
      if (I and 2) = 0 then V := 32400 else V := -32400;
      Buf[(I * 2 + C) * 2] := V and $FF;
      Buf[(I * 2 + C) * 2 + 1] := (V shr 8) and $FF;
    end;
  F := TFileStream.Create(Loud, fmCreate);
  try
    W := TWavWriter.Create(F, 44100, 2, 16, 0, Length(Buf));
    try
      W.Write(@Buf[0], Length(Buf));
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
  SetLength(S, 3);
  S[2] := Loud;
  FSet.Options.SampleRate := 88200;
  Job := RunJob(S);
  L := TStringList.Create;
  try
    Job.Report(L);
    AssertEquals('two headings, a blank line, the files', 10, L.Count);
    AssertEquals('CONVERTED, WITH A NOTE (1)', L[0]);
    AssertEquals(Loud, L[1]);
    AssertTrue(L[2], Pos('    -> ', L[2]) = 1);
    AssertTrue(L[3], Pos('    lowered by 3.', PointNotation(L[3])) = 1);
    AssertTrue(L[3], Pos(' dB to prevent clipping', L[3]) > 0);
    AssertEquals('', L[4]);
    AssertEquals('CONVERTED (2)', L[5]);
    AssertEquals(S[0], L[6]);
    AssertEquals('    -> ' + FDir + 'out\A\01 track.flac', L[7]);
    AssertTrue(Job.Summary, Pos('3 files converted and checked in ', Job.Summary) = 1);
    AssertEquals('.', Job.Summary[Length(Job.Summary)]);
  finally
    L.Free;
    Job.Free;
  end;
  { with the prevention off the report counts the samples }
  FSet.Options.PreventClipping := False;
  FSet.Folder := FDir + 'out2';
  Job := RunJob([Loud]);
  try
    AssertTrue(JobFileNote(Job.FileAt(0)), Pos(' samples clipped', JobFileNote(Job.FileAt(0))) > 0);
    AssertTrue(Job.Summary, Pos('1 file converted and checked in ', Job.Summary) = 1);
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.TheThreadsAreFromOneToEight;
var
  Job: TConvertJob;
begin
  AssertTrue((DefaultJobThreads >= 1) and (DefaultJobThreads <= 8));
  FSet.Threads := 0;
  Job := TConvertJob.Create([], FSet);
  AssertEquals(DefaultJobThreads, Job.ThreadCount);
  Job.Free;
  FSet.Threads := 100;
  Job := TConvertJob.Create([], FSet);
  AssertEquals(MAX_JOB_THREADS, Job.ThreadCount);
  Job.Free;
end;

{ An album that becomes DSD is one stream on one worker, whatever the number of
  threads: its tracks are shown one after the other, one written while a later
  one waits }
procedure TTestJobs.ADsdAlbumIsWrittenOneTrackAfterTheOther;
var
  List: TStringArray;
  Job: TConvertJob;
  F0, F2: TJobFile;
  SeenOrder, SeenBar: Boolean;
  I, MostBusy: Integer;
  Row: TAlbumRow;
  St: TAlbumJobState;
begin
  List := nil;
  MakeFolder('album', 3, 44100, List);
  MostBusy := 0;
  SeenBar := False;
  Row := Default(TAlbumRow);
  Row.IsAlbum := True;
  Row.First := 0;
  Row.Count := 3;
  FSet.Options.Target := ctDsf;
  FSet.Threads := 8;
  SeenOrder := False;
  Job := TConvertJob.Create(List, FSet);
  try
    Job.Start;
    while not Job.Finished do
    begin
      Sleep(1);
      F0 := Job.FileAt(0);
      F2 := Job.FileAt(2);
      if (F0.State = jsRunning) and (F0.Progress >= CONVERT_SHARE) and (F2.State = jsWaiting) then
        SeenOrder := True;
      if Job.BusyWorkers > MostBusy then MostBusy := Job.BusyWorkers;
      St := AlbumJobState(Job, Row);
      if St.Bar and (St.Fraction > 0) and (St.Fraction < 1) then SeenBar := True;
    end;
    Job.WaitFor;
    AssertTrue('the first track written while the last one waited', SeenOrder);
    AssertEquals('one core held the album, of eight', 1, MostBusy);
    AssertEquals('no core after the end', 0, Job.BusyWorkers);
    AssertTrue('the album row showed its bar on the way', SeenBar);
    St := AlbumJobState(Job, Row);
    AssertEquals('and then that it is done', 'Done', St.Text);
    AssertFalse('without a bar', St.Bar);
    AssertEquals('all of it', 1.0, St.Fraction, 1e-9);
    for I := 0 to 2 do
      AssertTrue(Format('track %d done', [I + 1]), Job.FileAt(I).State = jsDone);
  finally
    Job.Free;
  end;
end;

{ Every worker takes a track of an album, and the new files are those of the
  album as one stream }
procedure TTestJobs.AnAlbumUsesEveryCore;
var
  List, T: TStringArray;
  Job: TConvertJob;
  Res: TConvertResults;
  I, N, MostRunning, MostBusy: Integer;
  A, B: TBytes;
begin
  List := nil;
  Res := nil;
  MakeFolder('in\album', 9, 44100 * 2, List);
  FSet.Options.SampleRate := 96000;
  FSet.Threads := 4;
  MostRunning := 0;
  MostBusy := 0;
  Job := TConvertJob.Create(List, FSet);
  try
    Job.Start;
    while not Job.Finished do
    begin
      { without the pause this loop keeps the lock of the job from its workers }
      Sleep(1);
      N := 0;
      for I := 0 to 8 do
        with Job.FileAt(I) do
          if (State = jsRunning) and (Progress > 0) and (Progress < CONVERT_SHARE) then Inc(N);
      if N > MostRunning then MostRunning := N;
      if Job.BusyWorkers > MostBusy then MostBusy := Job.BusyWorkers;
    end;
    Job.WaitFor;
    AssertEquals('done' + Failures(Job), 9, Job.Counts.Done);
    AssertTrue(Format('several tracks at the same time (%d)', [MostRunning]), (MostRunning >= 3) and (MostRunning <= 4));
    AssertEquals('all four cores', 4, MostBusy);
    AssertEquals('none after the end', 0, Job.BusyWorkers);
    T := nil;
    SetLength(T, 9);
    for I := 0 to 8 do T[I] := FDir + Format('one\%d.flac', [I]);
    AssertEquals('as one stream', 9, ConvertAlbum(List, T, FSet.Options, nil, Res));
    for I := 0 to 8 do
    begin
      AssertTrue('part of an album', Job.FileAt(I).Res.Joined);
      AssertEquals('its progress at the end', 1.0, Job.FileAt(I).Progress);
      A := FileBytes(T[I]);
      B := FileBytes(Job.FileAt(I).Target);
      AssertTrue(Format('track %d is that of the one stream', [I + 1]),
        (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A)));
    end;
    AssertEquals('nine files and nothing else', 9, FilesBelow(FDir + 'out', ''));
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.AnAlbumWhoseFilesAreThereIsNotConverted;
var
  List: TStringArray;
  Job: TConvertJob;
  I: Integer;
  Worked: Boolean;
begin
  List := nil;
  MakeFolder('in\album', 4, 20000, List);
  FSet.Options.SampleRate := 96000;
  Job := RunJob(List);
  AssertEquals('done' + Failures(Job), 4, Job.Counts.Done);
  Job.Free;
  FSet.Options.IfExists := ieLeave;
  Worked := False;
  Job := TConvertJob.Create(List, FSet);
  try
    Job.Start;
    while not Job.Finished do
    begin
      Sleep(1);
      for I := 0 to 3 do
        if Job.FileAt(I).State = jsRunning then Worked := True;
    end;
    Job.WaitFor;
    AssertEquals('all were there', 4, Job.Counts.Left);
    AssertFalse('and none was worked on', Worked);
  finally
    Job.Free;
  end;
end;

procedure TTestJobs.ATrackThatFailsDoesNotFailItsAlbum;
var
  List: TStringArray;
  Job: TConvertJob;
  Held: TFileStream;
  I: Integer;
begin
  List := nil;
  MakeFolder('in\album', 5, 20000, List);
  FSet.Options.SampleRate := 96000;
  FSet.Options.IfExists := ieReplace;
  Job := RunJob(List);
  AssertEquals('done' + Failures(Job), 5, Job.Counts.Done);
  { another program has the new file of the third track open }
  Held := TFileStream.Create(Job.FileAt(2).Target, fmOpenRead or fmShareExclusive);
  Job.Free;
  try
    Job := RunJob(List);
    try
      AssertEquals('four are made', 4, Job.Counts.Done);
      AssertTrue('the third failed', Job.FileAt(2).State = jsFailed);
      AssertTrue('and says why', JobFileNote(Job.FileAt(2)) <> '');
      for I := 0 to 4 do
        if I <> 2 then AssertTrue(Format('track %d', [I + 1]), Job.FileAt(I).State = jsDone);
    finally
      Job.Free;
    end;
  finally
    Held.Free;
  end;
  AssertEquals('five files and nothing else', 5, FilesBelow(FDir + 'out', ''));
end;

procedure TTestJobs.CancelInAnAlbumLeavesNoHalfFile;
var
  List: TStringArray;
  Job: TConvertJob;
  Way: Integer;
begin
  List := nil;
  MakeFolder('in\album', 12, 60000, List);
  FSet.Options.SampleRate := 192000;
  FSet.Threads := 4;
  { stopped early, in the middle and close to the end }
  for Way := 0 to 2 do
  begin
    Job := TConvertJob.Create(List, FSet);
    try
      Job.Start;
      while (Job.Progress < 0.02 + 0.4 * Way) and not Job.Finished do Sleep(0);
      Job.Cancel;
      Job.WaitFor;
      AssertEquals('none waits or runs', 0, Job.Counts.Waiting + Job.Counts.Running);
      AssertEquals('all are cancelled' + Failures(Job), 12, Job.Counts.Cancelled);
      AssertEquals('no worker is busy', 0, Job.BusyWorkers);
    finally
      Job.Free;
    end;
    AssertEquals('no file is left', 0, FilesBelow(FDir + 'out', ''));
  end;
end;

procedure TTestJobs.AnAlbumMadeAgainIsShown;
var
  List: array of string;
  Job: TConvertJob;
  Albums, Files, MostAlbums, I: Integer;
  DB, SeenDB, FileDB: Double;
  Row: TAlbumRow;
  St: TAlbumJobState;
  SeenRow: Boolean;
begin
  List := nil;
  SetLength(List, 2);
  for I := 0 to 1 do
  begin
    List[I] := FDir + Format('loud\%.2d.wav', [I + 1]);
    WriteWav(Format('loud\%.2d.wav', [I + 1]), I * 44100 * 3, 44100 * 3, True);
  end;
  FSet.Options.SampleRate := 88200;
  FSet.Threads := 2;
  Row := Default(TAlbumRow);
  Row.IsAlbum := True;
  Row.First := 0;
  Row.Count := 2;
  MostAlbums := 0;
  SeenDB := 0;
  FileDB := 0;
  SeenRow := False;
  Job := TConvertJob.Create(List, FSet);
  try
    Job.Start;
    while not Job.Finished do
    begin
      Sleep(1);
      Job.AgainRunning(Albums, Files, DB);
      if Albums > MostAlbums then MostAlbums := Albums;
      AssertEquals('no single file is made again', 0, Files);
      if DB < 0 then SeenDB := DB;
      if Job.FileAt(1).AgainDB < 0 then FileDB := Job.FileAt(1).AgainDB;
      St := AlbumJobState(Job, Row);
      if (St.AgainDB < 0) and St.Bar then SeenRow := True;
    end;
    Job.WaitFor;
    AssertEquals(Failures(Job), 0, Job.Counts.Failed);
    AssertEquals('the album was made a second time', 1, MostAlbums);
    AssertTrue('lowered', Job.FileAt(0).Res.LoweredDB < 0);
    AssertEquals('the job said by how much', Job.FileAt(0).Res.LoweredDB, SeenDB, 1e-9);
    AssertEquals('every file of it knew', Job.FileAt(0).Res.LoweredDB, FileDB, 1e-9);
    AssertTrue('the album row said so while it ran', SeenRow);
    Job.AgainRunning(Albums, Files, DB);
    AssertEquals('nothing after the end', 0, Albums + Files);
    AssertEquals('and the row says it is done', 0.0, AlbumJobState(Job, Row).AgainDB);
    AssertEquals('done, lowered', 'Done, lowered', AlbumJobState(Job, Row).Text);
  finally
    Job.Free;
  end;
end;

initialization
  RegisterTest(TTestJobs);

end.
