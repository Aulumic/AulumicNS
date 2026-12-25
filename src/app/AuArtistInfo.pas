unit AuArtistInfo;

{ ==============================================================================
  AulumicNS - AuArtistInfo
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Artist Info (a click on an artist in the banner): the biography and picture from Last.fm / Wikipedia /
  Wikimedia Commons (uLastFmScraper, one worker thread; a line under a downloaded picture names its author
  and licence and opens its page; the biography is Last.fm's
  with the user's own API key from Preferences, else Wikipedia's introduction;
  a line under it names the source and opens its page), saved in Data\MusicInfo,
  and how much of the artist the library holds. The biography can be edited
  (F2) and the picture replaced (Ctrl+O, a dropped file, Ctrl+V), copied
  (Ctrl+Shift+C) or removed (Del) - also from its right-click menu; the
  user's own biography and picture are kept by Refresh (F5).
  The picture has a pane at the left of the text, as wide as it is dragged; in a
  narrow window it is above the text. Without a biography a line of links opens
  the search of some sites for the artist in the browser.
  One window; it follows the next artist when it is opened again.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Math, Controls, Forms, ExtCtrls, Dialogs, LCLType,
  LCLIntf, Clipbrd, Graphics,
  AuGfx, AuTheme, AuIcons, AuControls, AuMenus, AuForms, uLibraryManager;

{ AMbId: the artist's MusicBrainz id when the tags of a file name it }
procedure ShowArtistInfo(AOwner: TComponent; ALibrary: TLibraryManager; const AArtist: string;
  const AMbId: string = '');
procedure CloseArtistInfo;
{ the setting Rounded panes changed: an open window follows it }
procedure ArtistInfoCardsChanged;
{ the window with a given text and no lookup (screenshot mode); without a
  text it looks as when nothing was found. APicture belongs to the window }
function CreateArtistInfoDemo(AOwner: TComponent; const AArtist, ABio, AStats: string;
  AEditing: Boolean; APicture: TGfxBitmap = nil): TAuForm;
{ the window for an artist, not shown; its lookup begins when it handles
  messages }
function CreateArtistInfoFor(AOwner: TComponent; const AArtist: string): TAuForm;
{ the address of the search for an artist on site AIndex of the line under
  'no biography' (0 .. ARTIST_SEARCH_COUNT - 1) }
function ArtistSearchUrl(AIndex: Integer; const AArtist: string): string;
{ the line under a downloaded picture, '' without anything to say }
function PictureCreditLine(const AAuthor, ALicence: string): string;
{ the line under a biography from Wikipedia: it names the language of an
  article that is not English }
function BioSourceLine(const AArticleUrl: string): string;

const
  ARTIST_SEARCH_COUNT = 5;

implementation

uses
  uLastFmScraper, uArtistFinder, uLibraryTypes, uAppConsts, uAppStrings, uOSUtils, AuLog, uSettingsManager;

var
  { the rejected Last.fm key is logged once per session }
  LastFmKeyRejectedLogged: Boolean = False;
  { and so is Last.fm's request for a Pro subscription }
  LastFmNeedsProLogged: Boolean = False;

const
  MAX_ARTIST_IMAGE_PX = 800;
  BTN = 38;
  { unscaled: the picture's pane beside the text, the least room of the text
    there, the width of the window from which they are side by side, the tallest
    picture above the text, and the room between a pane's edge and what is in it }
  PIC_DEFAULT_W = 300;
  PIC_MIN_W = 140;
  TEXT_MIN_W = 280;
  SIDE_BY_SIDE_W = 700;
  PIC_ABOVE_H = 300;
  PANE_PAD = 12;
  PANES_TOP = 78;

type
  TArtistSearchSite = record
    Name, Url, Tail: string;
  end;

const
  ARTIST_SEARCH: array[0..ARTIST_SEARCH_COUNT - 1] of TArtistSearchSite = (
    (Name: 'the web'; Url: 'https://www.google.com/search?q='; Tail: '%20biography'),
    (Name: 'Wikipedia'; Url: 'https://en.wikipedia.org/w/index.php?fulltext=1&search='; Tail: ''),
    (Name: 'Discogs'; Url: 'https://www.discogs.com/search/?type=artist&q='; Tail: ''),
    (Name: 'Bandcamp'; Url: 'https://bandcamp.com/search?item_type=b&q='; Tail: ''),
    (Name: 'AllMusic'; Url: 'https://www.allmusic.com/search/artists/'; Tail: ''));

type
  { TArtistPicture: the picture, fitted and centred; in edit mode an empty
    box to click when there is none }

  TArtistPicture = class(TAuControl)
  public
    Bitmap: TGfxBitmap;
    Editing: Boolean;
    OnRightClick: TNotifyEvent;   // the picture's menu
  protected
    procedure DoPaint(G: TGfx); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  end;

  { TArtistInfoForm }

  TArtistInfoForm = class(TAuForm)
  private
    FLibrary: TLibraryManager;
    FScraper: TLastFmWorker;
    FLoadTimer: TTimer;
    FArtistLbl, FStatsLbl, FEditHint, FSourceLbl, FPicSourceLbl: TAuLabel;
    FPicSourceUrl: string;
    FSourceUrl: string;          // the page the biography comes from ('' = none)
    FBtnWeb, FBtnPic, FBtnClear, FBtnEdit, FBtnRefresh: TAuIconButton;
    FPicView: TArtistPicture;
    FPicCard, FTextCard: TAuPanel;   // the two panes
    FSplit: TAuSplitter;             // between them, side by side
    FPlacing: Boolean;               // PlacePanes is at work
    FSearchLbl: TAuLabel;
    FSearch: array[0..ARTIST_SEARCH_COUNT - 1] of TAuLabel;
    FSearchDot: array[1..ARTIST_SEARCH_COUNT - 1] of TAuLabel;
    FBioMemo: TAuMemo;
    FCurrentArtist: string;
    FCurrentMbId: string;     { its MusicBrainz id by the tags, '' = none }
    FQueuedArtist: string;
    FQueuedForce: Boolean;
    FFetching: Boolean;          // between LoadArtist and the scraper's answer
    FAskedAt: QWord;             // when the scraper was asked (0: not yet)
    FAskedStored: Boolean;       // ... and whether a text was on disk then
    FIsEditing: Boolean;
    FBioModified: Boolean;
    FBioIsPlaceholder: Boolean;  // the memo shows one of our messages
    FBioText: string;            // the biography shown ('' with a message)
    FModalPromptActive: Boolean;
    FDemo: Boolean;
    FPicMenu: TAuMenu;           // the picture's menu (kept until its item ran)
    procedure LayoutControls;
    procedure PlacePanes(APicW: Integer);
    function PictureHeight(AWidth, ARoom: Integer): Integer;
    procedure LayoutPicCard;
    procedure LayoutTextCard;
    function PlaceSearch(X, Y, W: Integer; APlace: Boolean): Integer;
    function NothingFound: Boolean;
    procedure PicCardResize(Sender: TObject);
    procedure SplitMoved(Sender: TObject);
    procedure SearchClick(Sender: TObject);
    procedure ApplyCards;
    procedure PicMenu(Sender: TObject);
    function CopyPicture: Boolean;
    procedure MnCopyPicture(Sender: TObject);
    procedure MnPastePicture(Sender: TObject);
    procedure SetPicture(B: TGfxBitmap);
    function HasPicture: Boolean;
    function BioFilePath: string;
    function ImageFilePath: string;
    procedure SetBioText(const AText: string; AIsPlaceholder: Boolean);
    function IsPlaceholderBioText(const AText: string): Boolean;
    procedure CancelLookup;
    procedure StopTimer;
    procedure UpdateButtons;
    procedure SetEditMode(AEnable: Boolean);
    procedure SaveBioIfNeeded;
    function SaveImageBytes(const ABytes: TBytes): Boolean;
    function LoadImageFile(const AFileName: string): Boolean;
    function PasteImage: Boolean;
    procedure LoadTimer(Sender: TObject);
    procedure BioReceived(const AArtistName, ABioText, AImagePath: string);
    procedure BioChange(Sender: TObject);
    procedure WebClick(Sender: TObject);
    procedure SourceClick(Sender: TObject);
    procedure PicSourceClick(Sender: TObject);
    procedure UpdateSource;
    procedure UpdatePicSource;
    procedure PicClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure PicViewClick(Sender: TObject);
    procedure FormDrop(Sender: TObject; const FileNames: array of string);
    function AddBtn(AIcon: TAuIcon; const AHint: string; AClick: TNotifyEvent): TAuIconButton;
    procedure StepTextSize(Sender: TObject; ADelta: Integer);
    procedure MenuSizeStep(Sender: TObject; ADelta: Integer);
    procedure FillSizeItem(AItem: TAuMenuItem);
    procedure BioMenu(Sender, AMenu: TObject);
  protected
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DoClose(var CloseAction: TCloseAction); override;
  public
    constructor CreateInfo(AOwner: TComponent; ALibrary: TLibraryManager);
    destructor Destroy; override;
    procedure LoadArtist(const AArtist: string; ForceRefresh: Boolean = False; const AMbId: string = '');
    procedure ShowDemo(const AArtist, ABio, AStats: string; AEditing: Boolean; APicture: TGfxBitmap);
  end;

var
  GArtistInfo: TArtistInfoForm = nil;

procedure ShowArtistInfo(AOwner: TComponent; ALibrary: TLibraryManager; const AArtist, AMbId: string);
begin
  if GArtistInfo = nil then GArtistInfo := TArtistInfoForm.CreateInfo(AOwner, ALibrary);
  GArtistInfo.Show;
  if GArtistInfo.WindowState = wsMinimized then GArtistInfo.WindowState := wsNormal;
  GArtistInfo.BringToFront;
  GArtistInfo.LoadArtist(AArtist, False, AMbId);
end;

procedure CloseArtistInfo;
begin
  FreeAndNil(GArtistInfo);
end;

procedure ArtistInfoCardsChanged;
begin
  if GArtistInfo = nil then Exit;
  UseDpiOf(GArtistInfo);
  GArtistInfo.ApplyCards;
end;

function CreateArtistInfoFor(AOwner: TComponent; const AArtist: string): TAuForm;
var
  F: TArtistInfoForm;
begin
  F := TArtistInfoForm.CreateInfo(AOwner, nil);
  F.LoadArtist(AArtist);
  Result := F;
end;

function ArtistSearchUrl(AIndex: Integer; const AArtist: string): string;
begin
  Result := '';
  if (AIndex < 0) or (AIndex > High(ARTIST_SEARCH)) or (Trim(AArtist) = '') then Exit;
  Result := ARTIST_SEARCH[AIndex].Url + SimpleURLEncode(Trim(ExtractFirstArtist(AArtist))) + ARTIST_SEARCH[AIndex].Tail;
end;

function CreateArtistInfoDemo(AOwner: TComponent; const AArtist, ABio, AStats: string;
  AEditing: Boolean; APicture: TGfxBitmap): TAuForm;
var
  F: TArtistInfoForm;
begin
  F := TArtistInfoForm.CreateInfo(AOwner, nil);
  F.ShowDemo(AArtist, ABio, AStats, AEditing, APicture);
  Result := F;
end;

{ an empty marker file: the biography / picture is the user's own }
procedure WriteUserMarker(const APath: string);
var
  FS: TFileStream;
begin
  try
    FS := TFileStream.Create(APath, fmCreate);
    FS.Free;
  except
    { a missing marker only means Refresh may replace the item }
  end;
end;

{ ---- TArtistPicture ---- }

procedure TArtistPicture.DoPaint(G: TGfx);
var
  BW, BH: Integer;
  K, W, H: Single;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  if (Bitmap = nil) or not BitmapSize(Bitmap, BW, BH) or (BW <= 0) or (BH <= 0) then
  begin
    if Editing then
    begin
      G.FillRound(0, 0, Width, Height, S(10), Blend(EffBack, clText, 0.04));
      G.StrokeRound(0, 0, Width, Height, S(10), 1, clBorder);
      H := TextHeightWrapped(LBL_ARTIST_PIC_EMPTY, UIFont(12), Width - S(24));
      W := (Height - S(36) - S(10) - H) / 2;
      if W < S(6) then
        G.Text(LBL_ARTIST_PIC_EMPTY, S(12), 0, Width - S(24), Height, UIFont(12), clTextDim, 1, 1, tfWrap)
      else
      begin
        DrawIcon(G, icImage, Width / 2, W + S(18), S(36), clTextFaint);
        G.Text(LBL_ARTIST_PIC_EMPTY, S(12), W + S(46), Width - S(24), H + S(2), UIFont(12), clTextDim, 1, 0, tfWrap);
      end;
    end;
    Exit;
  end;
  K := Math.Min(Width / BW, Height / BH);
  W := BW * K;
  H := BH * K;
  G.DrawBitmapCover(Bitmap, (Width - W) / 2, (Height - H) / 2, W, H, S(6));
end;

procedure TArtistPicture.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if (Button = mbRight) and Assigned(OnRightClick) then OnRightClick(Self);
end;

{ ---- TArtistInfoForm ---- }

function TArtistInfoForm.AddBtn(AIcon: TAuIcon; const AHint: string; AClick: TNotifyEvent): TAuIconButton;
begin
  Result := TAuIconButton.Create(Self);
  Result.Parent := Body;
  Result.Icon := AIcon;
  Result.Hint := AHint;
  Result.ShowHint := True;
  Result.OnClick := AClick;
end;

constructor TArtistInfoForm.CreateInfo(AOwner: TComponent; ALibrary: TLibraryManager);
var
  W, H, I: Integer;
begin
  { 900 x 780 at first, then the size it had }
  ToolWindowSize(900, 780, W, H);
  CreateAu(AOwner, 'Artist Info', W, H);
  DropIn := VIEWER_DROP_PX;                // comes down from above as it opens
  HelpKeyword := 'Artist Info';
  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  Constraints.MinWidth := S(400);
  Constraints.MinHeight := S(420);
  RememberToolWindow(Self, twArtistInfo);
  FLibrary := ALibrary;
  FArtistLbl := AddLabel(Self, '', 20, 14, 400, False);
  FArtistLbl.FontSize := 18;
  FArtistLbl.Bold := True;
  FBtnWeb := AddBtn(icGlobe, HINT_ARTIST_WEB, @WebClick);
  FBtnPic := AddBtn(icImage, HINT_ARTIST_IMAGE, @PicClick);
  FBtnClear := AddBtn(icTrash, HINT_ARTIST_CLEAR_IMAGE, @ClearClick);
  FBtnEdit := AddBtn(icEdit, HINT_ARTIST_EDIT_START, @EditClick);
  FBtnRefresh := AddBtn(icRefresh, HINT_ARTIST_REFRESH, @RefreshClick);
  FStatsLbl := AddLabel(Self, '', 20, 0, 400);
  FStatsLbl.FontSize := 12;
  FPicCard := TAuPanel.Create(Self);
  FPicCard.Parent := Body;
  FPicCard.Visible := False;
  FSplit := TAuSplitter.Create(Self);
  FSplit.Parent := Body;
  FSplit.Target := FPicCard;
  FSplit.OnMoved := @SplitMoved;
  FSplit.Visible := False;
  FTextCard := TAuPanel.Create(Self);
  FTextCard.Parent := Body;
  FPicView := TArtistPicture.Create(Self);
  FPicView.Parent := FPicCard;
  FPicView.FocusOnClick := False;
  FPicView.OnClick := @PicViewClick;
  FPicView.OnRightClick := @PicMenu;
  FBioMemo := TAuMemo.Create(Self);
  FBioMemo.Parent := FTextCard;
  FBioMemo.ReadOnly := True;
  FBioMemo.Plain := True;
  FBioMemo.TextSize := AppSettings.Data.ArtistTextSize;
  FBioMemo.OnZoom := @StepTextSize;
  FBioMemo.OnMenu := @BioMenu;
  FBioMemo.OnChange := @BioChange;
  FEditHint := AddLabel(FTextCard, HINT_ARTIST_MEMO_EDIT, 20, 0, 400);
  FEditHint.FontSize := 12;
  FEditHint.Visible := False;
  FSourceLbl := AddLabel(FTextCard, '', 20, 0, 400, True);
  FSourceLbl.FontSize := 12;
  FSourceLbl.Hint := HINT_BIO_SOURCE;
  FSourceLbl.OnClick := @SourceClick;
  FSourceLbl.Visible := False;
  FPicSourceLbl := AddLabel(FPicCard, '', 20, 0, 400, True);
  FPicSourceLbl.FontSize := 12;
  FPicSourceLbl.Hint := HINT_PIC_SOURCE;
  FPicSourceLbl.OnClick := @PicSourceClick;
  FPicSourceLbl.Visible := False;
  FSearchLbl := AddLabel(FTextCard, LBL_ARTIST_SEARCH, 0, 0, 100);
  FSearchLbl.FontSize := 12;
  FSearchLbl.Visible := False;
  for I := 0 to High(FSearch) do
  begin
    if I > 0 then
    begin
      FSearchDot[I] := AddLabel(FTextCard, #$C2#$B7, 0, 0, 10);
      FSearchDot[I].FontSize := 12;
      FSearchDot[I].Visible := False;
    end;
    FSearch[I] := AddLabel(FTextCard, ARTIST_SEARCH[I].Name, 0, 0, 100);
    FSearch[I].FontSize := 12;
    FSearch[I].TextRole := crAccent;
    FSearch[I].Tag := I;
    FSearch[I].Hint := SafeFormat(FMT_HINT_ARTIST_SEARCH, [ARTIST_SEARCH[I].Name]);
    FSearch[I].ShowHint := True;
    FSearch[I].OnClick := @SearchClick;
    FSearch[I].Link := True;
    FSearch[I].Visible := False;
  end;
  FPicCard.OnResize := @PicCardResize;
  FLoadTimer := TAuTimer.Create(Self);
  FLoadTimer.Enabled := False;
  FLoadTimer.Interval := PANEL_LOAD_DELAY_MS;
  FLoadTimer.OnTimer := @LoadTimer;
  AllowDropFiles := True;
  OnDropFiles := @FormDrop;
  { the biography has the focus: the arrows and page keys scroll it }
  ActiveControl := FBioMemo;
  UpdateButtons;
  ApplyCards;
  LayoutControls;
end;

destructor TArtistInfoForm.Destroy;
begin
  SaveBioIfNeeded;
  StopTimer;
  { aborts a running request and waits for the worker: it never calls back
    into a window that is gone }
  FreeAndNil(FScraper);
  FreeAndNil(FPicMenu);
  SetPicture(nil);
  if GArtistInfo = Self then GArtistInfo := nil;
  inherited Destroy;
end;

procedure TArtistInfoForm.DoClose(var CloseAction: TCloseAction);
begin
  SaveBioIfNeeded;
  inherited DoClose(CloseAction);
  CloseAction := caFree;
end;

function TArtistInfoForm.HasPicture: Boolean;
begin
  Result := (FPicView <> nil) and (FPicView.Bitmap <> nil);
end;

procedure TArtistInfoForm.SetPicture(B: TGfxBitmap);
begin
  if FPicView = nil then
  begin
    if B <> nil then DisposeBitmap(B);
    Exit;
  end;
  if FPicView.Bitmap <> nil then DisposeBitmap(FPicView.Bitmap);
  FPicView.Bitmap := B;
  FPicView.Invalidate;
  UpdatePicSource;
end;

{ a line of text that takes more lines where it does not fit into one }
function LineHeight(L: TAuLabel; W: Integer): Integer;
begin
  L.WordWrap := Ceil(TextWidth(L.Caption, L.Font)) + S(4) > W;
  if L.WordWrap then Result := Math.Max(S(20), Ceil(TextHeightWrapped(L.Caption, L.Font, W)) + S(2))
  else Result := S(20);
end;

{ as wide as its text: only the text is the link }
procedure PlaceLine(L: TAuLabel; X, Y, W, H: Integer);
begin
  if not L.WordWrap then W := Math.Min(W, Ceil(TextWidth(L.Caption, L.Font)) + S(4));
  L.SetBounds(X, Y, W, H);
end;

procedure TArtistInfoForm.LayoutControls;
var
  X: Integer;
begin
  if FSearch[High(FSearch)] = nil then Exit;
  X := ClientWidth - S(20) - S(BTN);
  FBtnRefresh.SetBounds(X, S(12), S(BTN), S(BTN)); Dec(X, S(BTN));
  FBtnEdit.SetBounds(X, S(12), S(BTN), S(BTN)); Dec(X, S(BTN));
  FBtnClear.SetBounds(X, S(12), S(BTN), S(BTN)); Dec(X, S(BTN));
  FBtnPic.SetBounds(X, S(12), S(BTN), S(BTN)); Dec(X, S(BTN));
  FBtnWeb.SetBounds(X, S(12), S(BTN), S(BTN));
  FArtistLbl.SetBounds(S(20), S(12), Math.Max(S(40), X - S(28)), S(BTN));
  FStatsLbl.SetBounds(S(20), S(50), ClientWidth - S(40), S(20));
  FPicView.Editing := FIsEditing;
  if FIsEditing then FPicView.Cursor := crHandPoint else FPicView.Cursor := crDefault;
  if FSplit.Dragging then PlacePanes(FPicCard.Width)
  else if AppSettings.Data.ArtistPicW > 0 then PlacePanes(S(AppSettings.Data.ArtistPicW))
  else PlacePanes(S(PIC_DEFAULT_W));
end;

{ The two panes. Side by side the picture's has the width APicW, as far as the
  window allows; in a narrow window it is above the text, as high as its
  picture needs. Without a picture (and while none is chosen) the text has the
  whole window. }
procedure TArtistInfoForm.PlacePanes(APicW: Integer);
var
  Gap, Y, W, H, PH: Integer;
  Pic, Wide: Boolean;
begin
  if FPlacing then Exit;
  FPlacing := True;
  try
    Gap := S(CARD_GAP);
    Y := S(PANES_TOP);
    W := ClientWidth - 2 * Gap;
    H := Math.Max(S(80), BodyHeight - Y - Gap);
    Pic := HasPicture or FIsEditing;
    Wide := ClientWidth >= S(SIDE_BY_SIDE_W);
    if not Pic then FTextCard.SetBounds(Gap, Y, W, H)
    else if Wide then
    begin
      FSplit.MinSize := S(PIC_MIN_W);
      FSplit.MaxSize := W - Gap - S(TEXT_MIN_W);
      APicW := EnsureRange(APicW, FSplit.MinSize, FSplit.MaxSize);
      FPicCard.SetBounds(Gap, Y, APicW, H);
      FSplit.SetBounds(Gap + APicW, Y, Gap, H);
      FTextCard.SetBounds(2 * Gap + APicW, Y, W - APicW - Gap, H);
    end
    else
    begin
      PH := 2 * S(PANE_PAD);
      if FPicSourceLbl.Visible then Inc(PH, LineHeight(FPicSourceLbl, W - 2 * S(PANE_PAD)) + S(6));
      Inc(PH, PictureHeight(W - 2 * S(PANE_PAD), Math.Max(S(40), Math.Min(S(PIC_ABOVE_H), H - Gap - S(130) - PH))));
      FPicCard.SetBounds(Gap, Y, W, PH);
      FTextCard.SetBounds(Gap, Y + PH + Gap, W, Math.Max(S(60), H - PH - Gap));
    end;
    FPicCard.Visible := Pic;
    FSplit.Visible := Pic and Wide;
    if Pic then LayoutPicCard;
    LayoutTextCard;
  finally
    FPlacing := False;
  end;
end;

{ the height the picture takes at this width, at most ARoom }
function TArtistInfoForm.PictureHeight(AWidth, ARoom: Integer): Integer;
var
  BW, BH: Integer;
begin
  if HasPicture and BitmapSize(FPicView.Bitmap, BW, BH) and (BW > 0) and (BH > 0) then
    Result := Round(Math.Min(ARoom, AWidth * Double(BH) / BW))
  else
    Result := Math.Min(ARoom, Math.Min(S(180), AWidth));
  Result := Math.Max(S(20), Result);
end;

procedure TArtistInfoForm.LayoutPicCard;
var
  P, W, H, L: Integer;
begin
  P := S(PANE_PAD);
  W := Math.Max(S(20), FPicCard.Width - 2 * P);
  L := 0;
  if FPicSourceLbl.Visible then L := LineHeight(FPicSourceLbl, W);
  H := FPicCard.Height - 2 * P;
  if L > 0 then Dec(H, L + S(6));
  H := PictureHeight(W, Math.Max(S(20), H));
  FPicView.SetBounds(P, P, W, H);
  if L > 0 then PlaceLine(FPicSourceLbl, P, P + H + S(6), W, L);
end;

procedure TArtistInfoForm.LayoutTextCard;
var
  P, W, H, L, I, TH: Integer;
  Search: Boolean;
begin
  P := S(PANE_PAD);
  W := Math.Max(S(40), FTextCard.Width - 2 * P);
  H := FTextCard.Height;
  Search := NothingFound;
  FEditHint.Visible := FIsEditing;
  FSearchLbl.Visible := Search;
  for I := 0 to High(FSearch) do FSearch[I].Visible := Search;
  if not Search then
    for I := 1 to High(FSearchDot) do FSearchDot[I].Visible := False;
  L := 0;
  if FIsEditing then L := LineHeight(FEditHint, W)
  else if Search then L := PlaceSearch(P, 0, W, False)
  else if FSourceLbl.Visible then L := LineHeight(FSourceLbl, W);
  if Search then
  begin
    { the links come right after the message }
    TH := Ceil(TextHeightWrapped(FBioMemo.Text, UIFont(FBioMemo.TextSize), W - S(20))) + S(14);
    TH := Math.Max(S(30), Math.Min(TH, H - 2 * P - L - S(8)));
    FBioMemo.SetBounds(P, P, W, TH);
    PlaceSearch(P, P + TH + S(8), W, True);
    Exit;
  end;
  if FIsEditing then PlaceLine(FEditHint, P, H - P - L, W, L)
  else if L > 0 then PlaceLine(FSourceLbl, P, H - P - L, W, L);
  if L > 0 then Inc(L, S(8));
  FBioMemo.SetBounds(P, P, W, Math.Max(S(30), H - 2 * P - L));
end;

{ whether the line of search links is shown: the lookup is over and brought no
  text }
function TArtistInfoForm.NothingFound: Boolean;
begin
  Result := FBioIsPlaceholder and (not FIsEditing) and (not FFetching) and (Trim(FCurrentArtist) <> '');
end;

{ the links one after the other from X, Y, on more lines where they do not fit;
  the height they take }
function TArtistInfoForm.PlaceSearch(X, Y, W: Integer; APlace: Boolean): Integer;
var
  I, At, LW, DW, LH: Integer;
begin
  LH := S(20);
  Result := LH;
  LW := Ceil(TextWidth(FSearchLbl.Caption, FSearchLbl.Font)) + S(4);
  if APlace then FSearchLbl.SetBounds(X, Y, LW, LH);
  At := LW + S(4);
  for I := 0 to High(FSearch) do
  begin
    LW := Ceil(TextWidth(FSearch[I].Caption, FSearch[I].Font)) + S(4);
    DW := 0;
    if I > 0 then DW := S(16);
    if (At > 0) and (At + DW + LW > W) then
    begin
      { a new line begins with its link, not with the dot before it }
      At := 0;
      DW := 0;
      Inc(Result, LH);
    end;
    if APlace and (I > 0) then
    begin
      FSearchDot[I].HAlign := 1;
      FSearchDot[I].SetBounds(X + At, Y + Result - LH, S(12), LH);
      FSearchDot[I].Visible := DW > 0;
    end;
    if APlace then FSearch[I].SetBounds(X + At + DW, Y + Result - LH, LW, LH);
    Inc(At, DW + LW);
  end;
end;

procedure TArtistInfoForm.SearchClick(Sender: TObject);
var
  Url: string;
begin
  if FDemo then Exit;
  Url := ArtistSearchUrl(TAuLabel(Sender).Tag, FCurrentArtist);
  if Url <> '' then OpenURL(Url);
end;

{ the splitter gave the picture's pane another width }
procedure TArtistInfoForm.PicCardResize(Sender: TObject);
begin
  if FPlacing or (not FSplit.Visible) then Exit;
  UseDpiOf(Self);
  PlacePanes(FPicCard.Width);
end;

procedure TArtistInfoForm.SplitMoved(Sender: TObject);
begin
  AppSettings.Data.ArtistPicW := Round(FPicCard.Width / UIScale);
  LayoutControls;
end;

{ the panes as cards on the canvas, or on the window with a line between them }
procedure TArtistInfoForm.ApplyCards;
var
  Pane, Behind: TAuRole;
begin
  if CardsOn then
  begin
    Pane := crSurface;
    Behind := crCanvas;
  end
  else
  begin
    Pane := crBg;
    Behind := crBg;
  end;
  TitleBar.BackRole := Behind;
  TAuPanel(Body).BackRole := Behind;
  FSplit.BackRole := Behind;
  FSplit.Quiet := CardsOn;
  FPicCard.BackRole := Pane;
  FPicCard.Card := CardsOn;
  FTextCard.BackRole := Pane;
  FTextCard.Card := CardsOn;
  if HandleAllocated then
    RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN);
end;

procedure TArtistInfoForm.Resize;
begin
  inherited Resize;
  LayoutControls;
end;

function TArtistInfoForm.BioFilePath: string;
begin
  if Trim(FCurrentArtist) = '' then Exit('');
  Result := ResolveArtistCacheDir(FCurrentArtist) + FILE_ARTIST_BIO;
end;

function TArtistInfoForm.ImageFilePath: string;
begin
  if Trim(FCurrentArtist) = '' then Exit('');
  Result := ResolveArtistCacheDir(FCurrentArtist) + FILE_ARTIST_IMAGE;
end;

procedure TArtistInfoForm.SetBioText(const AText: string; AIsPlaceholder: Boolean);
begin
  FBioIsPlaceholder := AIsPlaceholder;
  if AIsPlaceholder then FBioText := '' else FBioText := AText;
  FBioMemo.Text := AText;
end;

{ whether a text the scraper delivered is empty or one of our messages }
function TArtistInfoForm.IsPlaceholderBioText(const AText: string): Boolean;
var
  T: string;
begin
  T := Trim(AText);
  Result := (T = '') or (T = LBL_FETCHING_INFO) or (T = LBL_BIO_UNAVAILABLE) or
    (T = LBL_ARTIST_INFO_UNAVAILABLE) or (T = ERR_LASTFM_MISSING_API_KEY) or
    (T = ERR_LASTFM_GENERIC) or (T = ERR_LASTFM_KEY_REJECTED) or (T = ERR_BIO_NOT_FOUND) or
    (T = ERR_LASTFM_NEEDS_PRO) or
    (Pos(ERR_LASTFM_NETWORK_PREFIX, T) = 1) or (Pos(ERR_LASTFM_API_PREFIX, T) = 1) or
    (Pos(ERR_LASTFM_PARSE_PREFIX, T) = 1) or (Pos(ERR_LASTFM_RESOLVE_PREFIX, T) = 1);
end;

procedure TArtistInfoForm.CancelLookup;
begin
  if FScraper <> nil then FScraper.Cancel;
  FFetching := False;
end;

procedure TArtistInfoForm.StopTimer;
begin
  if (FLoadTimer <> nil) and FLoadTimer.Enabled then FLoadTimer.Enabled := False;
end;

procedure TArtistInfoForm.UpdateButtons;
var
  HasArtist: Boolean;
begin
  HasArtist := (Trim(FCurrentArtist) <> '') and not FDemo;
  FBtnWeb.Enabled := HasArtist;
  FBtnPic.Enabled := HasArtist;
  FBtnEdit.Enabled := HasArtist;
  FBtnRefresh.Enabled := HasArtist and not FIsEditing;
  FBtnClear.Enabled := HasArtist and HasPicture;
  FBtnEdit.Active := FIsEditing;
  if FIsEditing then FBtnEdit.Hint := HINT_ARTIST_EDIT_DONE else FBtnEdit.Hint := HINT_ARTIST_EDIT_START;
  if FIsEditing then FPicView.Hint := HINT_ARTIST_IMG_EDIT else FPicView.Hint := '';
  FPicView.ShowHint := FIsEditing;
end;

{ the size of the biography's text, one step up or down; 0 = the standard size }
procedure TArtistInfoForm.StepTextSize(Sender: TObject; ADelta: Integer);
var
  V: Integer;
begin
  if ADelta = 0 then V := READ_TEXT_SIZE
  else V := EnsureRange(AppSettings.Data.ArtistTextSize + ADelta, READ_TEXT_MIN, READ_TEXT_MAX);
  AppSettings.Data.ArtistTextSize := V;
  FBioMemo.TextSize := V;
end;

procedure TArtistInfoForm.FillSizeItem(AItem: TAuMenuItem);
begin
  AItem.StepText := IntToStr(AppSettings.Data.ArtistTextSize);
  AItem.StepLow := AppSettings.Data.ArtistTextSize <= READ_TEXT_MIN;
  AItem.StepHigh := AppSettings.Data.ArtistTextSize >= READ_TEXT_MAX;
end;

procedure TArtistInfoForm.MenuSizeStep(Sender: TObject; ADelta: Integer);
begin
  StepTextSize(nil, ADelta);
  FillSizeItem(TAuMenuItem(Sender));
end;

{ the text's right-click menu gets the line for its size, as the playlist's has }
procedure TArtistInfoForm.BioMenu(Sender, AMenu: TObject);
var
  It: TAuMenuItem;
begin
  TAuMenu(AMenu).AddSeparator;
  It := TAuMenu(AMenu).AddStepper('Text size', @MenuSizeStep, icNone, 'Ctrl +/-');
  It.StepWidth := 30;
  FillSizeItem(It);
end;

procedure TArtistInfoForm.BioChange(Sender: TObject);
begin
  if not FIsEditing then Exit;
  FBioModified := True;
  FBioText := FBioMemo.Text;
end;

procedure TArtistInfoForm.SaveBioIfNeeded;
var
  BioFile, ArtistDir, CleanText: string;
  SL: TStringList;
begin
  if (not FBioModified) or (Trim(FCurrentArtist) = '') or FDemo then Exit;
  FBioModified := False;
  BioFile := BioFilePath;
  ArtistDir := IncludeTrailingPathDelimiter(ExtractFileDir(BioFile));
  CleanText := Trim(FBioText);
  try
    if CleanText = '' then
    begin
      if FileExists(BioFile) then SysUtils.DeleteFile(BioFile);
      { an emptied biography is fetched from the web again }
      SysUtils.DeleteFile(ArtistDir + FILE_ARTIST_BIO_USER);
      SysUtils.DeleteFile(ArtistDir + FILE_ARTIST_BIO_SOURCE);
    end
    else
    begin
      ForceDirectories(ArtistDir);
      SL := TStringList.Create;
      try
        SL.Text := CleanText;
        if SaveStringsAtomic(SL, BioFile, TEncoding.UTF8) then
          WriteUserMarker(ArtistDir + FILE_ARTIST_BIO_USER);
      finally
        SL.Free;
      end;
    end;
  except
    { a disk error leaves the old biography }
  end;
end;

procedure TArtistInfoForm.SetEditMode(AEnable: Boolean);
begin
  if AEnable = FIsEditing then Exit;
  if AEnable then
  begin
    if Trim(FCurrentArtist) = '' then Exit;
    { a lookup still running must not overwrite the edit }
    StopTimer;
    CancelLookup;
    FIsEditing := True;
    if FBioIsPlaceholder then SetBioText('', False);
    FBioMemo.ReadOnly := False;
    FBioMemo.Plain := False;
    UpdateSource;
    LayoutControls;
    UpdateButtons;
    if FBioMemo.CanFocus then FBioMemo.SetFocus;
  end
  else
  begin
    SaveBioIfNeeded;
    FIsEditing := False;
    FBioMemo.ReadOnly := True;
    FBioMemo.Plain := True;
    if Trim(FBioText) = '' then SetBioText(LBL_BIO_UNAVAILABLE, True);
    UpdateSource;
    LayoutControls;
    UpdateButtons;
  end;
end;

{ the picture as a JPEG of at most 800 px in the artist's folder, marked as
  the user's own (Refresh keeps it) }
function TArtistInfoForm.SaveImageBytes(const ABytes: TBytes): Boolean;
var
  B, Check: TGfxBitmap;
  ImgFile, Tmp: string;
  Placed, Asking: Boolean;
begin
  Result := False;
  if (Length(ABytes) < 8) or (Trim(FCurrentArtist) = '') or FDemo then Exit;
  B := ImageFromBytes(ABytes, MAX_ARTIST_IMAGE_PX);
  if B = nil then Exit;
  Asking := FFetching;
  StopTimer;
  CancelLookup;
  ImgFile := ImageFilePath;
  Tmp := ChangeFileExt(ImgFile, '.tmp.jpg');
  try
    ForceDirectories(ExtractFileDir(ImgFile));
    SysUtils.DeleteFile(Tmp);
    if not SaveBitmapJpeg(B, Tmp) then Exit;
    Check := ImageFromFile(Tmp, 0);
    if Check = nil then Exit;
    DisposeBitmap(Check);
    { the lookup was cancelled above; under the pictures' lock a download
      that was already on its way cannot come after this one }
    LockArtistPictures;
    try
      Placed := CommitAtomicFile(Tmp, ImgFile, False);
      if Placed then
      begin
        WriteUserMarker(ExtractFilePath(ImgFile) + FILE_ARTIST_IMAGE_USER);
        SysUtils.DeleteFile(ExtractFilePath(ImgFile) + FILE_ARTIST_IMAGE_SOURCE);
      end;
    finally
      UnlockArtistPictures;
    end;
    if Placed then
    begin
      SetPicture(B);
      B := nil;
      Result := True;
    end;
  finally
    if B <> nil then DisposeBitmap(B);
    if FileExists(Tmp) then SysUtils.DeleteFile(Tmp);
    { the text was still on its way: it is asked for again, and the lookup
      keeps the user's own picture }
    if Asking then
    begin
      FFetching := True;
      FLoadTimer.Enabled := True;
    end;
  end;
  if Result then
  begin
    LayoutControls;
    UpdateButtons;
  end;
end;

function TArtistInfoForm.LoadImageFile(const AFileName: string): Boolean;
var
  FS: TFileStream;
  Bytes: TBytes;
begin
  Result := False;
  if (AFileName = '') or not FileExists(AFileName) then Exit;
  try
    FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      if (FS.Size < 4) or (FS.Size > 50 * BYTES_PER_MB) then Exit;
      SetLength(Bytes, FS.Size);
      FS.ReadBuffer(Bytes[0], FS.Size);
    finally
      FS.Free;
    end;
  except
    Exit;
  end;
  Result := SaveImageBytes(Bytes);
end;

{ Ctrl+V: a copied picture (as a bitmap, saved and read back as a picture file) }
function TArtistInfoForm.PasteImage: Boolean;
var
  Bmp: Graphics.TBitmap;
  Tmp: string;
begin
  Result := False;
  if (Trim(FCurrentArtist) = '') or FDemo then Exit;
  try
    if not Clipboard.HasFormat(CF_BITMAP) then Exit;
    Tmp := GetTempDir(False) + Format('AulumicNS_artist_%d.bmp', [GetCurrentProcessId]);
    Bmp := Graphics.TBitmap.Create;
    try
      Bmp.LoadFromClipboardFormat(CF_BITMAP);
      Bmp.SaveToFile(Tmp);
    finally
      Bmp.Free;
    end;
    try
      Result := LoadImageFile(Tmp);
    finally
      SysUtils.DeleteFile(Tmp);
    end;
  except
    Result := False;
  end;
end;

procedure TArtistInfoForm.FormDrop(Sender: TObject; const FileNames: array of string);
var
  I: Integer;
  Ext: string;
begin
  if (Trim(FCurrentArtist) = '') or FModalPromptActive then Exit;
  for I := 0 to High(FileNames) do
  begin
    Ext := LowerCase(ExtractFileExt(FileNames[I]));
    if ((Ext = '.jpg') or (Ext = '.jpeg') or (Ext = '.png') or (Ext = '.bmp')) and LoadImageFile(FileNames[I]) then
      Break;
  end;
end;

procedure TArtistInfoForm.WebClick(Sender: TObject);
begin
  if Trim(FCurrentArtist) = '' then Exit;
  { the search is for copying text in, so editing starts }
  SetEditMode(True);
  OpenURL('https://www.google.com/search?q=' + SimpleURLEncode(ExtractFirstArtist(FCurrentArtist) + ' biography'));
end;

procedure TArtistInfoForm.SourceClick(Sender: TObject);
begin
  if FSourceUrl <> '' then OpenURL(FSourceUrl);
end;

{ the line under a downloaded biography that names where it is from; none
  while editing, for the user's own text and without a text }
procedure TArtistInfoForm.UpdateSource;
var
  Url, Line: string;
begin
  Line := '';
  Url := '';
  FSourceUrl := '';
  if (not FIsEditing) and (not FDemo) and (Trim(FBioText) <> '') and (Trim(FCurrentArtist) <> '') then
    case ArtistBioSource(ResolveArtistCacheDir(FCurrentArtist), Url) of
      bsWikipedia:
        begin
          Line := BioSourceLine(Url);
          FSourceUrl := Url;
        end;
      bsWikidata:
        begin
          Line := LBL_BIO_SOURCE_WIKIDATA;
          FSourceUrl := Url;
        end;
      bsLastFm:
        begin
          Line := LBL_BIO_SOURCE_LASTFM;
          FSourceUrl := LastFmArtistUrl(FCurrentArtist);
        end;
    end;
  FSourceLbl.Caption := Line;
  FSourceLbl.FitWidth;
  FSourceLbl.Visible := Line <> '';
  FSourceLbl.ShowHint := FSourceUrl <> '';
  { with an address to open it is a link, for the mouse and for the keyboard }
  FSourceLbl.Link := FSourceUrl <> '';
  UpdatePicSource;
end;

function BioSourceLine(const AArticleUrl: string): string;
var
  Lang: string;
begin
  Lang := WikipediaLanguageOfUrl(AArticleUrl);
  if (Lang = '') or (Lang = 'en') then Result := LBL_BIO_SOURCE_WIKIPEDIA
  else Result := SafeFormat(FMT_BIO_SOURCE_WIKIPEDIA_IN, [LanguageEnglishName(Lang)]);
end;

function PictureCreditLine(const AAuthor, ALicence: string): string;
begin
  if (AAuthor <> '') and (ALicence <> '') then Result := SafeFormat(FMT_PIC_CREDIT, [AAuthor, ALicence])
  else if AAuthor <> '' then Result := SafeFormat(FMT_PIC_CREDIT_ONE, [AAuthor])
  else if ALicence <> '' then Result := SafeFormat(FMT_PIC_CREDIT, [LBL_PIC_CREDIT_WIKIMEDIA, ALicence])
  else Result := '';
end;

procedure TArtistInfoForm.PicSourceClick(Sender: TObject);
begin
  if FPicSourceUrl <> '' then OpenURL(FPicSourceUrl);
end;

{ the line under a downloaded picture that names who made it and its licence;
  none while editing, for the user's own picture and for one without a credit }
procedure TArtistInfoForm.UpdatePicSource;
var
  Url, Author, Licence, Line: string;
begin
  if FPicSourceLbl = nil then Exit;
  if FDemo then Exit;
  Line := '';
  FPicSourceUrl := '';
  if (not FIsEditing) and HasPicture and (Trim(FCurrentArtist) <> '') and
     ArtistPictureCredit(ResolveArtistCacheDir(FCurrentArtist), Url, Author, Licence) then
  begin
    Line := PictureCreditLine(Author, Licence);
    if Line = '' then Line := SafeFormat(FMT_PIC_CREDIT_ONE, [LBL_PIC_CREDIT_WIKIMEDIA]);
    FPicSourceUrl := Url;
  end;
  FPicSourceLbl.Caption := Line;
  FPicSourceLbl.FitWidth;
  FPicSourceLbl.Visible := Line <> '';
  FPicSourceLbl.ShowHint := FPicSourceUrl <> '';
  FPicSourceLbl.Link := FPicSourceUrl <> '';
end;

procedure TArtistInfoForm.PicClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  if (Trim(FCurrentArtist) = '') or FModalPromptActive then Exit;
  D := TOpenDialog.Create(Self);
  FModalPromptActive := True;
  try
    D.Title := DLG_SELECT_ARTIST_PIC_TITLE;
    D.Filter := DLG_FILTER_ARTIST_PIC;
    D.Options := [ofFileMustExist, ofPathMustExist, ofEnableSizing];
    if D.Execute then LoadImageFile(D.FileName);
  finally
    FModalPromptActive := False;
    D.Free;
  end;
end;

procedure TArtistInfoForm.ClearClick(Sender: TObject);
var
  ImgFile: string;
  Res: TModalResult;
begin
  if (Trim(FCurrentArtist) = '') or (not HasPicture) or FModalPromptActive then Exit;
  FModalPromptActive := True;
  try
    Res := AuMessage(SafeFormat(MSG_REMOVE_ARTIST_PIC_CONFIRM, [FCurrentArtist]), amWarning, abYesNo,
      DLG_REMOVE_ARTIST_PIC_TITLE);
  finally
    FModalPromptActive := False;
  end;
  if Res <> mrYes then Exit;
  StopTimer;
  CancelLookup;
  ImgFile := ImageFilePath;
  if ImgFile <> '' then
  begin
    { the lookup was cancelled above: under the lock no download comes after }
    LockArtistPictures;
    try
      if FileExists(ImgFile) then SysUtils.DeleteFile(ImgFile);
      { without a picture, Refresh may download one again }
      SysUtils.DeleteFile(ExtractFilePath(ImgFile) + FILE_ARTIST_IMAGE_USER);
      SysUtils.DeleteFile(ExtractFilePath(ImgFile) + FILE_ARTIST_IMAGE_SOURCE);
    finally
      UnlockArtistPictures;
    end;
  end;
  SetPicture(nil);
  { (also in place of the note that it is being looked up: that was ended) }
  if (not FIsEditing) and (Trim(FBioText) = '') and
     ((not FBioIsPlaceholder) or (FBioMemo.Text = LBL_FETCHING_INFO)) then
    SetBioText(LBL_BIO_UNAVAILABLE, True);
  LayoutControls;
  UpdateButtons;
end;

procedure TArtistInfoForm.EditClick(Sender: TObject);
begin
  SetEditMode(not FIsEditing);
end;

procedure TArtistInfoForm.PicViewClick(Sender: TObject);
begin
  if FIsEditing then PicClick(Sender);
end;

{ a right click on the picture: the picture's actions, with their keys }
procedure TArtistInfoForm.PicMenu(Sender: TObject);
var
  HasArtist, CanPaste: Boolean;
begin
  if FModalPromptActive then Exit;
  HasArtist := (Trim(FCurrentArtist) <> '') and not FDemo;
  try
    CanPaste := HasArtist and Clipboard.HasFormat(CF_BITMAP);
  except
    CanPaste := False;
  end;
  FreeAndNil(FPicMenu);
  FPicMenu := TAuMenu.Create;
  FPicMenu.Add('Copy picture', @MnCopyPicture, icCopy, 'Ctrl+Shift+C').Enabled := HasPicture;
  FPicMenu.Add('Paste picture', @MnPastePicture, icPaste, 'Ctrl+V').Enabled := CanPaste;
  FPicMenu.AddSeparator;
  FPicMenu.Add('Choose picture...', @PicClick, icImage, 'Ctrl+O').Enabled := HasArtist;
  FPicMenu.Add('Remove picture...', @ClearClick, icTrash, 'Del').Enabled := HasArtist and HasPicture;
  FPicMenu.PopupAtCursor;
end;

{ the picture as shown onto the clipboard }
function TArtistInfoForm.CopyPicture: Boolean;
begin
  Result := HasPicture and CopyBitmapToClipboard(FPicView.Bitmap, Handle);
end;

procedure TArtistInfoForm.MnCopyPicture(Sender: TObject);
begin
  CopyPicture;
end;

procedure TArtistInfoForm.MnPastePicture(Sender: TObject);
begin
  PasteImage;
end;

procedure TArtistInfoForm.RefreshClick(Sender: TObject);
var
  BioFile, ImgFile: string;
  HasSavedBio, HasSavedImg: Boolean;
begin
  if (FCurrentArtist = '') or FIsEditing or FModalPromptActive or FDemo then Exit;
  BioFile := BioFilePath;
  ImgFile := ImageFilePath;
  { the user's own biography / picture are kept, so only downloaded ones ask }
  HasSavedBio := FileExists(BioFile) and (Trim(FBioText) <> '') and
    not FileExists(ExtractFilePath(BioFile) + FILE_ARTIST_BIO_USER);
  HasSavedImg := FileExists(ImgFile) and not FileExists(ExtractFilePath(ImgFile) + FILE_ARTIST_IMAGE_USER);
  if HasSavedBio or HasSavedImg then
  begin
    FModalPromptActive := True;
    try
      if AuMessage(SafeFormat(MSG_REFRESH_ARTIST_CONFIRM, [FCurrentArtist]), amQuestion, abYesNo,
        DLG_REFRESH_ARTIST_TITLE) <> mrYes then Exit;
    finally
      FModalPromptActive := False;
    end;
  end;
  LoadArtist(FCurrentArtist, True, FCurrentMbId);
end;

procedure TArtistInfoForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if FModalPromptActive then
  begin
    inherited KeyDown(Key, Shift);
    Exit;
  end;
  if (Key = Ord('V')) and (Shift = [ssCtrl]) and PasteImage then
  begin
    Key := 0;
    Exit;
  end;
  if (Key = Ord('O')) and (Shift = [ssCtrl]) then
  begin
    Key := 0;
    PicClick(nil);
    Exit;
  end;
  { the size of the text, as in the help: Ctrl with plus / minus (on some
    keyboards the plus needs Shift), Ctrl+0 for the standard size }
  if (Shift - [ssShift] = [ssCtrl]) and (Key in [VK_ADD, VK_OEM_PLUS, VK_SUBTRACT, VK_OEM_MINUS]) then
  begin
    if Key in [VK_ADD, VK_OEM_PLUS] then StepTextSize(nil, 1) else StepTextSize(nil, -1);
    Key := 0;
    Exit;
  end;
  if (Shift = [ssCtrl]) and (Key in [Ord('0'), VK_NUMPAD0]) then
  begin
    StepTextSize(nil, 0);
    Key := 0;
    Exit;
  end;
  if (Key = Ord('C')) and (Shift = [ssCtrl, ssShift]) then
  begin
    Key := 0;
    CopyPicture;
    Exit;
  end;
  if Shift = [] then
    case Key of
      VK_F2:
        begin
          Key := 0;
          SetEditMode(not FIsEditing);
          Exit;
        end;
      VK_F5:
        begin
          Key := 0;
          if FBtnRefresh.Enabled then RefreshClick(nil);
          Exit;
        end;
      VK_DELETE:
        { while editing, Del belongs to the biography }
        if not FIsEditing then
        begin
          Key := 0;
          if FBtnClear.Enabled then ClearClick(nil);
          Exit;
        end;
      VK_ESCAPE:
        { Esc ends editing first, then closes }
        if FIsEditing then
        begin
          Key := 0;
          SetEditMode(False);
          if FBioMemo.Visible and FBioMemo.CanFocus then FBioMemo.SetFocus;
          Exit;
        end;
    end;
  inherited KeyDown(Key, Shift);
end;

{ ---- loading ---- }

procedure TArtistInfoForm.LoadArtist(const AArtist: string; ForceRefresh: Boolean; const AMbId: string);
begin
  SaveBioIfNeeded;
  FIsEditing := False;
  FBioModified := False;
  FBioMemo.ReadOnly := True;
  FBioMemo.Plain := True;
  StopTimer;
  CancelLookup;
  SetPicture(nil);
  if Trim(AArtist) = '' then
  begin
    FCurrentArtist := '';
    FArtistLbl.Caption := LBL_UNKNOWN_ARTIST;
    FStatsLbl.Caption := '';
    SetBioText(LBL_ARTIST_INFO_UNAVAILABLE, True);
    UpdateSource;
    LayoutControls;
    UpdateButtons;
    Exit;
  end;
  FCurrentArtist := AArtist;
  FArtistLbl.Caption := AArtist;
  FStatsLbl.Caption := '';
  SetBioText(LBL_FETCHING_INFO, True);
  FFetching := True;
  FQueuedArtist := AArtist;
  FQueuedForce := ForceRefresh;
  FCurrentMbId := AMbId;
  UpdateSource;
  LayoutControls;
  UpdateButtons;
  { the window first, then the lookup (a short delay) }
  FLoadTimer.Enabled := True;
end;

procedure TArtistInfoForm.LoadTimer(Sender: TObject);
var
  Tracks: TTrackList;
  Albums: TStringList;
  I: Integer;
  P: PTrackInfo;
  Cached: string;
  Some: TStringArray;
begin
  Some := nil;
  FLoadTimer.Enabled := False;
  if FQueuedArtist <> FCurrentArtist then Exit;
  Cached := ResolveArtistCacheDir(FQueuedArtist) + FILE_ARTIST_IMAGE;
  if FileExists(Cached) then SetPicture(ImageFromFile(Cached, 1600));
  if FLibrary <> nil then
  begin
    Tracks := TTrackList.Create;
    Albums := TStringList.Create;
    try
      Albums.Sorted := True;
      Albums.Duplicates := dupIgnore;
      FLibrary.GetTracksByArtist(FQueuedArtist, Tracks);
      if (Tracks.Count = 0) and (Pos(';', FQueuedArtist) > 0) then
        FLibrary.GetTracksByArtist(ExtractFirstArtist(FQueuedArtist), Tracks);
      for I := 0 to Tracks.Count - 1 do
      begin
        P := Tracks[I];
        if (P <> nil) and (P^.Album <> '') then Albums.Add(P^.Album);
      end;
      FStatsLbl.Caption := SafeFormat(FMT_ARTIST_LIB_STATS, [Albums.Count, Tracks.Count]);
      { some of the albums tell artists of one name apart }
      SetLength(Some, Albums.Count);
      for I := 0 to Albums.Count - 1 do Some[I] := Albums[I];
      if Length(Some) > FINDER_MAX_ALBUMS then SetLength(Some, FINDER_MAX_ALBUMS);
    finally
      Albums.Free;
      Tracks.Free;
    end;
  end;
  LayoutControls;
  UpdateButtons;
  { one permanent worker; a newer request supersedes this one }
  if FScraper = nil then FScraper := TLastFmWorker.Create(@BioReceived);
  FFetching := True;
  FAskedStored := (not FQueuedForce) and FileExists(BioFilePath);
  FAskedAt := GetTickCount64;
  FScraper.RequestArtist(FQueuedArtist, FQueuedForce, Some, FCurrentMbId);
end;

procedure TArtistInfoForm.BioReceived(const AArtistName, ABioText, AImagePath: string);
const
  SLOW_INFO_LOG_MS = 300;
  FROM_TEXT: array[Boolean] of string = ('looked up', 'stored text');
var
  Came, Took: QWord;
begin
  UseDpiOf(Self);
  Came := GetTickCount64;
  if (ABioText = ERR_LASTFM_KEY_REJECTED) and not LastFmKeyRejectedLogged then
  begin
    LastFmKeyRejectedLogged := True;
    AddWarning(LOG_LASTFM_KEY_REJECTED);
  end;
  if (ABioText = ERR_LASTFM_NEEDS_PRO) and not LastFmNeedsProLogged then
  begin
    LastFmNeedsProLogged := True;
    AddWarning(LOG_LASTFM_NEEDS_PRO);
  end;
  if (csDestroying in ComponentState) or (AArtistName <> FCurrentArtist) or FIsEditing then Exit;
  FFetching := False;
  if (AImagePath <> '') and FileExists(AImagePath) then SetPicture(ImageFromFile(AImagePath, 1600));
  if Trim(ABioText) = '' then SetBioText(LBL_BIO_UNAVAILABLE, True)
  else SetBioText(ABioText, IsPlaceholderBioText(ABioText));
  UpdateSource;
  LayoutControls;
  UpdateButtons;
  { a slow one goes into the log: waiting for the answer, or showing it }
  Took := GetTickCount64 - Came;
  if (FAskedAt <> 0) and (Came - FAskedAt + Took >= SLOW_INFO_LOG_MS) then
    AddLog(SafeFormat('[Artist Info] %s: %s, answer after %d ms, shown in %d ms (%d characters).',
      [AArtistName, FROM_TEXT[FAskedStored], Integer(Came - FAskedAt), Integer(Took), Length(ABioText)]));
end;

procedure TArtistInfoForm.ShowDemo(const AArtist, ABio, AStats: string; AEditing: Boolean; APicture: TGfxBitmap);
begin
  FCurrentArtist := AArtist;
  FArtistLbl.Caption := AArtist;
  FStatsLbl.Caption := AStats;
  if (ABio = '') and not AEditing then SetBioText(LBL_BIO_UNAVAILABLE, True) else SetBioText(ABio, False);
  FDemo := True;
  SetPicture(APicture);
  if AEditing then
  begin
    FIsEditing := True;
    FBioMemo.ReadOnly := False;
    FBioMemo.Plain := False;
  end
  else
  begin
    FSourceLbl.Caption := LBL_BIO_SOURCE_WIKIPEDIA;
    FSourceLbl.FitWidth;
    FSourceLbl.Visible := ABio <> '';
    {$IFDEF DEBUG}
    { --shot-artist-pic=<picture file>: that picture with a made-up credit }
    if Application.HasOption('shot-artist-pic') then
      SetPicture(ImageFromFile(Application.GetOptionValue('shot-artist-pic'), 1600));
    {$ENDIF}
    FPicSourceLbl.Caption := PictureCreditLine('A. Photographer', 'CC BY-SA 4.0');
    FPicSourceLbl.Visible := HasPicture;
  end;
  LayoutControls;
  UpdateButtons;
  { the buttons look as they would for a real artist }
  FBtnWeb.Enabled := True;
  FBtnPic.Enabled := True;
  FBtnEdit.Enabled := True;
  FBtnRefresh.Enabled := not AEditing;
end;

end.
