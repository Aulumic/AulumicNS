unit TestMainForm;

{ ==============================================================================
  Aulumic Converter tests - TestMainForm
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The window with real jobs, without being shown: a file that is done isn't
  converted again, files that are added take the place of a finished list or
  join one that isn't, and the list says what each file becomes.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, Controls, Forms, fpcunit, testregistry, AuTheme, AuLists, AuControls, ACMainForm,
  ACHandOver, ACJobs, ACWriters;

type

  { TTestMainForm }

  TTestMainForm = class(TTestCase)
  private
    FDir: string;
    FForm: TConverterForm;
    FIni: TMemIniFile;
    FWasClass: UnicodeString;
    procedure MakeWav(const AName: string; ARate: Integer = 44100; ABits: Integer = 16; ATenths: Integer = 1);
    procedure Drop(const ANames: array of string);
    procedure Setting(const AKey: string; AValue: Integer);
    procedure RunJob;
    function List: TAuListView;
    { the text of a cell of the row of a file }
    function Cell(const AName: string; ACol: Integer): string;
    function States: string;
    { the line at the bottom: the sentence and the note }
    function Says(const AText: string): Boolean;
    function Text(const AFile: string): string;
    procedure PutText(const AFile, AText: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AFileThatIsDoneIsNotConvertedAgain;
    procedure NewFilesTakeThePlaceOfAFinishedList;
    procedure NewFilesJoinAListThatIsNotFinished;
    procedure OtherSettingsAskForNewFiles;
    procedure TheWindowStaysWhereItIsWhenAnAlbumGetsItsName;
    procedure TheListSaysWhatEachFileBecomes;
    procedure AFileThatFailedIsChosenAndSaysWhy;
    procedure ASkippedFileSaysSo;
    procedure TheReportIsKeptUntilTheNextStart;
    procedure TheListFollowsAJobWithItsProgressOnTheTaskbar;
    procedure WithAndWithoutRoundedPanes;
    procedure TheExampleIsWhereTheNewFileGoes;
    procedure ClosingDuringAJobAsks;
    procedure AFileThatHasTheFormatIsKept;
    procedure AFileThatHasTheFormatGoesAlong;
    procedure NotEnoughRoomIsAsked;
    procedure FilesThatAreThereNeedNoRoom;
    procedure CoversAskedForLaterAreCopied;
    procedure AtTheLeastSizeNothingLiesOverSomethingElse;
  end;

implementation

uses
  Types, Math, AuForms, ACReport, AuAudioTypes, audiotag, basetag;

const
  COL_ORIGINAL = 1;
  COL_NEW = 2;
  COL_STATE = 3;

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

procedure TTestMainForm.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'AulumicConverterTests-form-' +
    IntToStr(GetProcessID) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir);
  { a converter that is open on this PC hears nothing }
  FWasClass := ReceiverClass;
  ReceiverClass := UnicodeString('AulumicConverterTestReceiver' + IntToStr(GetProcessID));
  FForm := TConverterForm.Create(nil);
  FForm.NoReport := True;
  FIni := TMemIniFile.Create('');
  FIni.WriteInteger('Convert', 'Place', 1);
  FIni.WriteString('Convert', 'Folder', FDir + 'out');
  { a file that is there would be replaced: only the list itself keeps one }
  Setting('IfExists', 1);
end;

procedure TTestMainForm.TearDown;
begin
  FreeAndNil(FForm);
  FreeAndNil(FIni);
  ReceiverClass := FWasClass;
  DeleteTree(FDir);
end;

procedure TTestMainForm.MakeWav(const AName: string; ARate, ABits, ATenths: Integer);
var
  F: TFileStream;
  W: TWavWriter;
  Buf: array of Byte;
  I: Integer;
begin
  Buf := nil;
  SetLength(Buf, (ARate div 10) * ATenths * 2 * (ABits div 8));
  for I := 0 to High(Buf) do Buf[I] := (I * 7) and $0F;
  ForceDirectories(ExtractFilePath(FDir + AName));
  F := TFileStream.Create(FDir + AName, fmCreate);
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
end;

procedure TTestMainForm.Drop(const ANames: array of string);
var
  Paths: array of string;
  I: Integer;
begin
  Paths := nil;
  SetLength(Paths, Length(ANames));
  for I := 0 to High(ANames) do Paths[I] := FDir + ANames[I];
  FForm.OnDropFiles(FForm, Paths);
  FForm.WaitForInfo(5000);
end;

{ a setting of the column, as a person changes it }
procedure TTestMainForm.Setting(const AKey: string; AValue: Integer);
begin
  FIni.WriteInteger('Convert', AKey, AValue);
  FForm.Pane.LoadFrom(FIni);
  FForm.Pane.OnChange(FForm.Pane);
end;

procedure TTestMainForm.RunJob;
begin
  FForm.StartJob;
  if not FForm.Pane.Running then Exit;
  FForm.Job.WaitFor;
  FForm.CheckJob;
end;

function TTestMainForm.List: TAuListView;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to FForm.ComponentCount - 1 do
    if FForm.Components[I] is TAuListView then Exit(TAuListView(FForm.Components[I]));
end;

function TTestMainForm.Cell(const AName: string; ACol: Integer): string;
var
  R: Integer;
  S: string;
begin
  for R := 0 to List.RowCount - 1 do
  begin
    S := '';
    List.OnGetCell(List, R, 0, S);
    if S <> AName then Continue;
    Result := '';
    List.OnGetCell(List, R, ACol, Result);
    Exit;
  end;
  Result := 'no row ' + AName;
end;

{ every row with its state }
function TTestMainForm.States: string;
var
  R: Integer;
  S, T: string;
begin
  Result := '';
  for R := 0 to List.RowCount - 1 do
  begin
    S := '';
    T := '';
    List.OnGetCell(List, R, 0, S);
    List.OnGetCell(List, R, COL_STATE, T);
    Result := Result + S + '=' + T + ' ';
  end;
end;

function TTestMainForm.Says(const AText: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to FForm.ComponentCount - 1 do
    if (FForm.Components[I] is TAuLabel) and (Pos(AText, TAuLabel(FForm.Components[I]).Caption) > 0) then Exit(True);
end;

function TTestMainForm.Text(const AFile: string): string;
var
  F: TFileStream;
begin
  Result := '';
  F := TFileStream.Create(FDir + AFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

procedure TTestMainForm.PutText(const AFile, AText: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(FDir + AFile, fmCreate);
  try
    F.WriteBuffer(AText[1], Length(AText));
  finally
    F.Free;
  end;
end;

procedure TTestMainForm.AFileThatIsDoneIsNotConvertedAgain;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  Drop(['A']);
  AssertTrue('what Start will make', Says('2 files become FLAC files'));
  AssertEquals('no job yet', 'A= 01.wav= 02.wav= ', States);
  RunJob;
  AssertEquals('A=Done 01.wav=Done 02.wav=Done ', States);
  AssertTrue('the album keeps its folder', FileExists(FDir + 'out\A\01.flac'));
  AssertFalse('nothing is left to make', Says('become'));
  { Start again: nothing is touched }
  PutText('out\A\01.flac', 'mine');
  RunJob;
  AssertTrue('it is said', Says('All files in the list are converted already.'));
  AssertEquals('the file is as it was', 'mine', Text('out\A\01.flac'));
  { a new file that is gone is made again, alone }
  DeleteFile(FDir + 'out\A\02.flac');
  RunJob;
  AssertEquals('one file', 1, FForm.Job.Counts.Total);
  AssertTrue('made again', FileExists(FDir + 'out\A\02.flac'));
  AssertEquals('the other one is still as it was', 'mine', Text('out\A\01.flac'));
  AssertEquals('A=Done 01.wav=Done 02.wav=Done ', States);
end;

procedure TTestMainForm.NewFilesTakeThePlaceOfAFinishedList;
begin
  MakeWav('A\01.wav');
  MakeWav('B\01.wav');
  MakeWav('B\02.wav');
  PutText('notes.txt', 'no music');
  Drop(['A\01.wav']);
  RunJob;
  AssertEquals('01.wav=Done ', States);
  Drop(['notes.txt']);
  AssertEquals('nothing came: the list stays', '01.wav=Done ', States);
  AssertTrue('what was left out is said', Says('1 file left out'));
  Drop(['B']);
  AssertEquals('B= 01.wav= 02.wav= ', States);
  AssertEquals('its files', FDir + 'B\01.wav', FForm.Files[0].Path);
  RunJob;
  AssertTrue(FileExists(FDir + 'out\B\02.flac'));
  AssertEquals('only its own files are counted', 2, FForm.Job.Counts.Done);
end;

procedure TTestMainForm.NewFilesJoinAListThatIsNotFinished;
var
  Hold: TFileStream;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  MakeWav('B\01.wav');
  Drop(['A']);
  { another program has a source open }
  Hold := TFileStream.Create(FDir + 'A\02.wav', fmOpenReadWrite or fmShareExclusive);
  try
    RunJob;
    AssertEquals('A=1 failed 01.wav=Done 02.wav=Failed ', States);
    AssertTrue('how it went, and what Start does now',
      Says('1 file converted and checked in 0 s, 1 failed. Start tries the failed one again.'));
    AssertFalse('that has the line to itself', Says('become'));
    PutText('out\A\01.flac', 'mine');
    Drop(['B\01.wav']);
    AssertEquals('each keeps its state', 'A=1 failed 01.wav=Done 02.wav=Failed 01.wav= ', States);
  finally
    Hold.Free;
  end;
  RunJob;
  AssertEquals('A=Done 01.wav=Done 02.wav=Done 01.wav=Done ', States);
  AssertEquals('the failed one and the new one', 2, FForm.Job.Counts.Total);
  AssertEquals('the one that was done is not touched', 'mine', Text('out\A\01.flac'));
  AssertTrue('beside the first', FileExists(FDir + 'out\A\02.flac'));
  AssertTrue('in its own folder', FileExists(FDir + 'out\B\01.flac'));
end;

procedure TTestMainForm.OtherSettingsAskForNewFiles;
begin
  MakeWav('A\01.wav');
  Drop(['A\01.wav']);
  RunJob;
  AssertEquals('01.wav=Done ', States);
  Setting('Format', 2);
  AssertEquals('not done as AIFF', '01.wav= ', States);
  AssertTrue(Says('1 file becomes an AIFF file'));
  Setting('Format', 0);
  AssertEquals('back again: it is done', '01.wav=Done ', States);
  Setting('Threads', 1);
  AssertEquals('that changes no file', '01.wav=Done ', States);
  Setting('Format', 2);
  RunJob;
  AssertTrue(FileExists(FDir + 'out\A\01.aiff'));
  AssertEquals('01.wav=Done ', States);
end;

{ the name in the tags is known a moment after the files are in the list, and
  the rows are made again }
procedure TTestMainForm.TheWindowStaysWhereItIsWhenAnAlbumGetsItsName;
var
  I: Integer;
  T: TTagReader;
  C: TCommonTags;
  S: string;
begin
  for I := 1 to 2 do
  begin
    MakeWav(Format('folder\%d.wav', [I]));
    T := GetFileTagsObject(FDir + Format('folder\%d.wav', [I]));
    try
      C := Default(TCommonTags);
      C.Album := 'The Name';
      T.SetCommonTags(C);
      AssertTrue('tagged', T.UpdateFile);
    finally
      T.Free;
    end;
  end;
  FForm.SetBounds(140, 77, FForm.Width, FForm.Height);
  I := FForm.Top;
  Drop(['folder']);

  S := '';
  List.OnGetCell(List, 0, 0, S);
  AssertEquals('the album has its name', 'The Name', S);
  AssertEquals('the window did not move', I, FForm.Top);
end;

procedure TTestMainForm.TheListSaysWhatEachFileBecomes;
begin
  MakeWav('A\cd.wav');
  MakeWav('A\hires.wav', 192000, 24);
  MakeWav('A\wide.wav', 48000, 32);
  Drop(['A']);
  AssertEquals('WAV 24 / 192', Cell('hires.wav', COL_ORIGINAL));
  AssertEquals('FLAC 24 / 192', Cell('hires.wav', COL_NEW));
  AssertEquals('FLAC has no 32 bit', 'FLAC 24 / 48', Cell('wide.wav', COL_NEW));
  { at most 96 kHz }
  Setting('Rate', 102);
  AssertEquals('FLAC 24 / 96', Cell('hires.wav', COL_NEW));
  AssertEquals('a lower one stays', 'FLAC 16 / 44' + DefaultFormatSettings.DecimalSeparator + '1',
    Cell('cd.wav', COL_NEW));
  Setting('Format', 3);
  AssertEquals('DSF DSD64', Cell('cd.wav', COL_NEW));
end;

procedure TTestMainForm.AFileThatFailedIsChosenAndSaysWhy;
var
  Hold: TFileStream;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  MakeWav('A\03.wav');
  Drop(['A']);
  Hold := TFileStream.Create(FDir + 'A\02.wav', fmOpenReadWrite or fmShareExclusive);
  try
    RunJob;
  finally
    Hold.Free;
  end;
  AssertEquals('one row is chosen', 1, List.SelCount);
  AssertTrue('the file that failed', List.Selected[2]);
  AssertTrue('with the warning sign', FForm.InfoLine.Bad);
  AssertEquals('02.wav: Another program has this file open.', FForm.InfoLine.Text);
  AssertEquals('the whole text, when it is cut off', FForm.InfoLine.Text, FForm.InfoLine.Hint);
  FForm.SelectRow(0);
  AssertEquals('the album', '1 of 3 tracks failed. 02.wav: Another program has this file open.', FForm.InfoLine.Text);
  FForm.SelectRow(1);
  AssertFalse('a file that went well', FForm.InfoLine.Bad);
  { gone meanwhile }
  DeleteFile(FDir + 'A\02.wav');
  RunJob;
  AssertEquals('02.wav: The file isn''t there any more.', FForm.InfoLine.Text);
end;

procedure TTestMainForm.ASkippedFileSaysSo;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  Setting('IfExists', 0);
  ForceDirectories(FDir + 'out\A');
  PutText('out\A\02.flac', 'mine');
  Drop(['A']);
  RunJob;
  AssertEquals('A=Done 01.wav=Done 02.wav=Skipped ', States);
  AssertEquals('mine', Text('out\A\02.flac'));
  AssertTrue('counted', Says('1 file converted and checked in 0 s, 1 skipped.'));
  FForm.SelectRow(2);
  AssertFalse('that is no fault', FForm.InfoLine.Bad);
  AssertEquals('it says why', 1, Pos('Skipped: a file with the new name exists already.', FForm.InfoLine.Text));
end;

procedure TTestMainForm.TheReportIsKeptUntilTheNextStart;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  Drop(['A']);
  AssertFalse('no report yet', FForm.ReportLink.Visible);
  RunJob;
  AssertTrue('it can be opened again', FForm.ReportLink.Visible);
  AssertEquals('CONVERTED (2)', FForm.ReportLines[0]);
  { the list goes on without it }
  MakeWav('B\01.wav');
  Drop(['B']);
  AssertTrue('still there', FForm.ReportLink.Visible);
  AssertEquals('of the job that made it', 5, FForm.ReportLines.Count);
  FForm.StartJob;
  AssertFalse('not while the next one runs', FForm.ReportLink.Visible);
  FForm.Job.WaitFor;
  FForm.CheckJob;
  AssertTrue(FForm.ReportLink.Visible);
  AssertEquals('CONVERTED (1)', FForm.ReportLines[0]);
end;

procedure TTestMainForm.TheListFollowsAJobWithItsProgressOnTheTaskbar;
var
  I: Integer;
begin
  for I := 1 to 60 do MakeWav(Format('A\%.2d.wav', [I]));
  Setting('Threads', 1);
  Drop(['A']);
  { a list of about eight rows }
  List.Align := alNone;
  List.SetBounds(0, 0, 800, 300);
  AssertTrue(IntToStr(List.PageRows), (List.PageRows > 3) and (List.PageRows < 15));
  List.EnsureVisible(0);
  AssertEquals('at the top', 0, List.TopRow);
  AssertEquals('no progress', -1, FForm.Taskbar.Shown);
  FForm.StartJob;
  AssertTrue('progress from the start', FForm.Taskbar.Shown >= 0);
  while not FForm.Job.Finished do
  begin
    FForm.CheckJob;
    Sleep(1);
  end;
  FForm.CheckJob;
  AssertTrue(Format('the last files are in view (row %d is the first)', [List.TopRow]), List.TopRow > 30);
  AssertEquals('gone at the end', -1, FForm.Taskbar.Shown);
end;

{ the example of the Save to tab, and the file a job then makes }
procedure TTestMainForm.TheExampleIsWhereTheNewFileGoes;
begin
  Drop([]);
  AssertTrue('an empty list: ' + FForm.Pane.Example.AsText, Pos('01 Song', FForm.Pane.Example.AsText) > 0);
  MakeWav('Album\a.wav');
  MakeWav('Album\b.wav');
  Drop(['Album\a.wav', 'Album\b.wav']);
  Setting('Place', 2);
  AssertEquals('Album\' + LineEnding + '  a.wav (original)' + LineEnding + '  + Converted\' + LineEnding + '    + a.flac',
    FForm.Pane.Example.AsText);
  RunJob;
  AssertTrue('it is there', FileExists(FDir + 'Album\Converted\a.flac'));
  { a list that is done: still its first file }
  AssertTrue(FForm.Pane.Example.AsText, Pos('+ a.flac', FForm.Pane.Example.AsText) > 0);
  { a file that joins it is the first to be converted }
  AssertTrue(DeleteFile(FDir + 'Album\Converted\a.flac'));
  Setting('Place', 0);
  AssertEquals('Album\' + LineEnding + '  a.wav (original)' + LineEnding + '  + a.flac', FForm.Pane.Example.AsText);
end;

var
  Asked: string;
  Answer: Boolean;

function AskNothing(const ATitle, AMsg, AYes, ANo: string): Boolean;
begin
  Asked := ATitle + '|' + AMsg + '|' + AYes + '|' + ANo;
  Result := Answer;
end;

procedure TTestMainForm.ClosingDuringAJobAsks;
var
  I: Integer;
begin
  for I := 1 to 6 do MakeWav(Format('%d.wav', [I]));
  Drop(['1.wav', '2.wav', '3.wav', '4.wav', '5.wav', '6.wav']);
  ConverterAsk := @AskNothing;
  try
    Asked := '';
    AssertTrue('nothing runs, nothing is asked', FForm.CloseQuery);
    AssertEquals('', Asked);
    FForm.StartJob;
    Answer := False;
    AssertFalse('the window stays', FForm.CloseQuery);
    AssertEquals('Close|Files are still being converted. Stop and close?|Stop and close|Go on converting', Asked);
    AssertFalse('the job goes on', FForm.Job.Cancelled);
    Answer := True;
    AssertFalse('it closes once the job has ended', FForm.CloseQuery);
    AssertTrue('the job stops', FForm.Job.Cancelled);
    FForm.Job.WaitFor;
  finally
    ConverterAsk := nil;
  end;
end;

procedure TTestMainForm.WithAndWithoutRoundedPanes;
var
  Was, Panes: Boolean;
  Ini: TMemIniFile;
  Cards, I: Integer;
begin
  Was := CardsOn;
  Ini := TMemIniFile.Create('');
  try
    for Panes in Boolean do
    begin
      CardsOn := Panes;
      FreeAndNil(FForm);
      FForm := TConverterForm.Create(nil);
      Cards := 0;
      for I := 0 to FForm.ComponentCount - 1 do
        if (FForm.Components[I] is TAuPanel) and TAuPanel(FForm.Components[I]).Card then Inc(Cards);
      if CardsOn then AssertEquals('the list and the settings', 2, Cards)
      else AssertEquals('none', 0, Cards);
      FForm.StoreLook(Ini);
      AssertEquals('kept for the next start', CardsOn, Ini.ReadBool('UI', 'RoundedPanes', not CardsOn));
    end;
  finally
    CardsOn := Was;
    Ini.Free;
  end;
end;

{ a FLAC file to begin with, made by the window itself }
procedure TTestMainForm.AFileThatHasTheFormatIsKept;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  Setting('Place', 0);
  Drop(['A\01.wav']);
  RunJob;
  Drop(['A\01.flac', 'A\02.wav']);
  AssertEquals('Unchanged', Cell('01.flac', COL_NEW));
  AssertTrue('FLAC', Pos('FLAC 16', Cell('02.wav', COL_NEW)) = 1);
  AssertTrue('the sentence', Says('1 file is a FLAC file already and stays as it is.'));
  AssertEquals('the example is of a file that is converted', 'A\' + LineEnding + '  02.wav (original)' + LineEnding +
    '  + 02.flac', FForm.Pane.Example.AsText);
  RunJob;
  AssertEquals('A=Done 01.flac=Kept 02.wav=Done ', States);
  AssertFalse(FileExists(FDir + 'A\01 (2).flac'));
  RunJob;
  AssertTrue('done is done', Says('All files in the list are converted already.'));
  { another setting: the kept file is one to convert }
  Setting('Bits', 2);
  AssertTrue('24 bit', Pos('FLAC 24', Cell('01.flac', COL_NEW)) = 1);
  AssertTrue(Says('2 files become FLAC files'));
end;

procedure TTestMainForm.AFileThatHasTheFormatGoesAlong;
begin
  MakeWav('A\01.wav');
  MakeWav('A\02.wav');
  PutText('A\cover.jpg', 'picture');
  Setting('Format', 1);
  Drop(['A']);
  AssertTrue('the sentence', Says('All 2 files are WAV files already: they are copied unchanged, in '));
  RunJob;
  AssertEquals('A=Copied 01.wav=Copied 02.wav=Copied ', States);
  AssertTrue('byte for byte', Text('A\01.wav') = Text('out\A\01.wav'));
  AssertEquals('the cover too', 'picture', Text('out\A\cover.jpg'));
  AssertTrue('it is said', Says('2 files copied unchanged and checked in '));
  AssertTrue('with the cover', Says(' 1 cover or booklet copied.'));
end;

var
  RoomLeft: Int64;
  RoomAsked: string;

function RoomOf(const AFolder: string): Int64;
begin
  RoomAsked := RoomAsked + AFolder;
  Result := RoomLeft;
end;

procedure TTestMainForm.NotEnoughRoomIsAsked;
var
  Drive: string;
begin
  { 3 s of 192 kHz become 4.6 million bytes each }
  MakeWav('A\01.wav', 192000, 24, 30);
  MakeWav('A\02.wav', 192000, 24, 30);
  Setting('Format', 1);
  Setting('Bits', 3);
  Drop(['A']);
  Drive := UpperCase(ExtractFileDrive(FDir));
  ConverterAsk := @AskNothing;
  ConverterFreeRoom := @RoomOf;
  try
    Asked := '';
    Answer := False;
    RoomAsked := '';
    RoomLeft := 5 * 1024 * 1024;
    RunJob;
    AssertEquals('Not enough room|The new files need about 9 MB, and drive ' + Drive +
      ' has 5 MB free. Start anyway?|Start anyway|Cancel', Asked);
    AssertEquals('the drive is asked once, by a folder on it', FDir + 'out\A\', RoomAsked);
    AssertTrue('no job was started', FForm.Job = nil);
    AssertFalse(DirectoryExists(FDir + 'out'));
    { enough, or no answer: no question }
    Asked := '';
    RoomLeft := 10 * 1024 * 1024;
    AssertTrue('the first file', DeleteFile(FDir + 'A\02.wav'));
    RunJob;
    AssertEquals('', Asked);
    AssertTrue(FileExists(FDir + 'out\A\01.wav'));
    Setting('Bits', 2);
    Setting('Rate', 7);
    RoomLeft := -1;
    RunJob;
    AssertEquals('a drive that gives no answer', '', Asked);
    { a file that is done already needs no room any more }
    RoomLeft := 1000;
    RunJob;
    AssertEquals('only the one that failed is left, and its size is known', True, Pos('need about 6 MB', Asked) > 0);
    Asked := '';
    Answer := True;
    RunJob;
    AssertTrue('asked', Asked <> '');
    AssertTrue('and started', FForm.Job.Counts.Failed = 1);
    { nor one that stays as it is }
    Asked := '';
    Setting('Place', 0);
    Setting('Rate', 0);
    Setting('Bits', 0);
    MakeWav('A\02.wav', 192000, 24, 30);
    RunJob;
    AssertEquals('', Asked);
    AssertEquals('A=Kept 01.wav=Kept 02.wav=Kept ', States);
  finally
    ConverterAsk := nil;
    ConverterFreeRoom := nil;
  end;
end;

procedure TTestMainForm.FilesThatAreThereNeedNoRoom;
begin
  MakeWav('A\01.wav', 192000, 24, 30);
  MakeWav('A\02.wav', 192000, 24, 30);
  Setting('Format', 1);
  Setting('Bits', 3);
  ForceDirectories(FDir + 'out\A');
  PutText('out\A\01.wav', 'there');
  Drop(['A']);
  ConverterAsk := @AskNothing;
  ConverterFreeRoom := @RoomOf;
  try
    { room for one file of the two }
    RoomLeft := 5 * 1024 * 1024;
    Answer := False;
    Asked := '';
    Setting('IfExists', 2);
    RunJob;
    AssertTrue('the first one gets a number: ' + Asked, Pos('need about 9 MB', Asked) > 0);
    Asked := '';
    Setting('IfExists', 0);
    RunJob;
    AssertEquals('the first one is skipped', '', Asked);
    AssertEquals('there', Text('out\A\01.wav'));
    AssertTrue(FileExists(FDir + 'out\A\02.wav'));
  finally
    ConverterAsk := nil;
    ConverterFreeRoom := nil;
  end;
end;

procedure TTestMainForm.CoversAskedForLaterAreCopied;
begin
  MakeWav('A\01.wav');
  PutText('A\cover.jpg', #$FF#$D8'a picture');
  Setting('CopyExtras', 0);
  Drop(['A']);
  RunJob;
  AssertTrue(FileExists(FDir + 'out\A\01.flac'));
  AssertFalse(FileExists(FDir + 'out\A\cover.jpg'));
  PutText('out\A\01.flac', 'mine');
  Setting('CopyExtras', 1);
  RunJob;
  AssertTrue('Start copies them', FileExists(FDir + 'out\A\cover.jpg'));
  AssertTrue(Says('The files are converted already. 1 cover or booklet copied.'));
  AssertEquals('and nothing else', 'mine', Text('out\A\01.flac'));
  { done is done: one that is taken out stays out }
  DeleteFile(FDir + 'out\A\cover.jpg');
  RunJob;
  AssertTrue(Says('All files in the list are converted already.'));
  AssertFalse(FileExists(FDir + 'out\A\cover.jpg'));
end;

{ the window and its report, as small as they can be made: no control over
  another one beside it, none beyond the edge of what it is in }
procedure TTestMainForm.AtTheLeastSizeNothingLiesOverSomethingElse;

  { (an empty text covers nothing) }
  function Seen(C: TControl): Boolean;
  begin
    Result := C.Visible and (C.Width > 0) and (C.Height > 0) and not ((C is TAuLabel) and (TAuLabel(C).Caption = ''));
  end;

  procedure LookIn(P: TWinControl; const AName: string);
  var
    I, K: Integer;
    C, D: TControl;
    R: TRect;
  begin
    for I := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[I];
      if not Seen(C) then Continue;
      if (C.Left < -1) or (C.Left + C.Width > P.ClientWidth + 1) then
        Fail(Format('%s: %s "%s" at %d, %d wide, in %d', [AName, C.ClassName, C.Hint, C.Left, C.Width, P.ClientWidth]));
      for K := I + 1 to P.ControlCount - 1 do
      begin
        D := P.Controls[K];
        if not Seen(D) or (C.Align = alClient) or (D.Align = alClient) then Continue;
        if Types.IntersectRect(R, C.BoundsRect, D.BoundsRect) and (R.Right - R.Left > 2) and (R.Bottom - R.Top > 2) then
          Fail(Format('%s: %s "%s" (%d,%d %dx%d) and %s "%s" (%d,%d %dx%d)', [AName, C.ClassName, C.Hint, C.Left, C.Top,
            C.Width, C.Height, D.ClassName, D.Hint, D.Left, D.Top, D.Width, D.Height]));
      end;
      if (C is TWinControl) and not (C is TAuScrollBox) then LookIn(TWinControl(C), AName);
    end;
  end;

  procedure Check(AForm: TForm; const AName: string);
  begin
    AForm.Show;
    AForm.SetBounds(AForm.Left, AForm.Top, Max(100, AForm.Constraints.MinWidth), Max(100, AForm.Constraints.MinHeight));
    Application.ProcessMessages;
    LookIn(AForm, AName);
  end;

var
  Lines: TStringList;
  F: TReportForm;
begin
  Check(FForm, 'The converter');
  Lines := TStringList.Create;
  F := nil;
  try
    Lines.Add('A line');
    F := TReportForm.CreateReport(nil, Lines, '1 file converted', Lines);
    Check(F, 'The report');
  finally
    F.Free;
    Lines.Free;
  end;
end;

initialization
  RegisterTest(TTestMainForm);

end.
