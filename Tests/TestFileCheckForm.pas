unit TestFileCheckForm;

{ ==============================================================================
  AulumicNS tests - TestFileCheckForm
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Check files window: the lines above its list, the list's cells and its
  order by a click on a heading, what Copy list gives, and a real check of a
  few files from the start to the list (one check at a time; closing it while
  it runs stops it).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, fpcunit, testregistry, AuForms, AuFileCheck, AuFileCheckForm, TestHelpers;

type
  TTestFileCheckForm = class(TTestCase)
  private
    FDir: string;
    function WaitForList(AMs: Integer): Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheLinesAboveTheListSayWhatWasFound;
    procedure TheListSortsByAClickOnAHeading;
    procedure CopyListGivesAFindingAndItsFileALine;
    procedure ARealCheckEndsInItsList;
    procedure OneCheckRunsAtATimeAndClosingStopsIt;
  end;

implementation

function Finding(const APath: string; AKind: TFileCheckKind; AFrames: Integer; AAt: Double): TFileCheckFinding;
begin
  Result := Default(TFileCheckFinding);
  Result.Path := APath;
  Result.Res.Kind := AKind;
  Result.Res.DamagedFrames := AFrames;
  Result.Res.DamageAt := AAt;
end;

procedure TTestFileCheckForm.SetUp;
begin
  FDir := CreateTestDir;
end;

procedure TTestFileCheckForm.TearDown;
begin
  CloseFileCheckWindow;
  FileCheckBusy := nil;
  RemoveTestDir(FDir);
end;

function TTestFileCheckForm.WaitForList(AMs: Integer): Boolean;
var
  Waited: Integer;
begin
  Waited := 0;
  while FileCheckRunning and (Waited < AMs) do
  begin
    Application.ProcessMessages;
    Sleep(20);
    Inc(Waited, 20);
  end;
  Result := not FileCheckRunning;
end;

procedure TTestFileCheckForm.TheLinesAboveTheListSayWhatWasFound;
var
  F: TAuForm;
  Sub: string;
begin
  F := CreateFileCheckResults(nil, [Finding('C:\M\A\1.flac', fcDamaged, 2, 761),
    Finding('C:\M\B\2.wav', fcCutShort, 0, -1), Finding('C:\M\C\3.ape', fcCannotRead, 0, -1)], 10, 13, False);
  try
    AssertEquals('3 files need a look', FileCheckHeadText(F, Sub));
    AssertEquals('10 files are fine. No file was changed.', Sub);
    AssertEquals('Every finding is a line', 3, FileCheckRowCount(F));
  finally
    F.Free;
  end;
  F := CreateFileCheckResults(nil, [Finding('C:\M\A\1.flac', fcDamaged, 1, -1)], 12, 20, True);
  try
    AssertEquals('1 file needs a look', FileCheckHeadText(F, Sub));
    AssertEquals('A stopped check says how far it came',
      '12 files are fine. Stopped after 13 of 20 files. No file was changed.', Sub);
  finally
    F.Free;
  end;
  F := CreateFileCheckResults(nil, [], 1, 1, False);
  try
    AssertEquals('No file needs a look', FileCheckHeadText(F, Sub));
    AssertEquals('1 file is fine. No file was changed.', Sub);
    AssertEquals('An empty list', 0, FileCheckRowCount(F));
  finally
    F.Free;
  end;
  F := CreateFileCheckResults(nil, [], 4, 4, True);
  try
    FileCheckHeadText(F, Sub);
    AssertEquals('Stopped at the very end: nothing to say about it',
      '4 files are fine. No file was changed.', Sub);
  finally
    F.Free;
  end;
end;

procedure TTestFileCheckForm.TheListSortsByAClickOnAHeading;
var
  F: TAuForm;
begin
  F := CreateFileCheckResults(nil, [Finding('C:\M\B\zeta.flac', fcCannotRead, 0, -1),
    Finding('C:\M\C\alpha.flac', fcDamaged, 1, 5), Finding('C:\M\A\mid.flac', fcCutShort, 0, -1)], 0, 3, False);
  try
    AssertEquals('In the order found', 'zeta.flac', FileCheckCell(F, 0, 1));
    AssertEquals('The folder column', 'C:\M\B', FileCheckCell(F, 0, 2));
    AssertEquals('What was found', 'Cannot be read', FileCheckCell(F, 0, 0));
    FileCheckSort(F, 1);
    AssertEquals('By file', 'alpha.flac', FileCheckCell(F, 0, 1));
    AssertEquals('By file', 'zeta.flac', FileCheckCell(F, 2, 1));
    FileCheckSort(F, 1);
    AssertEquals('A second click: backwards', 'zeta.flac', FileCheckCell(F, 0, 1));
    FileCheckSort(F, 2);
    AssertEquals('By folder', 'C:\M\A', FileCheckCell(F, 0, 2));
    AssertEquals('By folder', 'C:\M\C', FileCheckCell(F, 2, 2));
    FileCheckSort(F, 0);
    AssertEquals('By what was found: damage first', 'Damaged: 1 frame at 0:05', FileCheckCell(F, 0, 0));
    AssertEquals('By what was found: a file not read last', 'Cannot be read', FileCheckCell(F, 2, 0));
  finally
    F.Free;
  end;
end;

procedure TTestFileCheckForm.CopyListGivesAFindingAndItsFileALine;
var
  F: TAuForm;
  SL: TStringList;
begin
  F := CreateFileCheckResults(nil, [Finding('C:\M\A\1.flac', fcDamaged, 2, 761),
    Finding('C:\M\B\2.wav', fcMd5Differs, 0, -1)], 5, 7, False);
  SL := TStringList.Create;
  try
    SL.Text := FileCheckListText(F);
    AssertEquals(2, SL.Count);
    AssertEquals('Damaged: 2 frames at 12:41'#9'C:\M\A\1.flac', SL[0]);
    AssertEquals('The sound differs from what was stored (MD5)'#9'C:\M\B\2.wav', SL[1]);
    FileCheckSort(F, 1);
    FileCheckSort(F, 1);
    SL.Text := FileCheckListText(F);
    AssertEquals('In the order of the list', 'The sound differs from what was stored (MD5)'#9'C:\M\B\2.wav', SL[0]);
  finally
    SL.Free;
    F.Free;
  end;
end;

procedure TTestFileCheckForm.ARealCheckEndsInItsList;
var
  Paths: TStringList;
  B: TBytes;
  Sub: string;
  FS: TFileStream;
begin
  WritePatternWav(FDir + 'good.wav', 3000);
  WritePatternFlac(FDir + 'good.flac', 9000);
  { a WAV file whose last part is gone (its header names more) }
  B := ReadFileBytes(FDir + 'good.wav');
  FS := TFileStream.Create(FDir + 'cut.wav', fmCreate);
  try
    FS.WriteBuffer(B[0], Length(B) - 800);
  finally
    FS.Free;
  end;
  Paths := TStringList.Create;
  try
    Paths.Add(FDir + 'good.wav');
    Paths.Add(FDir + 'good.flac');
    Paths.Add(FDir + 'cut.wav');
    ShowFileCheck(nil, Paths, 2);
    AssertTrue('The window is there', FileCheckWindow <> nil);
    AssertTrue('The check ends in its list', WaitForList(15000));
    AssertEquals('1 file needs a look', FileCheckHeadText(FileCheckWindow, Sub));
    AssertEquals('2 files are fine. No file was changed.', Sub);
    AssertEquals('cut.wav', FileCheckCell(FileCheckWindow, 0, 1));
    AssertTrue('Shorter than it says', Pos('Shorter than it says', FileCheckCell(FileCheckWindow, 0, 0)) = 1);
  finally
    Paths.Free;
  end;
end;

var
  HoldAll: Boolean = False;

function HoldEverything(const AFile: string): Boolean;
begin
  Result := HoldAll;
end;

procedure TTestFileCheckForm.OneCheckRunsAtATimeAndClosingStopsIt;
var
  Paths, Other: TStringList;
  First: TAuForm;
  Sub: string;
begin
  WritePatternWav(FDir + 'a.wav', 3000);
  WritePatternWav(FDir + 'b.wav', 3000);
  Paths := TStringList.Create;
  Other := TStringList.Create;
  try
    Paths.Add(FDir + 'a.wav');
    Paths.Add(FDir + 'b.wav');
    Other.Add(FDir + 'b.wav');
    { every file is wanted by something else: the check waits }
    HoldAll := True;
    FileCheckBusy := @HoldEverything;
    ShowFileCheck(nil, Paths, 1);
    First := FileCheckWindow;
    AssertTrue('It runs', FileCheckRunning);
    ShowFileCheck(nil, Other, 1);
    AssertTrue('A second check shows the one that runs', FileCheckWindow = First);
    AssertEquals('It is still the first check', 2, FileCheckTotal(FileCheckWindow));
    { closed while it runs: the check stops and the window goes }
    First.Close;
    Application.ProcessMessages;
    AssertTrue('Closed: no window', FileCheckWindow = nil);
    AssertFalse('Nothing runs', FileCheckRunning);
    HoldAll := False;
    { a list that is done gives way to a new check }
    ShowFileCheck(nil, Paths, 1);
    AssertTrue(WaitForList(15000));
    First := FileCheckWindow;
    ShowFileCheck(nil, Other, 1);
    AssertTrue('A new window for the new check', FileCheckWindow <> nil);
    AssertEquals('The new check', 1, FileCheckTotal(FileCheckWindow));
    AssertTrue(WaitForList(15000));
    AssertEquals('No file needs a look', FileCheckHeadText(FileCheckWindow, Sub));
  finally
    HoldAll := False;
    Other.Free;
    Paths.Free;
  end;
end;

initialization
  RegisterTest(TTestFileCheckForm);

end.