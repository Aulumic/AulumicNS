unit AuForms;

{ ==============================================================================
  AulumicNS - AuForms
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Base window class (TAuForm: themed title bar and background, Enter /
  Escape handling, follows theme switches), message and input dialogs, and
  toast notifications. All windows are built in code - no .lfm files.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Math, Controls, Forms, ExtCtrls, LCLType, LMessages,
  AuGfx, AuAnim, AuTheme, AuIcons, AuControls, AuTitleBar;

type
  { what a window remembers: its size (one that can be resized), its place }
  TAuKeep = (akSize, akPlace);
  TAuKeeps = set of TAuKeep;

  { TAuForm }

  TAuForm = class(TForm)
  private
    FDefaultButton: TAuButton;
    FIsDialog: Boolean;
    FTitleBar: TAuTitleBar;
    FBody: TAuPanel;
    FBodyScroll: TAuScrollBox;
    FCloakPending: Boolean;     // shown cloaked, AUM_UNCLOAK posted
    FFade: TAuWindowFade;       // fades in when it opens (not the main window)
    FFadeIn: Boolean;
    FDropIn: Integer;
    FThemeShot: TGfxBitmap;     // how the window looked before the theme changed
    FCreateExtra96: Integer;    // the height Windows added at CreateWnd (96 DPI)
    FCreateExtraKnown: Boolean;
    FHelpButton: Boolean;       // the "?" button is in the title bar
    FMemory: PAuWindowMemory;   // RememberIn (nil: nothing is remembered)
    FKeeps: TAuKeeps;
    { the size and place the program gave the window, and whether the user
      changed them since: only then they are remembered }
    FPutKnown, FSized, FMoved: Boolean;
    { what is remembered cannot be used on the screens that are there now: the
      window has its standard size and place. The first thing the user does to
      it is remembered whole }
    FAstray: Boolean;
    FStandardW, FStandardH: Integer;   // the size without anything remembered (96 DPI; 0 = not known)
    FPutL, FPutT, FPutW, FPutH: Integer;
    procedure HelpButtonClick(Sender: TObject);
    procedure ThemeFade(Data: PtrInt);
    function GetBody: TWinControl;
    function DialogArea(out AArea: TRect): Boolean;
    function OpensAtItsPlace: Boolean;
    function PlaceMonitor: TMonitor;
    procedure MarkPut;
    procedure NoteWindow;
    procedure FitFixedWindow;
    function MemoryIsUsable: Boolean;
    procedure OpenAtStandardPlace;
    procedure StayOnScreen;
    function ParentFor(AParent: TWinControl): TWinControl;
    procedure ThemeChanged(Sender: TObject);
    procedure WMDpiChangedAu(var Msg: TLMessage); message LM_DPICHANGED;
  protected
    { the colour of the window where no control covers it }
    function FormBack: TARGB; virtual;
    procedure CreateWnd; override;
    { A minimized window has a client area of nothing. On its way back it is
      not minimized any more, but for a moment it still has the client area of
      a minimized one: a strip, whose size depends on the scaling. The window
      keeps the layout it had (see TAuPanel.AlignControls) while there is no
      room below the title bar, or less than half of the least size it has: it
      is laid out again when Windows gives it its size back. }
    procedure AlignControls(AControl: TControl; var RemainingClientRect: TRect); override;
    procedure RealSetText(const AValue: TCaption); override;
    procedure WndProc(var TheMessage: TLMessage); override;
    { the window has been painted and is on the screen (every time it is shown) }
    procedure NowOnScreen; virtual;
    { two moments before that: the window is about to be shown (its handles
      exist), and it is about to be painted for the first time }
    procedure AboutToShow; virtual;
    procedure AboutToPaint; virtual;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    { the help topic that F1 and the "?" button open (HelpKeyword; a window
      whose topic follows what it shows overrides it) and the button's hint }
    function HelpTopic: string; virtual;
    function HelpHint: string; virtual;
    procedure ThemeUpdated; virtual;
    procedure DpiUpdated; virtual;
    procedure VisibleChanging; override;
    { For a window that changes its size by itself (a small page, then a list):
      what is done between the two is the program's doing, not the user's, so
      it is not remembered; EndPut also brings the window back onto its
      screen. }
    procedure BeginPut;
    procedure EndPut;
    { the top left corner to remember: of the size the window opens with }
    function PlaceToNote: TPoint; virtual;
    { the size it has now is one to remember }
    function NotesSize: Boolean; virtual;
    { gives the window a size that SizeToRemember gave }
    procedure SetRememberedSize(AW, AH: Integer);
    { whether such a size is one for the screen the window opens on: not larger
      than it by more than a tenth }
    function RememberedSizeFits(AW, AH: Integer): Boolean;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer = 0); override;
    constructor CreateAu(AOwner: TComponent; const ACaption: string; AW, AH: Integer);
    destructor Destroy; override;
    { rescales the whole window (geometry, cached sizes, fonts) to a new DPI }
    procedure RescaleTo(NewDpi: Integer);
    { replaces the Windows title bar with TAuTitleBar (call before the other
      controls are created, so that it is the topmost one) }
    procedure EnableCustomFrame;
    { puts the "?" button into the title bar of a window with a HelpKeyword,
      once; called when the window is about to be shown and before a picture
      of it is taken, so the keyword may be set at any time before }
    procedure AddHelpButton;
    function HasHelpButton: Boolean;
    property TitleBar: TAuTitleBar read FTitleBar;
    { the area below the title bar: a dialog (CreateAu) places its controls on
      this panel; the Add* methods take Self for it. Self without a body. }
    property Body: TWinControl read GetBody;
    { the client height below the title bar }
    function BodyHeight: Integer;
    { the size to remember for a sizable window, in 96-DPI
      units, so that CreateAu(.., W, H) brings it back as it is. The height
      is BodyHeight less the caption and frame Windows added when the handle
      was created (measured in CreateWnd; NewWindowCaptionExtra misses the
      padded border of a sizable frame) - remembering BodyHeight itself would
      make the window about 30 px higher at every opening. }
    procedure SizeToRemember(out W, H: Integer);
    { makes the window at most as large as the work area of the
      main window's monitor (less a margin). Only for a window whose content
      follows its size (a sizable one, scrolling pages): a small screen at a
      large scaling (1920 x 1080 at 150 % leaves 1280 x 688). }
    procedure FitToWorkArea;
    { Called by a constructor in place of FitToWorkArea, once the border and
      the smallest size are set. The window opens with the size and at the
      place it had the last time, wholly on its screen, and writes both into
      AMemory when the user moves or resizes it. A window that was never moved
      opens where Position puts it. One whose screen is gone, or that is too
      large for its screen, opens as if nothing were remembered: with its
      standard size, where Position puts it; AMemory stays as it is until the
      user moves or resizes the window. A maximized or minimized window keeps
      what it had before. AMemory = nil: nothing is remembered. }
    procedure RememberIn(AMemory: PAuWindowMemory; AKeeps: TAuKeeps);
    { the box a window of a fixed size scrolls in on a screen that is lower than
      the window (nil: it fits, or can be resized) }
    property BodyScroll: TAuScrollBox read FBodyScroll;
    { moves the window, at the size it has, back into AArea when it reaches
      out of it (its top left corner stays inside when it is larger) }
    procedure KeepInArea(const AArea: TRect);
    { the Tab key goes through the controls of AParent that take the focus
      from left to right, whatever the order they were created in (a row of
      buttons that is built from its right end) }
    procedure TabOrderLeftToRight(AParent: TWinControl);
    { renders the client area into a PNG file: every control paints itself
      (TAuControl.RenderTo), so it works without a composited desktop
      (screenshot mode, the help screenshots) }
    procedure SaveImage(const AFileName: string);
    function AddLabel(AParent: TWinControl; const ACaption: string; X, Y, W: Integer; ADim: Boolean = True): TAuLabel;
    { gives a label of several lines (its width, font and text are set) the
      height its text needs, at least AMinH; the height, unscaled. What is
      below it is placed by that. }
    function FitHeight(ALabel: TAuLabel; AMinH: Integer): Integer;
    function AddHeading(AParent: TWinControl; const ACaption: string; X, Y, W: Integer): TAuLabel;
    function AddEdit(AParent: TWinControl; X, Y, W: Integer; const AText: string = ''): TAuEdit;
    function AddSpin(AParent: TWinControl; X, Y, W, AMin, AMax, AValue: Integer): TAuEdit;
    function AddCombo(AParent: TWinControl; X, Y, W: Integer; const AItems: array of string; AIndex: Integer = 0): TAuCombo;
    function AddCheck(AParent: TWinControl; const ACaption: string; X, Y, W: Integer; AChecked: Boolean): TAuCheckBox;
    function AddSwitch(AParent: TWinControl; const ACaption, ADesc: string; X, Y, W: Integer; AChecked: Boolean): TAuSwitch;
    function AddRadio(AParent: TWinControl; const ACaption: string; X, Y, W, AGroup: Integer; AChecked: Boolean): TAuRadio;
    function AddButton(AParent: TWinControl; const ACaption: string; X, Y, W: Integer;
      AKind: TAuButtonKind = bkNormal; AClick: TNotifyEvent = nil): TAuButton;
    property DefaultButton: TAuButton read FDefaultButton write FDefaultButton;
    property IsDialog: Boolean read FIsDialog write FIsDialog;
    { fades in when it is shown (windows made with CreateAu: on) }
    property FadeIn: Boolean read FFadeIn write FFadeIn;
    { > 0: the window also comes down this far (unscaled pixels) into its
      place while it fades in - the cover and the artist viewer }
    property DropIn: Integer read FDropIn write FDropIn;
  end;

var
  { opens the help at a topic; set by the help window's unit. F1 in a
    TAuForm with a HelpKeyword calls it with that keyword. }
  AuShowHelp: procedure(const ATopic: string) = nil;

type
  TAuMsgKind = (amInfo, amWarning, amError, amQuestion);
  TAuMsgButtons = (abOK, abOKCancel, abYesNo, abYesNoCancel);

  { TAuToast - transient notification at the bottom of a window }

  TAuToast = class(TAuControl)
  private
    FTitle, FText: string;
    FIcon: TAuIcon;
    FTimer: TTimer;
    FBottom: Integer;
    procedure TimerTick(Sender: TObject);
  protected
    procedure DoPaint(G: TGfx); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure ScaleCached(K: Double); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure DpiChanged; override;
    procedure ShowToast(const ATitle, AText: string; AIcon: TAuIcon = icInfo; AMillis: Integer = 3200);
    procedure Place;
    property BottomOffset: Integer read FBottom write FBottom;
  end;

const
  { how far the cover and the artist viewer come down as they open (unscaled) }
  VIEWER_DROP_PX = 140;
  AppTitle = 'Aulumic';

{ the font of the interface (AuGfx.UIFONT_*): in use at once, every open window
  is laid out again }
procedure SetUIFont(AKind: Integer);
{ every open window is laid out again: the font or the size of the texts has
  changed }
procedure RelayoutAllForms;
function AuMessage(const Msg: string; Kind: TAuMsgKind = amInfo; Buttons: TAuMsgButtons = abOK;
  const Title: string = AppTitle): TModalResult;
function AuInput(const Title, Prompt: string; var Value: string): Boolean;
{ The work area that limits the size of a dialog: the main window's monitor
  (AMainArea) - or its owner's (AOwnerArea) when the owner is a window at
  another scaling than the main window, which a monitor of its own gave it. }
function AreaForDialog(const AMainArea, AOwnerArea: TRect; AMainDpi, AOwnerDpi: Integer): TRect;
{ moves R, at its size, into AArea; True when it had to be moved }
function MoveRectIntoArea(const AArea: TRect; var R: TRect): Boolean;
{ the message window of AuMessage, not shown yet (screenshot mode) }
function CreateMessageForm(const Msg: string; Kind: TAuMsgKind = amInfo; Buttons: TAuMsgButtons = abOK;
  const Title: string = AppTitle): TAuForm;

implementation

{ ---- TAuForm ---- }

constructor TAuForm.CreateNew(AOwner: TComponent; Num: Integer);
var
  D: Integer;
begin
  { a dialog starts with the DPI of the window that owns it }
  D := CurDpi;
  if (AOwner is TCustomForm) and (TCustomForm(AOwner).PixelsPerInch >= 48) then
    D := TCustomForm(AOwner).PixelsPerInch;
  inherited CreateNew(AOwner, Num);
  Scaled := False;              // scaling is done by RescaleTo, not by the LCL
  PixelsPerInch := D;
  CurDpi := D;
  Color := ToTColor(clBg);
  KeyPreview := True;
  AddThemeListener(@ThemeChanged);
end;

{ a dialog: our own title bar in the background colour (no icon, only the
  close button; minimize / maximize when a descendant allows them) and the
  body panel below it, AW x AH (unscaled) }
constructor TAuForm.CreateAu(AOwner: TComponent; const ACaption: string; AW, AH: Integer);
begin
  CreateNew(AOwner, 0);
  FIsDialog := True;
  FFadeIn := True;
  Caption := ACaption;
  BorderStyle := bsDialog;
  BorderIcons := [biSystemMenu];
  Position := poOwnerFormCenter;
  EnableCustomFrame;
  FTitleBar.ShowIcon := False;
  FTitleBar.BackRole := crBg;
  FBody := TAuPanel.Create(Self);
  FBody.Parent := Self;
  FBody.Align := alClient;
  FBody.BackRole := crBg;
  FBody.BorderSides := 0;
  FBody.TabStop := False;
  ClientWidth := S(AW);
  ClientHeight := S(AH) + FTitleBar.Height;
end;

function TAuForm.GetBody: TWinControl;
begin
  if FBody <> nil then Result := FBody else Result := Self;
end;

function TAuForm.ParentFor(AParent: TWinControl): TWinControl;
begin
  if (AParent = Self) and (FBody <> nil) then Result := FBody else Result := AParent;
end;

function TAuForm.BodyHeight: Integer;
begin
  if FBodyScroll <> nil then Exit(FBodyScroll.ContentHeight);
  Result := ClientHeight;
  if (FTitleBar <> nil) and FTitleBar.Visible then Dec(Result, FTitleBar.Height);
end;

{ the height a window grows by when its handle is created:
  until then Height is its client height; Windows puts a caption and a frame
  around it, and the own title bar (WM_NCCALCSIZE) turns them into client
  area. Measured: caption + fixed frame for a dialog, caption + resize frame
  for a sizable window (at the DPI of the main window) }
type
  TGetDpiForWindowF = function(Wnd: HWND): UINT; stdcall;
  TGetSystemMetricsForDpiF = function(Index: Integer; Dpi: UINT): Integer; stdcall;

function NewWindowCaptionExtra(ASizeable: Boolean): Integer;
var
  Lib: HMODULE;
  PDpi: TGetDpiForWindowF;
  PMet: TGetSystemMetricsForDpiF;
  Dpi: UINT;
  FrameIdx: Integer;
begin
  if ASizeable then FrameIdx := SM_CYSIZEFRAME else FrameIdx := SM_CYFIXEDFRAME;
  Lib := GetModuleHandle('user32.dll');
  PDpi := nil;
  PMet := nil;
  if Lib <> 0 then
  begin
    PDpi := TGetDpiForWindowF(GetProcAddress(Lib, 'GetDpiForWindow'));
    PMet := TGetSystemMetricsForDpiF(GetProcAddress(Lib, 'GetSystemMetricsForDpi'));
  end;
  Dpi := 0;
  if Assigned(PDpi) and (Application.MainForm <> nil) and Application.MainForm.HandleAllocated then
    Dpi := PDpi(Application.MainForm.Handle);
  if Assigned(PMet) and (Dpi >= 48) then
    Result := PMet(SM_CYCAPTION, Dpi) + PMet(FrameIdx, Dpi) + 2
  else
    Result := GetSystemMetrics(SM_CYCAPTION) + GetSystemMetrics(FrameIdx) + 2;
end;

procedure TAuForm.SizeToRemember(out W, H: Integer);
var
  Dpi: Integer;
begin
  Dpi := PixelsPerInch;
  if Dpi < 48 then Dpi := 96;
  W := Round(ClientWidth * 96 / Dpi);
  if FCreateExtraKnown then H := Round(BodyHeight * 96 / Dpi) - FCreateExtra96
  else H := Round((BodyHeight - NewWindowCaptionExtra(BorderStyle in [bsSizeable, bsSizeToolWin])) * 96 / Dpi);
end;

function AreaForDialog(const AMainArea, AOwnerArea: TRect; AMainDpi, AOwnerDpi: Integer): TRect;
begin
  if (AMainDpi >= 48) and (AOwnerDpi >= 48) and (AOwnerDpi <> AMainDpi) and
    (AOwnerArea.Right > AOwnerArea.Left) and (AOwnerArea.Bottom > AOwnerArea.Top) then
    Result := AOwnerArea
  else
    Result := AMainArea;
end;

function MoveRectIntoArea(const AArea: TRect; var R: TRect): Boolean;
var
  W, H, L, T: Integer;
begin
  W := R.Right - R.Left;
  H := R.Bottom - R.Top;
  L := R.Left;
  T := R.Top;
  if L + W > AArea.Right then L := AArea.Right - W;
  if L < AArea.Left then L := AArea.Left;
  if T + H > AArea.Bottom then T := AArea.Bottom - H;
  if T < AArea.Top then T := AArea.Top;
  Result := (L <> R.Left) or (T <> R.Top);
  R := Bounds(L, T, W, H);
end;

procedure TAuForm.KeepInArea(const AArea: TRect);
var
  R, W: TRect;
  P: Windows.TPoint;
begin
  R := Bounds(Left, Top, Width, Height);
  { with the own title bar the client area is all that is seen: the frame
    beside and below it is invisible, and a caption is not there }
  P.X := 0;
  P.Y := 0;
  if HandleAllocated and (FTitleBar <> nil) and Windows.GetClientRect(Handle, W) and Windows.ClientToScreen(Handle, P) then
    R := Bounds(P.X, P.Y, W.Right, W.Bottom);
  W := R;
  if MoveRectIntoArea(AArea, R) then SetBounds(Left + R.Left - W.Left, Top + R.Top - W.Top, Width, Height);
end;

{ the work area this window opens in }
function TAuForm.DialogArea(out AArea: TRect): Boolean;
var
  M, MO: TMonitor;
begin
  Result := False;
  { a window that opens where it was: the screen of that place, in the pixels
    of the scaling the window has now }
  if OpensAtItsPlace then
  begin
    M := PlaceMonitor;
    if M <> nil then
    begin
      AArea := WorkAreaOf(M);
      if (ForcedDpi = 0) and (M.PixelsPerInch >= 48) and (PixelsPerInch >= 48) and (M.PixelsPerInch <> PixelsPerInch) then
        AArea := Bounds(AArea.Left, AArea.Top, MulDiv(AArea.Right - AArea.Left, PixelsPerInch, M.PixelsPerInch),
          MulDiv(AArea.Bottom - AArea.Top, PixelsPerInch, M.PixelsPerInch));
      Exit(True);
    end;
  end;
  M := nil;
  if (Application.MainForm <> nil) and Application.MainForm.HandleAllocated then
    M := Screen.MonitorFromWindow(Application.MainForm.Handle);
  if M = nil then M := Screen.PrimaryMonitor;
  if M = nil then Exit;
  AArea := WorkAreaOf(M);
  { a dialog of a window that stands on a monitor with another scaling }
  if (Owner is TCustomForm) and TCustomForm(Owner).HandleAllocated and (Application.MainForm <> nil) then
  begin
    MO := Screen.MonitorFromWindow(TCustomForm(Owner).Handle);
    if MO <> nil then
      AArea := AreaForDialog(AArea, WorkAreaOf(MO), Application.MainForm.PixelsPerInch, TCustomForm(Owner).PixelsPerInch);
  end;
  Result := True;
end;

{ A window of a fixed size that is higher than the screen (1920 x 1080 at
  175 % leaves 569 lines) becomes as high as the screen, and what is below its
  title bar scrolls: the body moves into a scroll box at the height it was
  built for. A window that fits is left as it is. }
procedure TAuForm.FitFixedWindow;
var
  WA: TRect;
  Full, Room: Integer;
begin
  if (FBody = nil) or (FTitleBar = nil) or (BorderStyle in [bsSizeable, bsSizeToolWin]) then Exit;
  if not DialogArea(WA) then Exit;
  Room := WA.Bottom - WA.Top - FTitleBar.Height;
  if FBodyScroll <> nil then Full := FBodyScroll.ContentHeight
  else Full := ClientHeight - FTitleBar.Height;
  if (Room < S(120)) or ((FBodyScroll = nil) and (Full <= Room)) then Exit;
  if FBodyScroll = nil then
  begin
    FBodyScroll := TAuScrollBox.Create(Self);
    FBodyScroll.BackRole := FBody.BackRole;
    FBodyScroll.TabStop := False;
    FBodyScroll.Parent := Self;
    FBodyScroll.Align := alClient;
    FBodyScroll.Content.BackRole := FBody.BackRole;
    FBodyScroll.Content.TabStop := False;
    FBodyScroll.ContentHeight := Full;
    FBody.Parent := FBodyScroll.Content;
    { the scroll bar beside the body, not over it }
    ClientWidth := ClientWidth + S(12);
  end;
  ClientHeight := FTitleBar.Height + Min(Full, Room);
  FBodyScroll.Relayout;
end;

{ with its standard size in the middle of the screen of the main window }
procedure TAuForm.OpenAtStandardPlace;
var
  A: TRect;
begin
  FAstray := True;
  if not DialogArea(A) then Exit;
  if (FStandardW > 0) and (akSize in FKeeps) and NotesSize then SetRememberedSize(FStandardW, FStandardH);
  FitToWorkArea;
  SetBounds(A.Left + (A.Right - A.Left - Width) div 2, A.Top + (A.Bottom - A.Top - Height) div 2, Width, Height);
end;

{ The window as it is on its screen now: not higher than it (FitFixedWindow)
  and wholly inside its work area; at its standard place when its screen is
  gone (one that was hidden there). Asked when the window is about to be seen
  and when the resolution, the scaling or the taskbar changed while it is
  open. The main window and a maximized one are the business of Windows. }
procedure TAuForm.StayOnScreen;
var
  M: TMonitor;
begin
  if (FTitleBar = nil) or not HandleAllocated or (WindowState <> wsNormal) or (Self = Application.MainForm) then Exit;
  { (what is done here is not the user's doing: see NoteWindow) }
  FPutKnown := False;
  FitFixedWindow;
  if not PlaceStillThere(MonitorWorkAreas, Bounds(Left, Top, Width, Height)) then OpenAtStandardPlace;
  M := Screen.MonitorFromWindow(Handle);
  if M <> nil then KeepInArea(WorkAreaOf(M));
  MarkPut;
end;

{ ---- the size and the place of the last time ---- }

function TAuForm.OpensAtItsPlace: Boolean;
begin
  Result := (FMemory <> nil) and not FAstray and (akPlace in FKeeps) and
    (FMemory^.Left <> WINDOW_NO_PLACE) and (FMemory^.Top <> WINDOW_NO_PLACE);
end;

{ the monitor of the place the window had, the nearest one when that place is
  on none; once the window is made: the monitor it is on }
function TAuForm.PlaceMonitor: TMonitor;
begin
  if HandleAllocated then Result := Screen.MonitorFromWindow(Handle)
  else Result := Screen.MonitorFromRect(Bounds(FMemory^.Left, FMemory^.Top, Width, Height));
end;

procedure TAuForm.SetRememberedSize(AW, AH: Integer);
begin
  if HandleAllocated and FCreateExtraKnown then Inc(AH, FCreateExtra96);
  ClientWidth := MulDiv(AW, PixelsPerInch, 96);
  ClientHeight := MulDiv(AH, PixelsPerInch, 96) + FTitleBar.Height;
end;

function TAuForm.RememberedSizeFits(AW, AH: Integer): Boolean;
var
  A: TRect;
begin
  if not DialogArea(A) then Exit(True);
  Result := (Int64(MulDiv(AW, PixelsPerInch, 96)) * 10 <= Int64(A.Right - A.Left) * 11) and
    (Int64(MulDiv(AH, PixelsPerInch, 96) + FTitleBar.Height) * 10 <= Int64(A.Bottom - A.Top) * 11);
end;

{ whether the window can open with what is remembered of it }
function TAuForm.MemoryIsUsable: Boolean;
var
  W, H: Integer;
  M: TMonitor;
  Sized: Boolean;
begin
  Sized := (akSize in FKeeps) and NotesSize and (FMemory^.W > 0) and (FMemory^.H > 0);
  if not OpensAtItsPlace then Exit(not Sized or RememberedSizeFits(FMemory^.W, FMemory^.H));
  W := ClientWidth;
  H := ClientHeight;
  if Sized then
  begin
    W := MulDiv(FMemory^.W, PixelsPerInch, 96);
    H := MulDiv(FMemory^.H, PixelsPerInch, 96) + FTitleBar.Height;
  end;
  { in the pixels of the screen it was on }
  M := PlaceMonitor;
  if (M <> nil) and (ForcedDpi = 0) and (M.PixelsPerInch >= 48) and (PixelsPerInch >= 48) then
  begin
    W := MulDiv(W, M.PixelsPerInch, PixelsPerInch);
    H := MulDiv(H, M.PixelsPerInch, PixelsPerInch);
  end;
  Result := PlaceStillThere(MonitorWorkAreas, Bounds(FMemory^.Left, FMemory^.Top, W, H));
end;

procedure TAuForm.RememberIn(AMemory: PAuWindowMemory; AKeeps: TAuKeeps);
const
  { the frame around a window that can be resized is not seen: a window at the
    edge of the screen reaches this far over it }
  FRAME_REACH = 12;
var
  M: TMonitor;
  R, A: TRect;
begin
  FMemory := AMemory;
  FKeeps := AKeeps;
  FStandardW := MulDiv(ClientWidth, 96, PixelsPerInch);
  FStandardH := MulDiv(ClientHeight - FTitleBar.Height, 96, PixelsPerInch);
  FAstray := (FMemory <> nil) and not MemoryIsUsable;
  if (FMemory <> nil) and not FAstray and (akSize in FKeeps) and NotesSize and (FMemory^.W > 0) and (FMemory^.H > 0) then
    SetRememberedSize(FMemory^.W, FMemory^.H);
  FitToWorkArea;
  { (pictures of the screenshot mode show no place) }
  if not OpensAtItsPlace then Exit;
  M := PlaceMonitor;
  if M = nil then Exit;
  A := WorkAreaOf(M);
  InflateRect(A, S(FRAME_REACH), S(FRAME_REACH));
  R := Bounds(FMemory^.Left, FMemory^.Top, Width, Height);
  MoveRectIntoArea(A, R);
  Position := poDesigned;
  SetBounds(R.Left, R.Top, Width, Height);
end;

procedure TAuForm.MarkPut;
begin
  FPutL := Left;
  FPutT := Top;
  FPutW := ClientWidth;
  FPutH := ClientHeight;
  FSized := False;
  FMoved := False;
  FPutKnown := True;
end;

{ the window was moved or got another size: what the user did is remembered }
procedure TAuForm.NoteWindow;
var
  P: TPoint;
begin
  if (FMemory = nil) or not FPutKnown or FCloakPending or not HandleAllocated or not IsWindowVisible(Handle) or
    IsZoomed(Handle) or IsIconic(Handle) then Exit;
  if (FFade <> nil) and FFade.Moving then Exit;
  if (ClientWidth <> FPutW) or (ClientHeight <> FPutH) then FSized := True;
  if (Left <> FPutL) or (Top <> FPutT) then FMoved := True;
  { a new size at a place that is gone, or a new place with a size that is too
    large, would bring the standard ones back at the next opening }
  if FAstray and (FSized or FMoved) then
  begin
    FAstray := False;
    FSized := True;
    FMoved := True;
  end;
  if FSized and (akSize in FKeeps) and NotesSize then SizeToRemember(FMemory^.W, FMemory^.H);
  if FMoved and (akPlace in FKeeps) then
  begin
    P := PlaceToNote;
    FMemory^.Left := PlaceToStore(P.X);
    FMemory^.Top := PlaceToStore(P.Y);
  end;
end;

function TAuForm.PlaceToNote: TPoint;
begin
  Result := Point(Left, Top);
end;

function TAuForm.NotesSize: Boolean;
begin
  Result := True;
end;

procedure TAuForm.BeginPut;
begin
  FPutKnown := False;
end;

procedure TAuForm.EndPut;
begin
  { a window that is not shown is brought onto its screen when it is }
  if Visible then StayOnScreen;
end;

{ A window that was only hidden is centred again by the LCL when it is shown
  (Position); one that was moved stays where it was left }
procedure TAuForm.VisibleChanging;
begin
  if not Visible and OpensAtItsPlace and (Position <> poDesigned) then Position := poDesigned;
  inherited VisibleChanging;
end;

procedure TAuForm.FitToWorkArea;
var
  WA: TRect;
  Margin, MaxW, MaxH: Integer;
  Fixed: Boolean;
begin
  if not DialogArea(WA) then Exit;
  { a window of a fixed size cannot be made larger by hand: it gets all of the
    screen when it needs it }
  Fixed := not (BorderStyle in [bsSizeable, bsSizeToolWin]);
  if Fixed or ((FMemory <> nil) and not FAstray and (akSize in FKeeps) and (FMemory^.W > 0)) then Margin := 0
  else Margin := S(16);
  MaxW := WA.Right - WA.Left - Margin;
  MaxH := WA.Bottom - WA.Top - Margin;
  if (MaxW < S(200)) or (MaxH < S(200)) then Exit;
  { the minimum first: it would keep the window from getting smaller }
  if Constraints.MinWidth > MaxW then Constraints.MinWidth := MaxW;
  if Constraints.MinHeight > MaxH then Constraints.MinHeight := MaxH;
  { the client area: with the own title bar it is the whole visible window
    (before the handle exists the LCL still counts a standard frame into
    Width / Height; a window of a fixed size loses that again: CreateWnd) }
  if not (HandleAllocated or Fixed) then Dec(MaxH, NewWindowCaptionExtra(True));
  if ClientWidth > MaxW then ClientWidth := MaxW;
  if ClientHeight > MaxH then ClientHeight := MaxH;
end;

procedure TAuForm.SaveImage(const AFileName: string);
var
  B: TGfxBitmap;
  X: TGfx;
  I: Integer;
  C: TControl;
  St: UINT;
begin
  AddHelpButton;
  CurDpi := PixelsPerInch;
  B := nil;
  X := TGfx.CreateBitmap(ClientWidth, ClientHeight);
  try
    X.FillRect(0, 0, ClientWidth, ClientHeight, FormBack);
    for I := 0 to ControlCount - 1 do
    begin
      C := Controls[I];
      if not (C.Visible and (C is TAuControl)) then Continue;
      St := X.Save;
      X.Translate(C.Left, C.Top);
      X.IntersectClipRect(0, 0, C.Width, C.Height);
      TAuControl(C).RenderTo(X);
      X.Restore(St);
    end;
    B := X.ToBitmap;
  finally
    X.Free;
  end;
  SaveBitmapPng(B, AFileName);
  DisposeBitmap(B);
end;

destructor TAuForm.Destroy;
begin
  Application.RemoveAsyncCalls(Self);
  { an animation of the window itself may still run, with a step routine here }
  AnimForget(Self);
  FreeAndNil(FThemeShot);
  FreeAndNil(FFade);
  RemoveThemeListener(@ThemeChanged);
  inherited Destroy;
end;

procedure TAuForm.CreateWnd;
var
  D, H0: Integer;
  R: TRect;
  M: TMonitor;
begin
  H0 := ClientHeight;             // before the handle: what CreateAu asked for
  inherited CreateWnd;
  ApplyTitleBar(Handle);
  if FTitleBar <> nil then
  begin
    { the border style may have changed after EnableCustomFrame }
    FTitleBar.Sizeable := BorderStyle in [bsSizeable, bsSizeToolWin];
    FTitleBar.ShowMinMax := (biMaximize in BorderIcons) and (BorderStyle in [bsSizeable, bsSingle]);
    FTitleBar.ShowMinimize := biMinimize in BorderIcons;
    InstallCustomFrame(Self, FTitleBar);
    { what Windows added to the height (caption and frame,
      now client area): SizeToRemember takes it off again }
    if not FCreateExtraKnown and Windows.GetClientRect(Handle, R) and (PixelsPerInch >= 48) then
    begin
      FCreateExtra96 := Round((R.Bottom - R.Top - H0) * 96 / PixelsPerInch);
      FCreateExtraKnown := True;
      { a window of a fixed size gets the height it was built for: its
        controls are placed from that height, and what Windows added would
        be an empty band under its buttons }
      if (FCreateExtra96 > 0) and not (BorderStyle in [bsSizeable, bsSizeToolWin]) then
      begin
        ClientHeight := H0;
        FCreateExtra96 := 0;
      end;
    end;
  end;
  { the window may have been created on a monitor with another DPI than the
    one the form was built for }
  if ForcedDpi > 0 then D := ForcedDpi else D := WindowDpi(Handle);
  if (D >= 48) and (D <> PixelsPerInch) then
  begin
    RescaleTo(D);
    { its place was worked out for the size it had before: a window that
      grew from its top left corner may reach over the edge of its monitor }
    if (ForcedDpi = 0) and (WindowState = wsNormal) then
    begin
      M := Screen.MonitorFromWindow(Handle);
      if M <> nil then KeepInArea(WorkAreaOf(M));
    end;
  end;
  FitFixedWindow;
end;

procedure TAuForm.AlignControls(AControl: TControl; var RemainingClientRect: TRect);
var
  Bar: Integer;
begin
  if FTitleBar <> nil then Bar := FTitleBar.Height else Bar := 0;
  if HandleAllocated and (IsIconic(Handle) or
    (RemainingClientRect.Right - RemainingClientRect.Left <= Constraints.MinWidth div 2) or
    (RemainingClientRect.Bottom - RemainingClientRect.Top <= Math.Max(Bar, Constraints.MinHeight div 2))) then Exit;
  inherited AlignControls(AControl, RemainingClientRect);
end;

procedure TAuForm.EnableCustomFrame;
begin
  if FTitleBar <> nil then Exit;
  FTitleBar := TAuTitleBar.Create(Self);
  FTitleBar.Parent := Self;
  FTitleBar.Align := alTop;
  FTitleBar.Top := 0;
  FTitleBar.Sizeable := BorderStyle in [bsSizeable, bsSizeToolWin];
  FTitleBar.ShowMinMax := (biMaximize in BorderIcons) and (BorderStyle in [bsSizeable, bsSingle]);
  if HandleAllocated then InstallCustomFrame(Self, FTitleBar);
end;

procedure TAuForm.RealSetText(const AValue: TCaption);
begin
  inherited RealSetText(AValue);
  if FTitleBar <> nil then FTitleBar.Invalidate;
end;

procedure TAuForm.WndProc(var TheMessage: TLMessage);
begin
  if HandleAllocated and (PixelsPerInch >= 48) then CurDpi := PixelsPerInch;
  { no white flash: the window is shown cloaked and uncloaked once all its
    controls have painted (the posted message comes before the first paint
    would; ShowModal's loop handles it too) }
  if TheMessage.Msg = AUM_UNCLOAK then
  begin
    FCloakPending := False;
    StayOnScreen;
    AboutToPaint;
    if FFadeIn then
    begin
      if FFade = nil then FFade := TAuWindowFade.Create(Self);
      if FDropIn > 0 then FFade.Start(S(FDropIn), ANIM_DROP) else FFade.Start(0);
    end
    else
      PaintAndUncloak(Handle);
    NowOnScreen;
    TheMessage.Result := 0;
    Exit;
  end;
  if TheMessage.Msg = AUM_STAYONSCREEN then
  begin
    if Visible then StayOnScreen;
    TheMessage.Result := 0;
    Exit;
  end;
  { A window that opens maximized gets no WM_SHOWWINDOW before it is on the
    screen, so the moment it is about to be shown is also taken from
    WM_WINDOWPOSCHANGING: without that it would stand there unpainted until
    the cloak came. }
  if (((TheMessage.Msg = WM_SHOWWINDOW) and (TheMessage.WParam <> 0) and (TheMessage.LParam = 0)) or
      ((TheMessage.Msg = WM_WINDOWPOSCHANGING) and (TheMessage.LParam <> 0) and
       ((PWindowPos(TheMessage.LParam)^.flags and SWP_SHOWWINDOW) <> 0))) and
    HandleAllocated and not FCloakPending then
  begin
    SetWindowCloak(Handle, True);
    FCloakPending := True;
    AddHelpButton;
    AboutToShow;
    PostMessage(Handle, AUM_UNCLOAK, 0, 0);
  end;
  inherited WndProc(TheMessage);
  if (TheMessage.Msg = LM_MOVE) or (TheMessage.Msg = LM_SIZE) then NoteWindow;
end;

procedure TAuForm.NowOnScreen;
begin
end;

function TAuForm.HelpTopic: string;
begin
  Result := HelpKeyword;
end;

function TAuForm.HelpHint: string;
begin
  Result := 'Help (F1)';
end;

procedure TAuForm.AddHelpButton;
begin
  if FHelpButton or (FTitleBar = nil) or (HelpTopic = '') then Exit;
  { the last of the window's own buttons, so it sits next to minimize }
  FHelpButton := FTitleBar.AddButton(icHelp, HelpHint, @HelpButtonClick) >= 0;
end;

function TAuForm.HasHelpButton: Boolean;
begin
  Result := FHelpButton;
end;

procedure TAuForm.HelpButtonClick(Sender: TObject);
begin
  if (HelpTopic <> '') and Assigned(AuShowHelp) then AuShowHelp(HelpTopic);
end;

procedure TAuForm.AboutToShow;
begin
end;

procedure TAuForm.AboutToPaint;
begin
end;

procedure TAuForm.WMDpiChangedAu(var Msg: TLMessage);
var
  R: PRect;
  NewDpi, W, H: Integer;
  WasMoved: Boolean;
begin
  Msg.Result := 0;
  if ForcedDpi > 0 then Exit;          // screenshot mode keeps its scaling
  NewDpi := HiWord(Cardinal(Msg.WParam));
  R := PRect(Msg.LParam);
  if (NewDpi >= 48) and (NewDpi <> PixelsPerInch) then RescaleTo(NewDpi);
  { the system suggests the new window rectangle (same physical size ratio) }
  if (R <> nil) and (FTitleBar <> nil) and not (BorderStyle in [bsSizeable, bsSizeToolWin]) then
  begin
    { a window of a fixed size has the size its contents need: the rectangle
      of Windows counts a caption and a frame the LCL would add once more }
    W := ClientWidth;
    H := ClientHeight;
    SetBounds(R^.Left, R^.Top, Width, Height);
    ClientWidth := W;
    ClientHeight := H;
    { moved here by the user: still a place to remember }
    WasMoved := FMoved;
    StayOnScreen;
    if WasMoved and FPutKnown then
    begin
      FMoved := True;
      NoteWindow;
    end;
  end
  else if R <> nil then
    SetBounds(R^.Left, R^.Top, R^.Right - R^.Left, R^.Bottom - R^.Top);
  Msg.Result := 0;
end;

procedure RelayoutTree(C: TWinControl);
var
  I: Integer;
begin
  for I := 0 to C.ControlCount - 1 do
  begin
    if C.Controls[I] is TAuControl then TAuControl(C.Controls[I]).DpiChanged;
    if C.Controls[I] is TWinControl then RelayoutTree(TWinControl(C.Controls[I]));
  end;
end;

procedure PrepareTree(C: TWinControl);
var
  I: Integer;
begin
  for I := 0 to C.ControlCount - 1 do
  begin
    if C.Controls[I] is TAuControl then TAuControl(C.Controls[I]).DpiChanging;
    if C.Controls[I] is TWinControl then PrepareTree(TWinControl(C.Controls[I]));
  end;
end;

procedure TAuForm.RescaleTo(NewDpi: Integer);
var
  OldDpi, W, H: Integer;
begin
  OldDpi := PixelsPerInch;
  if (NewDpi < 48) or (OldDpi < 48) or (NewDpi = OldDpi) then Exit;
  W := MulDiv(ClientWidth, NewDpi, OldDpi);
  H := MulDiv(ClientHeight, NewDpi, OldDpi);
  { before anything has its new size }
  PrepareTree(Self);
  DisableAlign;
  try
    { LCL scales bounds, constraints and spacings of every control; our
      controls rescale their own cached sizes in ScaleCached }
    AutoAdjustLayout(lapAutoAdjustForDPI, OldDpi, NewDpi, Width, MulDiv(Width, NewDpi, OldDpi));
    PixelsPerInch := NewDpi;
    CurDpi := NewDpi;
    { the LCL scales the size without the caption and frame of Windows, which
      are client area here: a window of a fixed size would lose a strip at its
      lower edge }
    if HandleAllocated and (FTitleBar <> nil) and not (BorderStyle in [bsSizeable, bsSizeToolWin]) then
    begin
      ClientWidth := W;
      ClientHeight := H;
    end;
  finally
    EnableAlign;
  end;
  CurDpi := NewDpi;
  RelayoutTree(Self);
  DpiUpdated;
  if HandleAllocated then
    RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN or RDW_FRAME);
end;

procedure TAuForm.DpiUpdated;
begin
  { descendants re-layout DPI dependent parts here }
end;

function TAuForm.FormBack: TARGB;
begin
  Result := clBg;
end;

{ the owners that place controls in OnResize: the event comes only with
  another size }
procedure ResizeEvents(C: TWinControl);
var
  I: Integer;
begin
  for I := 0 to C.ControlCount - 1 do
  begin
    if (C.Controls[I] is TAuControl) and Assigned(C.Controls[I].OnResize) then C.Controls[I].OnResize(C.Controls[I]);
    if C.Controls[I] is TWinControl then ResizeEvents(TWinControl(C.Controls[I]));
  end;
end;

procedure RelayoutAllForms;
var
  I, Dpi: Integer;
  F: TCustomForm;
begin
  if Screen = nil then Exit;
  Dpi := CurDpi;
  try
    { as after a change of the scaling, with the same scaling: a control that
      keeps measured texts lays itself out in DpiChanged or Resize }
    for I := 0 to Screen.CustomFormCount - 1 do
    begin
      F := Screen.CustomForms[I];
      if not (F is TAuForm) then Continue;
      UseDpiOf(F);
      F.DisableAlign;
      try
        PrepareTree(F);
        RelayoutTree(F);
        ResizeEvents(F);
      finally
        F.EnableAlign;
      end;
    end;
  finally
    CurDpi := Dpi;
  end;
  RefreshAllForms;
end;

procedure SetUIFont(AKind: Integer);
begin
  if (AKind < 0) or (AKind >= UIFONT_COUNT) then AKind := UIFONT_STANDARD;
  if AKind = UIFontKind then Exit;
  UIFontKind := AKind;
  RelayoutAllForms;
end;

procedure TAuForm.ThemeChanged(Sender: TObject);
begin
  Color := ToTColor(FormBack);
  ThemeUpdated;
  { the fade starts when everybody has heard of the new theme }
  if FThemeShot <> nil then Application.QueueAsyncCall(@ThemeFade, 0);
end;

procedure TAuForm.ThemeFade(Data: PtrInt);
var
  B: TGfxBitmap;
begin
  UseDpiOf(Self);
  B := FThemeShot;
  FThemeShot := nil;
  CrossFadeFrom(Self, B);
end;

{ before the colours change: a picture of every window that is on screen }
procedure FormsThemeChanging;
var
  I: Integer;
  F: TCustomForm;
begin
  for I := 0 to Screen.CustomFormCount - 1 do
  begin
    F := Screen.CustomForms[I];
    if (F is TAuForm) and F.Visible and (F.WindowState <> wsMinimized) then
    begin
      FreeAndNil(TAuForm(F).FThemeShot);
      TAuForm(F).FThemeShot := SnapshotControls(F);
    end;
  end;
end;

procedure TAuForm.ThemeUpdated;
begin
  { descendants refresh cached theme dependent state here }
end;

procedure TAuForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  inherited KeyDown(Key, Shift);
  if Key = 0 then Exit;
  if FIsDialog and (Key = VK_ESCAPE) then
  begin
    Key := 0;
    ModalResult := mrCancel;
    if not (fsModal in FormState) then Close;
  end
  else if (Key = VK_F1) and (Shift = []) and (HelpTopic <> '') and Assigned(AuShowHelp) then
  begin
    { the help at this window's topic }
    Key := 0;
    AuShowHelp(HelpTopic);
  end
  else if (Key = VK_RETURN) and (FDefaultButton <> nil) and FDefaultButton.Enabled then
  begin
    { only simple input controls pass Enter on to the default button; buttons,
      combos and lists use Enter themselves }
    if (ActiveControl = nil) or ((ActiveControl is TAuEdit) and not (ActiveControl is TAuMemo)) or (ActiveControl is TAuCheckBox) or
       (ActiveControl is TAuSwitch) or (ActiveControl is TAuRadio) or (ActiveControl is TAuSlider) or
       (ActiveControl is TAuSegmented) or (ActiveControl is TAuSwatches) or (ActiveControl is TAuTabs) or
       ((ActiveControl is TAuControl) and TAuControl(ActiveControl).EnterIsDefault) then
    begin
      Key := 0;
      FDefaultButton.Click;
    end;
  end;
end;

function TAuForm.AddLabel(AParent: TWinControl; const ACaption: string; X, Y, W: Integer; ADim: Boolean): TAuLabel;
begin
  Result := TAuLabel.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(22));
  Result.Caption := ACaption;
  if ADim then Result.TextRole := crTextDim;
end;

function TAuForm.FitHeight(ALabel: TAuLabel; AMinH: Integer): Integer;
begin
  Result := Math.Max(AMinH, Ceil(TextHeightWrapped(ALabel.Caption, UIFont(ALabel.FontSize, ALabel.Bold), ALabel.Width) / UIScale) + 1);
  ALabel.WordWrap := True;
  ALabel.VAlign := 0;
  ALabel.Height := S(Result);
end;

function TAuForm.AddHeading(AParent: TWinControl; const ACaption: string; X, Y, W: Integer): TAuLabel;
begin
  Result := TAuLabel.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(28));
  Result.FontSize := 15;
  Result.Bold := True;
  Result.Caption := ACaption;
end;

function TAuForm.AddEdit(AParent: TWinControl; X, Y, W: Integer; const AText: string): TAuEdit;
begin
  Result := TAuEdit.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(32));
  Result.Text := AText;
end;

function TAuForm.AddSpin(AParent: TWinControl; X, Y, W, AMin, AMax, AValue: Integer): TAuEdit;
begin
  Result := AddEdit(AParent, X, Y, W);
  Result.Numeric := True;
  Result.Spin := True;
  Result.MinValue := AMin;
  Result.MaxValue := AMax;
  Result.Value := AValue;
end;

function TAuForm.AddCombo(AParent: TWinControl; X, Y, W: Integer; const AItems: array of string; AIndex: Integer): TAuCombo;
var
  I: Integer;
begin
  Result := TAuCombo.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(32));
  for I := 0 to High(AItems) do Result.Items.Add(AItems[I]);
  Result.ItemIndex := AIndex;
end;

function TAuForm.AddCheck(AParent: TWinControl; const ACaption: string; X, Y, W: Integer; AChecked: Boolean): TAuCheckBox;
begin
  Result := TAuCheckBox.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(26));
  Result.Caption := ACaption;
  Result.Checked := AChecked;
end;

function TAuForm.AddSwitch(AParent: TWinControl; const ACaption, ADesc: string; X, Y, W: Integer; AChecked: Boolean): TAuSwitch;
begin
  Result := TAuSwitch.Create(Self);
  Result.Parent := ParentFor(AParent);
  if ADesc <> '' then Result.SetBounds(S(X), S(Y), S(W), S(48))
  else Result.SetBounds(S(X), S(Y), S(W), S(28));
  Result.Caption := ACaption;
  Result.Description := ADesc;
  Result.Checked := AChecked;
end;

function TAuForm.AddRadio(AParent: TWinControl; const ACaption: string; X, Y, W, AGroup: Integer; AChecked: Boolean): TAuRadio;
begin
  Result := TAuRadio.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(26));
  Result.Caption := ACaption;
  Result.GroupIndex := AGroup;
  Result.Checked := AChecked;
end;

function TAuForm.AddButton(AParent: TWinControl; const ACaption: string; X, Y, W: Integer;
  AKind: TAuButtonKind; AClick: TNotifyEvent): TAuButton;
begin
  Result := TAuButton.Create(Self);
  Result.Parent := ParentFor(AParent);
  Result.SetBounds(S(X), S(Y), S(W), S(32));
  Result.Caption := ACaption;
  Result.Kind := AKind;
  Result.OnClick := AClick;
end;

{ ---- message box ---- }

type
  TMsgIconView = class(TAuControl)
  public
    Kind: TAuMsgKind;
  protected
    procedure DoPaint(G: TGfx); override;
  end;

procedure TMsgIconView.DoPaint(G: TGfx);
var
  C: TARGB;
  Ic: TAuIcon;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  case Kind of
    amWarning: begin C := clWarn; Ic := icWarning; end;
    amError: begin C := clBad; Ic := icWarning; end;
    amQuestion: begin C := clAccentText; Ic := icInfo; end;
  else
    begin C := clAccentText; Ic := icInfo; end;
  end;
  G.FillCircle(Width / 2, Height / 2, Width / 2, Blend(EffBack, C, 0.16));
  DrawIcon(G, Ic, Width / 2, Height / 2, Width * 0.55, C);
end;

function CreateMessageForm(const Msg: string; Kind: TAuMsgKind; Buttons: TAuMsgButtons; const Title: string): TAuForm;
var
  F: TAuForm;
  L: TAuLabel;
  IV: TMsgIconView;
  TH, H, X: Integer;

  function Btn(const C: string; R: TModalResult; Primary: Boolean): TAuButton;
  begin
    if Primary then Result := F.AddButton(F, C, 0, 0, 100, bkPrimary)
    else Result := F.AddButton(F, C, 0, 0, 100);
    Result.ModalResult := R;
    Result.Width := Math.Max(S(100), Result.PreferredWidth);
    X := X - Round(Result.Width / UIScale);
    Result.Left := S(X);
    Result.Top := S(H - 56);
    X := X - 10;
  end;

begin
  TH := Ceil(TextHeightWrapped(Msg, UIFont(13), S(360)) / UIScale);
  H := Math.Max(140, TH + 104);
  if H > 600 then H := 600;
  F := TAuForm.CreateAu(Application.MainForm, Title, 480, H);
  Result := F;
  try
    IV := TMsgIconView.Create(F);
    IV.Parent := F.Body;
    IV.Kind := Kind;
    IV.SetBounds(S(24), S(18), S(40), S(40));
    L := F.AddLabel(F, Msg, 84, 18, 372, False);
    L.Height := S(H - 90);
    L.WordWrap := True;
    L.VAlign := 0;
    { made from the right: the default button at the right end }
    X := 456;
    case Buttons of
      abOK: F.DefaultButton := Btn('OK', mrOK, True);
      abOKCancel:
        begin
          F.DefaultButton := Btn('OK', mrOK, True);
          Btn('Cancel', mrCancel, False);
        end;
      abYesNo:
        begin
          F.DefaultButton := Btn('Yes', mrYes, True);
          Btn('No', mrNo, False);
        end;
      abYesNoCancel:
        begin
          F.DefaultButton := Btn('Yes', mrYes, True);
          Btn('Cancel', mrCancel, False);
          Btn('No', mrNo, False);
        end;
    end;
    F.TabOrderLeftToRight(F.Body);
    F.ActiveControl := F.DefaultButton;
  except
    F.Free;
    raise;
  end;
end;

procedure TAuForm.TabOrderLeftToRight(AParent: TWinControl);
var
  L: TFPList;
  I, J: Integer;
  C: TWinControl;
begin
  if AParent = nil then Exit;
  L := TFPList.Create;
  try
    for I := 0 to AParent.ControlCount - 1 do
      if (AParent.Controls[I] is TWinControl) and TWinControl(AParent.Controls[I]).TabStop then
      begin
        C := TWinControl(AParent.Controls[I]);
        { kept sorted by the left edge (a handful of controls) }
        J := 0;
        while (J < L.Count) and (TWinControl(L[J]).Left <= C.Left) do Inc(J);
        L.Insert(J, C);
      end;
    for I := 0 to L.Count - 1 do TWinControl(L[I]).TabOrder := I;
  finally
    L.Free;
  end;
end;

function AuMessage(const Msg: string; Kind: TAuMsgKind; Buttons: TAuMsgButtons; const Title: string): TModalResult;
var
  F: TAuForm;
begin
  F := CreateMessageForm(Msg, Kind, Buttons, Title);
  try
    Result := F.ShowModal;
    if (Buttons = abYesNo) and (Result = mrCancel) then Result := mrNo;
  finally
    F.Free;
  end;
end;

function AuInput(const Title, Prompt: string; var Value: string): Boolean;
var
  F: TAuForm;
  E: TAuEdit;
  B1, B2: TAuButton;
begin
  F := TAuForm.CreateAu(Application.MainForm, Title, 520, 160);
  try
    F.AddLabel(F, Prompt, 24, 18, 472);
    E := F.AddEdit(F, 24, 46, 472, Value);
    B2 := F.AddButton(F, 'Cancel', 288, 108, 96);
    B2.ModalResult := mrCancel;
    B1 := F.AddButton(F, 'OK', 400, 108, 96, bkPrimary);
    B1.ModalResult := mrOK;
    F.DefaultButton := B1;
    F.ActiveControl := E;
    E.SelectAll;
    Result := F.ShowModal = mrOK;
    if Result then Value := E.Text;
  finally
    F.Free;
  end;
end;

{ ---- TAuToast ---- }

constructor TAuToast.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Visible := False;
  FBottom := S(24);
  FTimer := TAuTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.OnTimer := @TimerTick;
  FocusOnClick := False;
end;

procedure TAuToast.Place;
var
  W: Integer;
begin
  if Parent = nil then Exit;
  { a note is shown from wherever its cause comes: a timer, a thread's answer }
  UseDpiOf(Self);
  W := Ceil(Math.Max(TextWidth(FTitle, UIFont(13, True)), TextWidth(FText, UIFont(12.5)))) + S(84);
  if W > Parent.ClientWidth - S(40) then W := Parent.ClientWidth - S(40);
  if FText <> '' then Height := S(62) else Height := S(46);
  Width := W;
  Left := (Parent.ClientWidth - W) div 2;
  Top := Parent.ClientHeight - Height - FBottom;
end;

procedure TAuToast.ShowToast(const ATitle, AText: string; AIcon: TAuIcon; AMillis: Integer);
begin
  FTitle := ATitle;
  FText := AText;
  FIcon := AIcon;
  Place;
  Visible := True;
  BringToFront;
  Invalidate;
  FTimer.Enabled := False;
  FTimer.Interval := AMillis;
  FTimer.Enabled := True;
end;

procedure TAuToast.ScaleCached(K: Double);
begin
  FBottom := Round(FBottom * K);
end;

procedure TAuToast.DpiChanged;
begin
  if Visible then Place;
  inherited DpiChanged;
end;

procedure TAuToast.TimerTick(Sender: TObject);
begin
  FTimer.Enabled := False;
  Visible := False;
end;

procedure TAuToast.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  FTimer.Enabled := False;
  Visible := False;
end;

procedure TAuToast.DoPaint(G: TGfx);
begin
  G.FillRect(0, 0, Width, Height, ParentBack);
  G.FillRound(0, 0, Width, Height, S(12), clCard);
  G.StrokeRound(0, 0, Width, Height, S(12), 1, clBorderHi);
  G.FillCircle(S(30), Height / 2, S(14), Blend(clCard, clAccent, 0.18));
  DrawIcon(G, FIcon, S(30), Height / 2, S(16), clAccentText);
  if FText <> '' then
  begin
    G.Text(FTitle, S(56), S(10), Width - S(70), S(22), UIFont(13, True), clText, 0, 1);
    G.Text(FText, S(56), S(31), Width - S(70), S(20), UIFont(12.5), clTextDim, 0, 1);
  end
  else
    G.Text(FTitle, S(56), 0, Width - S(70), Height, UIFont(13, True), clText, 0, 1);
end;

initialization
  OnThemeChanging := @FormsThemeChanging;

finalization
  OnThemeChanging := nil;

end.
