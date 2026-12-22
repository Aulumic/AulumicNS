unit TestProperties;

{$mode ObjFPC}{$H+}

{ ==============================================================================
  AulumicNS tests - TestProperties
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Tags page of the Properties window with made-up records (no file is
  read or written): one file shows its values; several files show a value
  they share and "Varies" where they differ; Title and Track
  cannot be set for several files at once; a text typed into a field goes to
  every selected file and to no other, and marks only those as changed; a
  field left alone changes nothing. The Work field among them. The box of the
  pre-emphasis mark: ticked, empty or a dash, and what a click does.
  =============================================================================}

interface

uses
  Classes, SysUtils, Forms, fpcunit, testregistry, AuForms, AuTagLoader, AuPropertiesForm;

type
  TTestProperties = class(TTestCase)
  private
    FForm: TAuForm;
    FJobs: Integer;          // jobs handed to the tag writer
    function Rec(I: Integer): PTagEditNodeData;
    procedure TakeJobs(ABatchList: TList);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure OneFileShowsItsValues;
    procedure SeveralFilesShowWhatTheyShare;
    procedure TitleAndTrackAreNotForSeveralFiles;
    procedure ATypedValueGoesToEverySelectedFile;
    procedure AFieldLeftAloneChangesNothing;
    procedure AnEmptiedFieldClearsTheValue;
    procedure AnEmptyVariesFieldLeavesEachValue;
    procedure AVariesFieldEmptiedAgainGivesEachValueBack;
    procedure ATypedTotalIsKept;
    procedure TextThatIsNoNumberLeavesTheNumber;
    procedure TheFolderOfAFileEndsWithADelimiter;
    procedure TheInspectorSumsUpSeveralFiles;
    procedure ThePreEmphasisBoxShowsAndSetsTheMark;
    procedure ACueTrackKeepsItsMark;
    procedure AFilesMarkIsReadIntoTheEditor;
    procedure TheDashComesBackToEachFilesOwnMark;
    procedure SaveAsksBeforeFilesGetTheMark;
  end;

implementation

uses
  uAppStrings, uEngineStateManager, uMetadataPayloads, TestHelpers;

{ three tracks of one album: the first two are one work, the third another;
  the composer differs on the third }
procedure TTestProperties.SetUp;
const
  TITLES: array[0..2] of string = ('Symphony No. 5: I. Allegro', 'Symphony No. 5: II. Andante', 'Overture');
  WORKS: array[0..2] of string = ('Symphony No. 5', 'Symphony No. 5', 'Egmont');
var
  Data: TList;
  D: PTagEditNodeData;
  I: Integer;
begin
  FJobs := 0;
  AppStateManager.OnEnqueueMetadataBatch := @TakeJobs;
  Data := TList.Create;
  for I := 0 to 2 do
  begin
    New(D);
    D^ := Default(TTagEditNodeData);
    D^.FilePath := Format('C:\No Such Folder\%.2d.flac', [I + 1]);
    D^.Current.Title := TITLES[I];
    D^.Current.Artist := 'An Orchestra';
    D^.Current.AlbumArtist := 'An Orchestra';
    D^.Current.Album := 'The Album';
    D^.Current.Genre := 'Classical';
    D^.Current.Composer := 'Beethoven';
    D^.Current.Work := WORKS[I];
    D^.Current.Track := I + 1;
    D^.Current.Disc := 1;
    D^.Current.DateStr := '1977';
    D^.Current.PreEmphasis := I = 2;
    D^.Original := D^.Current;
    Data.Add(D);
  end;
  FForm := CreatePropertiesForm(nil, Data, nil);
  Data.Free;                 // (nil when the form took the list over)
end;

procedure TTestProperties.TearDown;
begin
  FreeAndNil(FForm);
  AppStateManager.OnEnqueueMetadataBatch := nil;
end;

{ the tag writer of the tests: counts the jobs a save hands over and frees
  them, as the writer does when it is done }
procedure TTestProperties.TakeJobs(ABatchList: TList);
var
  I: Integer;
begin
  for I := 0 to ABatchList.Count - 1 do
  begin
    Inc(FJobs);
    Dispose(PMetadataJob(ABatchList[I]));
  end;
end;

function TTestProperties.Rec(I: Integer): PTagEditNodeData;
begin
  Result := PropertiesRecord(FForm, I);
  AssertTrue('Record ' + IntToStr(I), Result <> nil);
end;

procedure TTestProperties.OneFileShowsItsValues;
begin
  PropertiesSelectRows(FForm, [1]);
  AssertEquals('Symphony No. 5: II. Andante', PropertiesFieldText(FForm, 'Title'));
  AssertEquals('The Album', PropertiesFieldText(FForm, 'Album'));
  AssertEquals('Beethoven', PropertiesFieldText(FForm, 'Composer'));
  AssertEquals('Symphony No. 5', PropertiesFieldText(FForm, 'Work'));
  AssertEquals('2', PropertiesFieldText(FForm, 'Track'));
  AssertEquals('1977', PropertiesFieldText(FForm, 'Year'));
  AssertEquals('No hint for one file', '', PropertiesFieldHint(FForm, 'Work'));
  AssertTrue('The title of one file can be edited', PropertiesFieldEnabled(FForm, 'Title'));
end;

procedure TTestProperties.SeveralFilesShowWhatTheyShare;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  AssertEquals('A value all share', 'The Album', PropertiesFieldText(FForm, 'Album'));
  AssertEquals('No hint then', '', PropertiesFieldHint(FForm, 'Album'));
  AssertEquals('The work differs: the field is empty', '', PropertiesFieldText(FForm, 'Work'));
  AssertEquals('And says so', LBL_MULTIPLE_VALUES, PropertiesFieldHint(FForm, 'Work'));
  AssertTrue('It can be edited', PropertiesFieldEnabled(FForm, 'Work'));

  { the two movements alone share their work }
  PropertiesSelectRows(FForm, [0, 1]);
  AssertEquals('Symphony No. 5', PropertiesFieldText(FForm, 'Work'));
  AssertEquals('', PropertiesFieldHint(FForm, 'Work'));
end;

procedure TTestProperties.TitleAndTrackAreNotForSeveralFiles;
begin
  PropertiesSelectRows(FForm, [0, 1]);
  AssertFalse('Title', PropertiesFieldEnabled(FForm, 'Title'));
  AssertFalse('Track', PropertiesFieldEnabled(FForm, 'Track'));
  AssertEquals(LBL_UNIQUE_PER_TRACK, PropertiesFieldHint(FForm, 'Title'));
  AssertEquals('The title field is empty', '', PropertiesFieldText(FForm, 'Title'));
  { typing there changes no file }
  PropertiesTypeField(FForm, 'Title', 'One Title For All');
  AssertEquals('Symphony No. 5: I. Allegro', Rec(0)^.Current.Title);
  AssertEquals('Symphony No. 5: II. Andante', Rec(1)^.Current.Title);
  AssertFalse('Nothing is marked as changed', Rec(0)^.IsModified or Rec(1)^.IsModified);
end;

procedure TTestProperties.ATypedValueGoesToEverySelectedFile;
begin
  PropertiesSelectRows(FForm, [0, 1]);
  PropertiesTypeField(FForm, 'Work', 'Symphony No. 5 in C minor, Op. 67');
  AssertEquals('The first', 'Symphony No. 5 in C minor, Op. 67', Rec(0)^.Current.Work);
  AssertEquals('The second', 'Symphony No. 5 in C minor, Op. 67', Rec(1)^.Current.Work);
  AssertEquals('Not the file that was not selected', 'Egmont', Rec(2)^.Current.Work);
  AssertTrue('The two are marked as changed', Rec(0)^.IsModified and Rec(1)^.IsModified);
  AssertFalse('The third is not', Rec(2)^.IsModified);
  AssertEquals('What was loaded is kept to compare with', 'Symphony No. 5', Rec(0)^.Original.Work);
  AssertEquals('The other fields stay', 'Beethoven', Rec(0)^.Current.Composer);
  AssertEquals('The titles too', 'Symphony No. 5: II. Andante', Rec(1)^.Current.Title);

  { a field that showed "multiple values": one value for all }
  PropertiesSelectRows(FForm, [0, 1, 2]);
  AssertEquals(LBL_MULTIPLE_VALUES, PropertiesFieldHint(FForm, 'Work'));
  PropertiesTypeField(FForm, 'Work', 'One Work');
  AssertEquals('One Work', Rec(0)^.Current.Work);
  AssertEquals('One Work', Rec(2)^.Current.Work);
  PropertiesSelectRows(FForm, [0, 1, 2]);
  AssertEquals('Shared now', 'One Work', PropertiesFieldText(FForm, 'Work'));
  AssertEquals('No hint any more', '', PropertiesFieldHint(FForm, 'Work'));

  { typed back to what the file had: not changed any more }
  PropertiesSelectRows(FForm, [2]);
  PropertiesTypeField(FForm, 'Work', 'Egmont');
  AssertFalse('Back to the loaded value', Rec(2)^.IsModified);
end;

procedure TTestProperties.AFieldLeftAloneChangesNothing;
var
  I: Integer;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  PropertiesSelectRows(FForm, [0]);
  PropertiesSelectRows(FForm, [1, 2]);
  PropertiesSelectRows(FForm, [0, 1, 2]);
  for I := 0 to 2 do
    AssertFalse('Selecting files changes none of them', Rec(I)^.IsModified);
  AssertEquals('Symphony No. 5', Rec(0)^.Current.Work);
  AssertEquals('Egmont', Rec(2)^.Current.Work);
  { another field edited: the works that differ stay as they are }
  PropertiesTypeField(FForm, 'Genre', 'Orchestral');
  AssertEquals('Orchestral', Rec(2)^.Current.Genre);
  AssertEquals('Symphony No. 5', Rec(1)^.Current.Work);
  AssertEquals('Egmont', Rec(2)^.Current.Work);
end;

procedure TTestProperties.AnEmptiedFieldClearsTheValue;
begin
  PropertiesSelectRows(FForm, [0, 1]);
  PropertiesTypeField(FForm, 'Work', '');
  AssertEquals('The first', '', Rec(0)^.Current.Work);
  AssertEquals('The second', '', Rec(1)^.Current.Work);
  AssertTrue('Marked as changed', Rec(0)^.IsModified and Rec(1)^.IsModified);
  AssertEquals('The third keeps its work', 'Egmont', Rec(2)^.Current.Work);
end;

{ a field that shows "Varies" is empty on the screen: a change that leaves it
  empty (a key with nothing to delete) is no wish to empty every file }
procedure TTestProperties.AnEmptyVariesFieldLeavesEachValue;
var
  I: Integer;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  AssertEquals(LBL_MULTIPLE_VALUES, PropertiesFieldHint(FForm, 'Work'));
  PropertiesTypeField(FForm, 'Work', '');
  AssertEquals('The first', 'Symphony No. 5', Rec(0)^.Current.Work);
  AssertEquals('The second', 'Symphony No. 5', Rec(1)^.Current.Work);
  AssertEquals('The third', 'Egmont', Rec(2)^.Current.Work);
  for I := 0 to 2 do
    AssertFalse('Nothing is marked as changed', Rec(I)^.IsModified);
  AssertEquals('The field still says so', LBL_MULTIPLE_VALUES, PropertiesFieldHint(FForm, 'Work'));
end;

{ a text typed into such a field and taken out again: every file has the
  value it had when the files were selected, an edit made before included }
procedure TTestProperties.AVariesFieldEmptiedAgainGivesEachValueBack;
begin
  PropertiesSelectRows(FForm, [2]);
  PropertiesTypeField(FForm, 'Work', 'Egmont, Op. 84');
  PropertiesSelectRows(FForm, [0, 1, 2]);
  PropertiesTypeField(FForm, 'Work', 'X');
  AssertEquals('Typed: one value for all', 'X', Rec(0)^.Current.Work);
  PropertiesTypeField(FForm, 'Work', '');
  AssertEquals('The first', 'Symphony No. 5', Rec(0)^.Current.Work);
  AssertEquals('The second', 'Symphony No. 5', Rec(1)^.Current.Work);
  AssertEquals('The third keeps its earlier edit', 'Egmont, Op. 84', Rec(2)^.Current.Work);
  AssertFalse('The first two are as loaded', Rec(0)^.IsModified or Rec(1)^.IsModified);
  AssertTrue('The third is still changed', Rec(2)^.IsModified);
  AssertEquals(LBL_MULTIPLE_VALUES, PropertiesFieldHint(FForm, 'Work'));
  { a value typed after that goes to all again }
  PropertiesTypeField(FForm, 'Work', 'One Work');
  AssertEquals('One Work', Rec(1)^.Current.Work);
  AssertEquals('One Work', Rec(2)^.Current.Work);
end;

{ '1/2' in Disc, '5/12' in Track: the number and the total }
procedure TTestProperties.ATypedTotalIsKept;
begin
  PropertiesSelectRows(FForm, [0, 1]);
  PropertiesTypeField(FForm, 'Disc', '1/2');
  AssertEquals('The disc stays 1', 1, Rec(0)^.Current.Disc);
  AssertEquals('Its total', 2, Rec(0)^.Current.DiscTotal);
  AssertEquals('In the second file too', 2, Rec(1)^.Current.DiscTotal);
  AssertTrue('A total alone is a change', Rec(0)^.IsModified and Rec(1)^.IsModified);
  AssertEquals('Not the third', 0, Rec(2)^.Current.DiscTotal);
  PropertiesSelectRows(FForm, [0, 1]);
  AssertEquals('Shown as typed', '1/2', PropertiesFieldText(FForm, 'Disc'));

  PropertiesSelectRows(FForm, [2]);
  PropertiesTypeField(FForm, 'Track', '7/12');
  AssertEquals(7, Rec(2)^.Current.Track);
  AssertEquals(12, Rec(2)^.Current.TrackTotal);
  { the number taken out in front of the total: the number stays }
  PropertiesTypeField(FForm, 'Track', '/12');
  AssertEquals('Still 7', 7, Rec(2)^.Current.Track);
  { the total taken out again }
  PropertiesTypeField(FForm, 'Track', '3');
  AssertEquals('Back to the track it had', 3, Rec(2)^.Current.Track);
  AssertEquals(0, Rec(2)^.Current.TrackTotal);
  AssertFalse('As loaded', Rec(2)^.IsModified);
end;

{ 'CD1' is no number: the files keep the number they have; only an empty
  field takes it away }
procedure TTestProperties.TextThatIsNoNumberLeavesTheNumber;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  PropertiesTypeField(FForm, 'Disc', 'CD1');
  AssertEquals('The first', 1, Rec(0)^.Current.Disc);
  AssertEquals('The third', 1, Rec(2)^.Current.Disc);
  AssertFalse('Nothing changed', Rec(0)^.IsModified or Rec(2)^.IsModified);
  PropertiesTypeField(FForm, 'Disc', '2');
  AssertEquals(2, Rec(1)^.Current.Disc);
  PropertiesTypeField(FForm, 'Disc', '');
  AssertEquals('Emptied: no disc number', 0, Rec(1)^.Current.Disc);
  AssertTrue(Rec(1)^.IsModified);
end;

{ what "Open folder" hands to Explorer for a file's folder }
procedure TTestProperties.TheFolderOfAFileEndsWithADelimiter;
begin
  AssertEquals('m:\music\album\', FolderOfFile('m:\music\album\01 - Track.flac'));
  AssertEquals('A file in a drive''s root', 'm:\', FolderOfFile('m:\track.flac'));
  AssertEquals('No folder', '', FolderOfFile('track.flac'));
end;

{ the test's files are in no library: the summary names them as such and
  shows what the editor holds, also a value typed a moment ago }
procedure TTestProperties.TheInspectorSumsUpSeveralFiles;
var
  S: string;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  S := PropertiesInspectorText(FForm);
  AssertTrue('The number of tracks: ' + S, Pos(INS_LBL_TRACKS_SELECTED + '3', S) > 0);
  AssertTrue('None is in a library', Pos(INS_LBL_NOT_IN_LIBRARY + '3', S) > 0);
  AssertTrue('The format', Pos(INS_LBL_FORMAT + 'FLAC', S) > 0);
  AssertTrue('One folder', Pos(INS_LBL_FOLDER_PATH + 'C:\No Such Folder', S) > 0);
  AssertTrue('The album all share', Pos(INS_LBL_ALBUM + 'The Album', S) > 0);
  AssertTrue('The year', Pos(INS_LBL_YEAR + '1977', S) > 0);
  AssertTrue('No size without a library record', Pos(INS_LBL_TOTAL_FILE_SIZE, S) = 0);

  PropertiesSelectRows(FForm, [2]);
  PropertiesTypeField(FForm, 'Genre', 'Overtures');
  PropertiesSelectRows(FForm, [0, 1, 2]);
  S := PropertiesInspectorText(FForm);
  AssertTrue('Two genres with their counts: ' + S, Pos(INS_LBL_GENRE + 'Classical (2), Overtures (1)', S) > 0);
end;


{ one file: its mark; several: a dash where they differ, and a click marks
  them all; a second click takes the mark away again, and a file back at its
  first value is no longer counted as changed }
procedure TTestProperties.ThePreEmphasisBoxShowsAndSetsTheMark;
var
  C, M, E: Boolean;
begin
  PropertiesSelectRows(FForm, [2]);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('The marked file', C and not M and E);
  PropertiesSelectRows(FForm, [0]);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('An unmarked file', (not C) and (not M) and E);
  PropertiesSelectRows(FForm, [0, 1]);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('Two unmarked files', (not C) and (not M));

  PropertiesSelectRows(FForm, [0, 1, 2]);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('They differ: a dash', M and E);
  AssertFalse('Showing it changed nothing', Rec(0)^.IsModified or Rec(2)^.IsModified);
  PropertiesClickPreEmphasis(FForm);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('A click ticks it', C and not M);
  AssertTrue('Every file marked', Rec(0)^.Current.PreEmphasis and Rec(1)^.Current.PreEmphasis and
    Rec(2)^.Current.PreEmphasis);
  AssertTrue('The two that were not are changed', Rec(0)^.IsModified and Rec(1)^.IsModified);
  AssertFalse('The one that was is not', Rec(2)^.IsModified);

  PropertiesClickPreEmphasis(FForm);
  AssertFalse('A second click takes the mark away', Rec(0)^.Current.PreEmphasis or Rec(1)^.Current.PreEmphasis or
    Rec(2)^.Current.PreEmphasis);
  AssertFalse('The first two are back as they were', Rec(0)^.IsModified or Rec(1)^.IsModified);
  AssertTrue('The third is changed now', Rec(2)^.IsModified);
end;

{ a track of a cue sheet: its mark is shown, the box cannot be changed }
procedure TTestProperties.ACueTrackKeepsItsMark;
var
  Data: TList;
  D: PTagEditNodeData;
  C, M, E: Boolean;
begin
  FreeAndNil(FForm);
  Data := TList.Create;
  New(D);
  D^ := Default(TTagEditNodeData);
  D^.FilePath := 'C:\No Such Folder\Album|02.flac';
  D^.Current.Title := 'Track 2';
  D^.Current.PreEmphasis := True;
  D^.Original := D^.Current;
  Data.Add(D);
  FForm := CreatePropertiesForm(nil, Data, nil);
  Data.Free;
  PropertiesSelectRows(FForm, [0]);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('Its mark is shown', C);
  AssertFalse('It cannot be changed', E);
  PropertiesClickPreEmphasis(FForm);
  AssertTrue('A click does nothing', Rec(0)^.Current.PreEmphasis);
  AssertFalse('Nothing changed', Rec(0)^.IsModified);
end;

{ files that differ: dash, all marked, none marked, and the dash again with
  each file's own mark, nothing changed }
procedure TTestProperties.TheDashComesBackToEachFilesOwnMark;
var
  C, M, E: Boolean;
begin
  PropertiesSelectRows(FForm, [0, 1, 2]);
  PropertiesClickPreEmphasis(FForm);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('all marked', C and not M and Rec(0)^.Current.PreEmphasis and Rec(1)^.Current.PreEmphasis);
  PropertiesClickPreEmphasis(FForm);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('none marked', (not C) and (not M) and not Rec(2)^.Current.PreEmphasis);
  PropertiesClickPreEmphasis(FForm);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertTrue('the dash again', M);
  AssertFalse('the first two without', Rec(0)^.Current.PreEmphasis or Rec(1)^.Current.PreEmphasis);
  AssertTrue('the third with its mark', Rec(2)^.Current.PreEmphasis);
  AssertFalse('nothing changed', Rec(0)^.IsModified or Rec(1)^.IsModified or Rec(2)^.IsModified);
  PropertiesClickPreEmphasis(FForm);
  AssertTrue('and round again: all marked', Rec(0)^.Current.PreEmphasis and Rec(2)^.Current.PreEmphasis);
  { one file: two states only }
  PropertiesSelectRows(FForm, [0]);
  PropertiesClickPreEmphasis(FForm);
  PropertiesClickPreEmphasis(FForm);
  PropertiesPreEmphasis(FForm, C, M, E);
  AssertFalse('one file has no dash', M);
 end;

var
  AskedFor: Integer;
  AskAnswer: Boolean;

function AnswerMark(ACount: Integer): Boolean;
begin
  AskedFor := ACount;
  Result := AskAnswer;
end;

{ Save asks before files get the mark; No saves them without it }
procedure TTestProperties.SaveAsksBeforeFilesGetTheMark;
begin
  PropertiesAskMark := @AnswerMark;
  try
    { No: the two keep no mark, and nothing else of theirs changed }
    AskedFor := 0;
    AskAnswer := False;
    PropertiesSelectRows(FForm, [0, 1]);
    PropertiesClickPreEmphasis(FForm);
    PropertiesClickSave(FForm);
    AssertEquals('asked for two files', 2, AskedFor);
    AssertFalse('No: not marked', Rec(0)^.Current.PreEmphasis or Rec(1)^.Current.PreEmphasis);
    AssertFalse('nor changed', Rec(0)^.IsModified or Rec(1)^.IsModified);
    AssertEquals('No: nothing for the tag writer', 0, FJobs);
    { Yes: marked }
    AskedFor := 0;
    AskAnswer := True;
    PropertiesSelectRows(FForm, [0, 1]);     // (Save closes the window; here it shows the files again)
    PropertiesClickPreEmphasis(FForm);
    PropertiesClickSave(FForm);
    AssertEquals(2, AskedFor);
    AssertTrue('Yes: marked', Rec(0)^.Current.PreEmphasis and Rec(1)^.Current.PreEmphasis);
    AssertEquals('Yes: a job for each file', 2, FJobs);
    { taking a mark away asks nothing (a new window: Save closes one) }
    TearDown;
    SetUp;
    AskedFor := 0;
    PropertiesSelectRows(FForm, [2]);
    PropertiesClickPreEmphasis(FForm);
    PropertiesClickSave(FForm);
    AssertEquals('not asked', 0, AskedFor);
    AssertFalse(Rec(2)^.Current.PreEmphasis);
    { another field alone asks nothing }
    PropertiesSelectRows(FForm, [1]);
    PropertiesTypeField(FForm, 'Genre', 'Symphonic');
    PropertiesClickSave(FForm);
    AssertEquals('still not asked', 0, AskedFor);
  finally
    PropertiesAskMark := nil;
  end;
end;

{ the record the editor gets from a file carries the file's mark }
procedure TTestProperties.AFilesMarkIsReadIntoTheEditor;
var
  Dir: string;
  D: PTagEditNodeData;
begin
  Dir := CreateTestDir;
  try
    WritePatternWav(Dir + 'marked.wav', 1000);
    AddWavId3Tag(Dir + 'marked.wav', ['TIT2', 'Marked', 'TXXX', 'PRE_EMPHASIS'#0'1']);
    WritePatternWav(Dir + 'plain.wav', 1000);
    AddWavId3Tag(Dir + 'plain.wav', ['TIT2', 'Plain']);
    D := ReadTagRecord(Dir + 'marked.wav');
    try
      AssertTrue('Marked', D^.Current.PreEmphasis);
      AssertTrue('As loaded', D^.Original.PreEmphasis);
    finally
      Dispose(D);
    end;
    D := ReadTagRecord(Dir + 'plain.wav');
    try
      AssertFalse('Not marked', D^.Current.PreEmphasis);
    finally
      Dispose(D);
    end;
  finally
    RemoveTestTree(Dir);
  end;
end;

initialization
  RegisterTest(TTestProperties);

end.
