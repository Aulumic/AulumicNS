unit AuFileCheckForm;

{ ==============================================================================
  AulumicNS - AuFileCheckForm
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Check files window (the Tools menus of the library, the tiles and the
  playlist for a selection; Main menu > Tools for the whole library). While
  it checks: the folder and the file being read with a bar, the files done,
  those that need a look and the time left with a bar for the whole job, and
  Stop. When it is done (or stopped): a list of only the files that need a
  look - what was found, the file and its folder - with the count of the
  files that are fine. Nothing is changed in any file, and nothing is kept
  once the window closes.

  The files are read by AuFileCheck.TFileCheckJob on worker threads that keep
  out of the way of playback and the rest of the program; the window only
  looks at the job's numbers on a timer.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, Forms, LCLType,
  AuGfx, AuTheme, AuIcons, AuControls, AuLists, AuMenus, AuForms, AuFileCheck;

{ Checks these files (paths of music files or cue tracks) in a window of its
  own, which is not modal. AThreads: files read at the same time. A check
  that is running is shown instead of a second one. }
procedure ShowFileCheck(AOwner: TComponent; APaths: TStrings; AThreads: Integer);
{ a check is running (its window may be behind others) }
function FileCheckRunning: Boolean;
{ at exit: the check stops, the window goes }
procedure CloseFileCheckWindow;
{ the window, not shown (screenshot mode): AResults its list of findings,
  else the window while it checks }
function CreateFileCheckDemo(AOwner: TComponent; AResults: Boolean): TAuForm;
{ for tests: the check of that window has ended, its list comes }
procedure FileCheckDemoResults(AForm: TAuForm);

{ for tests: the window with these findings, not shown, and its list }
function CreateFileCheckResults(AOwner: TComponent; const AFindings: array of TFileCheckFinding;
  AFine, ATotal: Integer; AStopped: Boolean): TAuForm;
function FileCheckRowCount(AForm: TAuForm): Integer;
function FileCheckCell(AForm: TAuForm; ARow, ACol: Integer): string;
{ a click on the heading of column ACol (0 Finding, 1 File, 2 Folder) }
procedure FileCheckSort(AForm: TAuForm; ACol: Integer);
{ what Copy list puts on the clipboard }
function FileCheckListText(AForm: TAuForm): string;
{ the line above the list and the line under its heading }
function FileCheckHeadText(AForm: TAuForm; out ASub: string): string;
{ the window that is open (nil: none), and how many files its check has }
function FileCheckWindow: TAuForm;
function FileCheckTotal(AForm: TAuForm): Integer;

implementation

uses
  Clipbrd, AuTagLoader, uSettingsManager;

const
  SCAN_W = 600;
  SCAN_H = 250;
  RES_W = 960;
  RES_H = 560;
  { the label of the folder and of the file: room for two lines each, so
    the bars never move }
  LABEL_2_LINES = 44;
  POLL_MS = 250;
  { the time left is said once this much of the job is done and this long
    has passed }
  ETA_AFTER_FILES = 3;
  ETA_AFTER_MS = 5000;

type
  { TFileCheckForm }

  TFileCheckForm = class(TAuForm)
  private
    FJob: TFileCheckJob;
    FTimer: TAuTimer;
    FStarted: QWord;
    FOnResults: Boolean;
    FScanW, FScanH: Integer;            // the window's size while it checked (96 DPI)
    FStopped: Boolean;
    FTotal, FFine: Integer;
    FFound: array of TFileCheckFinding;
    FShown: array of Integer;           // the findings in the list, in its order
    FSortCol: Integer;                  // -1: in the order found
    FSortDesc: Boolean;
    FRowMenu: TAuMenu;                  // the menu of a right-clicked row (kept until its entry ran)
    { while it checks }
    FFolder, FFile, FStats: TAuLabel;
    FBarFile, FBarJob: TAuProgress;
    FBtnStop: TAuButton;
    { the results }
    FHead, FSub: TAuLabel;
    FList: TAuListView;
    FBtnFolder, FBtnCopy, FBtnClose: TAuButton;
    procedure Layout;
    procedure ShowPage(AResults: Boolean);
    procedure Tick(Sender: TObject);
    procedure ShowProgress;
    procedure TakeResults;
    procedure ShowResults;
    procedure UpdateHead;
    procedure SortShown;
    function ShownBefore(A, B: Integer): Boolean;
    function ShownFinding(ARow: Integer): Integer;
    function CellText(AFinding, ACol: Integer): string;
    procedure ListCell(Sender: TObject; Row, Col: Integer; var AText: string);
    procedure ListDraw(Sender: TObject; G: TGfx; Row, Col: Integer; X, Y, W, H: Single; var Handled: Boolean);
    function ListTypeText(Sender: TObject; Row: Integer): string;
    procedure ListSel(Sender: TObject);
    procedure ListActivate(Sender: TObject; Index: Integer);
    procedure ListContext(Sender: TObject; Row: Integer; ScreenPt: TPoint);
    procedure HeaderClick(Sender: TObject; Col: Integer);
    procedure SortItemClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure FolderClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    function ListText: string;
  protected
    function PlaceToNote: TPoint; override;
    procedure Resize; override;
    procedure DoClose(var CloseAction: TCloseAction); override;
  public
    constructor CreateCheck(AOwner: TComponent);
    destructor Destroy; override;
    procedure Start(APaths: TStrings; AThreads: Integer);
  end;

var
  GForm: TFileCheckForm = nil;

function FindingIsBad(AKind: TFileCheckKind): Boolean;
begin
  Result := AKind in [fcCannotOpen, fcCannotRead, fcNotChecked];
end;

{ the folder's last part, as the window names where it is }
function FolderName(const APath: string): string;
var
  D: string;
begin
  D := ExcludeTrailingPathDelimiter(ExtractFileDir(APath));
  Result := ExtractFileName(D);
  if Result = '' then Result := D;
end;

{ ---- the routines of the unit ---- }

procedure ShowFileCheck(AOwner: TComponent; APaths: TStrings; AThreads: Integer);
begin
  if (APaths = nil) or (APaths.Count = 0) then Exit;
  if GForm <> nil then
  begin
    if not GForm.FOnResults then
    begin
      { one check at a time: the one that runs }
      if GForm.WindowState = wsMinimized then GForm.WindowState := wsNormal;
      GForm.Show;
      GForm.BringToFront;
      Exit;
    end;
    { a list of an earlier check gives way to the new check }
    FreeAndNil(GForm);
  end;
  GForm := TFileCheckForm.CreateCheck(AOwner);
  GForm.Start(APaths, AThreads);
  GForm.Show;
end;

function FileCheckWindow: TAuForm;
begin
  Result := GForm;
end;

function FileCheckTotal(AForm: TAuForm): Integer;
begin
  if AForm is TFileCheckForm then Result := TFileCheckForm(AForm).FTotal else Result := -1;
end;

function FileCheckRunning: Boolean;
begin
  Result := (GForm <> nil) and not GForm.FOnResults;
end;

procedure CloseFileCheckWindow;
begin
  FreeAndNil(GForm);
end;

function DemoFinding(const APath: string; AKind: TFileCheckKind; AFrames: Integer;
  AAt, AEnds, ALen: Double): TFileCheckFinding;
begin
  Result := Default(TFileCheckFinding);
  Result.Path := APath;
  Result.Res.Kind := AKind;
  Result.Res.DamagedFrames := AFrames;
  Result.Res.DamageAt := AAt;
  Result.Res.EndsAt := AEnds;
  Result.Res.Length := ALen;
end;

function CreateFileCheckDemo(AOwner: TComponent; AResults: Boolean): TAuForm;
var
  F: TFileCheckForm;
begin
  if AResults then
  begin
    Result := CreateFileCheckResults(AOwner, [
      DemoFinding('C:\Music\Copper Lanterns\2016 - Harbour Songs\03 - Salt in the Air.flac', fcDamaged, 2, 761, 0, 0),
      DemoFinding('C:\Music\The Example Quartet\First Light\04 - The Long Way Round.wav', fcCutShort, 0, -1, 192, 441),
      DemoFinding('C:\Music\The Example Quartet\Night Train\02 - Sleeper Car.flac', fcMd5Differs, 0, -1, 0, 0)],
      45814, 45817, False);
    Exit;
  end;
  F := TFileCheckForm.CreateCheck(AOwner);
  F.FFolder.Caption := '2016 - Harbour Songs';
  F.FFile.Caption := '04 - Low Tide.flac';
  F.FBarFile.Position := 0.62;
  F.FBarJob.Position := 1204 / 45817;
  F.FStats.Caption := '1,204 of 45,817 files  ·  2 need a look  ·  about 3 h 40 min left';
  Result := F;
end;

procedure FileCheckDemoResults(AForm: TAuForm);
begin
  if AForm is TFileCheckForm then TFileCheckForm(AForm).ShowResults;
end;

function CreateFileCheckResults(AOwner: TComponent; const AFindings: array of TFileCheckFinding;
  AFine, ATotal: Integer; AStopped: Boolean): TAuForm;
var
  F: TFileCheckForm;
  I: Integer;
begin
  F := TFileCheckForm.CreateCheck(AOwner);
  SetLength(F.FFound, Length(AFindings));
  for I := 0 to High(AFindings) do F.FFound[I] := AFindings[I];
  F.FFine := AFine;
  F.FTotal := ATotal;
  F.FStopped := AStopped;
  F.ShowResults;
  Result := F;
end;

function FileCheckRowCount(AForm: TAuForm): Integer;
begin
  if AForm is TFileCheckForm then Result := TFileCheckForm(AForm).FList.RowCount else Result := -1;
end;

function FileCheckCell(AForm: TAuForm; ARow, ACol: Integer): string;
begin
  Result := '';
  if AForm is TFileCheckForm then TFileCheckForm(AForm).ListCell(nil, ARow, ACol, Result);
end;

procedure FileCheckSort(AForm: TAuForm; ACol: Integer);
begin
  if AForm is TFileCheckForm then TFileCheckForm(AForm).HeaderClick(nil, ACol);
end;

function FileCheckListText(AForm: TAuForm): string;
begin
  if AForm is TFileCheckForm then Result := TFileCheckForm(AForm).ListText else Result := '';
end;

function FileCheckHeadText(AForm: TAuForm; out ASub: string): string;
begin
  Result := '';
  ASub := '';
  if not (AForm is TFileCheckForm) then Exit;
  Result := TFileCheckForm(AForm).FHead.Caption;
  ASub := TFileCheckForm(AForm).FSub.Caption;
end;

{ ---- TFileCheckForm ---- }

constructor TFileCheckForm.CreateCheck(AOwner: TComponent);
begin
  CreateAu(AOwner, 'Check files', SCAN_W, SCAN_H);
  HelpKeyword := 'Check files';
  { a fixed size: the check's page has nothing that a larger window would
    show more of, and the list's page is made large enough when it comes }
  RememberToolWindow(Self, twCheckFiles);
  FSortCol := -1;

  { while it checks: a long folder or file name takes a second line; one
    line sits right above its bar, so the bars never move }
  FFolder := AddLabel(Self, '', 24, 0, SCAN_W - 48, False);
  FFolder.Bold := True;
  FFolder.WordWrap := True;
  FFolder.VAlign := 2;
  FFile := AddLabel(Self, '', 24, 0, SCAN_W - 48);
  FFile.WordWrap := True;
  FFile.VAlign := 2;
  FBarFile := TAuProgress.Create(Self);
  FBarFile.Parent := Body;
  FStats := AddLabel(Self, '', 24, 0, SCAN_W - 48);
  FStats.FontSize := 12;
  FBarJob := TAuProgress.Create(Self);
  FBarJob.Parent := Body;
  FBtnStop := AddButton(Self, 'Stop', 0, 0, 110, bkNormal, @StopClick);
  FBtnStop.Icon := icStopSolid;
  FBtnStop.Hint := 'Stop the check. What was found so far is listed.';
  FBtnStop.ShowHint := True;

  { the results }
  FHead := AddHeading(Self, '', 24, 14, RES_W - 48);
  FSub := AddLabel(Self, '', 24, 0, RES_W - 48);
  FList := TAuListView.Create(Self);
  FList.Parent := Body;
  FList.AddColumn('Finding', Round(330 * TextGrowth));
  FList.AddColumn('File', 300, 0, True);
  FList.AddColumn('Folder', Round(300 / TextGrowth));
  FList.AutoFit := True;
  FList.MultiSelect := True;
  FList.RowMenu := False;
  FList.RowHeight := S(30);
  FList.BackRole := crCard;
  FList.EmptyText := 'No file needs a look.';
  FList.OnGetCell := @ListCell;
  FList.OnDrawCell := @ListDraw;
  FList.OnTypeText := @ListTypeText;
  FList.OnSelChange := @ListSel;
  FList.OnActivate := @ListActivate;
  FList.OnRowContext := @ListContext;
  FList.OnHeaderClick := @HeaderClick;
  FList.SortColumn := -1;
  FBtnFolder := AddButton(Self, 'Open folder', 0, 0, 150, bkNormal, @FolderClick);
  FBtnFolder.Icon := icFolder;
  FBtnFolder.Hint := 'Show the selected file in its folder in Explorer.';
  FBtnFolder.ShowHint := True;
  FBtnCopy := AddButton(Self, 'Copy list', 0, 0, 130, bkNormal, @CopyClick);
  FBtnCopy.Icon := icCopy;
  FBtnCopy.Hint := 'Copy the findings and their files as text.';
  FBtnCopy.ShowHint := True;
  FBtnClose := AddButton(Self, 'Close', 0, 0, 110, bkPrimary, @CloseClick);

  FList.TabOrder := 0;
  FBtnFolder.TabOrder := 1;
  FBtnCopy.TabOrder := 2;
  FBtnClose.TabOrder := 3;

  FTimer := TAuTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := POLL_MS;
  FTimer.OnTimer := @Tick;
  ShowPage(False);
end;

destructor TFileCheckForm.Destroy;
begin
  if FTimer <> nil then FTimer.Enabled := False;
  { the workers let go within one block of a file }
  FreeAndNil(FJob);
  FRowMenu.Free;
  if GForm = Self then GForm := nil;
  inherited Destroy;
end;

procedure TFileCheckForm.Start(APaths: TStrings; AThreads: Integer);
begin
  FreeAndNil(FJob);
  FJob := TFileCheckJob.Create(APaths, AThreads);
  FTotal := FJob.Total;
  FStarted := GetTickCount64;
  FJob.Start;
  ShowProgress;
  FTimer.Enabled := True;
end;

procedure TFileCheckForm.ShowPage(AResults: Boolean);
begin
  FOnResults := AResults;
  FFolder.Visible := not AResults;
  FFile.Visible := not AResults;
  FBarFile.Visible := not AResults;
  FStats.Visible := not AResults;
  FBarJob.Visible := not AResults;
  FBtnStop.Visible := not AResults;
  FHead.Visible := AResults;
  FSub.Visible := AResults;
  FList.Visible := AResults;
  FBtnFolder.Visible := AResults;
  FBtnCopy.Visible := AResults;
  FBtnClose.Visible := AResults;
  if AResults then DefaultButton := FBtnClose else DefaultButton := nil;
  Layout;
end;

procedure TFileCheckForm.Layout;
var
  W, H, BY: Integer;
begin
  if FBtnClose = nil then Exit;
  UseDpiOf(Self);
  W := ClientWidth;
  H := BodyHeight;
  BY := H - S(24) - S(34);
  if FOnResults then
  begin
    FHead.SetBounds(S(24), S(14), W - S(48), S(30));
    FSub.SetBounds(S(24), S(46), W - S(48), S(22));
    FList.SetBounds(S(24), S(78), W - S(48), BY - S(78) - S(16));
    FBtnFolder.SetBounds(S(24), BY, S(150), S(34));
    FBtnClose.SetBounds(W - S(24) - S(110), BY, S(110), S(34));
    FBtnCopy.SetBounds(FBtnClose.Left - S(10) - S(130), BY, S(130), S(34));
  end
  else
  begin
    FFolder.SetBounds(S(24), S(12), W - S(48), S(LABEL_2_LINES));
    FFile.SetBounds(S(24), S(56), W - S(48), S(LABEL_2_LINES));
    FBarFile.SetBounds(S(24), S(104), W - S(48), S(6));
    FStats.SetBounds(S(24), S(122), W - S(48), S(22));
    FBarJob.SetBounds(S(24), S(150), W - S(48), S(6));
    FBtnStop.SetBounds(W - S(24) - S(110), BY, S(110), S(34));
  end;
end;

{ the place to remember is that of the smaller page the window opens with (the
  list grows around its middle) }
function TFileCheckForm.PlaceToNote: TPoint;
begin
  Result := inherited PlaceToNote;
  if not FOnResults then Exit;
  Inc(Result.X, (Width - MulDiv(FScanW, PixelsPerInch, 96)) div 2);
  Inc(Result.Y, (Height - MulDiv(FScanH, PixelsPerInch, 96)) div 2);
end;

procedure TFileCheckForm.Resize;
begin
  inherited Resize;
  Layout;
end;

{ ---- while it checks ---- }

procedure TFileCheckForm.Tick(Sender: TObject);
begin
  if FJob = nil then
  begin
    FTimer.Enabled := False;
    Exit;
  end;
  UseDpiOf(Self);
  if FJob.Finished then
  begin
    FTimer.Enabled := False;
    TakeResults;
    ShowResults;
  end
  else
    ShowProgress;
end;

function DurationText(AMs: QWord): string;
var
  Min: QWord;
begin
  Min := (AMs + 59999) div 60000;
  if Min < 2 then Result := 'about a minute'
  else if Min < 60 then Result := Format('about %d min', [Min])
  else Result := Format('about %d h %d min', [Min div 60, Min mod 60]);
end;

function Thousands(N: Integer): string;
begin
  Result := FormatFloat('#,##0', N);
end;

procedure TFileCheckForm.ShowProgress;
var
  P: Single;
  Cur, Line: string;
  Done, Look: Integer;
  Spent: QWord;
begin
  if FJob = nil then Exit;
  Cur := FJob.CurrentFile(P);
  if Cur <> '' then
  begin
    FFolder.Caption := FolderName(Cur);
    FFile.Caption := ExtractFileName(Cur);
  end
  else if FJob.Stopped then
    FFile.Caption := 'Stopping...';
  FBarFile.Position := P;
  Done := FJob.Done;
  Look := FJob.FindingCount;
  if FTotal > 0 then FBarJob.Position := Done / FTotal;
  Line := Format('%s of %s files', [Thousands(Done), Thousands(FTotal)]);
  if Look = 1 then Line := Line + '  ·  1 needs a look'
  else if Look > 1 then Line := Line + Format('  ·  %s need a look', [Thousands(Look)]);
  Spent := GetTickCount64 - FStarted;
  if (Done >= ETA_AFTER_FILES) and (Spent >= ETA_AFTER_MS) and (Done < FTotal) then
    Line := Line + '  ·  ' + DurationText(Round(Spent / Done * (FTotal - Done))) + ' left';
  FStats.Caption := Line;
end;

procedure TFileCheckForm.StopClick(Sender: TObject);
begin
  if FJob = nil then Exit;
  FStopped := True;
  FJob.Stop;
  FBtnStop.Enabled := False;
  FFile.Caption := 'Stopping...';
end;

{ the job's findings into the window; the job is let go }
procedure TFileCheckForm.TakeResults;
var
  I: Integer;
begin
  if FJob = nil then Exit;
  FStopped := FStopped or FJob.Stopped;
  FTotal := FJob.Total;
  FFine := FJob.Fine;
  SetLength(FFound, FJob.FindingCount);
  for I := 0 to High(FFound) do FFound[I] := FJob.Finding(I);
  { a stopped check leaves files unchecked: not findings }
  FreeAndNil(FJob);
end;

{ ---- the results ---- }

procedure TFileCheckForm.UpdateHead;
var
  Look, Done: Integer;
begin
  Look := Length(FFound);
  Done := FFine + Look;
  if Look = 0 then FHead.Caption := 'No file needs a look'
  else if Look = 1 then FHead.Caption := '1 file needs a look'
  else FHead.Caption := Format('%s files need a look', [Thousands(Look)]);
  if FFine = 1 then FSub.Caption := '1 file is fine.'
  else FSub.Caption := Format('%s files are fine.', [Thousands(FFine)]);
  if FStopped and (Done < FTotal) then
    FSub.Caption := FSub.Caption + Format(' Stopped after %s of %s files.', [Thousands(Done), Thousands(FTotal)]);
  FSub.Caption := FSub.Caption + ' No file was changed.';
end;

procedure TFileCheckForm.ShowResults;
var
  I, W, H: Integer;
  WA: TRect;
  AreaScale: Single;
begin
  UseDpiOf(Self);
  SetLength(FShown, Length(FFound));
  for I := 0 to High(FFound) do FShown[I] := I;
  SortShown;
  UpdateHead;
  FList.RowCount := Length(FShown);
  if Length(FShown) > 0 then FList.SelectOnly(0);
  { a bigger window for the list (within the work area; at 1080p and 150 %
    it fits as it is) }
  BeginPut;
  FScanW := MulDiv(Width, 96, PixelsPerInch);
  FScanH := MulDiv(Height, 96, PixelsPerInch);
  W := S(RES_W);
  H := S(RES_H) + TitleBar.Height;
  if HandleAllocated then
  begin
    WA := WorkAreaOf(Screen.MonitorFromWindow(Handle));
    W := Math.Min(W, WA.Right - WA.Left - S(40));
    H := Math.Min(H, WA.Bottom - WA.Top - S(40));
    SetBounds(Left + (Width - W) div 2, Top + (Height - H) div 2, W, H);
    if Top < WA.Top then Top := WA.Top;
    if Left < WA.Left then Left := WA.Left;
  end
  else
  begin
    OpeningWorkArea(WA.Right, WA.Bottom, AreaScale);
    SetBounds(Left, Top, Math.Min(W, WA.Right - S(40)), Math.Min(H, WA.Bottom - S(40)));
  end;
  ShowPage(True);
  EndPut;
  FList.FitColumns;
  ListSel(nil);
  if Visible then
  begin
    if WindowState = wsMinimized then WindowState := wsNormal;
    BringToFront;
    if FList.CanFocus then FList.SetFocus;
  end;
end;

function TFileCheckForm.ShownFinding(ARow: Integer): Integer;
begin
  if (ARow >= 0) and (ARow < Length(FShown)) then Result := FShown[ARow] else Result := -1;
end;

function TFileCheckForm.CellText(AFinding, ACol: Integer): string;
begin
  Result := '';
  if (AFinding < 0) or (AFinding > High(FFound)) then Exit;
  case ACol of
    0: Result := FileCheckText(FFound[AFinding].Res);
    1: Result := ExtractFileName(FFound[AFinding].Path);
    2: Result := ExcludeTrailingPathDelimiter(ExtractFileDir(FFound[AFinding].Path));
  end;
end;

procedure TFileCheckForm.ListCell(Sender: TObject; Row, Col: Integer; var AText: string);
begin
  AText := CellText(ShownFinding(Row), Col);
end;

function TFileCheckForm.ListTypeText(Sender: TObject; Row: Integer): string;
begin
  Result := CellText(ShownFinding(Row), 1);
end;

{ the finding with its mark: a triangle for damage, a cross for a file that
  could not be read - a shape as well as a colour }
procedure TFileCheckForm.ListDraw(Sender: TObject; G: TGfx; Row, Col: Integer; X, Y, W, H: Single;
  var Handled: Boolean);
var
  F: Integer;
  Ic: TAuIcon;
  C: TARGB;
begin
  F := ShownFinding(Row);
  if F < 0 then Exit;
  Handled := True;
  if Col = 0 then
  begin
    if FindingIsBad(FFound[F].Res.Kind) then
    begin
      Ic := icClose;
      C := clBad;
    end
    else
    begin
      Ic := icWarning;
      C := clWarn;
    end;
    DrawIcon(G, Ic, X + S(14), Y + H / 2, S(16), C);
    G.Text(CellText(F, 0), X + S(30), Y, W - S(34), H, UIFont(13), clText, 0, 1);
  end
  else
    G.Text(CellText(F, Col), X + S(8), Y, W - S(12), H, UIFont(13), IfC(Col = 1, clText, clTextDim), 0, 1);
end;

procedure TFileCheckForm.ListSel(Sender: TObject);
begin
  FBtnFolder.Enabled := FList.SelCount > 0;
  FBtnCopy.Enabled := Length(FFound) > 0;
end;

procedure TFileCheckForm.ListActivate(Sender: TObject; Index: Integer);
begin
  if Index >= 0 then FolderClick(nil);
end;

{ A click on a column heading sorts by it, a second one backwards: by what
  was found (the kind, then the place), by file name, or by folder - the
  files of one album stand together. }
procedure TFileCheckForm.HeaderClick(Sender: TObject; Col: Integer);
begin
  if (Col < 0) or (Col > 2) then Exit;
  if Col = FSortCol then FSortDesc := not FSortDesc
  else
  begin
    FSortCol := Col;
    FSortDesc := False;
  end;
  FList.SortColumn := FSortCol;
  FList.SortDescending := FSortDesc;
  SortShown;
  FList.Changed;
end;

function TFileCheckForm.ShownBefore(A, B: Integer): Boolean;
var
  R: Integer;
begin
  R := 0;
  case FSortCol of
    0: begin
         R := Ord(FFound[A].Res.Kind) - Ord(FFound[B].Res.Kind);
         if R = 0 then R := AnsiCompareText(FFound[A].Path, FFound[B].Path);
       end;
    1: R := AnsiCompareText(ExtractFileName(FFound[A].Path), ExtractFileName(FFound[B].Path));
    2: R := AnsiCompareText(FFound[A].Path, FFound[B].Path);
  end;
  if R = 0 then R := A - B;
  if FSortDesc then R := -R;
  Result := R < 0;
end;

procedure TFileCheckForm.SortShown;

  procedure Sort(L, R: Integer);
  var
    I, J, P, Tmp: Integer;
  begin
    while L < R do
    begin
      I := L;
      J := R;
      P := FShown[(L + R) shr 1];
      repeat
        while ShownBefore(FShown[I], P) do Inc(I);
        while ShownBefore(P, FShown[J]) do Dec(J);
        if I <= J then
        begin
          Tmp := FShown[I];
          FShown[I] := FShown[J];
          FShown[J] := Tmp;
          Inc(I);
          Dec(J);
        end;
      until I > J;
      if J - L < R - I then
      begin
        Sort(L, J);
        L := I;
      end
      else
      begin
        Sort(I, R);
        R := J;
      end;
    end;
  end;

var
  I: Integer;
begin
  if FSortCol < 0 then
  begin
    for I := 0 to High(FShown) do FShown[I] := I;
    Exit;
  end;
  if Length(FShown) > 1 then Sort(0, High(FShown));
end;

procedure TFileCheckForm.SortItemClick(Sender: TObject);
begin
  if Sender is TAuMenuItem then HeaderClick(nil, TAuMenuItem(Sender).Tag);
end;

procedure TFileCheckForm.ListContext(Sender: TObject; Row: Integer; ScreenPt: TPoint);
const
  SORT_NAMES: array[0..2] of string = ('Finding', 'File', 'Folder');
var
  Sub: TAuMenu;
  It: TAuMenuItem;
  I: Integer;
begin
  if Length(FFound) = 0 then Exit;
  FRowMenu.Free;
  FRowMenu := TAuMenu.Create;
  It := FRowMenu.Add('Open folder...', @FolderClick, icFolder);
  It.Enabled := FList.SelCount > 0;
  FRowMenu.Add('Copy list', @CopyClick, icCopy);
  { what a click on a column heading does, for the keyboard }
  Sub := FRowMenu.AddSub('Sort by', icSortAsc);
  for I := 0 to High(SORT_NAMES) do
  begin
    It := Sub.Add(SORT_NAMES[I], @SortItemClick, icNone, '', I);
    It.Radio := True;
    It.Checked := I = FSortCol;
  end;
  FRowMenu.Popup(ScreenPt.X, ScreenPt.Y);
end;

{ Explorer with the first selected file selected in its folder }
procedure TFileCheckForm.FolderClick(Sender: TObject);
var
  Rows: TIntegerArray;
  F: Integer;
begin
  Rows := FList.SelectedRows;
  if Length(Rows) = 0 then Exit;
  F := ShownFinding(Rows[0]);
  if F < 0 then Exit;
  OpenFolderWithWindow(Self, FFound[F].Path);
end;

{ one line a finding: what was found, a tab, the file - in the list's order }
function TFileCheckForm.ListText: string;
var
  I, F: Integer;
begin
  Result := '';
  for I := 0 to High(FShown) do
  begin
    F := FShown[I];
    Result := Result + FileCheckText(FFound[F].Res) + #9 + FFound[F].Path + LineEnding;
  end;
end;

procedure TFileCheckForm.CopyClick(Sender: TObject);
begin
  if Length(FFound) > 0 then Clipboard.AsText := ListText;
end;

procedure TFileCheckForm.CloseClick(Sender: TObject);
begin
  Close;
end;

{ closed while it checks: the check stops (the workers let go within a
  block); the window and what it found go }
procedure TFileCheckForm.DoClose(var CloseAction: TCloseAction);
begin
  inherited DoClose(CloseAction);
  FTimer.Enabled := False;
  if FJob <> nil then FJob.Stop;
  if GForm = Self then GForm := nil;
  CloseAction := caFree;
end;

end.
