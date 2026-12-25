unit TestWindowMemory;

{ ==============================================================================
  AulumicNS tests - TestWindowMemory
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The size and the place a window had the last time (TAuForm.RememberIn): what
  the user did is remembered and comes back, what the program did is not, and
  whatever is remembered, the window opens wholly on a screen that is there.
  Then every window of TOOL_WINDOWS, and the text sizes of Artist Info and the
  help. The windows are really shown, for a moment.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Types, Math, Controls, Forms, LCLType, fpcunit, testregistry, AuTheme, AuAnim, AuControls, AuForms,
  AuMenus, AuLists, AuFolderPicker, uAppConsts, uSettingsManager, ALMetadata, uPlaybackManager, uLibraryTypes, AuArtistInfo, AuCoverViewer, AuBooklet,
  AuSpectrogramForm, AuHelp, AuLogForm, AuDebugQueue, AuReplayGainForm, AuFileCheckForm, AuPropertiesForm, AuLibraryCheck,
  AuVirtualFolderForm, TestHelpers;

type
  TTestWindowMemory = class(TTestCase)
  private
    FMem: TAuWindowMemory;
    FKept: TAppSettingsData;
    FForm: TAuForm;
    FDir: string;
    procedure Open(AKeeps: TAuKeeps; AShow: Boolean = True);
    procedure Shut;
    procedure MoveTo(AForm: TAuForm; ALeft, ATop: Integer);
    function MemText: string;
    function StandardText(AKeeps: TAuKeeps): string;
    function PlaceText(AForm: TAuForm): string;
    procedure CheckOnScreen(const AWhat: string; AForm: TAuForm);
    function MakeWindow(AWindow: TToolWindow): TAuForm;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AWindowOpensAsItWasLeft;
    procedure OpeningItAgainAndAgainMovesNothing;
    procedure AWindowThatWasNeverTouchedKeepsNothing;
    procedure AScreenThatIsGoneGivesTheStandardPlaceAndSize;
    procedure AWindowPartlyOffTheScreenIsMovedOntoIt;
    procedure ATooLargeWindowGetsItsStandardSize;
    procedure WhatIsDoneToALostWindowIsRememberedWhole;
    procedure ASmallScreenDoesNotForgetTheLargeSize;
    procedure AWindowHiddenOnAScreenThatGoesComesBackInTheMiddle;
    procedure ADialogTooLargeForTheScreenGetsItsStandardSize;
    procedure TheResultsOfTheReplayGainScannerFitASmallScreen;
    procedure AnotherScalingGivesTheSameSize;
    procedure MaximizedAndMinimizedAreNoPlaces;
    procedure AHiddenWindowComesBackWhereItWasLeft;
    procedure ADialogKeepsItsSizeAlone;
    procedure TheWayDownAtTheOpeningIsNoPlace;
    procedure AChangeOfTheScreenIsNotRemembered;
    procedure EveryWindowOpensAsItWasLeft;
    procedure EveryWindowOpensOnTheScreenWhateverIsStored;
    procedure ThePlaceOfTheReplayGainScannerIsThatOfItsFirstPage;
    procedure ThePlaceOfCheckFilesIsThatOfItsFirstPage;
    procedure TheHelpOpensAsItWasLeft;
    procedure TheTextOfArtistInfoHasItsOwnSize;
    procedure TheTextSizeIsInTheRightClickMenu;
    procedure TheLineBeingReadStaysAtAnotherTextSize;
    procedure TheHelpKeepsItsTextSize;
  end;

implementation

type
  TOpenForm = class(TAuForm);
  TOpenMemo = class(TAuMemo);
  TOpenView = class(TMdView);

const
  NOTHING: TAuWindowMemory = (W: 0; H: 0; Left: WINDOW_NO_PLACE; Top: WINDOW_NO_PLACE);

procedure Pump;
var
  I: Integer;
begin
  for I := 1 to 4 do
  begin
    Application.ProcessMessages;
    Sleep(1);
  end;
end;

procedure TTestWindowMemory.SetUp;
begin
  FMem := NOTHING;
  FKept := AppSettings.Data;
  FForm := nil;
  HelpMemory := nil;
  FolderPickerMemory := nil;
  FDir := IncludeTrailingPathDelimiter(CreateTestDir);
  HelpTextSize := READ_TEXT_SIZE;
  CurDpi := 96;
  ForcedDpi := 96;
end;

procedure TTestWindowMemory.TearDown;
begin
  FreeAndNil(FForm);
  CloseHelpWindow;
  AppSettings.Data := FKept;
  RemoveTestDir(FDir);
  FolderPickerMemory := nil;
  HelpMemory := nil;
  HelpTextSize := READ_TEXT_SIZE;
  AnimationsOn := False;
  ForcedDpi := 0;
  ForcedWorkW := 0;
  ForcedWorkH := 0;
end;

{ a window of 400 x 300 that remembers in FMem }
procedure TTestWindowMemory.Open(AKeeps: TAuKeeps; AShow: Boolean);
begin
  FreeAndNil(FForm);
  FForm := TAuForm.CreateAu(nil, 'Memory', 400, 300);
  FForm.BorderStyle := bsSizeable;
  FForm.BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  FForm.Constraints.MinWidth := 200;
  FForm.Constraints.MinHeight := 200;
  FForm.RememberIn(@FMem, AKeeps);
  if not AShow then Exit;
  FForm.Show;
  Pump;
end;

procedure TTestWindowMemory.Shut;
begin
  FForm.Hide;
  Pump;
  FreeAndNil(FForm);
end;

procedure TTestWindowMemory.MoveTo(AForm: TAuForm; ALeft, ATop: Integer);
begin
  AForm.SetBounds(ALeft, ATop, AForm.Width, AForm.Height);
  Pump;
end;

function TTestWindowMemory.MemText: string;
begin
  Result := Format('%d x %d at %d, %d', [FMem.W, FMem.H, FMem.Left, FMem.Top]);
end;

function TTestWindowMemory.PlaceText(AForm: TAuForm): string;
begin
  Result := Format('%d x %d at %d, %d', [AForm.ClientWidth, AForm.ClientHeight, AForm.Left, AForm.Top]);
end;

{ all that is seen of the window (its frame is not) }
procedure TTestWindowMemory.CheckOnScreen(const AWhat: string; AForm: TAuForm);
var
  R, A: TRect;
  P: TPoint;
begin
  P := AForm.ClientToScreen(Point(0, 0));
  R := Bounds(P.X, P.Y, AForm.ClientWidth, AForm.ClientHeight);
  A := WorkAreaOf(Screen.MonitorFromWindow(AForm.Handle));
  AssertTrue(Format('%s: %d,%d - %d,%d is not inside %d,%d - %d,%d', [AWhat, R.Left, R.Top, R.Right, R.Bottom, A.Left, A.Top,
    A.Right, A.Bottom]), (R.Left >= A.Left) and (R.Top >= A.Top) and (R.Right <= A.Right) and (R.Bottom <= A.Bottom));
end;

procedure TTestWindowMemory.AWindowOpensAsItWasLeft;
var
  Was: string;
begin
  Open([akSize, akPlace]);
  FForm.ClientWidth := 640;
  FForm.ClientHeight := 420;
  MoveTo(FForm, 123, 87);
  Was := PlaceText(FForm);
  AssertEquals('The place is noted at once', '123, 87', Format('%d, %d', [FMem.Left, FMem.Top]));
  AssertEquals('The width too', 640, FMem.W);
  Shut;
  Open([akSize, akPlace]);
  AssertEquals('Opened again', Was, PlaceText(FForm));
  { back to exactly where it opened: that is a place as well }
  MoveTo(FForm, 200, 100);
  AssertEquals(200, FMem.Left);
  MoveTo(FForm, 123, 87);
  AssertEquals('Moved back', 123, FMem.Left);
  { one pixel over the edge is a place, and not the number for "none" }
  MoveTo(FForm, -1, 40);
  AssertEquals('One pixel over the edge', -2, FMem.Left);
  Shut;
  Open([akSize, akPlace]);
  AssertEquals('-2, 40', Format('%d, %d', [FForm.Left, FForm.Top]));
end;

procedure TTestWindowMemory.OpeningItAgainAndAgainMovesNothing;
var
  Was, Seen: string;
  I: Integer;
begin
  FMem.W := 700;
  FMem.H := 500;
  FMem.Left := 60;
  FMem.Top := 50;
  Was := MemText;
  Open([akSize, akPlace]);
  AssertEquals('The width it had', 700, FForm.ClientWidth);
  AssertEquals('The place it had', '60, 50', Format('%d, %d', [FForm.Left, FForm.Top]));
  Seen := PlaceText(FForm);
  for I := 1 to 5 do
  begin
    Shut;
    Open([akSize, akPlace]);
    AssertEquals('Opening ' + IntToStr(I), Seen, PlaceText(FForm));
    AssertEquals('Remembered after ' + IntToStr(I), Was, MemText);
  end;
end;

{ opened and closed: the next one opens in the middle of the main window again,
  wherever that is by then }
procedure TTestWindowMemory.AWindowThatWasNeverTouchedKeepsNothing;
begin
  Open([akSize, akPlace]);
  AssertTrue('Placed by Position', FForm.Position = poOwnerFormCenter);
  Shut;
  AssertEquals('0 x 0 at -1, -1', MemText);
  { made larger: a size, still no place }
  Open([akSize]);
  FForm.ClientWidth := 520;
  Pump;
  AssertEquals('520 at -1, -1', Format('%d at %d, %d', [FMem.W, FMem.Left, FMem.Top]));
end;

{ the test window as it opens with nothing remembered }
function TTestWindowMemory.StandardText(AKeeps: TAuKeeps): string;
var
  Kept: TAuWindowMemory;
begin
  Kept := FMem;
  FMem := NOTHING;
  Open(AKeeps);
  Result := PlaceText(FForm);
  Shut;
  FMem := Kept;
end;

procedure TTestWindowMemory.AScreenThatIsGoneGivesTheStandardPlaceAndSize;
const
  { the last two: less than a quarter of the window would be seen }
  FAR_OFF: array[0..7, 0..1] of Integer = ((90000, 90000), (-90000, 40), (40, -90000), (-90000, -90000), (30000, 100),
    (-3000, 200), (-399, -299), (-500, 60));
var
  I: Integer;
  Was, Standard: string;
begin
  Standard := StandardText([akSize, akPlace]);
  for I := 0 to High(FAR_OFF) do
  begin
    FMem.W := 600;
    FMem.H := 400;
    FMem.Left := FAR_OFF[I, 0];
    FMem.Top := FAR_OFF[I, 1];
    Was := MemText;
    Open([akSize, akPlace]);
    CheckOnScreen(Was, FForm);
    AssertEquals(Was + ': the standard size and place', Standard, PlaceText(FForm));
    { a screen that is only switched off: the place is still known when it is
      there again }
    AssertEquals('Not forgotten', Was, MemText);
    Shut;
  end;
end;

procedure TTestWindowMemory.AWindowPartlyOffTheScreenIsMovedOntoIt;
begin
  FMem.W := 600;
  FMem.H := 400;
  FMem.Left := -300;
  FMem.Top := 60;
  Open([akSize, akPlace]);
  CheckOnScreen('Half of it was off the screen', FForm);
  AssertEquals('Its size is kept', 600, FForm.ClientWidth);
  AssertEquals('Its height on the screen too', 60, FForm.Top);
  AssertTrue('At the edge, not in the middle: ' + PlaceText(FForm), FForm.Left < 20);
end;

procedure TTestWindowMemory.ATooLargeWindowGetsItsStandardSize;
var
  Standard, Was: string;
begin
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  Standard := StandardText([akSize, akPlace]);
  FMem.W := 1500;
  FMem.H := 500;
  FMem.Left := 100;
  FMem.Top := 100;
  Was := MemText;
  Open([akSize, akPlace]);
  AssertEquals('Too wide', Standard, PlaceText(FForm));
  AssertEquals('Kept for the large screen', Was, MemText);
  Shut;
  FMem.W := 500;
  FMem.H := 900;
  Open([akSize, akPlace]);
  AssertEquals('Too high', Standard, PlaceText(FForm));
  Shut;
  { never moved: only its size is remembered }
  FMem.Left := WINDOW_NO_PLACE;
  FMem.Top := WINDOW_NO_PLACE;
  Open([akSize, akPlace]);
  AssertEquals('Too high, without a place', Standard, PlaceText(FForm));
  Shut;
  { a little larger than the screen: as large as the screen allows }
  FMem.W := 1060;
  FMem.H := 500;
  Open([akSize, akPlace]);
  CheckOnScreen('A little too wide', FForm);
  AssertTrue('Nearly the whole width: ' + PlaceText(FForm), FForm.ClientWidth >= 1000);
end;

procedure TTestWindowMemory.WhatIsDoneToALostWindowIsRememberedWhole;
var
  Seen: string;
begin
  FMem.W := 700;
  FMem.H := 500;
  FMem.Left := 90000;
  FMem.Top := 90000;
  Open([akSize, akPlace]);
  { only its size is changed: the old place would bring the standard size back }
  FForm.ClientWidth := FForm.ClientWidth + 50;
  Pump;
  AssertEquals('Sized: the place of now', FForm.Left, FMem.Left);
  Seen := PlaceText(FForm);
  Shut;
  Open([akSize, akPlace]);
  AssertEquals('Sized', Seen, PlaceText(FForm));
  Shut;
  { only its place is changed: the old size is too large for this screen }
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  FMem.W := 1500;
  FMem.H := 900;
  FMem.Left := 100;
  FMem.Top := 80;
  Open([akSize, akPlace]);
  MoveTo(FForm, 33, 44);
  AssertEquals('Moved: the size of now', '400 x 300', Format('%d x %d', [FMem.W, FMem.H]));
  Seen := PlaceText(FForm);
  Shut;
  Open([akSize, akPlace]);
  AssertEquals('Moved', Seen, PlaceText(FForm));
end;

procedure TTestWindowMemory.AWindowHiddenOnAScreenThatGoesComesBackInTheMiddle;
var
  Was: string;
  A: TRect;
begin
  ForcedWorkW := 2600;
  ForcedWorkH := 1500;
  FMem.W := 700;
  FMem.H := 500;
  Open([akSize, akPlace]);
  MoveTo(FForm, 1500, 800);
  Was := MemText;
  FForm.Hide;
  Pump;
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  FForm.Show;
  Pump;
  CheckOnScreen('Shown again', FForm);
  AssertEquals('The standard size', 400, FForm.ClientWidth);
  AssertTrue('Not as high as it was', FForm.ClientHeight < 450);
  A := WorkAreaOf(Screen.MonitorFromWindow(FForm.Handle));
  AssertTrue('In the middle: ' + PlaceText(FForm), (Abs(FForm.Left - A.Left - (1024 - FForm.Width) div 2) <= 2) and
    (Abs(FForm.Top - A.Top - (700 - FForm.Height) div 2) <= 2));
  AssertEquals('The place on the large screen is still known', Was, MemText);
end;

procedure TTestWindowMemory.ADialogTooLargeForTheScreenGetsItsStandardSize;
var
  Standard: string;
begin
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  Standard := StandardText([akSize]);
  FMem.W := 1800;
  FMem.H := 1000;
  Open([akSize]);
  AssertEquals(Standard, PlaceText(FForm));
  Shut;
  FMem.W := 800;
  FMem.H := 500;
  Open([akSize]);
  AssertEquals('One that fits keeps its size', 800, FForm.ClientWidth);
end;

procedure TTestWindowMemory.TheResultsOfTheReplayGainScannerFitASmallScreen;
var
  F: TAuForm;
  Text: array[0..1] of string;
  I: Integer;
begin
  ForcedWorkW := 1366;
  ForcedWorkH := 720;
  for I := 0 to 1 do
  begin
    AppSettings.Data.ToolWindows[twReplayGain] := NOTHING;
    if I = 1 then
    begin
      AppSettings.Data.ToolWindows[twReplayGain].W := 3000;
      AppSettings.Data.ToolWindows[twReplayGain].H := 1700;
    end;
    F := MakeWindow(twReplayGain);
    try
      F.Show;
      Pump;
      ReplayGainDemoResults(F);
      Pump;
      CheckOnScreen('The results', F);
      Text[I] := PlaceText(F);
    finally
      F.Free;
    end;
  end;
  AssertEquals('Too large a size: the standard one', Text[0], Text[1]);
end;

procedure TTestWindowMemory.ASmallScreenDoesNotForgetTheLargeSize;
var
  Was: string;
begin
  FMem.W := 1500;
  FMem.H := 900;
  FMem.Left := 300;
  FMem.Top := 100;
  Was := MemText;
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  Open([akSize, akPlace]);
  CheckOnScreen('A small screen', FForm);
  Shut;
  AssertEquals('The large size is still known', Was, MemText);
  ForcedWorkW := 2560;
  ForcedWorkH := 1400;
  Open([akSize, akPlace]);
  AssertEquals('Large again', '1500 at 300, 100', Format('%d at %d, %d', [FForm.ClientWidth, FForm.Left, FForm.Top]));
end;

procedure TTestWindowMemory.AnotherScalingGivesTheSameSize;
var
  Was: string;
begin
  FMem.W := 600;
  FMem.H := 400;
  FMem.Left := 40;
  FMem.Top := 40;
  Was := MemText;
  ForcedDpi := 144;
  CurDpi := 144;
  Open([akSize, akPlace]);
  AssertEquals('150 %', 900, FForm.ClientWidth);
  FForm.ClientWidth := 960;
  Pump;
  AssertEquals('Kept in the units of 100 %', 640, FMem.W);
  AssertEquals('The height was not touched', 400, FMem.H);
  Shut;
  ForcedDpi := 96;
  CurDpi := 96;
  Open([akSize, akPlace]);
  AssertEquals('100 %', 640, FForm.ClientWidth);
  AssertTrue(Was <> '');
end;

procedure TTestWindowMemory.MaximizedAndMinimizedAreNoPlaces;
var
  Was: string;
begin
  FMem.W := 500;
  FMem.H := 350;
  FMem.Left := 150;
  FMem.Top := 120;
  Open([akSize, akPlace]);
  MoveTo(FForm, 160, 130);
  Was := MemText;
  FForm.WindowState := wsMaximized;
  Pump;
  AssertTrue('Maximized', FForm.ClientWidth > 700);
  AssertEquals('Maximized', Was, MemText);
  FForm.WindowState := wsNormal;
  Pump;
  AssertEquals('And back', Was, MemText);
  FForm.WindowState := wsMinimized;
  Pump;
  AssertEquals('Minimized', Was, MemText);
end;

{ as the help and the booklet are: closed means hidden }
procedure TTestWindowMemory.AHiddenWindowComesBackWhereItWasLeft;
var
  L: Integer;
begin
  Open([akSize, akPlace]);
  L := FForm.Left;
  FForm.Hide;
  Pump;
  FForm.Show;
  Pump;
  AssertEquals('Not moved: the middle', L, FForm.Left);
  AssertEquals('Showing it again is no move', -1, FMem.Left);
  MoveTo(FForm, 77, 66);
  FForm.Hide;
  Pump;
  FForm.Show;
  Pump;
  AssertEquals('Moved: where it was left', '77, 66', Format('%d, %d', [FForm.Left, FForm.Top]));
  AssertEquals(77, FMem.Left);
end;

procedure TTestWindowMemory.ADialogKeepsItsSizeAlone;
begin
  Open([akSize]);
  MoveTo(FForm, 33, 44);
  FForm.ClientWidth := 555;
  Pump;
  AssertEquals('555 at -1, -1', Format('%d at %d, %d', [FMem.W, FMem.Left, FMem.Top]));
  Shut;
  { a place in the file, of another version or by hand, moves no dialog }
  FMem.Left := 11;
  FMem.Top := 12;
  Open([akSize], False);
  AssertTrue(FForm.Position = poOwnerFormCenter);
  AssertEquals(555, FForm.ClientWidth);
end;

{ the cover viewer and Artist Info come down from above as they open }
procedure TTestWindowMemory.TheWayDownAtTheOpeningIsNoPlace;
var
  Until_: QWord;
  Tops: Integer;
  T0: Integer;
begin
  AnimationsOn := True;
  if not AnimActive then Exit;      // Windows' animations are off on this PC
  FMem.Left := 210;
  FMem.Top := 220;
  Open([akSize, akPlace], False);
  FForm.DropIn := 140;
  FForm.Show;
  Tops := 0;
  T0 := MaxInt;
  Until_ := GetTickCount64 + 1500;
  while GetTickCount64 < Until_ do
  begin
    Application.ProcessMessages;
    if FForm.Top <> T0 then Inc(Tops);
    T0 := FForm.Top;
    AssertEquals('On its way', '210, 220', Format('%d, %d', [FMem.Left, FMem.Top]));
    Sleep(2);
  end;
  AssertTrue('It did come down', Tops > 3);
  AssertEquals('Arrived', 220, FForm.Top);
  MoveTo(FForm, 211, 220);
  AssertEquals('And moved by hand', 211, FMem.Left);
end;

{ the screen gets smaller under an open window: it follows, and the place it
  had is still the one that is remembered }
procedure TTestWindowMemory.AChangeOfTheScreenIsNotRemembered;
begin
  ForcedWorkW := 2000;
  ForcedWorkH := 1200;
  Open([akSize, akPlace]);
  MoveTo(FForm, 1400, 700);
  AssertEquals(1400, FMem.Left);
  ForcedWorkW := 1024;
  ForcedWorkH := 700;
  SendMessage(FForm.Handle, WM_DISPLAYCHANGE, 32, 0);
  Pump;
  CheckOnScreen('The smaller screen', FForm);
  AssertEquals('Still known', '1400, 700', Format('%d, %d', [FMem.Left, FMem.Top]));
  Shut;
  ForcedWorkW := 2000;
  ForcedWorkH := 1200;
  Open([akSize, akPlace]);
  AssertEquals('The large screen again', '1400, 700', Format('%d, %d', [FForm.Left, FForm.Top]));
end;

{ the program's window, not shown }
function TTestWindowMemory.MakeWindow(AWindow: TToolWindow): TAuForm;
var
  Paths: TStringList;
  Items: TList;
  Tracks: TTrackList;
begin
  Result := nil;
  Paths := TStringList.Create;
  Items := TList.Create;
  Tracks := TTrackList.Create;
  try
    case AWindow of
      twArtistInfo: Result := CreateArtistInfoDemo(nil, 'The Example Quartet', 'A text.', '', False);
      twCoverViewer: Result := CreateCoverViewer(nil, Default(TAudioMetadata), 'C:\Nowhere\a.flac');
      twBooklet: Result := CreateBookletWindow(nil);
      twSpectrogram: Result := CreateSpectrogramDemo(nil, True);
      twHelp: begin HelpMemory := @AppSettings.Data.ToolWindows[twHelp]; Result := CreateHelpForm(nil, ''); end;
      twLog: Result := CreateLogWindow(nil);
      twDebugQueue: Result := CreateDebugQueueDemo(nil, Paths, 'Default', nil);
      twReplayGain: Result := CreateReplayGainDemo(nil, False);
      twCheckFiles: Result := CreateFileCheckDemo(nil, False);
      twProperties: Result := CreatePropertiesForm(nil, Items, nil);
      twTagCheck: Result := CreateLibraryCheckForm(nil, 'the library', Tracks);
      twFolderPicker: begin FolderPickerMemory := @AppSettings.Data.ToolWindows[twFolderPicker]; Result := CreateFolderPicker('A folder', FDir); end;
      twVirtualFolder: Result := CreateVirtualFolderForm(nil, 'C:\Nowhere', '', nil, False, nil);
    end;
  finally
    Tracks.Free;
    Items.Free;
    Paths.Free;
  end;
end;

{ every window of the table takes its size and its place, and writes both back
  under its own entry and no other }
procedure TTestWindowMemory.EveryWindowOpensAsItWasLeft;
var
  T, O: TToolWindow;
  Nm: string;
  F: TAuForm;
  Extra: Integer;
begin
  ForcedWorkW := 1900;
  ForcedWorkH := 1000;
  for T := Low(TToolWindow) to High(TToolWindow) do
  begin
    Nm := TOOL_WINDOWS[T].Key;
    for O := Low(TToolWindow) to High(TToolWindow) do AppSettings.Data.ToolWindows[O] := NOTHING;
    AppSettings.Data.ToolWindows[T].W := 1003;
    AppSettings.Data.ToolWindows[T].H := 704;
    AppSettings.Data.ToolWindows[T].Left := 151;
    AppSettings.Data.ToolWindows[T].Top := 92;
    F := MakeWindow(T);
    try
      AssertTrue(Nm + ' is there', F <> nil);
      { (the ReplayGain scanner's size is that of its table) }
      if TOOL_WINDOWS[T].Size and (T <> twReplayGain) then
      begin
        AssertEquals(Nm + ': width', 1003, F.ClientWidth);
        AssertEquals(Nm + ': height', 704, F.BodyHeight);
      end;
      if TOOL_WINDOWS[T].Place then
        AssertEquals(Nm + ': place', '151, 92', Format('%d, %d', [F.Left, F.Top]))
      else
        AssertTrue(Nm + ': in the middle', F.Position <> poDesigned);
      F.Show;
      Pump;
      CheckOnScreen(Nm, F);
      MoveTo(F, 161, 97);
      if TOOL_WINDOWS[T].Place then
        AssertEquals(Nm + ': the new place', '161, 97',
          Format('%d, %d', [AppSettings.Data.ToolWindows[T].Left, AppSettings.Data.ToolWindows[T].Top]))
      else
        AssertEquals(Nm + ': no place', 151, AppSettings.Data.ToolWindows[T].Left);
      if TOOL_WINDOWS[T].Size and (T <> twReplayGain) then
      begin
        Extra := AppSettings.Data.ToolWindows[T].H;
        F.ClientWidth := 1050;
        Pump;
        AssertEquals(Nm + ': the new width', 1050, AppSettings.Data.ToolWindows[T].W);
        AssertEquals(Nm + ': the height as it was', Extra, AppSettings.Data.ToolWindows[T].H);
      end;
      for O := Low(TToolWindow) to High(TToolWindow) do
        if O <> T then
          with AppSettings.Data.ToolWindows[O] do
            AssertEquals(Nm + ' writes nothing to ' + TOOL_WINDOWS[O].Key, '0 0 -1 -1', Format('%d %d %d %d', [W, H, Left, Top]));
    finally
      F.Free;
    end;
  end;
end;

{ values no window ever wrote, at a small screen and a large scaling }
procedure TTestWindowMemory.EveryWindowOpensOnTheScreenWhateverIsStored;
const
  BAD: array[0..4] of TAuWindowMemory = (
    (W: 20000; H: 20000; Left: 100000; Top: 100000),
    (W: 200; H: 200; Left: -100000; Top: -100000),
    (W: 20000; H: 200; Left: 0; Top: 100000),
    (W: 200; H: 20000; Left: 1000; Top: -50),
    (W: 0; H: 0; Left: 99999; Top: -2));
var
  T: TToolWindow;
  F: TAuForm;
  I: Integer;
  Standard: string;
begin
  ForcedWorkW := 1366;
  ForcedWorkH := 720;
  for T := Low(TToolWindow) to High(TToolWindow) do
    for I := -1 to High(BAD) do
    begin
      if I < 0 then AppSettings.Data.ToolWindows[T] := NOTHING else AppSettings.Data.ToolWindows[T] := BAD[I];
      { (the settings leave out what a window does not keep) }
      if not TOOL_WINDOWS[T].Size then
      begin
        AppSettings.Data.ToolWindows[T].W := 0;
        AppSettings.Data.ToolWindows[T].H := 0;
      end;
      { a dialog of a size that fits has nothing wrong }
      if (I = 1) and not TOOL_WINDOWS[T].Place then Continue;
      { nor has the small first page of these two: the size is not its own }
      if (I = 3) and (T in [twReplayGain, twCheckFiles]) then Continue;
      F := MakeWindow(T);
      try
        F.Show;
        Pump;
        CheckOnScreen(Format('%s, %d', [TOOL_WINDOWS[T].Key, I]), F);
        if I < 0 then Standard := PlaceText(F)
        else AssertEquals(Format('%s, %d: its standard size and place', [TOOL_WINDOWS[T].Key, I]), Standard, PlaceText(F));
      finally
        F.Free;
      end;
    end;
end;

function ListOf(AForm: TAuForm): TAuListView;

  function Find(C: TWinControl): TAuListView;
  var
    I: Integer;
  begin
    Result := nil;
    if C is TAuListView then Exit(TAuListView(C));
    for I := 0 to C.ControlCount - 1 do
      if C.Controls[I] is TWinControl then
      begin
        Result := Find(TWinControl(C.Controls[I]));
        if Result <> nil then Exit;
      end;
  end;

begin
  Result := Find(AForm);
end;

{ the scanner opens small and grows around its middle for the table: opening it
  again and again must not let it wander }
procedure TTestWindowMemory.ThePlaceOfTheReplayGainScannerIsThatOfItsFirstPage;
var
  F: TAuForm;
  I: Integer;
  First, Table: string;
  Middle: Integer;
begin
  Middle := 0;
  ForcedWorkW := 1900;
  ForcedWorkH := 1000;
  AppSettings.Data.ToolWindows[twReplayGain] := NOTHING;
  First := '';
  Table := '';
  for I := 1 to 4 do
  begin
    F := CreateReplayGainDemo(nil, False);
    try
      F.Show;
      Pump;
      if I = 1 then MoveTo(F, 500, 300);
      if First = '' then First := PlaceText(F) else AssertEquals('The first page', First, PlaceText(F));
      if I > 1 then
        AssertTrue(Format('Around the middle the table had: %d, was %d', [F.Left + F.Width div 2, Middle]),
          Abs(F.Left + F.Width div 2 - Middle) <= 1);
      ReplayGainDemoResults(F);
      Pump;
      CheckOnScreen('The table', F);
      if I = 1 then
      begin
        AssertEquals('The columns are as wide as they are meant to be', 100, ListOf(F).Column(1).Width);
        AssertEquals('The table''s own size is no size of the user', 0, AppSettings.Data.ToolWindows[twReplayGain].W);
        F.ClientWidth := 1100;
        MoveTo(F, F.Left - 70, F.Top);
        Table := PlaceText(F);
        Middle := F.Left + F.Width div 2;
        AssertEquals(1100, AppSettings.Data.ToolWindows[twReplayGain].W);
        First := '';
      end
      else
      begin
        AssertEquals('The table has the size it had', 1100, F.ClientWidth);
        AssertTrue('and is where it was: ' + PlaceText(F) + ' / ' + Table, Pos(Copy(Table, 1, Pos(' at ', Table)), PlaceText(F)) = 1);
      end;
    finally
      F.Free;
    end;
  end;
end;

procedure TTestWindowMemory.ThePlaceOfCheckFilesIsThatOfItsFirstPage;
var
  F: TAuForm;
  I: Integer;
  First: string;
begin
  ForcedWorkW := 1900;
  ForcedWorkH := 1000;
  AppSettings.Data.ToolWindows[twCheckFiles] := NOTHING;
  First := '';
  for I := 1 to 4 do
  begin
    F := CreateFileCheckDemo(nil, False);
    try
      F.Show;
      Pump;
      { at the edge of the screen, where the list has to give way }
      if I = 1 then MoveTo(F, 1250, 650);
      if First = '' then First := PlaceText(F) else AssertEquals('The first page', First, PlaceText(F));
      FileCheckDemoResults(F);
      Pump;
      CheckOnScreen('The list', F);
    finally
      F.Free;
    end;
  end;
end;

{ the program's own window, closed and opened by the program's routines }
procedure TTestWindowMemory.TheHelpOpensAsItWasLeft;
var
  F: TAuForm;
  Was: string;
begin
  ForcedWorkW := 1900;
  ForcedWorkH := 1000;
  AppSettings.Data.ToolWindows[twHelp] := NOTHING;
  HelpMemory := @AppSettings.Data.ToolWindows[twHelp];
  ShowHelpWindow('');
  Pump;
  F := HelpWindow;
  F.ClientWidth := 1000;
  MoveTo(F, 222, 111);
  Was := PlaceText(F);
  F.Close;
  Pump;
  ShowHelpWindow('');
  Pump;
  AssertEquals('Closed and opened', Was, PlaceText(HelpWindow));
  CloseHelpWindow;
  ShowHelpWindow('');
  Pump;
  AssertEquals('After a restart', Was, PlaceText(HelpWindow));
end;

function MemoOf(AForm: TAuForm): TAuMemo;

  function Find(C: TWinControl): TAuMemo;
  var
    I: Integer;
  begin
    Result := nil;
    if C is TAuMemo then Exit(TAuMemo(C));
    for I := 0 to C.ControlCount - 1 do
      if C.Controls[I] is TWinControl then
      begin
        Result := Find(TWinControl(C.Controls[I]));
        if Result <> nil then Exit;
      end;
  end;

begin
  Result := Find(AForm);
end;

procedure TTestWindowMemory.TheTextOfArtistInfoHasItsOwnSize;
var
  F: TAuForm;
  M: TAuMemo;

  procedure Press(AKey: Word; AShift: TShiftState; ASize: Integer; const AWhat: string);
  begin
    TOpenForm(F).KeyDown(AKey, AShift);
    AssertEquals(AWhat, ASize, Round(M.TextSize));
    AssertEquals(AWhat + ', kept', ASize, AppSettings.Data.ArtistTextSize);
    AssertEquals(AWhat + ': the key was used', 0, AKey);
  end;

var
  I: Integer;
begin
  AppSettings.Data.ArtistTextSize := 17;
  F := CreateArtistInfoDemo(nil, 'The Example Quartet', 'A text to read.', '', False);
  try
    M := MemoOf(F);
    AssertEquals('The size it had', 17, Round(M.TextSize));
    Press(VK_OEM_PLUS, [ssCtrl], 18, 'Ctrl +');
    Press(VK_OEM_PLUS, [ssCtrl, ssShift], 19, 'Ctrl Shift +');
    Press(VK_ADD, [ssCtrl], 20, 'Ctrl + of the number pad');
    Press(VK_OEM_MINUS, [ssCtrl], 19, 'Ctrl -');
    Press(VK_SUBTRACT, [ssCtrl], 18, 'Ctrl - of the number pad');
    Press(Ord('0'), [ssCtrl], READ_TEXT_SIZE, 'Ctrl 0');
    TOpenMemo(M).DoMouseWheel([ssCtrl], 120, Point(0, 0));
    AssertEquals('Ctrl and the wheel', READ_TEXT_SIZE + 1, AppSettings.Data.ArtistTextSize);
    TOpenMemo(M).DoMouseWheel([], 120, Point(0, 0));
    AssertEquals('The wheel alone scrolls', READ_TEXT_SIZE + 1, AppSettings.Data.ArtistTextSize);
    for I := 1 to 40 do TOpenMemo(M).DoMouseWheel([ssCtrl], 120, Point(0, 0));
    AssertEquals('Up to the largest', READ_TEXT_MAX, Round(M.TextSize));
    for I := 1 to 40 do TOpenMemo(M).DoMouseWheel([ssCtrl], -120, Point(0, 0));
    AssertEquals('Down to the smallest', READ_TEXT_MIN, Round(M.TextSize));
  finally
    F.Free;
  end;
  F := CreateArtistInfoDemo(nil, 'Another', 'A text.', '', False);
  try
    AssertEquals('The next window has it too', READ_TEXT_MIN, Round(MemoOf(F).TextSize));
  finally
    F.Free;
  end;
end;

procedure TTestWindowMemory.TheTextSizeIsInTheRightClickMenu;
var
  F: TAuForm;
  M: TAuMenu;
  It: TAuMenuItem;
begin
  AppSettings.Data.ArtistTextSize := READ_TEXT_MAX - 1;
  F := CreateArtistInfoDemo(nil, 'The Example Quartet', 'A text to read.', '', False);
  M := TAuMenu.Create;
  try
    MemoOf(F).OnMenu(MemoOf(F), M);
    It := M.Item(M.Count - 1);
    AssertEquals('Text size', It.Caption);
    AssertTrue(It.Stepper);
    AssertEquals(IntToStr(READ_TEXT_MAX - 1), It.StepText);
    AssertFalse(It.StepHigh);
    It.OnStep(It, 1);
    AssertEquals('One larger', IntToStr(READ_TEXT_MAX), It.StepText);
    AssertTrue('No larger one', It.StepHigh);
    AssertEquals(READ_TEXT_MAX, Round(MemoOf(F).TextSize));
    It.OnStep(It, 0);
    AssertEquals('The standard size', IntToStr(READ_TEXT_SIZE), It.StepText);
    AssertEquals(READ_TEXT_SIZE, AppSettings.Data.ArtistTextSize);
  finally
    M.Free;
    F.Free;
  end;
end;

procedure TTestWindowMemory.TheLineBeingReadStaysAtAnotherTextSize;
var
  F: TAuForm;
  M: TAuMemo;
  T: string;
  I, L: Integer;

  function TopWord: Integer;
  begin
    Result := M.LineStartOf(Min(M.LineCount - 1, M.ScrollOffset div Max(1, L)));
  end;

var
  Was, Now_: Integer;
begin
  T := '';
  for I := 1 to 900 do T := T + Format('word%d ', [I]);
  AppSettings.Data.ArtistTextSize := 14;
  F := CreateArtistInfoDemo(nil, 'The Example Quartet', T, '', False);
  try
    F.ClientWidth := 700;
    F.ClientHeight := 500;
    F.Show;
    Pump;
    M := MemoOf(F);
    AssertTrue('A text that scrolls', M.ScrollBar.Visible);
    L := Round(19 * FontScale * M.TextSize / 13);
    M.ScrollBar.Position := L * 12;
    Pump;
    Was := TopWord;
    AssertTrue('Scrolled', Was > 200);
    for I := 1 to 4 do TOpenMemo(M).DoMouseWheel([ssCtrl], 120, Point(0, 0));
    Pump;
    L := Round(19 * FontScale * M.TextSize / 13);
    Now_ := TopWord;
    AssertTrue(Format('The text at the top is still there: %d, was %d', [Now_, Was]), (Now_ <= Was) and (Now_ > Was - 200));
  finally
    F.Free;
  end;
end;

procedure TTestWindowMemory.TheHelpKeepsItsTextSize;
var
  V: TMdView;
  Was: Integer;
begin
  HelpTextSize := 18;
  V := TMdView.Create(nil);
  try
    V.Zoom(1);
    AssertEquals('One larger than it was', 19, HelpTextSize);
    V.Zoom(-1);
    V.Zoom(-1);
    AssertEquals(17, HelpTextSize);
    V.Zoom(40);
    AssertEquals(READ_TEXT_MAX, HelpTextSize);
    V.Zoom(-40);
    AssertEquals(READ_TEXT_MIN, HelpTextSize);
    V.Zoom(0);
    AssertEquals(READ_TEXT_SIZE, HelpTextSize);
  finally
    V.Free;
  end;
  { a number that no help window gave }
  HelpTextSize := 5000;
  V := TMdView.Create(nil);
  try
    V.Zoom(-1);
    Was := HelpTextSize;
    AssertEquals(READ_TEXT_MAX - 1, Was);
  finally
    V.Free;
  end;
end;

initialization
  RegisterTest(TTestWindowMemory);
end.
