{ =============================================================================
  AulumicNS tests - TestMonitorDpi
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Two monitors with different scalings, with made-up work areas and windows
  that are given their scaling by hand: code that runs outside a message of
  its window (a note, a timer) uses that window's scaling; a window that
  grew when it was created on another monitor comes back onto it; a dialog
  is limited by the monitor it opens on; the main window's remembered size
  follows a scaling that changed between two starts; a window whose edge is
  at -1 keeps its place; a scrolled page keeps its place when its window
  changes its scaling. Each has a case with one scaling, in which nothing
  may change.
  =============================================================================}
unit TestMonitorDpi;

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Types, IniFiles, Forms, Controls, fpcunit, testregistry,
  AuTheme, AuControls, AuForms, AuToneForm, LMessages,
  uSettingsManager, AuPrefs, TestHelpers;

type
  TTestMonitorDpi = class(TTestCase)
  private
    FDpi: Integer;
    FDir: string;
    FSeen: Integer;
    function WindowAt(ADpi: Integer): TAuForm;
    procedure NoteScale(Sender: TObject);
    function ToastHeightWith(AOwnDpi, AOtherDpi: Integer; out AGap: Integer): Integer;
    function TimerScaleWith(AOwnDpi, AOtherDpi: Integer): Integer;
    function Remembered(AStoredDpi, ANowDpi, AMinW, AMinH, L, T, W, H: Integer): string;
    function ScrollAfter(AFromDpi, AToDpi: Integer): Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ANoteIsPlacedAtItsOwnWindowsScaling;
    procedure ATimerRunsAtItsOwnersScaling;
    procedure WithOneScalingNoteAndTimerAreAsBefore;
    procedure AWindowThatGrewComesBackOntoItsScreen;
    procedure AWindowInsideItsScreenIsNotMoved;
    procedure ADialogIsLimitedByTheScreenItOpensOn;
    procedure WithOneScalingTheLimitIsTheMainWindowsScreen;
    procedure ARememberedSizeFollowsAnotherScaling;
    procedure TheSameScalingLeavesTheRememberedSizeAlone;
    procedure TheScalingIsStoredWithTheSize;
    procedure AnEdgeAtMinusOneIsStillAPlace;
    procedure AScrolledPageKeepsItsPlaceAtAnotherScaling;
    procedure WithoutAnotherScalingThePageStaysWhereItIs;
    procedure AFixedWindowFitsAScreenThatIsLower;
    procedure AFixedWindowThatFitsIsLeftAlone;
    procedure AWindowThatCanBeResizedGetsNoScrollBox;
    procedure AWindowFollowsAScreenThatChangesWhileItIsOpen;
    procedure AWindowShownAgainFitsTheScreenOfNow;
    procedure TheEqWindowFollowsAnotherScaling;
    procedure PreferencesFitsFullHdAt150WithoutScrolling;
  end;

implementation

const
  { a 1920 x 1080 screen with a 40 pixel taskbar at the bottom }
  FULL_HD: TRect = (Left: 0; Top: 0; Right: 1920; Bottom: 1040);
  { a 4K screen }
  LARGE: TRect = (Left: 0; Top: 0; Right: 3840; Bottom: 2088);
  { a tablet of 1368 x 912 beside it }
  TABLET: TRect = (Left: 3840; Top: 0; Right: 5208; Bottom: 912);

type
  { DoOnTimer is what the timer's tick calls }
  TOpenTimer = class(TAuTimer);

procedure TTestMonitorDpi.SetUp;
begin
  FDpi := CurDpi;
  FDir := CreateTestDir;
end;

procedure TTestMonitorDpi.TearDown;
begin
  CurDpi := FDpi;
  RemoveTestTree(FDir);
end;

{ a window that is built for a monitor of this scaling }
function TTestMonitorDpi.WindowAt(ADpi: Integer): TAuForm;
begin
  CurDpi := ADpi;
  Result := TAuForm.CreateNew(nil);
  Result.SetBounds(0, 0, 800, 600);
end;

procedure TTestMonitorDpi.NoteScale(Sender: TObject);
begin
  FSeen := S(100);
end;

{ A window at AOwnDpi shows a note while a window at AOtherDpi was the last
  one to handle a message: the note's height, and the gap below it }
function TTestMonitorDpi.ToastHeightWith(AOwnDpi, AOtherDpi: Integer; out AGap: Integer): Integer;
var
  Own, Other: TAuForm;
  Toast: TAuToast;
begin
  Own := WindowAt(AOwnDpi);
  Toast := TAuToast.Create(Own);
  Toast.Parent := Own;
  Other := WindowAt(AOtherDpi);
  try
    CurDpi := AOtherDpi;
    Toast.ShowToast('Scan finished', '');
    Result := Toast.Height;
    AGap := Own.ClientHeight - Toast.Top - Toast.Height;
  finally
    Other.Free;
    Own.Free;
  end;
end;

function TTestMonitorDpi.TimerScaleWith(AOwnDpi, AOtherDpi: Integer): Integer;
var
  Own: TAuForm;
  T: TOpenTimer;
begin
  Own := WindowAt(AOwnDpi);
  try
    T := TOpenTimer.Create(Own);
    T.Enabled := False;
    T.OnTimer := @NoteScale;
    CurDpi := AOtherDpi;
    FSeen := 0;
    T.DoOnTimer;
    Result := FSeen;
  finally
    Own.Free;
  end;
end;

procedure TTestMonitorDpi.ANoteIsPlacedAtItsOwnWindowsScaling;
var
  Gap: Integer;
begin
  AssertEquals('at 100 % while a window at 200 % had the last message', 46, ToastHeightWith(96, 192, Gap));
  AssertEquals('its distance from the bottom', 24, Gap);
  AssertEquals('at 200 % while a window at 100 % had the last message', 92, ToastHeightWith(192, 96, Gap));
  AssertEquals(48, Gap);
end;

procedure TTestMonitorDpi.ATimerRunsAtItsOwnersScaling;
begin
  AssertEquals('S(100) in the tick of a timer of a window at 100 %', 100, TimerScaleWith(96, 192));
  AssertEquals('of a window at 200 %', 200, TimerScaleWith(192, 96));
end;

procedure TTestMonitorDpi.WithOneScalingNoteAndTimerAreAsBefore;
var
  Gap: Integer;
begin
  AssertEquals(69, ToastHeightWith(144, 144, Gap));
  AssertEquals(36, Gap);
  AssertEquals(46, ToastHeightWith(96, 96, Gap));
  AssertEquals(150, TimerScaleWith(144, 144));
  AssertEquals(100, TimerScaleWith(96, 96));
end;

{ The mini player, built at 100 % for the lower right corner of a screen at
  200 %: when its window is created there it is twice as large from its top
  left corner }
procedure TTestMonitorDpi.AWindowThatGrewComesBackOntoItsScreen;
var
  F: TAuForm;
  R: TRect;
begin
  F := WindowAt(192);
  try
    F.SetBounds(1700, 900, 400, 200);
    F.KeepInArea(FULL_HD);
    AssertEquals('left', 1520, F.Left);
    AssertEquals('top', 840, F.Top);
    AssertEquals('its size stays', 400, F.Width);
    AssertEquals(200, F.Height);
  finally
    F.Free;
  end;
  { over the left and the top edge }
  R := Rect(-50, -20, 350, 180);
  AssertTrue(MoveRectIntoArea(FULL_HD, R));
  AssertEquals(0, R.Left);
  AssertEquals(0, R.Top);
  AssertEquals(400, R.Right);
  AssertEquals(200, R.Bottom);
  { larger than the area: its top left corner is inside }
  R := Rect(500, 300, 500 + 2400, 300 + 1300);
  AssertTrue(MoveRectIntoArea(FULL_HD, R));
  AssertEquals(0, R.Left);
  AssertEquals(0, R.Top);
  AssertEquals(2400, R.Right);
end;

procedure TTestMonitorDpi.AWindowInsideItsScreenIsNotMoved;
var
  F: TAuForm;
  R: TRect;
begin
  R := Rect(1500, 800, 1900, 1000);
  AssertFalse(MoveRectIntoArea(FULL_HD, R));
  AssertEquals(1500, R.Left);
  AssertEquals(800, R.Top);
  R := FULL_HD;
  AssertFalse('filling the area', MoveRectIntoArea(FULL_HD, R));
  F := WindowAt(144);
  try
    F.SetBounds(1500, 800, 400, 200);
    F.KeepInArea(FULL_HD);
    AssertEquals(1500, F.Left);
    AssertEquals(800, F.Top);
  finally
    F.Free;
  end;
end;

{ the main window on the large screen at 100 %, its owner (or the main window
  itself) on the tablet at 200 % }
procedure TTestMonitorDpi.ADialogIsLimitedByTheScreenItOpensOn;
var
  A: TRect;
  W, H, TW, TH: Integer;
  K: Single;
begin
  A := AreaForDialog(LARGE, TABLET, 96, 192);
  AssertEquals('the owner''s screen', 3840, A.Left);
  AssertEquals(5208, A.Right);
  AssertEquals(912, A.Bottom);
  { a tool window opened from a main window on the tablet, the large screen
    being the primary one }
  ChooseOpeningArea(3840, 2088, 96, 1368, 912, 192, 1.0, W, H, K);
  AssertEquals(1368, W);
  AssertEquals(912, H);
  AssertEquals(2.0, K, 0.001);
  ToolWindowSizeFor(W, H, K, 900, 780, TW, TH);
  AssertTrue('no wider than the tablet shows: ' + IntToStr(TW), TW <= 684);
  AssertTrue('no higher: ' + IntToStr(TH), TH <= 456);
end;

procedure TTestMonitorDpi.WithOneScalingTheLimitIsTheMainWindowsScreen;
var
  A: TRect;
  W, H, TW, TH: Integer;
  K: Single;
begin
  A := AreaForDialog(LARGE, TABLET, 144, 144);
  AssertEquals(0, A.Left);
  AssertEquals(3840, A.Right);
  AssertEquals(2088, A.Bottom);
  A := AreaForDialog(LARGE, TABLET, 144, 0);
  AssertEquals('a scaling that is not known', 3840, A.Right);
  ChooseOpeningArea(3840, 2088, 144, 2560, 1400, 144, 1.5, W, H, K);
  AssertEquals(3840, W);
  AssertEquals(2088, H);
  AssertEquals(1.5, K, 0.001);
  ToolWindowSizeFor(W, H, K, 900, 780, TW, TH);
  AssertEquals(900, TW);
  AssertEquals(780, TH);
  { 1920 x 1040 at 150 %: 92 % of 1280 x 693, less the title bar }
  ToolWindowSizeFor(1920, 1040, 1.5, 1400, 940, TW, TH);
  AssertEquals(1178, TW);
  AssertEquals(598, TH);
end;

function TTestMonitorDpi.Remembered(AStoredDpi, ANowDpi, AMinW, AMinH, L, T, W, H: Integer): string;
begin
  RescaleRememberedWindow([FULL_HD], AStoredDpi, ANowDpi, AMinW, AMinH, L, T, W, H);
  Result := Format('%d,%d %dx%d', [L, T, W, H]);
end;

procedure TTestMonitorDpi.ARememberedSizeFollowsAnotherScaling;
begin
  { stored at 100 %, the screen is at 200 % now: the window's smallest size
    alone (1720 x 1040) would push it over the right edge }
  AssertEquals('twice the size, as far as the screen goes', '0,0 1920x1040',
    Remembered(96, 192, 1720, 1040, 900, 100, 1000, 700));
  AssertEquals('100 % to 150 %', '420,0 1500x1040', Remembered(96, 144, 1290, 840, 900, 100, 1000, 700));
  AssertEquals('200 % to 100 %: half the size where it was', '900,100 800x500',
    Remembered(192, 96, 600, 400, 900, 100, 1600, 1000));
  AssertEquals('never below the smallest size', '900,100 860x560',
    Remembered(192, 96, 860, 560, 900, 100, 1400, 900));
end;

procedure TTestMonitorDpi.TheSameScalingLeavesTheRememberedSizeAlone;
begin
  AssertEquals('900,100 1000x700', Remembered(144, 144, 1290, 840, 900, 100, 1000, 700));
  AssertEquals('a file that does not say', '900,100 1000x700', Remembered(0, 192, 1720, 1040, 900, 100, 1000, 700));
  AssertEquals('over the edge as it was stored', '1500,100 1000x700',
    Remembered(96, 96, 860, 560, 1500, 100, 1000, 700));
end;

procedure TTestMonitorDpi.TheScalingIsStoredWithTheSize;
var
  St: TAppSettings;
  W: TForm;
  Ini: TMemIniFile;
  F: string;
  Dpi: Integer;
begin
  F := FDir + 'AulumicNS.ini';
  W := TForm.CreateNew(nil);
  try
    W.SetBounds(100, 80, 1200, 800);
    Dpi := W.PixelsPerInch;
    St := TAppSettings.CreateFor(F);
    try
      St.Load;
      AssertEquals('a file without the key', 0, St.Data.WinDpi);
      AssertTrue(St.Save(W));
    finally
      St.Free;
    end;
    Ini := TMemIniFile.Create(F);
    try
      AssertEquals(Dpi, Ini.ReadInteger('Window', 'SizeDpi', -5));
      AssertEquals('the size is in pixels as before', 1200, Ini.ReadInteger('Window', 'Width', 0));
      Ini.WriteInteger('Window', 'SizeDpi', 192);
      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
    St := TAppSettings.CreateFor(F);
    try
      St.Load;
      AssertEquals(192, St.Data.WinDpi);
      AssertEquals('reading changes no size', 1200, St.Data.WinWidth);
      AssertEquals(800, St.Data.WinHeight);
    finally
      St.Free;
    end;
    Ini := TMemIniFile.Create(F);
    try
      Ini.WriteInteger('Window', 'SizeDpi', 7);
      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
    St := TAppSettings.CreateFor(F);
    try
      St.Load;
      AssertEquals('a value that cannot be one', 0, St.Data.WinDpi);
    finally
      St.Free;
    end;
  finally
    W.Free;
  end;
end;

procedure TTestMonitorDpi.AnEdgeAtMinusOneIsStillAPlace;
var
  St: TAppSettings;
  W: TForm;
begin
  AssertEquals('the value that means no place is never stored for a place', -2, PlaceToStore(-1));
  AssertEquals(-2, PlaceToStore(-2));
  AssertEquals(0, PlaceToStore(0));
  AssertEquals(-1920, PlaceToStore(-1920));
  AssertEquals(350, PlaceToStore(350));
  W := TForm.CreateNew(nil);
  St := TAppSettings.CreateFor(FDir + 'AulumicNS.ini');
  try
    St.Load;
    AssertEquals('a first start has no place', -1, St.Data.WinLeft);
    AssertEquals(-1, St.Data.WinTop);
    W.SetBounds(-1, -1, 1200, 800);
    St.TakeWindow(W);
    AssertTrue('left', St.Data.WinLeft < -1);
    AssertTrue('top', St.Data.WinTop < -1);
    AssertEquals(1200, St.Data.WinWidth);
    W.SetBounds(300, 200, 1200, 800);
    St.TakeWindow(W);
    AssertEquals('any other place as it is', 300, St.Data.WinLeft);
    AssertEquals(200, St.Data.WinTop);
  finally
    St.Free;
    W.Free;
  end;
end;

{ a page of 2000 pixels in a view of 500, scrolled to 400, in a window that
  goes from one scaling to another }
function TTestMonitorDpi.ScrollAfter(AFromDpi, AToDpi: Integer): Integer;
var
  F: TAuForm;
  Box: TAuScrollBox;
begin
  F := WindowAt(AFromDpi);
  try
    F.SetBounds(0, 0, 600, 500);
    Box := TAuScrollBox.Create(F);
    Box.Parent := F;
    Box.SetBounds(0, 0, 600, 500);
    Box.ContentHeight := 2000;
    Box.ScrollTo(400);
    AssertEquals('scrolled', 400, Box.ScrollOffset);
    F.RescaleTo(AToDpi);
    AssertEquals('the content has the new scaling', Round(2000 * AToDpi / AFromDpi), Box.ContentHeight);
    Result := Box.ScrollOffset;
    AssertEquals('the content is where the bar says', -Result, Box.Content.Top);
  finally
    F.Free;
  end;
end;

procedure TTestMonitorDpi.AScrolledPageKeepsItsPlaceAtAnotherScaling;
begin
  AssertEquals('100 % to 200 %', 800, ScrollAfter(96, 192));
  AssertEquals('200 % to 100 %', 200, ScrollAfter(192, 96));
  AssertEquals('100 % to 150 %', 600, ScrollAfter(96, 144));
end;

procedure TTestMonitorDpi.WithoutAnotherScalingThePageStaysWhereItIs;
begin
  AssertEquals(400, ScrollAfter(144, 144));
  AssertEquals(400, ScrollAfter(96, 96));
end;

{ a fixed dialog of 400 x 600 with a button at its lower edge, its handle made
  as Windows makes it, on a screen of AWorkW x AWorkH }
function FixedWindow(AWorkW, AWorkH: Integer; ASizeable: Boolean; out AButton: TAuButton;
  out ABuilt: Integer): TAuForm;
begin
  ForcedWorkW := AWorkW;
  ForcedWorkH := AWorkH;
  CurDpi := 96;
  Result := TAuForm.CreateAu(nil, 'Fixed', 400, 600);
  if ASizeable then Result.BorderStyle := bsSizeable;
  AButton := Result.AddButton(Result, 'OK', 20, 550, 100);
  ABuilt := Result.ClientHeight;
  Result.HandleNeeded;
  Result.SetBounds(-4000, 0, Result.Width, Result.Height);
  Result.Position := poDesigned;
  Result.Show;                       // (LCL lays out only a window that is shown)
end;

procedure TTestMonitorDpi.AFixedWindowFitsAScreenThatIsLower;
var
  F: TAuForm;
  B: TAuButton;
  Built: Integer;
  P: TPoint;
begin
  ForcedDpi := 96;
  F := FixedWindow(1097, 500, False, B, Built);
  try
    AssertTrue('it scrolls', F.BodyScroll <> nil);
    AssertEquals('as high as the screen', 500, F.ClientHeight);
    AssertEquals('the body keeps its height', 600, F.BodyHeight);
    AssertEquals('the body keeps its width', 400, F.Body.Width);
    F.BodyScroll.ScrollTo(10000);
    P := B.ClientToParent(Point(0, B.Height), F);
    AssertTrue(Format('the button is in view at the end: %d', [P.Y]), (P.Y <= 500) and (P.Y > F.TitleBar.Height));
  finally
    F.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

procedure TTestMonitorDpi.AFixedWindowThatFitsIsLeftAlone;
var
  F: TAuForm;
  B: TAuButton;
  Built: Integer;
begin
  ForcedDpi := 96;
  F := FixedWindow(1097, 700, False, B, Built);
  try
    AssertTrue('no scroll box', F.BodyScroll = nil);
    AssertEquals('its height', Built, F.ClientHeight);
    AssertEquals('its width', 400, F.ClientWidth);
    AssertTrue('the body in the window itself', F.Body.Parent = F);
  finally
    F.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

procedure TTestMonitorDpi.AWindowThatCanBeResizedGetsNoScrollBox;
var
  F: TAuForm;
  B: TAuButton;
  Built: Integer;
begin
  ForcedDpi := 96;
  F := FixedWindow(1097, 500, True, B, Built);
  try
    AssertTrue('no scroll box', F.BodyScroll = nil);
  finally
    F.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

{ is all that is seen of the window (its frame is not) on the screen of
  AWorkW x AWorkH? }
procedure CheckOnScreen(const AWhat: string; F: TAuForm; AWorkW, AWorkH: Integer);
var
  R: TRect;
  P: TPoint;
begin
  P := F.ClientToScreen(Point(0, 0));
  R := Bounds(P.X, P.Y, F.ClientWidth, F.ClientHeight);
  TAssert.AssertTrue(Format('%s: %d,%d - %d,%d in %d x %d', [AWhat, R.Left, R.Top, R.Right, R.Bottom, AWorkW, AWorkH]),
    (R.Left >= 0) and (R.Top >= 0) and (R.Right <= AWorkW) and (R.Bottom <= AWorkH));
end;

{ the resolution changes under an open window: it gets lower and moves up, and
  has its own height again when there is room }
procedure TTestMonitorDpi.AWindowFollowsAScreenThatChangesWhileItIsOpen;
var
  F: TAuForm;
  B: TAuButton;
  Built, Outer: Integer;
begin
  ForcedDpi := 96;
  F := FixedWindow(1600, 900, False, B, Built);
  try
    F.SetBounds(1150, 250, F.Width, F.Height);
    Application.ProcessMessages;
    AssertEquals('it stays where there is room', 250, F.Top);
    CheckOnScreen('large', F, 1600, 900);
    Outer := F.ClientHeight;
    ForcedWorkW := 1097;
    ForcedWorkH := 700;
    SendMessage(F.Handle, WM_DISPLAYCHANGE, 32, 0);
    Application.ProcessMessages;
    CheckOnScreen('moved', F, 1097, 700);
    AssertEquals('as high as before', Outer, F.ClientHeight);
    { the taskbar takes room }
    ForcedWorkH := 500;
    SendMessage(F.Handle, WM_SETTINGCHANGE, SPI_SETWORKAREA, 0);
    Application.ProcessMessages;
    CheckOnScreen('lower', F, 1097, 500);
    AssertTrue('it scrolls', F.BodyScroll <> nil);
    ForcedWorkH := 900;
    SendMessage(F.Handle, WM_DISPLAYCHANGE, 32, 0);
    Application.ProcessMessages;
    AssertEquals('its own height again', Outer, F.ClientHeight);
  finally
    F.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

{ a window that was hidden, as the EQ window is, while the screen changed }
procedure TTestMonitorDpi.AWindowShownAgainFitsTheScreenOfNow;
var
  F: TAuForm;
  B: TAuButton;
  Built: Integer;
begin
  ForcedDpi := 96;
  F := FixedWindow(1600, 900, False, B, Built);
  try
    F.SetBounds(1150, 250, F.Width, F.Height);
    Application.ProcessMessages;
    F.Hide;
    ForcedWorkW := 1097;
    ForcedWorkH := 569;
    F.Show;
    Application.ProcessMessages;
    CheckOnScreen('shown again', F, 1097, 569);
  finally
    F.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

{ the EQ window open low on a large screen, then the screen becomes 1920 x 1080
  at 175 %, as Windows tells it: the new scaling with the rectangle it
  suggests, then the new resolution; and back }
{ 1920 x 1080 at 150 % less the taskbar of Windows (48 lines at 100 %): every
  page and every tab in one piece }
procedure TTestMonitorDpi.PreferencesFitsFullHdAt150WithoutScrolling;
var
  F: TAuForm;
  SL: TStringList;
  Fit: string;
begin
  ForcedDpi := 144;
  CurDpi := 144;
  ForcedWorkW := 1920;
  ForcedWorkH := 1080 - 72;
  SL := TStringList.Create;
  F := nil;
  try
    F := CreatePrefsForm(nil, SL, 0);
    F.Position := poDesigned;
    F.SetBounds(-4000, 0, F.Width, F.Height);
    F.Show;
    Application.ProcessMessages;
    AssertTrue(Format('As high as the screen at most: %d', [F.ClientHeight]), F.ClientHeight <= ForcedWorkH);
    AssertTrue('The window itself does not scroll', F.BodyScroll = nil);
    Fit := PrefsPageFit(F);
    AssertTrue('Something was measured', Pos('Shortcuts', Fit) > 0);
    AssertEquals(Fit, 0, Pos('SCROLLS', Fit));
  finally
    F.Free;
    SL.Free;
    ForcedDpi := 0;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

procedure TTestMonitorDpi.TheEqWindowFollowsAnotherScaling;
const
  NEW_DPI = 168;
var
  F: TAuToneForm;
  R: TRect;
  Was, WasH: Integer;

  procedure Change(ADpi, AWorkW, AWorkH: Integer);
  begin
    Windows.GetWindowRect(F.Handle, R);
    R := Bounds(MulDiv(R.Left, ADpi, F.PixelsPerInch), MulDiv(R.Top, ADpi, F.PixelsPerInch),
      MulDiv(R.Right - R.Left, ADpi, F.PixelsPerInch), MulDiv(R.Bottom - R.Top, ADpi, F.PixelsPerInch));
    SendMessage(F.Handle, LM_DPICHANGED, MakeWParam(ADpi, ADpi), LPARAM(@R));
    ForcedWorkW := AWorkW;
    ForcedWorkH := AWorkH;
    SendMessage(F.Handle, WM_DISPLAYCHANGE, 32, 0);
    Application.ProcessMessages;
  end;

begin
  ForcedDpi := 0;
  ForcedWorkW := 3840;
  ForcedWorkH := 2088;
  F := TAuToneForm.CreateTone(nil);
  try
    F.Position := poDesigned;
    F.Show;
    F.SetBounds(1282, 700, F.Width, F.Height);
    Application.ProcessMessages;
    Was := F.PixelsPerInch;
    WasH := F.ClientHeight;
    Change(NEW_DPI, 1920, 996);
    AssertEquals('the new scaling', NEW_DPI, F.PixelsPerInch);
    CheckOnScreen('at 175 %', F, 1920, 996);
    AssertTrue(Format('its own height, no band under it: %d', [F.ClientHeight]), Abs(F.ClientHeight - MulDiv(558, NEW_DPI, 96)) <= 2);
    AssertTrue('it need not scroll', F.BodyScroll = nil);
    Change(Was, 3840, 2088);
    AssertTrue(Format('back: %d and %d', [WasH, F.ClientHeight]), Abs(F.ClientHeight - WasH) <= 3);
  finally
    F.Free;
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

initialization
  RegisterTest(TTestMonitorDpi);

end.
