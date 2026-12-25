unit ACMainForm;

{ ==============================================================================
  Aulumic Converter - ACMainForm
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The main window: the list of the files to convert, with the buttons that
  add and remove them, and beside it the column of settings with the Start
  button (TConvertSettingsPane). Files also come from the command line, from a
  text file that lists them (--list=<file>) and by dropping files or folders
  on the window.

  Start makes a TConvertJob of the list; a timer asks it how far it is (the
  State column, the status line, the taskbar button), keeps the files being
  converted in view and shows the report when it has ended. While it runs the
  list cannot be changed.

  With rounded panes (CardsOn, as Aulumic shows its windows) the list with
  the line under it and the settings are two panes on the window's canvas.

  The window is built in code on the GUI library of Aulumic (no .lfm). Its
  place, the settings and the theme are kept in AulumicConverter.ini beside the program.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Math, Controls, Forms, Dialogs, IniFiles, LCLType,
  AuGfx, AuTheme, AuIcons, AuControls, AuMenus, AuLists, AuForms, AuAppIcon, AuFolderPicker,
  ACFileList, ACConvert, ACJobs, ACSettingsPane, ACReport, ACHandOver, ACSourceInfo, ACAlbumRows, ACTaskbar;

const
  APP_NAME = 'Aulumic Converter';
  INI_NAME = 'AulumicConverter.ini';

type
  { The line under the list: more about the file or album that is chosen, or
    with a warning sign why it failed. The whole text is its hint. }

  TInfoLine = class(TAuControl)
  private
    FText: string;
    FBad: Boolean;
  protected
    procedure DoPaint(G: TGfx); override;
  public
    procedure Say(const AText: string; ABad: Boolean = False);
    property Text: string read FText;
    property Bad: Boolean read FBad;
  end;

  { TConverterForm }

  TConverterForm = class(TAuForm)
  private
    FFiles: TConvertList;
    FToolbar, FStatus: TAuPanel;
    FBtnAddFiles, FBtnAddFolder, FBtnRemove, FBtnClear: TAuButton;
    FList: TAuListView;
    FCount, FNote: TAuLabel;
    FBar: TAuProgress;
    FPane: TConvertSettingsPane;
    FJob: TConvertJob;
    FTimer: TAuTimer;
    FClosing: Boolean;
    FNoReport: Boolean;
    FReceiver: TListReceiver;
    FListArea: TAuPanel;
    FInfoLine: TInfoLine;
    { the report of the last job, kept to be opened again }
    FReportLink: TAuLabel;
    FReportLines, FReportFiles: TStringList;
    FReportSum: string;
    FTaskbar: TTaskbarProgress;
    { files of the list: the first and the last that were being converted when
      the list last followed the job (-1: not yet) }
    FFollowFirst, FFollowLast: Integer;
    FInfos: TSourceInfoStore;
    FInfoTimer: TAuTimer;
    FInfoSeen: Integer;
    FInfoNext: QWord;              // InfoTick: not before this tick
    FPaneLeft: Boolean;
    FRowMenu: TAuMenu;             // kept until its item has run
    FMenuFile: Integer;            // the file of the row the menu is for (an album: its first)
    FMenuNew: string;              // a new file of that row ('': none yet)
    FKey: string;                  // the settings as they stand (JobKeyOf): a file done with others is not done
    FExtrasKey: string;            // those of the last job that copied all covers and booklets
    FJobKey: string;               // those of the job that runs or ran last
    { the rows of the list: albums and their files (ACAlbumRows) }
    FRows: TAlbumRows;
    FAlbumWas: array of Boolean;   // each album row was selected at the last change
    FFactsSeen: Integer;
    FIconBig, FIconSmall: HICON;
    FLastFolder: string;
    FThemeBtn: Integer;            // the title bar's sun / moon button
    procedure BuildUI;
    procedure ShowThemeButton;
    procedure ThemeLooksChanged(Sender: TObject);
    procedure ToolbarResize(Sender: TObject);
    procedure StatusResize(Sender: TObject);
    procedure ListCell(Sender: TObject; Row, Col: Integer; var AText: string);
    procedure ListDrawCell(Sender: TObject; G: TGfx; Row, Col: Integer; X, Y, W, H: Single; var Handled: Boolean);
    function ListTextWidth(const S: string): Single;
    procedure DrawState(G: TGfx; const AText: string; AIcon: Integer; X, Y, W, H: Single; AColor: TARGB);
    procedure PaneChanged(Sender: TObject);
    procedure ShowExampleOf(const AItems: TJobItems);
    function NewNameOf(const ASource: string): string;
    procedure UpdateMainButton;
    procedure SetCount(const AText: string);
    procedure SetNote(const AText: string);
    procedure ListSelChange(Sender: TObject);
    procedure AddFilesClick(Sender: TObject);
    procedure AddFolderClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure FormDropFiles(Sender: TObject; const FileNames: array of string);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure ListChanged(AAdded: Integer; ASay: Boolean);
    procedure ShowAdded;
    function EnoughRoom(const AItems: TJobItems; const ASettings: TJobSettings): Boolean;
    procedure StartClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure JobEnded;
    procedure ShowJobState;
    procedure FollowJob;
    function RowInView(AFile: Integer): Boolean;
    procedure ReportClick(Sender: TObject);
    procedure SetToolsEnabled(AOn: Boolean);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure PlacePane(Sender: TObject);
    procedure ThemeClick(Sender: TObject);
    procedure SideClick(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure AboutClick(Sender: TObject);
    procedure InfoTick(Sender: TObject);
    procedure ShowInfoLine;
    procedure ListRowContext(Sender: TObject; Row: Integer; P: TPoint);
    procedure MnOpenSource(Sender: TObject);
    procedure MnOpenNew(Sender: TObject);
    function NewFileOf(AFile: Integer): string;
    procedure RebuildRows(AKeep: Boolean);
    function FileOfRow(ARow: Integer): Integer;
    function StateOf(AFile: Integer; out AState: TJobFile): Boolean;
    function AlbumState(const ARow: TAlbumRow): TAlbumJobState;
    function ItemsToDo(ACheckFiles: Boolean; out AItems: TJobItems): Integer;
    function ListFinished: Boolean;
    function Take(const APaths: array of string; const AListFile: string = ''): Integer;
    function Busy: Boolean;
    function TakeHandedOver(const AListFile: string): Boolean;
    procedure TakeCommandLine;
    procedure RestorePlace;
    procedure SavePlace;
    procedure StorePlace(AIni: TCustomIniFile);
    procedure SessionEnds(Sender: TObject);
    function IniFileName: string;
  protected
    function FormBack: TARGB; override;
    procedure CreateWnd; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    property Files: TConvertList read FFiles;
    property Pane: TConvertSettingsPane read FPane;
    property Job: TConvertJob read FJob;
    procedure StoreLook(AIni: TCustomIniFile);
    property InfoLine: TInfoLine read FInfoLine;
    property ReportLines: TStringList read FReportLines;
    property ReportLink: TAuLabel read FReportLink;
    property Taskbar: TTaskbarProgress read FTaskbar;
    { the job's end shows no report window (pictures of the window) }
    property NoReport: Boolean read FNoReport write FNoReport;
    { True when the window can take files from another start now: no job
      runs and no dialog is open }
    function CanTakeFiles: Boolean;
    { as the Start button does it }
    procedure StartJob;
    { the status line's sentence about what Start will make, after the
      settings were set by the program (pictures) }
    procedure UpdateSummary;
    { chooses a row, as a click does (pictures) }
    procedure SelectRow(ARow: Integer);
    { waits, at most AMs, until every file of the list was looked at (pictures) }
    procedure WaitForInfo(AMs: Integer);
    { what the timer does, at once }
    procedure CheckJob;
  end;

var
  ConverterForm: TConverterForm;

var
  { answers a question in place of its window (tests) }
  ConverterAsk: function(const ATitle, AMsg, AYes, ANo: string): Boolean = nil;
  { the free room of a drive (tests) }
  ConverterFreeRoom: function(const AFolder: string): Int64 = nil;

{ The theme of the settings file, or of the command line, before the first
  window is made }
procedure ApplyStartTheme;

implementation

uses
  uAppConsts, AuHelp, AuAudioTypes, AuDialogs, ACTags, ACAbout, ACRoom;

const
  SEC_WINDOW = 'Window';
  SEC_UI = 'UI';
  MARGIN = 16;
  TOOLBAR_H = 64;
  { on the canvas the panes give the room }
  TOOLBAR_CARD_H = 56;
  STATUS_H = 34;
  BTN_H = 36;
  DEFAULT_W = 1180;
  DEFAULT_H = 680;
  { the list never gets narrower than this; the window holds it and the column }
  LIST_MIN_W = 590;
  INFO_H = 30;
  INFO_MS = 200;
  PANE_W = 300;
  MIN_W = MARGIN + LIST_MIN_W + PANE_W + 16;
  MIN_H = 480;
  TICK_MS = 200;
  COL_NAME = 0;
  COL_ORIGINAL = 1;
  COL_NEW = 2;
  COL_STATE = 3;
  { the sign in front of a state }
  STATE_ICON_W = 20;

function IniPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + INI_NAME;
end;

procedure ApplyStartTheme;
var
  Ini: TIniFile;
  Mode, Accent, Hue, Profile, Font: Integer;
  Panes: Boolean;
begin
  Mode := Ord(tmDark);
  Accent := 0;
  Hue := -1;
  Profile := 0;
  Font := UIFONT_STANDARD;
  Panes := True;
  try
    Ini := TIniFile.Create(IniPath);
    try
      Mode := Ini.ReadInteger(SEC_UI, 'ThemeMode', Ord(tmDark));
      Accent := Ini.ReadInteger(SEC_UI, 'Accent', 0);
      Hue := Ini.ReadInteger(SEC_UI, 'AccentHue', -1);
      Profile := Ini.ReadInteger(SEC_UI, 'ColourProfile', 0);
      Font := Ini.ReadInteger(SEC_UI, 'Font', UIFONT_STANDARD);
      Panes := Ini.ReadBool(SEC_UI, 'RoundedPanes', True);
    finally
      Ini.Free;
    end;
  except
    // a settings file that cannot be read: the standard look
  end;
  ChooseStartTheme(Application.GetOptionValue('theme'), Application.GetOptionValue('accent'),
    Mode, Accent, Mode, Accent);
  { --theme comes from Aulumic: a profile or font it does not name is its
    first, and its panes are rounded unless it says they are not }
  if Application.HasOption('theme') then
  begin
    Profile := 0;
    Font := UIFONT_STANDARD;
    Panes := True;
  end;
  CardsOn := ChooseStartKind(Application.GetOptionValue('panes'), Ord(Panes), 2) = 1;
  ColourProfile := ChooseStartKind(Application.GetOptionValue('profile'), Profile, PROFILE_COUNT);
  UIFontKind := ChooseStartKind(Application.GetOptionValue('ui-font'), Font, UIFONT_COUNT);
  AccentHue := ChooseStartHue(Application.GetOptionValue('accent-hue'), Hue);
  SetTheme(TAuThemeMode(Mode), Accent);
end;

{ The file dialog's filter, from the extensions the decoders know }
function MusicFilter: string;
var
  L: TStringList;
  I: Integer;
  Mask: string;
begin
  Mask := '';
  L := TStringList.Create;
  try
    L.CommaText := FILE_VALID_EXTS;
    for I := 0 to L.Count - 1 do
    begin
      if Mask <> '' then Mask := Mask + ';';
      Mask := Mask + '*' + L[I];
    end;
  finally
    L.Free;
  end;
  Result := 'Music files|' + Mask + '|All files|*.*';
end;

{ TInfoLine }

procedure TInfoLine.Say(const AText: string; ABad: Boolean);
begin
  if (AText = FText) and (ABad = FBad) then Exit;
  FText := AText;
  FBad := ABad;
  Hint := AText;
  ShowHint := AText <> '';
  Invalidate;
end;

procedure TInfoLine.DoPaint(G: TGfx);
var
  X: Single;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  X := 0;
  if CardsOn then
  begin
    { a line between it and the list, as under the headings }
    X := S(18);
    G.FillRect(S(8), 0, Width - S(28), 1, clBorder);
  end;
  if FBad then
  begin
    DrawIcon(G, icWarning, X + S(7), Height / 2, S(14), clBad);
    G.Text(FText, X + S(STATE_ICON_W), 0, Width - X - S(STATE_ICON_W + 8), Height, UIFont(12), clText, 0, 1);
  end
  else
    G.Text(FText, X, 0, Width - X - S(8), Height, UIFont(12), clTextDim, 0, 1);
end;

{ A question whose two buttons say what they do. The careful answer - ANo -
  is the one the Enter key gives. }
function AskTwo(const ATitle, AMsg, AYes, ANo: string): Boolean;
begin
  if Assigned(ConverterAsk) then Exit(ConverterAsk(ATitle, AMsg, AYes, ANo));
  Result := ALMessageDlg(ATitle, AMsg, AYes, ANo, False, mbNo, mkQuestion) = mrYes;
end;

{ TConverterForm }

constructor TConverterForm.Create(AOwner: TComponent);
var
  D: Integer;
begin
  FFiles := TConvertList.Create;
  FReportLines := TStringList.Create;
  FReportFiles := TStringList.Create;
  FTaskbar := TTaskbarProgress.Create;
  FFollowFirst := -1;
  FFollowLast := -1;
  { built for the scaling of the screen it opens on; RestorePlace moves it }
  D := MonitorDpiAt(Screen.WorkAreaLeft + Screen.WorkAreaWidth div 2,
    Screen.WorkAreaTop + Screen.WorkAreaHeight div 2);
  CurDpi := D;

  CreateNew(AOwner, 0);
  PixelsPerInch := D;
  Caption := APP_NAME;
  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  KeyPreview := True;
  Constraints.MinWidth := S(MIN_W);
  Constraints.MinHeight := S(MIN_H);

  { the title bar first: it is the topmost control }
  EnableCustomFrame;
  if CardsOn then TitleBar.BackRole := crCanvas else TitleBar.BackRole := crBg;

  BuildUI;
  RestorePlace;

  OnClose := @FormClose;
  Application.AddOnEndSessionHandler(@SessionEnds);
  OnCloseQuery := @FormCloseQuery;
  AllowDropFiles := True;
  OnDropFiles := @FormDropFiles;
  ActiveControl := FList;
  TakeCommandLine;
  UpdateSummary;
  UpdateMainButton;
  { a window made for a picture is not one to hand files to }
  if not Application.HasOption('shot') then FReceiver := TListReceiver.Create(@TakeHandedOver);
end;

destructor TConverterForm.Destroy;
begin
  Application.RemoveOnEndSessionHandler(@SessionEnds);
  RemoveThemeListener(@ThemeLooksChanged);
  if FIconBig <> 0 then DestroyIcon(FIconBig);
  if FIconSmall <> 0 then DestroyIcon(FIconSmall);
  FreeAndNil(FReceiver);
  FreeAndNil(FRowMenu);
  CloseHelpWindow;
  if FInfoTimer <> nil then FInfoTimer.Enabled := False;
  if FTimer <> nil then FTimer.Enabled := False;
  { a job that still runs is cancelled and waited for }
  FreeAndNil(FJob);
  inherited Destroy;
  FTaskbar.Free;
  FReportFiles.Free;
  FReportLines.Free;
  FInfos.Free;
  FFiles.Free;
end;

function TConverterForm.FormBack: TARGB;
begin
  if CardsOn then Result := clCanvas else Result := clBg;
end;

procedure TConverterForm.CreateWnd;
begin
  inherited CreateWnd;
  if FIconBig = 0 then FIconBig := AppIconHandle(GetSystemMetrics(SM_CXICON));
  if FIconSmall = 0 then FIconSmall := AppIconHandle(GetSystemMetrics(SM_CXSMICON));
  SendMessage(Handle, WM_SETICON, ICON_BIG, LPARAM(FIconBig));
  SendMessage(Handle, WM_SETICON, ICON_SMALL, LPARAM(FIconSmall));
end;

function TConverterForm.IniFileName: string;
begin
  Result := IniPath;
end;

procedure TConverterForm.BuildUI;

  function NewButton(const ACaption, AHint: string; AIcon: TAuIcon; AClick: TNotifyEvent): TAuButton;
  begin
    Result := TAuButton.Create(Self);
    Result.Parent := FToolbar;
    Result.Caption := ACaption;
    Result.Icon := AIcon;
    Result.Hint := AHint;
    Result.ShowHint := True;
    Result.OnClick := AClick;
  end;

  function NewLabel(AParent: TWinControl; ARole: TAuRole): TAuLabel;
  begin
    Result := TAuLabel.Create(Self);
    Result.Parent := AParent;
    Result.FontSize := 12;
    Result.TextRole := ARole;
  end;

var
  Behind, Pane_: TAuRole;
begin
  Color := ToTColor(FormBack);
  if CardsOn then
  begin
    Behind := crCanvas;
    Pane_ := crSurface;
  end
  else
  begin
    Behind := crBg;
    Pane_ := crBg;
  end;

  { the status line (alBottom before the client area) }
  FStatus := TAuPanel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.Height := S(STATUS_H);
  if CardsOn then
  begin
    FStatus.BackRole := crCanvas;
    FStatus.BorderSides := 0;
  end
  else
  begin
    FStatus.BackRole := crPanel;
    FStatus.BorderRole := crBorder;
    FStatus.BorderSides := 2;               // a line along the top
  end;
  FStatus.TabStop := False;
  FCount := NewLabel(FStatus, crText);
  FNote := NewLabel(FStatus, crTextDim);
  FBar := TAuProgress.Create(Self);
  FBar.Parent := FStatus;
  FBar.Visible := False;
  FReportLink := NewLabel(FStatus, crAccent);
  FReportLink.Caption := 'Report';
  FReportLink.Link := True;
  FReportLink.HAlign := 2;
  FReportLink.Hint := 'Open the report of the last conversion.';
  FReportLink.ShowHint := True;
  FReportLink.OnClick := @ReportClick;
  FReportLink.Visible := False;
  FStatus.OnResize := @StatusResize;

  { the buttons }
  FToolbar := TAuPanel.Create(Self);
  FToolbar.Parent := Self;
  FToolbar.Align := alTop;
  FToolbar.Top := TitleBar.Top + TitleBar.Height;
  if CardsOn then FToolbar.Height := S(TOOLBAR_CARD_H) else FToolbar.Height := S(TOOLBAR_H);
  FToolbar.BackRole := Behind;
  FToolbar.BorderSides := 0;
  FToolbar.TabStop := False;
  FBtnAddFiles := NewButton('Add files...', 'Add music files to the list (Insert).', icPlus, @AddFilesClick);
  FBtnAddFiles.Kind := bkPrimary;
  FBtnAddFolder := NewButton('Add folder...', 'Add the music files of a folder and its sub folders.',
    icFolderPlus, @AddFolderClick);
  FBtnRemove := NewButton('Remove', 'Take the selected files off the list (Delete). The files stay where they are.',
    icTrash, @RemoveClick);
  FBtnClear := NewButton('Clear', 'Empty the list. The files stay where they are.', icClose, @ClearClick);
  FToolbar.OnResize := @ToolbarResize;

  { the settings }
  FPane := TConvertSettingsPane.Create(Self);
  FPane.Parent := Self;
  FPane.Align := alRight;
  FPane.Width := S(PANE_W);
  FPane.OnStart := @StartClick;
  FPane.OnCancel := @CancelClick;
  FPane.OnChange := @PaneChanged;
  FThemeBtn := TitleBar.AddButton(icSun, '', @ThemeClick);
  ShowThemeButton;
  AddThemeListener(@ThemeLooksChanged);
  TitleBar.AddButton(icSidebar, 'Move the settings to the other side of the list', @SideClick);
  TitleBar.AddButton(icHelp, 'Help (F1)', @HelpClick);
  TitleBar.AddButton(icInfo, 'About Aulumic Converter', @AboutClick);

  FInfos := TSourceInfoStore.Create;
  FInfoTimer := TAuTimer.Create(Self);
  FInfoTimer.Enabled := False;
  FInfoTimer.Interval := INFO_MS;
  FInfoTimer.OnTimer := @InfoTick;

  FTimer := TAuTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := TICK_MS;
  FTimer.OnTimer := @TimerTick;

  { the files }
  FListArea := TAuPanel.Create(Self);
  FListArea.Parent := Self;
  FListArea.Align := alClient;
  FListArea.BackRole := Pane_;
  FListArea.BorderSides := 0;
  FListArea.TabStop := False;
  if CardsOn then
  begin
    FListArea.CardMargin := Rect(CARD_GAP, 0, CARD_GAP, 0);
    FListArea.Card := True;
  end
  else
    FListArea.BorderSpacing.Bottom := S(6);
  { more about the file a click chose, under the list }
  FInfoLine := TInfoLine.Create(Self);
  FInfoLine.Parent := FListArea;
  FInfoLine.Align := alBottom;
  FInfoLine.Height := S(INFO_H);
  FList := TAuListView.Create(Self);
  FList.Parent := FListArea;
  FList.Align := alClient;
  FList.MultiSelect := True;
  FList.RowMenu := False;
  FList.AutoFit := True;
  FList.RowHeight := S(30);
  { as a pane the list and the line under it are one card }
  if CardsOn then FList.BackRole := Pane_ else FList.BackRole := crCard;
  { the names take the room there is; a folder is said once, on its album's row }
  FList.AddColumn('Name', 300, 0, True);
  FList.AddColumn('Original', 124);
  FList.AddColumn('New file', 124);
  FList.AddColumn('State', 132);
  { in the smallest window every column keeps room for what it says }
  FList.SetColumnMinWidth(0, 180);
  FList.SetColumnMinWidth(1, 110);
  FList.SetColumnMinWidth(2, 110);
  FList.SetColumnMinWidth(3, 116);
  FList.EmptyText := 'No files yet.' + LineEnding + 'Add files or folders, or drop them here.';
  FList.OnGetCell := @ListCell;
  FList.OnDrawCell := @ListDrawCell;
  FList.OnSelChange := @ListSelChange;
  FList.OnRowContext := @ListRowContext;

  ListChanged(0, False);
  PlacePane(nil);
end;

procedure TConverterForm.ToolbarResize(Sender: TObject);
var
  X: Integer;

  procedure Place(B: TAuButton; AMin, AGap: Integer);
  var
    W: Integer;
  begin
    W := Math.Max(S(AMin), B.PreferredWidth);
    B.SetBounds(X, (FToolbar.Height - S(BTN_H)) div 2, W, S(BTN_H));
    Inc(X, W + S(AGap));
  end;

begin
  { in line with the pane under them }
  if CardsOn then X := S(CARD_GAP) else X := S(MARGIN);
  Place(FBtnAddFiles, 130, 10);
  Place(FBtnAddFolder, 130, 24);
  Place(FBtnRemove, 110, 10);
  Place(FBtnClear, 100, 0);
end;

procedure TConverterForm.StatusResize(Sender: TObject);
var
  BarW, Avail, CW, NoteX: Integer;
begin
  { at the right the bar while a job runs, else the way back to its report }
  BarW := 0;
  if FBar.Visible then BarW := S(PANE_W - MARGIN * 2)
  else if FReportLink.Visible then BarW := Ceil(TextWidth(FReportLink.Caption, FReportLink.Font)) + S(8);
  { the summary as wide as it is; a note beside it keeps room to be read }
  Avail := Math.Max(0, FStatus.Width - S(MARGIN) * 2 - BarW - S(12));
  CW := Ceil(TextWidth(FCount.Caption, FCount.Font)) + S(4);
  if FNote.Caption <> '' then CW := Math.Min(CW, Avail * 3 div 5)
  else CW := Math.Min(CW, Avail);
  FCount.SetBounds(S(MARGIN), S(6), Math.Max(0, CW), S(22));
  NoteX := S(MARGIN) + CW + S(24);
  if FCount.Caption = '' then NoteX := S(MARGIN);
  FNote.SetBounds(NoteX, S(6), Math.Max(0, FStatus.Width - NoteX - S(MARGIN) - BarW - S(12)), S(22));
  FBar.SetBounds(FStatus.Width - S(MARGIN) - BarW, (FStatus.Height - S(6)) div 2, BarW, S(6));
  FReportLink.SetBounds(FStatus.Width - S(MARGIN) - BarW, S(6), BarW, S(22));
end;

{ the settings at the right or the left of the list (the button in the title bar) }
procedure TConverterForm.PlacePane(Sender: TObject);
begin
  if FPaneLeft then
  begin
    FPane.Align := alLeft;
    FPane.Left := 0;
  end
  else
  begin
    FPane.Align := alRight;
    FPane.Left := ClientWidth - FPane.Width;
  end;
  if CardsOn then
  begin
    { the gap between the two panes is the list's }
    if FPaneLeft then FPane.CardMargin := Rect(CARD_GAP, 0, 0, 0)
    else FPane.CardMargin := Rect(0, 0, CARD_GAP, 0);
    FPane.ReAlign;
    FPane.Invalidate;
  end
  else if FPaneLeft then
  begin
    FListArea.BorderSpacing.Left := 0;
    FListArea.BorderSpacing.Right := S(MARGIN);
  end
  else
  begin
    FListArea.BorderSpacing.Left := S(MARGIN);
    FListArea.BorderSpacing.Right := 0;
  end;
  FListArea.Constraints.MinWidth := S(LIST_MIN_W);
end;

{ the sun in the dark theme, the moon in the light one: what a click
  switches to (a theme that follows Windows shows the look it has now) }
procedure TConverterForm.ShowThemeButton;
begin
  if ThemeIsDark then
    TitleBar.SetButton(FThemeBtn, icSun, 'Switch to the light theme')
  else
    TitleBar.SetButton(FThemeBtn, icMoon, 'Switch to the dark theme');
end;

procedure TConverterForm.ThemeLooksChanged(Sender: TObject);
begin
  ShowThemeButton;
end;

procedure TConverterForm.ThemeClick(Sender: TObject);
begin
  if ThemeIsDark then SetTheme(tmLight, AccentIndex)
  else SetTheme(tmDark, AccentIndex);
  ShowThemeButton;
end;

procedure TConverterForm.SideClick(Sender: TObject);
begin
  FPaneLeft := not FPaneLeft;
  PlacePane(nil);
end;

procedure TConverterForm.AboutClick(Sender: TObject);
begin
  ShowConverterAbout(Self);
end;

procedure TConverterForm.HelpClick(Sender: TObject);
begin
  ShowHelpWindow('');
end;

{ more files of the list were looked at: their columns and the line under the list }
procedure TConverterForm.InfoTick(Sender: TObject);
var
  More: Boolean;
  Began: QWord;
begin
  { with tens of thousands of files one look takes a good part of a second:
    while more is being read the window has most of the time for itself }
  Began := GetTickCount64;
  if (Began < FInfoNext) and ((FInfos.Pending > 0) or (FInfos.FactsPending > 0)) then Exit;
  More := False;
  if FInfos.Version <> FInfoSeen then
  begin
    FInfoSeen := FInfos.Version;
    More := True;
  end;
  if FInfos.FactsVersion <> FFactsSeen then
  begin
    FFactsSeen := FInfos.FactsVersion;
    More := True;
  end;
  if More then
  begin
    { an album is named by the tag its files share }
    RebuildRows(True);
    FList.Invalidate;
    ShowInfoLine;
    { which files have the format already; not over what is said of the last job }
    if (not Busy) and (FCount.Caption <> '') then UpdateSummary;
  end;
  FInfoNext := GetTickCount64 + (GetTickCount64 - Began) * 6;
  { (the last file may have come in since the look above) }
  if (FInfos.Pending = 0) and (FInfos.FactsPending = 0) and (FInfos.Version = FInfoSeen) and
     (FInfos.FactsVersion = FFactsSeen) then FInfoTimer.Enabled := False;
end;

function SameRows(const A, B: TAlbumRows): Boolean;
var
  I: Integer;
begin
  Result := Length(A) = Length(B);
  if Result then
    for I := 0 to High(A) do
      if (A[I].IsAlbum <> B[I].IsAlbum) or (A[I].First <> B[I].First) or (A[I].Count <> B[I].Count) or
         (A[I].Title <> B[I].Title) or (A[I].Parent <> B[I].Parent) then Exit(False);
end;

function ToIntegerArray(const A: TIntArray): TIntegerArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(A));
  for I := 0 to High(A) do Result[I] := A[I];
end;

{ The rows of the list from the files and what is known of them so far.
  AKeep: the files that were selected stay selected, the focus stays on its
  file (or album) and the first file in view stays in view. }
procedure TConverterForm.RebuildRows(AKeep: Boolean);
var
  RowFiles: TRowFiles;
  NewRows: TAlbumRows;
  Info: TSourceInfo;
  Sel: array of Boolean;
  SelFiles, SelRows: TIntArray;
  I, FocusFile, TopFile, Focus, TopRow_: Integer;
  FocusAlbum, TopAlbum: Boolean;

  { the row of a file, or of the album that begins with it }
  function RowFor(AFile: Integer; AAlbum: Boolean): Integer;
  begin
    Result := RowOfFile(FRows, AFile);
    if AAlbum and (Result > 0) and FRows[Result - 1].IsAlbum and (FRows[Result - 1].First = AFile) then Dec(Result);
  end;

begin
  RowFiles := nil;
  SetLength(RowFiles, FFiles.Count);
  for I := 0 to FFiles.Count - 1 do
  begin
    RowFiles[I].Path := FFiles[I].Path;
    if FInfos.Get(RowFiles[I].Path, Info) then RowFiles[I].Album := Info.Album;
  end;
  NewRows := BuildAlbumRows(RowFiles);
  if AKeep and SameRows(FRows, NewRows) then Exit;

  SelFiles := nil;
  FocusFile := -1;
  FocusAlbum := False;
  TopFile := -1;
  TopAlbum := False;
  if AKeep and (Length(FRows) = FList.RowCount) then
  begin
    Sel := nil;
    SetLength(Sel, Length(FRows));
    for I := 0 to High(FRows) do Sel[I] := FList.Selected[I];
    SelFiles := FilesOfRows(FRows, Sel);
    I := FList.FocusedRow;
    if (I >= 0) and (I <= High(FRows)) then
    begin
      FocusFile := FRows[I].First;
      FocusAlbum := FRows[I].IsAlbum;
    end;
    I := FList.TopRow;
    if (I >= 0) and (I <= High(FRows)) then
    begin
      TopFile := FRows[I].First;
      TopAlbum := FRows[I].IsAlbum;
    end;
  end;

  FRows := NewRows;
  FAlbumWas := nil;
  SetLength(FAlbumWas, Length(FRows));
  FList.RowCount := Length(FRows);
  if AKeep then
  begin
    SelRows := RowsOfFiles(FRows, SelFiles);
    for I := 0 to High(SelRows) do
      if FRows[SelRows[I]].IsAlbum then FAlbumWas[SelRows[I]] := True;
    Focus := -1;
    if FocusFile >= 0 then Focus := RowFor(FocusFile, FocusAlbum);
    TopRow_ := -1;
    if TopFile >= 0 then TopRow_ := RowFor(TopFile, TopAlbum);
    FList.RestoreSelection(ToIntegerArray(SelRows), Focus, TopRow_);
  end
  else
    FList.ClearSelection;
  FList.Changed;
end;

function TConverterForm.FileOfRow(ARow: Integer): Integer;
begin
  Result := -1;
  if (ARow >= 0) and (ARow <= High(FRows)) and not FRows[ARow].IsAlbum then Result := FRows[ARow].First;
end;

{ What a job made of a file of the list, or is making of it. False when there is
  nothing to say: no job yet, or its new file was made with other settings
  than those chosen now. }
function TConverterForm.StateOf(AFile: Integer; out AState: TJobFile): Boolean;
begin
  AState := Default(TJobFile);
  Result := False;
  if (AFile < 0) or (AFile >= FFiles.Count) then Exit;
  if Busy then
  begin
    Result := AFile < FJob.Count;
    if Result then AState := FJob.FileAt(AFile);
  end
  else
  begin
    Result := (FFiles[AFile].LastKey <> '') and (FFiles[AFile].LastKey = FKey);
    if Result then AState := FFiles[AFile].Last;
  end;
end;

function TConverterForm.AlbumState(const ARow: TAlbumRow): TAlbumJobState;
var
  Files_: array of TJobFile;
  I: Integer;
begin
  Result := Default(TAlbumJobState);
  Files_ := nil;
  SetLength(Files_, ARow.Count);
  for I := 0 to ARow.Count - 1 do
    { an album with a file that no job has seen has no state as a whole }
    if not StateOf(ARow.First + I, Files_[I]) then Exit;
  Result := AlbumStateOf(Files_);
end;

{ The list for a job, with the files that are done already marked as kept.
  ACheckFiles: a new file that is gone is not done. Returns how many files are
  to be converted. }
function TConverterForm.ItemsToDo(ACheckFiles: Boolean; out AItems: TJobItems): Integer;
var
  I: Integer;
  F: TJobFile;
  Facts: TStreamFacts;
  Settings: TJobSettings;
  Why: string;
  Made: TStringArray;
  There: TBooleanArray;
  N: Integer;
begin
  Result := 0;
  FPane.JobSettings(Settings, Why);
  Made := nil;
  SetLength(Made, FFiles.Count);
  N := 0;
  F := Default(TJobFile);
  AItems := nil;
  SetLength(AItems, FFiles.Count);
  for I := 0 to FFiles.Count - 1 do
  begin
    AItems[I] := Default(TJobItem);
    AItems[I].Source := FFiles[I].Path;
    AItems[I].Root := FFiles[I].Root;
    AItems[I].Same := Settings.KeepSame and FInfos.GetFacts(FFiles[I].Path, Facts) and
      HasTheFormat(FFiles[I].Path, Facts, Settings.Options);
    if StateOf(I, F) and (F.State in [jsSame, jsDone]) then
    begin
      AItems[I].Kept := True;
      AItems[I].Before := F;
      if F.State = jsDone then
      begin
        Made[N] := F.Target;
        Inc(N);
      end;
    end
    else
      Inc(Result);
  end;
  { the new files of a drive that gives no answer count as there }
  SetLength(Made, N);
  if (not ACheckFiles) or not FilesThere(Made, There) then Exit;
  N := 0;
  for I := 0 to High(AItems) do
    if AItems[I].Kept and (AItems[I].Before.State = jsDone) then
    begin
      if not There[N] then
      begin
        AItems[I].Kept := False;
        AItems[I].Before := Default(TJobFile);
        Inc(Result);
      end;
      Inc(N);
    end;
end;

{ every file is done, or was there already }
function TConverterForm.ListFinished: Boolean;
var
  I: Integer;
  F: TJobFile;
begin
  Result := False;
  if (FFiles.Count = 0) or Busy then Exit;
  F := Default(TJobFile);
  for I := 0 to FFiles.Count - 1 do
    if not (StateOf(I, F) and (F.State in [jsDone, jsLeft, jsSame])) then Exit;
  Result := True;
end;

{ Files into the list: APaths, or what AListFile names. A finished list gives
  way to them. Returns how many were added, -1 when AListFile can't be read. }
function TConverterForm.Take(const APaths: array of string; const AListFile: string): Integer;
var
  New: TConvertList;

  function Add(AList: TConvertList): Integer;
  begin
    if AListFile <> '' then Result := AList.AddListFile(AListFile)
    else Result := AList.AddPaths(APaths);
  end;

begin
  if not ListFinished then Exit(Add(FFiles));
  New := TConvertList.Create;
  try
    Result := Add(New);
    if New.Count > 0 then
    begin
      FFiles.Free;
      FFiles := New;
      New := nil;
    end
    else
      { nothing came: the list stays, and what was left out is said }
      FFiles.Skipped := FFiles.Skipped + New.Skipped;
  finally
    New.Free;
  end;
end;

{ the line under the list: more about the file or album that was clicked, and
  why it failed when it did }
procedure TConverterForm.ShowInfoLine;
var
  Row, I, N, Failed, FirstBad: Integer;
  Rows: TIntegerArray;
  Info: TSourceInfo;
  Fmts: array of string;
  Infos: array of TSourceInfo;
  Known: array of Boolean;
  St: TJobFile;
  T, Note: string;
begin
  St := Default(TJobFile);
  Row := -1;
  if FList.SelCount > 0 then
  begin
    Row := FList.FocusedRow;
    if (Row < 0) or (Row > High(FRows)) or not FList.Selected[Row] then
    begin
      Rows := FList.SelectedRows;
      if Length(Rows) > 0 then Row := Rows[0] else Row := -1;
    end;
  end;
  if (Row < 0) or (Row > High(FRows)) then
  begin
    if FFiles.Count > 0 then FInfoLine.Say('Click a file or an album to see more about it.')
    else FInfoLine.Say('');
    Exit;
  end;
  if FRows[Row].IsAlbum then
  begin
    N := FRows[Row].Count;
    Failed := 0;
    FirstBad := -1;
    Note := '';
    for I := FRows[Row].First to FRows[Row].First + N - 1 do
      if StateOf(I, St) and (St.State = jsFailed) then
      begin
        Inc(Failed);
        if FirstBad < 0 then
        begin
          FirstBad := I;
          Note := JobFileNote(St);
        end;
      end;
    if Failed > 0 then
    begin
      FInfoLine.Say(Format('%d of %d tracks failed. %s: %s', [Failed, N, FFiles[FirstBad].Name, Note]), True);
      Exit;
    end;
    Fmts := nil;
    Infos := nil;
    Known := nil;
    SetLength(Fmts, N);
    SetLength(Infos, N);
    SetLength(Known, N);
    for I := 0 to N - 1 do
    begin
      Known[I] := FInfos.Get(FFiles[FRows[Row].First + I].Path, Infos[I]);
      Fmts[I] := KindText(FFiles[FRows[Row].First + I].Format, Infos[I]);
    end;
    FInfoLine.Say(AlbumDetails(FRows[Row], Fmts, Infos, Known));
    Exit;
  end;
  I := FRows[Row].First;
  Note := '';
  if StateOf(I, St) then
  begin
    Note := JobFileNote(St);
    if St.State = jsFailed then
    begin
      FInfoLine.Say(FFiles[I].Name + ': ' + Note, True);
      Exit;
    end;
  end;
  if FInfos.Get(FFiles[I].Path, Info) then T := ACSourceInfo.DetailsText(FFiles[I].Format, Info)
  else T := FFiles[I].Format + ' ...';
  if (St.State = jsLeft) and (Note <> '') then T := 'Skipped: ' + LowerCase(Note[1]) + Copy(Note, 2, MaxInt) + '   ' + T
  else if Note <> '' then T := UpperCase(Note[1]) + Copy(Note, 2, MaxInt) + '.   ' + T;
  FInfoLine.Say(T);
end;
{ a click with the right button chooses the row as one with the left does }
procedure TConverterForm.ListRowContext(Sender: TObject; Row: Integer; P: TPoint);
var
  I: Integer;
  Album: Boolean;
begin
  if (Row < 0) or (Row > High(FRows)) then Exit;
  if not FList.Selected[Row] then
  begin
    FList.SelectOnly(Row);
    ListSelChange(nil);
  end;
  { the folders of the files and of what was made of them }
  Album := FRows[Row].IsAlbum;
  FMenuFile := FRows[Row].First;
  FMenuNew := '';
  for I := FRows[Row].First to FRows[Row].First + FRows[Row].Count - 1 do
    if FMenuNew = '' then FMenuNew := NewFileOf(I);
  FreeAndNil(FRowMenu);
  FRowMenu := TAuMenu.Create;
  FRowMenu.Add('Open folder of the original...', @MnOpenSource, icFolder);
  if Album then FRowMenu.Add('Open folder of the new files...', @MnOpenNew, icFolder).Enabled := FMenuNew <> ''
  else FRowMenu.Add('Open folder of the new file...', @MnOpenNew, icFolder).Enabled := FMenuNew <> '';
  FRowMenu.Popup(P.X, P.Y);
end;

{ the file a job made of this file of the list ('': none yet) }
function TConverterForm.NewFileOf(AFile: Integer): string;
var
  F: TJobFile;
begin
  Result := '';
  F := Default(TJobFile);
  if StateOf(AFile, F) and (F.State = jsDone) then Result := F.Target;
end;

procedure TConverterForm.MnOpenSource(Sender: TObject);
begin
  if (FMenuFile >= 0) and (FMenuFile < FFiles.Count) then
    ShowFileInFolder(CueRealFile(FFiles[FMenuFile].Path));
end;

procedure TConverterForm.MnOpenNew(Sender: TObject);
begin
  if FMenuNew <> '' then ShowFileInFolder(FMenuNew);
end;

{ a row of the list (an album row or a file's) }
procedure TConverterForm.SelectRow(ARow: Integer);
begin
  if (ARow < 0) or (ARow > High(FRows)) then Exit;
  FList.SelectOnly(ARow);
  ListSelChange(nil);
end;

procedure TConverterForm.WaitForInfo(AMs: Integer);
var
  Until_: QWord;
begin
  Until_ := GetTickCount64 + QWord(AMs);
  while ((FInfos.Pending > 0) or (FInfos.FactsPending > 0)) and (GetTickCount64 < Until_) do Sleep(10);
  InfoTick(nil);
end;

{ The State column for a file, with the sign in front of it (-1: none): a
  state is told by its sign and its word, never by a colour alone }
function StateText(const AState: TJobFile; out AIcon: Integer; out AColor: TARGB): string;
begin
  Result := '';
  AIcon := -1;
  AColor := clTextDim;
  with AState do
    case State of
      jsWaiting: Result := 'Waiting';
      { how much of the file is written; the check after it is short }
      jsRunning:
        if AgainDB < 0 then Result := Format('Pass 2: %d %%', [Math.Min(100, Round(Progress / CONVERT_SHARE * 100))])
        else Result := Format('%d %%', [Math.Min(100, Round(Progress / CONVERT_SHARE * 100))]);
      jsDone:
        begin
          AIcon := Ord(icCheck);
          if SourceNotWhole(Res) then
          begin
            Result := 'Done, damaged';
            AIcon := Ord(icWarning);
            AColor := clWarn;
          end
          else if Res.LoweredDB < 0 then Result := 'Done, lowered'
          else if Res.ClippedSamples > 0 then
          begin
            Result := 'Done, clipped';
            AIcon := Ord(icWarning);
            AColor := clWarn;
          end
          else if Res.Unchanged then Result := 'Copied'
          else Result := 'Done';
        end;
      jsLeft: Result := 'Skipped';
      jsSame: Result := 'Kept';
      jsFailed:
        begin
          Result := 'Failed';
          AIcon := Ord(icWarning);
          AColor := clBad;
        end;
      jsCancelled: Result := 'Cancelled';
    end;
end;

procedure TConverterForm.ListCell(Sender: TObject; Row, Col: Integer; var AText: string);
var
  Info: TSourceInfo;
  Facts: TStreamFacts;
  St: TJobFile;
  F, Sign_: Integer;
  C: TARGB;
  Settings: TJobSettings;
  Why: string;
begin
  AText := '';
  if (Row < 0) or (Row > High(FRows)) then Exit;
  F := FRows[Row].First;
  if FRows[Row].IsAlbum then
  begin
    case Col of
      COL_NAME: AText := FRows[Row].Title;
      COL_STATE: AText := AlbumState(FRows[Row]).Text;
    end;
    Exit;
  end;
  case Col of
    COL_NAME: AText := FFiles[F].Name;
    COL_ORIGINAL:
      if FInfos.Get(FFiles[F].Path, Info) then AText := OriginalText(FFiles[F].Format, Info)
      else AText := FFiles[F].Format + ' ...';
    COL_NEW:
      if FInfos.GetFacts(FFiles[F].Path, Facts) then
      begin
        FPane.JobSettings(Settings, Why);
        if Settings.KeepSame and HasTheFormat(FFiles[F].Path, Facts, Settings.Options) then AText := 'Unchanged'
        else AText := NewFileText(Facts, Settings.Options);
      end
      else AText := '...';
    COL_STATE:
      if StateOf(F, St) then AText := StateText(St, Sign_, C);
  end;
end;

{ a state with its sign; the words of all states begin at one place }
procedure TConverterForm.DrawState(G: TGfx; const AText: string; AIcon: Integer; X, Y, W, H: Single; AColor: TARGB);
var
  C: TARGB;
begin
  if AText = '' then Exit;
  C := AColor;
  if AIcon >= 0 then DrawIcon(G, TAuIcon(AIcon), X + S(7), Y + H / 2, S(14), C);
  G.Text(AText, X + S(STATE_ICON_W), Y, W - S(STATE_ICON_W), H, UIFont(13), C, 0, 1);
end;

{ An album row: its icon, its name, the number of its tracks and its folder over
  the columns in front of State, then its state, with a bar while a job writes
  it. The tracks of an album are indented under it. A file that is in no album
  has its folder behind its name. Of a folder the end is shown: the start is
  the same for most files. }
procedure TConverterForm.ListDrawCell(Sender: TObject; G: TGfx; Row, Col: Integer; X, Y, W, H: Single;
  var Handled: Boolean);
var
  Pad, Indent, Sign_: Integer;
  Dim, C: TARGB;
  T, Count_: string;
  Span, TW, CW, BX, BW: Single;
  Bold: TGfxFont;
  St: TAlbumJobState;
  FSt: TJobFile;
  Sel: Boolean;

  { the folder in what is left behind AFrom, when that is enough to read it }
  procedure Folder(AFrom, ARight: Single);
  const
    DOT = #$C2#$B7;
  var
    DotW: Single;
  begin
    DotW := ListTextWidth(DOT + ' ') + S(4);
    if ARight - AFrom < S(90) then Exit;
    G.Text(DOT, AFrom, Y, DotW, H, UIFont(12), Dim, 0, 1);
    G.Text(PathTail(FFiles[FRows[Row].First].Folder, ARight - AFrom - DotW - S(4), @ListTextWidth), AFrom + DotW, Y,
      ARight - AFrom - DotW, H, UIFont(12), Dim, 0, 1);
  end;

begin
  if (Row < 0) or (Row > High(FRows)) then Exit;
  Pad := S(10);
  Sel := FList.Selected[Row];
  Dim := clTextDim;
  if Sel then Dim := clText;
  if FRows[Row].IsAlbum then
  begin
    { Original and New file are under the name }
    Handled := True;
    if Col = COL_NAME then
    begin
      Span := FList.ColumnLeft(COL_STATE) - FList.ColumnLeft(COL_NAME) - 2 * Pad;
      DrawIcon(G, icAlbum, X + Pad + S(8), Y + H / 2, S(16), Dim);
      Indent := S(26);
      Bold := UIFont(13, True);
      T := FRows[Row].Title;
      Count_ := AlbumCountText(FRows[Row]);
      St := AlbumState(FRows[Row]);
      if St.AgainDB < 0 then Count_ := Count_ + ', ' + AgainText;
      TW := TextWidth(T, Bold);
      CW := TextWidth(Count_, UIFont(12));
      { the name gives way to the number of tracks, never the other way round }
      if TW > Span - Indent - CW - S(14) then TW := Math.Max(S(40), Span - Indent - CW - S(14));
      G.Text(T, X + Pad + Indent, Y, TW + 1, H, Bold, clText, 0, 1);
      BX := X + Pad + Indent + TW + S(14);
      G.Text(Count_, BX, Y, Math.Max(0, Span - Indent - TW - S(14)), H, UIFont(12), Dim, 0, 1);
      Folder(BX + CW + S(8), X + Pad + Span);
    end
    else if Col = COL_STATE then
    begin
      St := AlbumState(FRows[Row]);
      X := X + Pad;
      W := W - 2 * Pad;
      if St.Bar then
      begin
        DrawState(G, St.Text, -1, X, Y, W, H, Dim);
        BX := X + S(STATE_ICON_W + 42);
        BW := W - S(STATE_ICON_W + 42);
        if BW > S(8) then
        begin
          G.FillRound(BX, Y + H / 2 - S(2), BW, S(4), S(2), clBorder);
          if St.Fraction > 0 then
            G.FillRound(BX, Y + H / 2 - S(2), Math.Max(S(4), BW * St.Fraction), S(4), S(2), clAccent);
        end;
      end
      else if St.Failed > 0 then DrawState(G, St.Text, Ord(icWarning), X, Y, W, H, clBad)
      else if St.Clipped or St.Damaged then DrawState(G, St.Text, Ord(icWarning), X, Y, W, H, clWarn)
      else if St.Done then DrawState(G, St.Text, Ord(icCheck), X, Y, W, H, Dim)
      else DrawState(G, St.Text, -1, X, Y, W, H, Dim);
    end;
    Exit;
  end;
  if Col = COL_NAME then
  begin
    Handled := True;
    Indent := 0;
    if FRows[Row].Parent >= 0 then Indent := S(26);
    T := FFiles[FRows[Row].First].Name;
    G.Text(T, X + Pad + Indent, Y, W - 2 * Pad - Indent, H, UIFont(13), clText, 0, 1);
    if FRows[Row].Parent < 0 then Folder(X + Pad + ListTextWidth(T) + S(10), X + W - Pad);
  end
  else if Col = COL_STATE then
  begin
    Handled := True;
    if not StateOf(FRows[Row].First, FSt) then Exit;
    T := StateText(FSt, Sign_, C);
    if C = clTextDim then C := Dim;
    DrawState(G, T, Sign_, X + Pad, Y, W - 2 * Pad, H, C);
  end;
end;
function TConverterForm.ListTextWidth(const S: string): Single;
begin
  Result := TextWidth(S, UIFont(13));
end;

procedure TConverterForm.PaneChanged(Sender: TObject);
begin
  { what was said of the last job is not about these settings }
  if not Busy then SetNote('');
  UpdateSummary;
  FList.Invalidate;
end;

{ The status line says what Start will make of the list: of the files that are
  not done with these settings }
procedure TConverterForm.UpdateSummary;
var
  Settings: TJobSettings;
  Items, ToDo: TJobItems;
  Why: string;
  I, N: Integer;
begin
  if Busy then Exit;
  FPane.JobSettings(Settings, Why);
  FKey := JobKeyOf(Settings);
  N := ItemsToDo(False, Items);
  ToDo := nil;
  SetLength(ToDo, N);
  N := 0;
  for I := 0 to High(Items) do
    if not Items[I].Kept then
    begin
      ToDo[N] := Items[I];
      Inc(N);
    end;
  SetCount(FPane.SummaryOf(ToDo));
  ShowExampleOf(Items);
end;

{ The example of the Save to tab: the first file that is still to be
  converted, or the first of a list that is done }
procedure TConverterForm.ShowExampleOf(const AItems: TJobItems);
var
  I: Integer;
  Same: Boolean;
begin
  { a file that is converted, if there is one }
  for Same := False to True do
    for I := 0 to High(AItems) do
      if (not AItems[I].Kept) and (AItems[I].Same = Same) then
      begin
        FPane.ShowExample(AItems, I, @NewNameOf);
        Exit;
      end;
  FPane.ShowExample(AItems, Math.Min(0, High(AItems)), @NewNameOf);
end;

{ The name of a new file as the job gives it, without reading a file: the
  title of a track of a cue sheet is known once the list has looked at it }
function TConverterForm.NewNameOf(const ASource: string): string;
var
  Info: TSourceInfo;
begin
  if not IsCuePath(ASource) then Exit(SuggestedName(ASource));
  Info := Default(TSourceInfo);
  if not FInfos.Get(ASource, Info) then Info.Title := '';
  Result := CueTrackName(ASource, Info.Title);
end;

{ One main button at a time: Add files while the list is empty, Start once
  it holds files }
procedure TConverterForm.UpdateMainButton;
var
  HasFiles: Boolean;
begin
  HasFiles := FFiles.Count > 0;
  if HasFiles then FBtnAddFiles.Kind := bkNormal else FBtnAddFiles.Kind := bkPrimary;
  if not FPane.Running then
    if HasFiles then FPane.StartButton.Kind := bkPrimary else FPane.StartButton.Kind := bkNormal;
  FBtnAddFiles.Invalidate;
  FPane.StartButton.Invalidate;
end;

procedure TConverterForm.SetCount(const AText: string);
begin
  FCount.Caption := AText;
  FCount.Hint := AText;
  FCount.ShowHint := AText <> '';
  StatusResize(nil);
end;

procedure TConverterForm.SetNote(const AText: string);
begin
  FNote.Caption := AText;
  StatusResize(nil);
end;

procedure TConverterForm.ListSelChange(Sender: TObject);
var
  Sel: array of Boolean;
  I: Integer;
begin
  { an album row chosen takes its tracks along }
  if (Length(FRows) = FList.RowCount) and (Length(FAlbumWas) = Length(FRows)) then
  begin
    Sel := nil;
    SetLength(Sel, Length(FRows));
    for I := 0 to High(FRows) do Sel[I] := FList.Selected[I];
    SyncAlbumSelection(FRows, Sel, FAlbumWas);
    for I := 0 to High(FRows) do
      if FList.Selected[I] <> Sel[I] then FList.Selected[I] := Sel[I];
  end;
  FBtnRemove.Enabled := (FList.SelCount > 0) and not Busy;
  ShowInfoLine;
end;

{ After the list's content changed. ASay: tell in the status line what an
  action of the person added. }
{ What was added last, with the heading of its folder: it may have joined an
  album in the middle of the list }
procedure TConverterForm.ShowAdded;
var
  R: Integer;
begin
  R := RowOfFile(FRows, FFiles.FirstAdded);
  if R < 0 then Exit;
  if (R > 0) and FRows[R - 1].IsAlbum then Dec(R);
  if (R >= FList.TopRow) and (R < FList.TopRow + FList.PageRows - 1) then Exit;
  FList.EnsureVisible(Math.Min(R + FList.PageRows - 1, FList.RowCount - 1));
  FList.EnsureVisible(R);
end;

procedure TConverterForm.ListChanged(AAdded: Integer; ASay: Boolean);
var
  S_: string;
  I: Integer;
begin
  { the states of a job that has ended belong to the list it was made of }
  if (FJob <> nil) and not Busy then FreeAndNil(FJob);
  FRows := nil;
  RebuildRows(False);
  if AAdded > 0 then ShowAdded;
  { what was added shows in the list and in the summary; what was not, here }
  S_ := '';
  if ASay and (AAdded >= 0) then
  begin
    if FFiles.Skipped = 1 then S_ := '1 file left out: it isn''t there or is no music file.'
    else if FFiles.Skipped > 1 then
      S_ := Format('%d files left out: they aren''t there or are no music files.', [FFiles.Skipped]);
  end;
  SetNote(S_);
  UpdateSummary;
  UpdateMainButton;
  FFiles.ResetSkipped;
  FBtnRemove.Enabled := FList.SelCount > 0;
  FBtnClear.Enabled := FFiles.Count > 0;
  { what the files are is read in the background }
  for I := 0 to FFiles.Count - 1 do FInfos.Want(FFiles[I].Path);
  if (FInfos.Pending > 0) or (FInfos.FactsPending > 0) then FInfoTimer.Enabled := True;
  ShowInfoLine;
end;

function TConverterForm.CanTakeFiles: Boolean;
begin
  Result := (not Busy) and (not FClosing) and (Application.ModalLevel = 0) and FBtnAddFiles.Enabled;
end;

{ A list another start was given (ACHandOver): its files go into this
  window's list and the window comes to the front. False while a job runs or
  a dialog is open: that start then opens a window of its own. }
function TConverterForm.TakeHandedOver(const AListFile: string): Boolean;
var
  N: Integer;
begin
  Result := False;
  if not CanTakeFiles then Exit;
  N := Take([], AListFile);
  if N < 0 then Exit;
  if IsHandedOverList(AListFile) then SysUtils.DeleteFile(AListFile);
  ListChanged(N, True);
  if HandleAllocated then
  begin
    if IsIconic(Handle) then ShowWindow(Handle, SW_RESTORE);
    SetForegroundWindow(Handle);
  end;
  Result := True;
end;

{ from Start until the end of the job was taken in (JobEnded) }
function TConverterForm.Busy: Boolean;
begin
  Result := (FJob <> nil) and (FPane.Running or not FJob.Finished);
end;

procedure TConverterForm.SetToolsEnabled(AOn: Boolean);
begin
  FBtnAddFiles.Enabled := AOn;
  FBtnAddFolder.Enabled := AOn;
  FBtnRemove.Enabled := AOn and (FList.SelCount > 0);
  FBtnClear.Enabled := AOn and (FFiles.Count > 0);
  AllowDropFiles := AOn;
end;

{ Asks before a job whose files are too much for a drive. The drives of the
  new files are asked, each for a moment only: one that is asleep is no
  reason to wait. False: do not start. }
function TConverterForm.EnoughRoom(const AItems: TJobItems; const ASettings: TJobSettings): Boolean;
var
  Targets, Folders: TStringArray;
  { for each file: its drive (its place in Drives; -1: it needs no room) and
    how many bytes its new file has }
  DriveOf: array of Integer;
  Bytes: array of Int64;
  Drives: TStringList;
  Free_: TInt64Array;
  Facts: TStreamFacts;
  Info: TSourceInfo;
  I, D: Integer;

  function Need(ADrive: Integer): Int64;
  var
    OfDrive: TInt64Array;
    J, N: Integer;
  begin
    OfDrive := nil;
    SetLength(OfDrive, Length(DriveOf));
    N := 0;
    for J := 0 to High(DriveOf) do
      if DriveOf[J] = ADrive then
      begin
        OfDrive[N] := Bytes[J];
        Inc(N);
      end;
    SetLength(OfDrive, N);
    Result := BytesTogether(OfDrive);
  end;

  { new files that are there already are left, or give their room to those that
    replace them }
  procedure PassOverThose(ADrive: Integer);
  var
    Paths: TStringArray;
    There: TBooleanArray;
    J, N: Integer;
  begin
    if ASettings.Options.IfExists = ieNumber then Exit;
    Paths := nil;
    SetLength(Paths, Length(DriveOf));
    N := 0;
    for J := 0 to High(DriveOf) do
      if DriveOf[J] = ADrive then
      begin
        Paths[N] := Targets[J];
        Inc(N);
      end;
    SetLength(Paths, N);
    if not FilesThere(Paths, There) then Exit;
    N := 0;
    for J := 0 to High(DriveOf) do
      if DriveOf[J] = ADrive then
      begin
        if There[N] then DriveOf[J] := -1;
        Inc(N);
      end;
  end;

begin
  Result := True;
  PlanItems(AItems, ASettings, Targets, @NewNameOf);
  Folders := nil;
  DriveOf := nil;
  Bytes := nil;
  SetLength(DriveOf, Length(AItems));
  SetLength(Bytes, Length(AItems));
  Drives := TStringList.Create;
  try
    for I := 0 to High(AItems) do
    begin
      DriveOf[I] := -1;
      if AItems[I].Kept or (AItems[I].Same and LandsBeside(AItems[I], ASettings)) then Continue;
      D := Drives.IndexOf(ExtractFileDrive(Targets[I]));
      if D < 0 then
      begin
        D := Drives.Add(ExtractFileDrive(Targets[I]));
        { not the drive but a folder on it is asked: another drive may be
          mounted there }
        SetLength(Folders, Drives.Count);
        Folders[D] := ExtractFilePath(Targets[I]);
      end;
      DriveOf[I] := D;
      Bytes[I] := SIZE_NOT_KNOWN;
      if not FInfos.Get(AItems[I].Source, Info) then Continue;
      { the tags of all files are read before the first one is opened }
      if not FInfos.GetFacts(AItems[I].Source, Facts) then Facts := FactsOfInfo(Info);
      Bytes[I] := NewFileBytes(Facts, Info, ASettings.Options, not IsCuePath(AItems[I].Source), AItems[I].Same);
    end;
    if Assigned(ConverterFreeRoom) then
    begin
      Free_ := nil;
      SetLength(Free_, Length(Folders));
      for D := 0 to High(Folders) do Free_[D] := ConverterFreeRoom(Folders[D]);
    end
    else Free_ := FreeRoomIn(Folders);
    for D := 0 to High(Folders) do
    begin
      if (Free_[D] < 0) or (Need(D) <= Free_[D]) then Continue;
      PassOverThose(D);
      if Need(D) <= Free_[D] then Continue;
      if not AskTwo('Not enough room', Format('The new files need about %s, and %s has %s free. Start anyway?',
        [RoomText(Need(D)), DriveText(Folders[D]), RoomText(Free_[D])]), 'Start anyway', 'Cancel') then Exit(False);
    end;
  finally
    Drives.Free;
  end;
end;

procedure TConverterForm.StartClick(Sender: TObject);
var
  Settings: TJobSettings;
  Why: string;
  Items: TJobItems;
  I: Integer;
  Extras: Boolean;
begin
  if Busy then Exit;
  if FFiles.Count = 0 then
  begin
    SetNote('Add files first.');
    Exit;
  end;
  if not FPane.JobSettings(Settings, Why) then
  begin
    { the one thing that can be missing is the folder: ask for it now }
    if not FPane.ChooseFolder then
    begin
      SetNote(Why);
      Exit;
    end;
    if not FPane.JobSettings(Settings, Why) then Exit;
  end;
  FKey := JobKeyOf(Settings);
  { covers and booklets were not asked for when the files were made }
  Settings.AllExtras := Settings.CopyExtras and (FExtrasKey <> FKey);
  if ItemsToDo(True, Items) = 0 then
  begin
    Extras := False;
    for I := 0 to High(Items) do
      if Items[I].Before.State = jsDone then Extras := Settings.AllExtras;
    if not Extras then
    begin
      SetNote('All files in the list are converted already.');
      Exit;
    end;
  end;
  if not EnoughRoom(Items, Settings) then Exit;
  FreeAndNil(FJob);
  FReportLink.Visible := False;
  FFollowFirst := -1;
  FFollowLast := -1;
  FJobKey := FKey;
  FJob := TConvertJob.CreateItems(Items, Settings);
  FPane.Running := True;
  SetToolsEnabled(False);
  FBar.Position := 0;
  FBar.Visible := True;
  StatusResize(nil);
  FJob.Start;
  ShowJobState;
  FTimer.Enabled := True;
end;

procedure TConverterForm.StartJob;
begin
  StartClick(nil);
end;

procedure TConverterForm.CheckJob;
begin
  TimerTick(nil);
end;

procedure TConverterForm.CancelClick(Sender: TObject);
begin
  if not Busy then Exit;
  FJob.Cancel;
  SetNote('Stopping...');
end;

procedure TConverterForm.TimerTick(Sender: TObject);
begin
  if FJob = nil then
  begin
    FTimer.Enabled := False;
    Exit;
  end;
  ShowJobState;
  if FJob.Finished then JobEnded;
end;

procedure TConverterForm.ShowJobState;
var
  C: TJobCounts;
  P, Sec, Left_, AgainDB: Double;
  Ended, AgainAlbums, AgainFiles: Integer;
  T: string;
begin
  if FJob = nil then Exit;
  C := FJob.Counts;
  P := FJob.Progress;
  FBar.Position := P;
  if HandleAllocated then FTaskbar.Show(Handle, P) else FTaskbar.Show(0, P);
  FollowJob;
  FList.Invalidate;
  ShowInfoLine;
  Ended := C.Done + C.Left + C.Failed + C.Cancelled + C.Same;
  SetCount(Format('%d of %d files', [Ended, C.Total]));
  if FJob.Cancelled then T := 'Stopping...'
  else if FJob.CopyingExtras then T := 'Copying covers and booklets'
  else
  begin
    T := CoresText(FJob.BusyWorkers, FJob.ThreadCount);
    FJob.AgainRunning(AgainAlbums, AgainFiles, AgainDB);
    if AgainAlbums + AgainFiles > 0 then T := T + ', ' + AgainStatusText(AgainAlbums, AgainFiles, AgainDB);
    if C.Failed = 1 then T := T + ', 1 failed'
    else if C.Failed > 1 then T := T + Format(', %d failed', [C.Failed]);
    Sec := FJob.Seconds;
    { a guess only once enough is done to go by }
    if (P >= 0.05) and (Sec >= 5) then
    begin
      Left_ := Sec * (1 - P) / P;
      if Left_ >= 90 then T := T + Format(', about %d min left', [Round(Left_ / 60)])
      else T := T + Format(', about %d s left', [Math.Max(1, Round(Left_))]);
    end;
  end;
  SetNote(T);
end;

{ the files being converted stay in view (FollowRow) }
procedure TConverterForm.FollowJob;
var
  I, First, Last, T: Integer;
  F: TJobFile;
begin
  if (FJob = nil) or FJob.Finished then Exit;
  First := -1;
  Last := -1;
  for I := 0 to FJob.Count - 1 do
  begin
    F := FJob.FileAt(I);
    { a track that is written waits for the others of its album }
    if (F.State = jsRunning) and (F.Progress < CONVERT_SHARE) then
    begin
      if First < 0 then First := I;
      Last := I;
    end;
  end;
  if First < 0 then Exit;
  T := FollowRow(FRows, First, Last, FFollowFirst, FFollowLast, FList.TopRow, FList.PageRows);
  if T >= 0 then
  begin
    FList.EnsureVisible(Math.Min(T + FList.PageRows - 1, FList.RowCount - 1));
    FList.EnsureVisible(T);
  end;
  { a list the person scrolled away is followed again from the same files }
  if (T >= 0) or (FFollowFirst < 0) or RowInView(First) then
  begin
    FFollowFirst := First;
    FFollowLast := Last;
  end;
end;

function TConverterForm.RowInView(AFile: Integer): Boolean;
var
  R: Integer;
begin
  R := RowOfFile(FRows, AFile);
  Result := (R >= FList.TopRow) and (R < FList.TopRow + FList.PageRows);
end;
procedure TConverterForm.JobEnded;
var
  I, FirstBad: Integer;
  C: TJobCounts;
begin
  FTimer.Enabled := False;
  if HandleAllocated then FTaskbar.Hide(Handle) else FTaskbar.Hide(0);
  { each file keeps what was made of it, also when others join the list }
  for I := 0 to FJob.Count - 1 do FFiles.SetLast(I, FJob.FileAt(I), FJobKey);
  C := FJob.Counts;
  if FJob.ExtrasDone then FExtrasKey := FJobKey;
  FPane.Running := False;
  SetToolsEnabled(True);
  FBar.Visible := False;
  { the report, to be opened again }
  FReportSum := FJob.Summary;
  FJob.Report(FReportLines);
  FReportFiles.Clear;
  FirstBad := -1;
  for I := 0 to FJob.Count - 1 do
    with FJob.FileAt(I) do
      if not Kept then
      begin
        if State = jsDone then FReportFiles.Add(Target);
        if (State = jsFailed) and (FirstBad < 0) then FirstBad := I;
      end;
  FReportLink.Visible := True;
  { a file that failed is chosen: the line under the list says why }
  if FirstBad >= 0 then SelectRow(RowOfFile(FRows, FirstBad))
  else ShowInfoLine;
  FList.Invalidate;
  UpdateSummary;
  UpdateMainButton;
  { how it went has the status line to itself, until something is changed }
  SetCount('');
  if C.Cancelled > 0 then SetNote(FReportSum + ' Start converts the rest.')
  else if C.Failed = 1 then SetNote(FReportSum + ' Start tries the failed one again.')
  else if C.Failed > 1 then SetNote(FReportSum + ' Start tries the failed ones again.')
  else SetNote(FReportSum);
  if FClosing then
  begin
    Close;
    Exit;
  end;
  if not FNoReport then ReportClick(nil);
end;

procedure TConverterForm.ReportClick(Sender: TObject);
begin
  if Busy or (FReportSum = '') then Exit;
  ShowReport(Self, FReportLines, FReportSum, FReportFiles);
end;
procedure TConverterForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  if not Busy then Exit;
  CanClose := False;
  if FClosing then Exit;
  if not AskTwo('Close', 'Files are still being converted. Stop and close?', 'Stop and close', 'Go on converting') then Exit;
  FClosing := True;
  FJob.Cancel;
end;

procedure TConverterForm.AddFilesClick(Sender: TObject);
var
  D: TOpenDialog;
  Names: array of string;
  I: Integer;
begin
  if Busy then Exit;
  D := TOpenDialog.Create(Self);
  try
    D.Title := 'Add files';
    D.Filter := MusicFilter;
    D.Options := D.Options + [ofAllowMultiSelect, ofFileMustExist, ofPathMustExist];
    if FLastFolder <> '' then D.InitialDir := FLastFolder;
    if not D.Execute then Exit;
    Names := nil;
    SetLength(Names, D.Files.Count);
    for I := 0 to D.Files.Count - 1 do Names[I] := D.Files[I];
    if Length(Names) > 0 then FLastFolder := ExtractFilePath(Names[0]);
  finally
    D.Free;
  end;
  ListChanged(Take(Names), True);
end;

procedure TConverterForm.AddFolderClick(Sender: TObject);
var
  Dir: string;
  N: Integer;
begin
  if Busy then Exit;
  Dir := FLastFolder;
  if not AuPickFolder('Add folder', Dir) then Exit;
  FLastFolder := IncludeTrailingPathDelimiter(Dir);
  Screen.Cursor := crHourGlass;
  try
    N := Take([Dir]);
  finally
    Screen.Cursor := crDefault;
  end;
  ListChanged(N, True);
end;

procedure TConverterForm.RemoveClick(Sender: TObject);
var
  Sel: array of Boolean;
  Gone: TIntArray;
  I, First: Integer;
begin
  if Busy then Exit;
  if Length(FRows) <> FList.RowCount then Exit;
  Sel := nil;
  SetLength(Sel, Length(FRows));
  for I := 0 to High(FRows) do Sel[I] := FList.Selected[I];
  { an album row selected has its tracks selected: they go with it }
  Gone := FilesOfRows(FRows, Sel);
  if Length(Gone) = 0 then Exit;
  First := Gone[0];
  FFiles.Remove(Gone);
  ListChanged(0, False);
  { the file that moved up into the place of the first one removed }
  if FFiles.Count > 0 then SelectRow(RowOfFile(FRows, Math.Min(First, FFiles.Count - 1)));
  FBtnRemove.Enabled := FList.SelCount > 0;
end;

procedure TConverterForm.ClearClick(Sender: TObject);
begin
  if Busy then Exit;
  FFiles.Clear;
  ListChanged(0, False);
  PlacePane(nil);
end;

procedure TConverterForm.FormDropFiles(Sender: TObject; const FileNames: array of string);
var
  N: Integer;
begin
  if Busy then Exit;
  Screen.Cursor := crHourGlass;
  try
    N := Take(FileNames);
  finally
    Screen.Cursor := crDefault;
  end;
  ListChanged(N, True);
end;

procedure TConverterForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if (ActiveControl = FList) and (Shift = []) and (Key = VK_DELETE) then
  begin
    RemoveClick(nil);
    Key := 0;
  end
  else if (ActiveControl = FList) and (Shift = [ssCtrl]) and (Key = VK_A) then
  begin
    FList.SelectAll;
    FBtnRemove.Enabled := FList.SelCount > 0;
    Key := 0;
  end
  else if (Shift = []) and (Key = VK_F1) then
  begin
    HelpClick(nil);
    Key := 0;
  end
  else if (Shift = []) and (Key = VK_INSERT) then
  begin
    AddFilesClick(nil);
    Key := 0;
  end;
  if Key <> 0 then inherited KeyDown(Key, Shift);
end;

{ Paths on the command line are files or folders; --list=<file> names a text
  file with one path per line, --list-once=<file> one that is deleted after
  reading. }
procedure TConverterForm.TakeCommandLine;
var
  I, N, Listed: Integer;
  P, ListFile: string;
  Paths: array of string;
  Any: Boolean;
begin
  N := 0;
  Any := False;
  Paths := nil;
  ListFile := Application.GetOptionValue('list');
  if ListFile <> '' then
  begin
    Any := True;
    Listed := FFiles.AddListFile(ListFile);
    if Listed > 0 then Inc(N, Listed);
  end;
  { a list another program wrote for this start: read and taken away }
  ListFile := ClaimedList;
  if ListFile = '' then ListFile := Application.GetOptionValue('list-once');
  if ListFile <> '' then
  begin
    Any := True;
    Listed := FFiles.AddListFile(ListFile);
    if Listed > 0 then Inc(N, Listed);
    if IsHandedOverList(ListFile) then SysUtils.DeleteFile(ListFile);
  end;
  for I := 1 to ParamCount do
  begin
    P := ParamStr(I);
    if (P = '') or (P[1] = '-') then Continue;
    Any := True;
    SetLength(Paths, Length(Paths) + 1);
    Paths[High(Paths)] := P;
  end;
  Inc(N, FFiles.AddPaths(Paths));
  if Any then ListChanged(N, True);
end;

procedure TConverterForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  { hidden, not freed: the program frees the window as soon as its message
    loop has ended, while everything the window uses is still there }
  CloseAction := caHide;
  Application.Terminate;
  SavePlace;
end;

{ The window where it was closed, on a screen that is there now; else in the
  middle of the main screen. The size is kept with the scaling it had. }
procedure TConverterForm.RestorePlace;
var
  Ini: TIniFile;
  L, T, W, H, D: Integer;
  Max_, Found: Boolean;
  R, A: TRect;
begin
  L := 0; T := 0; W := 0; H := 0; D := 0; Max_ := False;
  try
    Ini := TIniFile.Create(IniFileName);
    try
      L := Ini.ReadInteger(SEC_WINDOW, 'Left', 0);
      T := Ini.ReadInteger(SEC_WINDOW, 'Top', 0);
      W := Ini.ReadInteger(SEC_WINDOW, 'Width', 0);
      H := Ini.ReadInteger(SEC_WINDOW, 'Height', 0);
      D := Ini.ReadInteger(SEC_WINDOW, 'SizeDpi', 0);
      Max_ := Ini.ReadBool(SEC_WINDOW, 'Maximized', False);
      FLastFolder := Ini.ReadString(SEC_UI, 'LastFolder', '');
      FPane.LoadFrom(Ini);
      { settings files that kept the side with the conversion settings }
      FPaneLeft := Ini.ReadBool(SEC_UI, 'PaneLeft', Ini.ReadInteger('Convert', 'Side', 0) = 1);
      PlacePane(nil);
    finally
      Ini.Free;
    end;
  except
    W := 0;
  end;
  Position := poDesigned;
  Found := False;
  if (W > 0) and (H > 0) and (D >= 48) and (D <= 960) then
  begin
    W := MulDiv(W, PixelsPerInch, D);
    H := MulDiv(H, PixelsPerInch, D);
    Found := PlaceOnScreen(MonitorWorkAreas, L, T, W, H);
    R := Bounds(L, T, W, H);
  end;
  if not Found then
  begin
    A := WorkAreaOf(Screen.PrimaryMonitor);
    W := Math.Min(S(DEFAULT_W), A.Right - A.Left);
    H := Math.Min(S(DEFAULT_H), A.Bottom - A.Top);
    R := Bounds(A.Left + (A.Right - A.Left - W) div 2, A.Top + (A.Bottom - A.Top - H) div 2, W, H);
  end;
  SetBounds(R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top);
  if Max_ then WindowState := wsMaximized;
end;

{ Windows ends (a shutdown, a sign-out): the window is not closed then }
procedure TConverterForm.SessionEnds(Sender: TObject);
begin
  SavePlace;
end;

{ (a folder that cannot be written: the window opens in the middle next time,
  with the usual settings) }
procedure TConverterForm.SavePlace;
begin
  if not HandleAllocated then Exit;
  try
    ChangeIniFile(IniFileName, @StorePlace);
  except
    // nothing that could stop the program from closing
  end;
end;

procedure TConverterForm.StorePlace(AIni: TCustomIniFile);
begin
  { a window closed while it is minimized comes back where it was before }
  if not IsIconic(Handle) then
  begin
    if WindowState = wsMaximized then
    begin
      AIni.WriteInteger(SEC_WINDOW, 'Left', RestoredLeft);
      AIni.WriteInteger(SEC_WINDOW, 'Top', RestoredTop);
      AIni.WriteInteger(SEC_WINDOW, 'Width', RestoredWidth);
      AIni.WriteInteger(SEC_WINDOW, 'Height', RestoredHeight);
    end
    else
    begin
      AIni.WriteInteger(SEC_WINDOW, 'Left', Left);
      AIni.WriteInteger(SEC_WINDOW, 'Top', Top);
      AIni.WriteInteger(SEC_WINDOW, 'Width', Width);
      AIni.WriteInteger(SEC_WINDOW, 'Height', Height);
    end;
    AIni.WriteInteger(SEC_WINDOW, 'SizeDpi', PixelsPerInch);
    AIni.WriteBool(SEC_WINDOW, 'Maximized', WindowState = wsMaximized);
  end;
  AIni.WriteString(SEC_UI, 'LastFolder', FLastFolder);
  FPane.SaveTo(AIni);
  AIni.WriteBool(SEC_UI, 'PaneLeft', FPaneLeft);
  StoreLook(AIni);
end;

{ the look as it is now: Aulumic's when it started this window, else what was
  stored before and what the sun / moon button chose }
procedure TConverterForm.StoreLook(AIni: TCustomIniFile);
begin
  AIni.WriteInteger(SEC_UI, 'ThemeMode', Ord(ThemeMode));
  AIni.WriteInteger(SEC_UI, 'Accent', AccentIndex);
  AIni.WriteInteger(SEC_UI, 'AccentHue', AccentHue);
  AIni.WriteInteger(SEC_UI, 'ColourProfile', ColourProfile);
  AIni.WriteInteger(SEC_UI, 'Font', UIFontKind);
  AIni.WriteBool(SEC_UI, 'RoundedPanes', CardsOn);
end;

end.
