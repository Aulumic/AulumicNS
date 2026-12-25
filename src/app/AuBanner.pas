unit AuBanner;

{ ==============================================================================
  AulumicNS - AuBanner
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The "Now Playing" banner at the top of the main window:
    cover  Title                               FLAC        |peak |
           Album (link)                        24 bit/96   |meter|
           Genre                               Stereo      |     |
           Name role • Name role • +2 more     Rate (link) |     |
           Track 1 of 8 • 4:33 / 47:17  [badge] [book] [heart]
  The main menu and Preferences buttons are in the title bar
  (TAuTitleBar.AddButton), not here.
  With the spectrum as the meter there is no meter column; the spectrum
  lies in the bottom row, after the track line:
           Track 1 of 8 • 4:33 / 47:17  |||||spectrum|||||  [badge] [book] [heart]
  Everything is painted by this one control (clickable parts are hot
  spots), so the banner never flickers; only the peak meter and the
  spectrum are own child controls (they repaint up to 20 times a second).
  When the banner is made lower (the splitter below it) the fonts shrink
  and the rows disappear one by one; the spectrum gets lower with them and
  goes when it would be too low.
  As a column (Column) the same things stand below each other: a large
  cover, the text lines, one person a line, the source at the foot, and the
  spectrum below it (or the peak meter beside the text). In a low window
  people, genre and track line give way before the cover gets small.
  The background is a
  vertical gradient tinted with the main colour of the cover.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Math, Controls, Forms, LCLType,
  AuGfx, AuTheme, AuIcons, AuControls, AuExtra, AuAppIcon, uMetaUtils;

type
  TBannerHot = (bhNone, bhCover, bhAlbum, bhArtist, bhMoreArtists,
    bhRate, bhBadge, bhBooklet, bhHeart);
  { the badge has one title; its colour and its mark (a tick or a dot) say whether the samples reach the
    device unchanged }
  TBannerBadge = (bbNone, bbBitPerfect, bbProcessed);
  TBannerPointEvent = procedure(Sender: TObject; ScreenPt: TPoint) of object;
  TBannerArtistEvent = procedure(Sender: TObject; const AName: string) of object;

  { TNowPlayingBanner }

  TNowPlayingBanner = class(TAuControl)
  private
    FMeter: TAuPeakMeter;
    FSpectrum: TAuSpectrumBars;
    FWantSpectrum: Boolean;     // the spectrum in the bottom row in place of the peak meter (when there is room)
    FSqueezed: Boolean;         // it is wanted, but the window is too narrow for it
    FTextL, FTextR, FTextBottom: Integer;   // the text column, and the foot of its last line shown
    FGenreOn, FPeopleOn: Boolean;           // the genre and the people line are shown (Layout)
    FCover: TGfxBitmap;
    FAmbient: TARGB;
    FCard: Boolean;
    FColumn: Boolean;
    { the column's lines (LayoutColumn) }
    FTitleRect, FGenreRect, FMetaRect, FSourceRect: TRect;
    FSourceText: string;
    FPlaying: Boolean;
    FTitle, FAlbum, FGenre, FMeta: string;
    FPeople: TPersonArray;
    FShowRoles: Boolean;
    FCodec, FResolution, FChannels, FRate, FNotice: string;
    FBadge: TBannerBadge;
   FFavorite, FHasBooklet, FShowMeter: Boolean;
    FHot: TBannerHot;
    FHotArtist: Integer;
    FDown: TBannerHot;
    { layout, computed by Layout }
    FRects: array[TBannerHot] of TRect;
    FArtistRects: array of TRect;
    FShownArtists: Integer;
    FOnRate, FOnBadge, FOnMoreArtists, FOnContext: TBannerPointEvent;
    FOnCover, FOnAlbum, FOnHeart, FOnBooklet: TNotifyEvent;
    FOnArtist: TBannerArtistEvent;
    procedure MeterBack(Sender: TObject; G: TGfx);
    procedure SpectrumBack(Sender: TObject; G: TGfx);
    procedure SetWantSpectrum(V: Boolean);
    procedure SetCard(V: Boolean);
    procedure PaintBackground(G: TGfx; OffX, OffY, W, H: Single);
    function Ratio: Single;
    function InfoColumnW(R: Single; InfoR, TextL: Integer): Integer;
    function MinH: Integer;
    function MaxH: Integer;
    procedure SetColumn(V: Boolean);
    procedure LayoutColumn;
    procedure PaintColumn(G: TGfx);
    procedure PaintMarks(G: TGfx);
    procedure Layout;
    { the left end of the badge, booklet and heart row (the right end of the
      source column while none is shown) }
    function BadgeRowLeftOf: Integer;
    function LineGap: Integer;
    function TextFoot(ATopY: Integer; R: Single; AAlbum, AGenre, APeople: Boolean): Integer;
    function HotAt(X, Y: Integer; out ArtistIdx: Integer): TBannerHot;
    procedure SetShowMeter(V: Boolean);
    function GradTop: TARGB;
    function GradBottom: TARGB;
    function FontPx(Pt: Single): Single;
    function MoreText: string;
    function RoleFont: TGfxFont;
  protected
    procedure DoPaint(G: TGfx); override;
    procedure Resize; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure DpiChanged; override;
    { the cover (the banner keeps its own copy; nil = the logo) }
    procedure SetCover(B: TGfxBitmap);
    { the people of the track, in the order shown: a name is a link, its
      roles follow it smaller and dimmer. When not all fit with their
      roles the line shows the names alone, and "+n more" for the rest. }
    procedure SetPeople(const APeople: TPersonArray);
    procedure SetArtists(const Names: array of string);
    { the people behind "+n more": those the line has no room for }
    function OverflowPeople: TPersonArray;
    { the first of the people shown ('': none) }
    function FirstPerson: string;
    { where the popup of the badge opens (screen), as a click on it gives it }
    function BadgePopupPoint: TPoint;
    procedure Clear;
    procedure Changed;
    { the colour at the top of the banner gradient (the title bar above it) }
    function TopColor: TARGB;
    property Meter: TAuPeakMeter read FMeter;
    { in the bottom row when ShowMeter and ShowSpectrum are on and the banner
      is wide and high enough for it (else nothing is there) }
    property Spectrum: TAuSpectrumBars read FSpectrum;
    { the font of the track line ("Track 1 of 8 ...") at the present height }
    function MetaFont: TGfxFont;
    { the baseline of the track line (Track n of m), where the spectrum stands }
    function TrackLineFoot: Integer;
    { the top of row I (0 .. 3) of the source column, drawn in AF: its
      baseline on the baseline of line I of the text column (title, album,
      genre, people) }
    function SourceRowTop(I: Integer; AF: TGfxFont): Integer;
    { the text column and the foot of its last line shown (Layout) }
    property TextLeft: Integer read FTextL;
    property TextRight: Integer read FTextR;
    property TextBottom: Integer read FTextBottom;
    property BadgeRowLeft: Integer read BadgeRowLeftOf;
    property Playing: Boolean read FPlaying write FPlaying;
    property Title: string read FTitle write FTitle;
    property Album: string read FAlbum write FAlbum;
    property Genre: string read FGenre write FGenre;
    property Meta: string read FMeta write FMeta;
    property Codec: string read FCodec write FCodec;
    property Resolution: string read FResolution write FResolution;
    property Channels: string read FChannels write FChannels;
    property RateText: string read FRate write FRate;
    { "Opening..." / "Waiting for drive...": shown in place of the codec }
    property Notice: string read FNotice write FNotice;
    property Badge: TBannerBadge read FBadge write FBadge;
    property Favorite: Boolean read FFavorite write FFavorite;
    property HasBooklet: Boolean read FHasBooklet write FHasBooklet;
    property AmbientColor: TARGB read FAmbient write FAmbient;
    { the banner as a rounded card on the canvas colour }
    property Card: Boolean read FCard write SetCard;
    { everything below each other, for a high and narrow place at the side }
    property Column: Boolean read FColumn write SetColumn;
    { where the column shows the cover }
    property CoverRect: TRect read FRects[bhCover];
    { the top of the source lines at the column's foot }
    property ColumnFootTop: Integer read FSourceRect.Top;
    property ShowMeter: Boolean read FShowMeter write SetShowMeter;
    property ShowSpectrum: Boolean read FWantSpectrum write SetWantSpectrum;
    { the spectrum is wanted, but the banner is too narrow for it (the menus
      say so) }
    property SpectrumSqueezed: Boolean read FSqueezed;
    property OnCover: TNotifyEvent read FOnCover write FOnCover;
    property OnAlbum: TNotifyEvent read FOnAlbum write FOnAlbum;
    property OnArtist: TBannerArtistEvent read FOnArtist write FOnArtist;
    property OnMoreArtists: TBannerPointEvent read FOnMoreArtists write FOnMoreArtists;
    property OnRate: TBannerPointEvent read FOnRate write FOnRate;
    property OnBadge: TBannerPointEvent read FOnBadge write FOnBadge;
    property OnHeart: TNotifyEvent read FOnHeart write FOnHeart;
    property OnBooklet: TNotifyEvent read FOnBooklet write FOnBooklet;
    { a right-click anywhere on the banner }
    property OnContext: TBannerPointEvent read FOnContext write FOnContext;
  end;

const
  BADGE_TITLE = 'Signal path';  // names the popup a click on the badge opens
  BannerDefaultHeight = 200;    // unscaled
  BannerMinHeight = 60;
  BannerMaxHeight = 400;
  ColumnDefaultWidth = 340;     // as a column
  ColumnMinWidth = 260;
  ColumnMaxWidth = 560;

{ the main colour of a cover for the tint of the banner (the ambient
  colour): the average of about 48 x 48 sampled pixels, colourful pixels
  weighted more than grey, near black or near white ones; 0 = none }
function CoverAmbientColor(B: TGfxBitmap): TARGB;

implementation

function CoverAmbientColor(B: TGfxBitmap): TARGB;
var
  W, H: Integer;
  X, Y, StepX, StepY, Cr, Cg, Cb, Mx, Mn: Integer;
  P: PCardinal;
  C: Cardinal;
  Wt, SW, SR, SG, SB: Double;
begin
  Result := 0;
  if not BitmapSize(B, W, H) then Exit;
  SW := 0;
  SR := 0;
  SG := 0;
  SB := 0;
  begin
    StepX := Max(1, Integer(W) div 48);
    StepY := Max(1, Integer(H) div 48);
    Y := 0;
    while Y < Integer(H) do
    begin
      P := PCardinal(B.Row(Y));      // (a cover has no transparency)
      X := 0;
      while X < Integer(W) do
      begin
        C := P[X];
        Cr := (C shr 16) and $FF;
        Cg := (C shr 8) and $FF;
        Cb := C and $FF;
        Mx := Max(Cr, Max(Cg, Cb));
        Mn := Min(Cr, Min(Cg, Cb));
        Wt := 0.05 + (Mx - Mn) / 255;
        if (Mx < 30) or (Mn > 235) then Wt := Wt * 0.2;
        SW := SW + Wt;
        SR := SR + Wt * Cr;
        SG := SG + Wt * Cg;
        SB := SB + Wt * Cb;
        Inc(X, StepX);
      end;
      Inc(Y, StepY);
    end;
  end;
  if SW <= 0 then Exit;
  Result := TARGB($FF000000 or (Cardinal(Round(SR / SW)) shl 16) or
    (Cardinal(Round(SG / SW)) shl 8) or Cardinal(Round(SB / SW)));
end;

const
  EdgeW = 20;         // margin left / right
  InfoW = 180;        // the source information column (at least; wider when its text needs it)
  TextMinW = 160;     // what the title column keeps at the least
  MeterW = 22;        // the width of the peak meter
  SpectrumBands = 61;  // sixths of an octave, thin bars, as in full screen
  SpectrumMinW = 183;  // 61 bars of 3 px; narrower than this it is not shown
  SpectrumMaxW = 427;  // 61 bars of 7 px at the most: thin bars also in a maximized window
  SpectrumMinH = 14;   // lower than this it is not shown
  SpectrumMaxH = 48;   // its height at the default banner height (when there is room)
  RolePt = 10.5;      // the roles behind a name (the names are 12 pt)
  RoleGap = 6;        // between a name and its roles
  { the column }
  ColCoverMin = 140;  // lines give way before the cover gets smaller than this
  ColSpectrumH = 56;  // the spectrum at the foot ...
  ColSpectrumLowH = 28;  // ... and in a low window

constructor TNowPlayingBanner.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FocusOnClick := False;
  FShowMeter := True;
  FHot := bhNone;
  FDown := bhNone;
  FHotArtist := -1;
  Height := S(BannerDefaultHeight);
  FMeter := TAuPeakMeter.Create(Self);
  FMeter.Parent := Self;
  FMeter.OnPaintBack := @MeterBack;
  FSpectrum := TAuSpectrumBars.Create(Self);
  FSpectrum.Parent := Self;
  FSpectrum.Visible := False;
  FSpectrum.OnPaintBack := @SpectrumBack;
  FSpectrum.RestBands := SpectrumBands;
  FSpectrum.BarFill := 0.55;
  { no resting marks in the banner: nothing while nothing plays }
  FSpectrum.RestMarks := False;
  Clear;
end;

destructor TNowPlayingBanner.Destroy;
begin
  if FCover <> nil then DisposeBitmap(FCover);
  inherited Destroy;
end;

procedure TNowPlayingBanner.Clear;
begin
  FPlaying := False;
  FTitle := 'Aulumic';
  FAlbum := '';
  FGenre := '';
  FMeta := '';
  FPeople := nil;
  FCodec := '';
  FResolution := '';
  FChannels := '';
  FRate := '';
  FNotice := '';
  FBadge := bbNone;
  FFavorite := False;
  FHasBooklet := False;
  FAmbient := 0;
  SetCover(nil);
  FMeter.Active := False;
  FSpectrum.Active := False;
  Changed;
end;

procedure TNowPlayingBanner.SetCover(B: TGfxBitmap);
begin
  if FCover <> nil then DisposeBitmap(FCover);
  FCover := nil;
  if B <> nil then FCover := CloneBitmap(B);
  Invalidate;
end;

procedure TNowPlayingBanner.SetPeople(const APeople: TPersonArray);
begin
  FPeople := Copy(APeople);
end;

procedure TNowPlayingBanner.SetArtists(const Names: array of string);
var
  I: Integer;
begin
  FPeople := nil;
  for I := 0 to High(Names) do AddPeople(FPeople, Names[I], False);
end;

function TNowPlayingBanner.FirstPerson: string;
begin
  if Length(FPeople) > 0 then Result := FPeople[0].Name else Result := '';
end;

function TNowPlayingBanner.BadgePopupPoint: TPoint;
begin
  Result := ClientToScreen(Point(FRects[bhBadge].Left, FRects[bhBadge].Bottom + S(4)));
end;

function TNowPlayingBanner.OverflowPeople: TPersonArray;
begin
  Result := Copy(FPeople, FShownArtists, Length(FPeople) - FShownArtists);
end;

function TNowPlayingBanner.MoreText: string;
begin
  Result := Format('+%d more', [Length(FPeople) - FShownArtists]);
end;

function TNowPlayingBanner.RoleFont: TGfxFont;
begin
  Result := UIFont(FontPx(RolePt));
end;

procedure TNowPlayingBanner.Changed;
begin
  Layout;
  Invalidate;
  { the meter and the spectrum paint the banner's background themselves: a
    new cover's tint reaches them only when they repaint }
  FMeter.Invalidate;
  FSpectrum.Invalidate;
end;

procedure TNowPlayingBanner.SetWantSpectrum(V: Boolean);
begin
  if V = FWantSpectrum then Exit;
  FWantSpectrum := V;
  Changed;
end;

procedure TNowPlayingBanner.SetShowMeter(V: Boolean);
begin
  if V = FShowMeter then Exit;
  FShowMeter := V;
  Changed;
end;

procedure TNowPlayingBanner.DpiChanged;
begin
  Layout;
  inherited DpiChanged;
end;

procedure TNowPlayingBanner.Resize;
begin
  inherited Resize;
  Layout;
end;

function TNowPlayingBanner.MinH: Integer;
begin
  Result := S(BannerMinHeight);
end;

function TNowPlayingBanner.MaxH: Integer;
begin
  Result := S(BannerDefaultHeight);
end;

{ 0 at the smallest height, 1 at the default height and above }
function TNowPlayingBanner.Ratio: Single;
begin
  if Height <= MinH then Result := 0
  else if Height >= MaxH then Result := 1
  else Result := (Height - MinH) / (MaxH - MinH);
end;

function TNowPlayingBanner.FontPx(Pt: Single): Single;
begin
  { the banner's sizes are in points; the GUI fonts are in pixels at 96 dpi }
  Result := Pt * 4 / 3;
end;

function TNowPlayingBanner.GradTop: TARGB;
begin
  if FAmbient <> 0 then Result := Blend(clSurface, FAmbient, 0.30)
  else Result := Blend(clSurface, clAccent, 0.06);
end;

function TNowPlayingBanner.TopColor: TARGB;
begin
  Result := GradTop;
end;

function TNowPlayingBanner.GradBottom: TARGB;
begin
  if FCard then Result := clSurface else Result := clPanel;
end;

procedure TNowPlayingBanner.SetCard(V: Boolean);
begin
  if V = FCard then Exit;
  FCard := V;
  Invalidate;
end;

procedure TNowPlayingBanner.SetColumn(V: Boolean);
begin
  if V = FColumn then Exit;
  FColumn := V;
  Changed;
end;

procedure TNowPlayingBanner.PaintBackground(G: TGfx; OffX, OffY, W, H: Single);
begin
  { the gradient of the whole banner, seen through a window at OffX, OffY }
  G.FillRectGrad(0, 0, W, H, 0, -OffY - 1, 0, Height - OffY + 1, GradTop, GradBottom);
end;

procedure TNowPlayingBanner.MeterBack(Sender: TObject; G: TGfx);
begin
  PaintBackground(G, FMeter.Left, FMeter.Top, FMeter.Width, FMeter.Height);
end;

{ the banner's gradient behind the bars: they look see-through, and the
  spectrum repaints on its own without the banner }
procedure TNowPlayingBanner.SpectrumBack(Sender: TObject; G: TGfx);
begin
  PaintBackground(G, FSpectrum.Left, FSpectrum.Top, FSpectrum.Width, FSpectrum.Height);
end;

{ The width of the source column - InfoW, or what its widest row needs at
  the text size in use ("DSD to PCM: 705.6 kHz" at Larger), but the title
  column keeps TextMinW. Layout and DoPaint use it alike. }
function TNowPlayingBanner.InfoColumnW(R: Single; InfoR, TextL: Integer): Integer;
var
  F, FB: TGfxFont;
  Room: Integer;

  procedure Fit(const T: string; AFont: TGfxFont);
  begin
    if T <> '' then Result := Math.Max(Result, Ceil(TextWidth(T, AFont)) + S(4));
  end;

begin
  Result := S(InfoW);
  F := UIFont(FontPx(12 - (1 - R) * 3));
  FB := UIFont(FontPx(12 - (1 - R) * 3), True);
  if FNotice <> '' then Fit(FNotice, F) else Fit(FCodec, FB);
  Fit(FResolution, F);
  Fit(FChannels, F);
  Fit(FRate, F);
  Room := InfoR - TextL - S(12) - S(TextMinW);
  if Result > Room then Result := Math.Max(S(InfoW), Room);
end;

procedure TNowPlayingBanner.Layout;
var
  R: Single;
  Step, H, Gap, TopY, BotY, CoverSz, InfoL, InfoR, TextL, TextR, X, Y, RowH, W, MoreW, DotW: Integer;
  N, LineH: Integer;
  F, FR: TGfxFont;
  MeterOn, SpecWanted, SpecOn, SpecRoomOk: Boolean;
  SpecL, SpecR, SpecW, SpecH, SpecMax, SpecFoot, TextBot, MetaR, BadgeL: Integer;
  H0: TBannerHot;

  { Lays the people out from TextL and returns how many fit; all but the
    last must leave room for "+n more". X ends behind the last one's dot. }
  function FitPeople(WithRoles: Boolean): Integer;
  var
    K, EW: Integer;
  begin
    Result := 0;
    X := TextL;
    SetLength(FArtistRects, N);
    for K := 0 to N - 1 do
    begin
      EW := Ceil(TextWidth(FPeople[K].Name, F));
      if WithRoles and (FPeople[K].Roles <> '') then
        EW := EW + S(RoleGap) + Ceil(TextWidth(FPeople[K].Roles, FR));
      if (K = N - 1) and (X + EW > TextR) then Break;
      if (K < N - 1) and (X + EW + MoreW > TextR) then Break;
      FArtistRects[K] := Rect(X, Y, X + EW, Y + LineH);
      Inc(Result);
      X := X + EW + DotW;
    end;
  end;

begin
  for H0 := Low(TBannerHot) to High(TBannerHot) do FRects[H0] := Rect(0, 0, 0, 0);
  SetLength(FArtistRects, 0);
  FShownArtists := 0;
  H := Height;
  if (Width <= 0) or (H <= 0) then Exit;
  if FColumn then
  begin
    LayoutColumn;
    Exit;
  end;
  R := Ratio;
  Gap := LineGap;
  Step := (MaxH - MinH) div 4;
  TopY := S(20);
  BotY := H - S(10);
  { cover }
  CoverSz := Math.Max(S(24), BotY - TopY);
  X := S(EdgeW);
  FRects[bhCover] := Rect(X, TopY, X + CoverSz, TopY + CoverSz);
  { right part: peak meter and the source column }
  InfoR := Width - S(EdgeW);
  MeterOn := FShowMeter and (H >= MinH + Step div 2);
  TextL := FRects[bhCover].Right + S(20);
  { the thin peak meter at the right edge; the spectrum has no column of
    its own (it is placed in the bottom row at the end) }
  SpecWanted := MeterOn and FWantSpectrum;
  FMeter.Visible := MeterOn and not SpecWanted;
  if FMeter.Visible then
  begin
    FMeter.SetBounds(InfoR - S(MeterW), TopY, S(MeterW), BotY - TopY);
    InfoR := InfoR - S(MeterW) - S(20);
  end;
  InfoL := InfoR - InfoColumnW(R, InfoR, TextL);
  TextR := InfoL - S(12);
  { source column: codec / res / channels / rate rows, then badge, booklet, heart }
  { the same row height as DoPaint uses for the source column }
  RowH := Math.Max(S(20), Round(UIFont(FontPx(12 - (1 - R) * 3)).LineHeight * 1.45));
  Y := TopY;
  if FRate <> '' then
  begin
    { the rate row (4th) }
    if H >= MinH + Step * 3 then
    begin
      F := UIFont(FontPx(12 - (1 - R) * 3));
      W := Ceil(TextWidth(FRate, F));
      FRects[bhRate] := Rect(InfoR - W, SourceRowTop(3, F), InfoR, SourceRowTop(3, F) + RowH);
    end;
  end;
  if FPlaying and (H >= MinH + Step div 2) then
  begin
    X := InfoR;
    FRects[bhHeart] := Rect(X - S(28), BotY - S(28), X, BotY);
    X := X - S(32);
    if FHasBooklet then
    begin
      FRects[bhBooklet] := Rect(X - S(28), BotY - S(28), X, BotY);
      X := X - S(32);
    end;
    if FBadge <> bbNone then
    begin
      F := UIFont(11.5, True);
      W := Ceil(TextWidth(BADGE_TITLE, F)) + S(26);
      FRects[bhBadge] := Rect(X - W, BotY - S(24), X, BotY - S(4));
    end;
  end;
  { which of the lower text lines are shown: the genre and the people line
    go at their heights; with the spectrum in the bottom row they also make
    room for it, the people line first, when it would be lower than
    SpectrumMinH under them. Title and album never give way; the spectrum
    goes with the album line's height (so it does not come back where the
    album line has gone and left room) }
  FGenreOn := H >= MinH + Step * 2;
  FPeopleOn := (Length(FPeople) > 0) and (H >= MinH + Step * 3);
  SpecRoomOk := SpecWanted and (H >= MinH + Step);
  SpecFoot := TrackLineFoot;
  if SpecRoomOk then
  begin
    if FPeopleOn and (SpecFoot - TextFoot(TopY, R, True, FGenreOn, True) - S(10) < S(SpectrumMinH)) then
      FPeopleOn := False;
    if FGenreOn and (not FPeopleOn) and (SpecFoot - TextFoot(TopY, R, True, True, False) - S(10) < S(SpectrumMinH)) then
      FGenreOn := False;
  end;
  { text column: title, album, genre, artists, meta }
  Y := TopY;
  F := UITitleFont(FontPx(16 - (1 - R) * 6));
  Inc(Y, Ceil(F.LineHeight) + Gap);
  if FAlbum <> '' then
  begin
    F := UIFont(FontPx(14 - (1 - R) * 4), True);
    if H >= MinH + Step then
    begin
      W := Math.Min(Ceil(TextWidth(FAlbum, F)), TextR - TextL);
      FRects[bhAlbum] := Rect(TextL, Y, TextL + W, Y + Ceil(F.LineHeight));
      Inc(Y, Ceil(F.LineHeight) + Gap);
    end;
  end
  else if H >= MinH + Step then Inc(Y, Ceil(UIFont(FontPx(14 - (1 - R) * 4), True).LineHeight) + Gap);
  if FGenreOn then
    Inc(Y, Ceil(UIFont(FontPx(12 - (1 - R) * 3)).LineHeight) + Gap);
  { the people line: everyone with their roles when that fits; otherwise the
    names alone, as many as fit, then "+n more" }
  N := Length(FPeople);
  FShowRoles := False;
  if FPeopleOn then
  begin
    F := UIFont(FontPx(12));
    FR := RoleFont;
    LineH := Ceil(F.LineHeight);
    DotW := Ceil(TextWidth(' • ', F)) + S(8);
    MoreW := DotW + Ceil(TextWidth(Format('+%d more', [N]), F)) + S(4);
    FShowRoles := FitPeople(True) = N;
    if FShowRoles then FShownArtists := N else FShownArtists := FitPeople(False);
    if FShownArtists = 0 then
    begin
      { at least the first, cut off }
      FArtistRects[0] := Rect(TextL, Y, Math.Max(TextL + S(20), TextR - MoreW), Y + LineH);
      FShownArtists := 1;
      X := FArtistRects[0].Right + DotW;
    end;
    SetLength(FArtistRects, FShownArtists);
    if FShownArtists < N then
      FRects[bhMoreArtists] := Rect(X, Y, X + Ceil(TextWidth(MoreText, F)), Y + LineH);
  end;
  { the foot of the last text line shown (Y is the top of the people line,
    the lines above it have their gap behind them) }
  if FShownArtists > 0 then TextBot := Y + Ceil(UIFont(FontPx(12)).LineHeight)
  else TextBot := Y - Gap;
  FTextL := TextL;
  FTextR := TextR;
  FTextBottom := TextBot;
  { the spectrum in the bottom row, right after the track line, before the
    badge (or booklet, heart) and within the text column; its foot on the
    line's baseline. Its height follows the banner's
    (SpectrumMaxH at the default height) and the room under the text lines
    shown; too low, or too narrow, and it is not shown }
  SpecOn := False;
  FSqueezed := False;
  if SpecWanted then
  begin
    MetaR := TextL;
    if (FMeta <> '') and (H >= MinH + Step div 2) then
      MetaR := TextL + Ceil(TextWidth(FMeta, MetaFont));
    BadgeL := BadgeRowLeft;
    { right after the track line (a gap of 20), as wide as the room allows up
      to SpectrumMaxW: before the badge, within the text column }
    SpecL := MetaR + S(20);
    SpecR := Math.Min(TextR, BadgeL - S(20));
    SpecW := 0;
    if SpecR - SpecL > 0 then
      SpecW := FSpectrum.FitWidth(Math.Min(SpecR - SpecL, S(SpectrumMaxW)));
    if SpecW < FSpectrum.FitWidth(S(SpectrumMinW)) then
      FSqueezed := True
    else
    begin
      { the height it has at the default banner height with every line
        shown (at most SpectrumMaxH): smaller below that height in step with
        it, so it does not grow when a line makes room; taller above it, up
        to SpectrumMaxH }
      SpecMax := MaxH - S(10) - (BotY - SpecFoot) - TextFoot(TopY, 1, True, True, Length(FPeople) > 0) - S(10);
      SpecMax := Math.Max(S(SpectrumMinH), Math.Min(S(SpectrumMaxH), SpecMax));
      if H > MaxH then SpecMax := Math.Min(S(SpectrumMaxH), SpecMax + (H - MaxH));
      SpecH := Math.Min(SpecFoot - TextBot - S(10),
        Round(S(SpectrumMinH) + (SpecMax - S(SpectrumMinH)) * R));
      if SpecRoomOk and (SpecH >= S(SpectrumMinH)) then
      begin
        SpecOn := True;
        FSpectrum.SetBounds(SpecL, SpecFoot - SpecH, SpecW, SpecH);
      end;
    end;
  end;
  FSpectrum.Visible := SpecOn;
end;

{ The column, from its top: cover, title (two lines at the most), album,
  genre, the people, the track line. From its foot: the spectrum, the row of
  the badge, the rate, the source. The cover is as wide as the column while
  the height allows it; the people get what is left. }
procedure TNowPlayingBanner.LayoutColumn;
const
  SEP = '  •  ';
var
  L, R, TextR, Foot, TopY, X, Y, W, I, N, Rows, MinRows, Avail, CoverSz, SpecH, TitleH, AlbumH, LineH, RowH, MetaH,
    SrcH, FootH: Integer;
  FT, FA, F, FR: TGfxFont;
  SpecOn, MetaOn: Boolean;

  function TextH: Integer;
  begin
    Result := TitleH + S(4) + AlbumH;
    if FGenreOn then Inc(Result, S(8) + LineH);
    if MinRows > 0 then Inc(Result, S(8) + MinRows * RowH);
    if MetaOn then Inc(Result, S(8) + MetaH);
  end;

  function Room: Integer;
  begin
    FootH := S(14) + SrcH + S(2) + SrcH + S(8) + S(28);
    if SpecOn then Inc(FootH, S(10) + SpecH);
    Result := Foot - TopY - S(16) - TextH - FootH;
  end;

  procedure AddSource(const T: string);
  begin
    if T = '' then Exit;
    if FSourceText = '' then FSourceText := T
    else if TextWidth(FSourceText + SEP + T, UIFont(FontPx(11))) <= TextR - L then
      FSourceText := FSourceText + SEP + T;
  end;

begin
  L := S(EdgeW);
  R := Width - S(EdgeW);
  TopY := S(EdgeW);
  Foot := Height - S(16);
  SpecOn := FShowMeter and FWantSpectrum;
  FSqueezed := False;
  FMeter.Visible := FShowMeter and not FWantSpectrum;
  TextR := R;
  if FMeter.Visible then Dec(TextR, S(MeterW) + S(16));
  FT := UITitleFont(FontPx(16));
  FA := UIFont(FontPx(13), True);
  F := UIFont(FontPx(12));
  FR := RoleFont;
  TitleH := Ceil(FT.LineHeight);
  if TextHeightWrapped(FTitle, FT, TextR - L) > TitleH * 1.5 then TitleH := Ceil(2 * FT.LineHeight);
  if FAlbum <> '' then AlbumH := Ceil(FA.LineHeight) else AlbumH := 0;
  LineH := Ceil(F.LineHeight);
  RowH := LineH + S(3);
  MetaH := Ceil(UIFont(FontPx(10)).LineHeight);
  SrcH := Ceil(UIFont(FontPx(11)).LineHeight) + S(2);
  N := Length(FPeople);
  FGenreOn := FGenre <> '';
  MetaOn := FMeta <> '';
  MinRows := Math.Min(N, 2);
  SpecH := S(ColSpectrumH);
  FootH := 0;
  { what gives way in a low window, in this order }
  W := Math.Min(R - L, S(ColCoverMin));
  if Room < W then SpecH := S(ColSpectrumLowH);
  if Room < W then MinRows := 0;
  if Room < W then FGenreOn := False;
  if Room < W then MetaOn := False;
  if Room < W then SpecOn := False;
  Avail := Room;
  FPeopleOn := MinRows > 0;
  CoverSz := EnsureRange(Avail, S(48), Math.Max(S(48), R - L));
  X := L + (R - L - CoverSz) div 2;
  FRects[bhCover] := Rect(X, TopY, X + CoverSz, TopY + CoverSz);
  { the text }
  Y := TopY + CoverSz + S(16);
  if FMeter.Visible then FMeter.SetBounds(R - S(MeterW), Y, S(MeterW), Math.Max(1, Foot - Y));
  FTitleRect := Rect(L, Y, TextR, Y + TitleH);
  Inc(Y, TitleH + S(4));
  if FAlbum <> '' then
    FRects[bhAlbum] := Rect(L, Y, L + Math.Min(Ceil(TextWidth(FAlbum, FA)), TextR - L), Y + AlbumH);
  Inc(Y, AlbumH);
  FGenreRect := Rect(0, 0, 0, 0);
  if FGenreOn then
  begin
    Inc(Y, S(8));
    FGenreRect := Rect(L, Y, TextR, Y + LineH);
    Inc(Y, LineH);
  end;
  { one person a line, as many as there is room for, then "+n more" }
  FShowRoles := True;
  if FPeopleOn then
  begin
    Inc(Y, S(8));
    I := Foot - FootH - Y;
    if MetaOn then Dec(I, S(8) + MetaH);
    Rows := EnsureRange(I div RowH, MinRows, N);
    if Rows < N then FShownArtists := Math.Max(1, Rows - 1) else FShownArtists := N;
    SetLength(FArtistRects, FShownArtists);
    for I := 0 to FShownArtists - 1 do
    begin
      W := Ceil(TextWidth(FPeople[I].Name, F));
      if FPeople[I].Roles <> '' then W := W + S(RoleGap) + Ceil(TextWidth(FPeople[I].Roles, FR));
      FArtistRects[I] := Rect(L, Y, Math.Min(L + W, TextR), Y + LineH);
      Inc(Y, RowH);
    end;
    if FShownArtists < N then
    begin
      FRects[bhMoreArtists] := Rect(L, Y, L + Ceil(TextWidth(MoreText, F)), Y + LineH);
      Inc(Y, RowH);
    end;
  end;
  FMetaRect := Rect(0, 0, 0, 0);
  if MetaOn then
  begin
    Inc(Y, S(8));
    FMetaRect := Rect(L, Y, TextR, Y + MetaH);
    Inc(Y, MetaH);
  end;
  FTextL := L;
  FTextR := TextR;
  FTextBottom := Y;
  { the foot, upwards }
  Y := Foot;
  if SpecOn then
  begin
    W := FSpectrum.FitWidth(R - L);
    FSpectrum.SetBounds(L, Y - SpecH, W, SpecH);
    Dec(Y, SpecH + S(10));
  end;
  FSpectrum.Visible := SpecOn;
  Dec(Y, S(28));
  if FPlaying then
  begin
    X := L;
    if FBadge <> bbNone then
    begin
      W := Ceil(TextWidth(BADGE_TITLE, UIFont(11.5, True))) + S(26);
      FRects[bhBadge] := Rect(X, Y + S(4), X + W, Y + S(24));
      Inc(X, W + S(10));
    end
    else Dec(X, S(5));       // the first icon on the text's edge
    if FHasBooklet then
    begin
      FRects[bhBooklet] := Rect(X, Y, X + S(28), Y + S(28));
      Inc(X, S(32));
    end;
    FRects[bhHeart] := Rect(X, Y, X + S(28), Y + S(28));
  end;
  Dec(Y, S(8) + SrcH);
  if FRate <> '' then
    FRects[bhRate] := Rect(L, Y, L + Math.Min(TextR - L, Ceil(TextWidth(FRate, UIFont(FontPx(11))))), Y + SrcH);
  Dec(Y, S(2) + SrcH);
  FSourceText := '';
  if FNotice <> '' then AddSource(FNotice)
  else
  begin
    AddSource(FCodec);
    AddSource(FResolution);
    AddSource(FChannels);
  end;
  FSourceRect := Rect(L, Y, TextR, Y + SrcH);
end;

{ the foot of the text column's last line: title, and the album's row (also
  without an album: Layout keeps its room), the genre and the people line
  when asked for }
function TNowPlayingBanner.TextFoot(ATopY: Integer; R: Single; AAlbum, AGenre, APeople: Boolean): Integer;
begin
  Result := ATopY + Ceil(UITitleFont(FontPx(16 - (1 - R) * 6)).LineHeight);
  if AAlbum then
    Result := Result + LineGap + Ceil(UIFont(FontPx(14 - (1 - R) * 4), True).LineHeight);
  if AGenre then
    Result := Result + LineGap + Ceil(UIFont(FontPx(12 - (1 - R) * 3)).LineHeight);
  if APeople then
    Result := Result + LineGap + Ceil(UIFont(FontPx(12)).LineHeight);
end;

{ The space between two text lines: 10. With a larger text size than the
  normal one the lines this height shows would touch the bottom row (the track
  line, the badge): the space is then shared out evenly, 3 at the least. }
function TNowPlayingBanner.LineGap: Integer;
var
  R: Single;
  Step, N, Used, Foot: Integer;
begin
  Result := S(10);
  if FontScale <= 1 then Exit;
  R := Ratio;
  Step := (MaxH - MinH) div 4;
  if Height < MinH + Step then Exit;
  N := 2;
  Used := Ceil(UITitleFont(FontPx(16 - (1 - R) * 6)).LineHeight) + Ceil(UIFont(FontPx(14 - (1 - R) * 4), True).LineHeight);
  if Height >= MinH + Step * 2 then
  begin
    Inc(N);
    Inc(Used, Ceil(UIFont(FontPx(12 - (1 - R) * 3)).LineHeight));
  end;
  if Height >= MinH + Step * 3 then
  begin
    Inc(N);
    Inc(Used, Ceil(UIFont(FontPx(12)).LineHeight));
  end;
  Foot := Math.Min(Height - S(10) - Ceil(MetaFont.LineHeight) - S(2), Height - S(10) - S(24));
  Result := EnsureRange((Foot - S(20) - Used) div N, S(3), Result);
end;

function TNowPlayingBanner.BadgeRowLeftOf: Integer;
var
  HB: TBannerHot;
begin
  Result := Width - S(EdgeW);
  if FMeter.Visible then Result := FMeter.Left - S(20);
  for HB in [bhBadge, bhBooklet, bhHeart] do
    if (FRects[HB].Right > FRects[HB].Left) and (FRects[HB].Left < Result) then
      Result := FRects[HB].Left;
end;

function TNowPlayingBanner.MetaFont: TGfxFont;
begin
  Result := UIFont(FontPx(10 - (1 - Ratio) * 3));
end;

function TNowPlayingBanner.SourceRowTop(I: Integer; AF: TGfxFont): Integer;
var
  R: Single;
  Fs: array[0..3] of TGfxFont;
  K, Y: Integer;
begin
  R := Ratio;
  Fs[0] := UITitleFont(FontPx(16 - (1 - R) * 6));
  Fs[1] := UIFont(FontPx(14 - (1 - R) * 4), True);
  Fs[2] := UIFont(FontPx(12 - (1 - R) * 3));
  Fs[3] := UIFont(FontPx(12));
  I := EnsureRange(I, 0, 3);
  Y := S(20);
  for K := 0 to I - 1 do Inc(Y, Ceil(Fs[K].LineHeight) + LineGap);
  Result := Y + Round(Fs[I].Baseline) - Round(AF.Baseline);
end;

{ the track line is drawn from the top of its box, which ends at the bottom
  row (Height - 10); under its baseline is the room for descenders }
function TNowPlayingBanner.TrackLineFoot: Integer;
var
  F: TGfxFont;
begin
  F := MetaFont;
  Result := Height - S(10) - Ceil(F.LineHeight) - S(2) + Round(F.Baseline);
end;

function TNowPlayingBanner.HotAt(X, Y: Integer; out ArtistIdx: Integer): TBannerHot;
var
  H: TBannerHot;
  I: Integer;
  P: TPoint;
begin
  ArtistIdx := -1;
  P := Point(X, Y);
  for I := 0 to High(FArtistRects) do
    if PtInRect(FArtistRects[I], P) then
    begin
      ArtistIdx := I;
      Exit(bhArtist);
    end;
  for H := Succ(bhNone) to High(TBannerHot) do
    if (H <> bhArtist) and PtInRect(FRects[H], P) then
    begin
      if (H = bhCover) and not FPlaying then Continue;
      Exit(H);
    end;
  Result := bhNone;
end;

procedure TNowPlayingBanner.DoPaint(G: TGfx);
var
  R: Single;
  Step, H, Gap, TopY, BotY, TextL, TextR, InfoL, InfoR, Y, I, RowH: Integer;
  NameW, RoleDY: Integer;
  IsHot: Boolean;
  F, FR, BF: TGfxFont;
  Fg: TARGB;
  Rc: TRect;
  T: string;
  Rows: array[0..3] of string;

begin
  if FCard then
  begin
    G.FillRect(0, 0, Width, Height, clCanvas);
    G.FillRoundGrad(0, 0, Width, Height, S(CARD_RADIUS), GradTop, GradBottom, False);
  end
  else
    PaintBackground(G, 0, 0, Width, Height);
  H := Height;
  R := Ratio;
  Gap := LineGap;
  Step := (MaxH - MinH) div 4;
  TopY := S(20);
  BotY := H - S(10);
  { cover }
  Rc := FRects[bhCover];
  if FCover <> nil then
  begin
    G.FillRound(Rc.Left + S(2), Rc.Top + S(3), Rc.Right - Rc.Left, Rc.Bottom - Rc.Top, S(8), WithAlpha($FF000000, 60));
    G.DrawBitmapCover(FCover, Rc.Left, Rc.Top, Rc.Right - Rc.Left, Rc.Bottom - Rc.Top, S(8));
  end
  else
    DrawAppLogo(G, Rc.Left, Rc.Top, Rc.Right - Rc.Left, True);
  if FPlaying and (FHot = bhCover) then
    G.StrokeRound(Rc.Left, Rc.Top, Rc.Right - Rc.Left, Rc.Bottom - Rc.Top, S(8), SF(1.5), WithAlpha(clText, 120));
  if FColumn then
  begin
    PaintColumn(G);
    PaintMarks(G);
    Exit;
  end;
  { columns }
  InfoR := Width - S(EdgeW);
  if FMeter.Visible then InfoR := FMeter.Left - S(20);
  TextL := FRects[bhCover].Right + S(20);
  InfoL := InfoR - InfoColumnW(R, InfoR, TextL);
  TextR := InfoL - S(12);
  { title }
  Y := TopY;
  F := UITitleFont(FontPx(16 - (1 - R) * 6));
  G.Text(FTitle, TextL, Y, TextR - TextL, Ceil(F.LineHeight) + S(2), F, clText, 0, 0);
  Inc(Y, Ceil(F.LineHeight) + Gap);
  { album }
  if H >= MinH + Step then
  begin
    F := UIFont(FontPx(14 - (1 - R) * 4), True);
    if FAlbum <> '' then
    begin
      if FHot = bhAlbum then Fg := clAccentText else Fg := clText;
      G.Text(FAlbum, TextL, Y, TextR - TextL, Ceil(F.LineHeight) + S(2), F, Fg, 0, 0);
      if FHot = bhAlbum then
        G.FillRect(FRects[bhAlbum].Left, FRects[bhAlbum].Bottom - S(1), FRects[bhAlbum].Right - FRects[bhAlbum].Left, SF(1.2), Fg);
    end;
    Inc(Y, Ceil(F.LineHeight) + Gap);
  end;
  { genre }
  if FGenreOn then
  begin
    F := UIFont(FontPx(12 - (1 - R) * 3));
    G.Text(FGenre, TextL, Y, TextR - TextL, Ceil(F.LineHeight) + S(2), F, clTextDim, 0, 0);
    Inc(Y, Ceil(F.LineHeight) + Gap);
  end;
  { artists }
  if Length(FArtistRects) > 0 then
  begin
    F := UIFont(FontPx(12));
    FR := RoleFont;
    { the smaller role text stands on the line of the names }
    RoleDY := Round((F.LineHeight - FR.LineHeight) * 0.8);
    for I := 0 to High(FArtistRects) do
    begin
      Rc := FArtistRects[I];
      IsHot := (FHot = bhArtist) and (FHotArtist = I);
      Fg := IfC(IsHot, clAccentText, clText);
      NameW := Math.Min(Rc.Right - Rc.Left, Ceil(TextWidth(FPeople[I].Name, F)));
      G.Text(FPeople[I].Name, Rc.Left, Rc.Top, NameW + S(2), Rc.Bottom - Rc.Top + S(2), F, Fg, 0, 0);
      if IsHot then G.FillRect(Rc.Left, Rc.Bottom - S(1), NameW, SF(1.2), Fg);
      if FShowRoles and (FPeople[I].Roles <> '') then
        G.Text(FPeople[I].Roles, Rc.Left + NameW + S(RoleGap), Rc.Top + RoleDY,
          Rc.Right - Rc.Left - NameW - S(RoleGap) + S(2), Rc.Bottom - Rc.Top + S(2), FR, clTextDim, 0, 0);
      if (I < High(FArtistRects)) or (FShownArtists < Length(FPeople)) then
        G.Text(' • ', Rc.Right + S(2), Rc.Top, S(30), Rc.Bottom - Rc.Top + S(2), F, clTextDim, 0, 0);
    end;
    Rc := FRects[bhMoreArtists];
    if Rc.Right > Rc.Left then
    begin
      Fg := IfC(FHot = bhMoreArtists, clAccentText, clTextDim);
      G.Text(MoreText, Rc.Left, Rc.Top, Rc.Right - Rc.Left + S(4), Rc.Bottom - Rc.Top + S(2), F, Fg, 0, 0);
      if FHot = bhMoreArtists then G.FillRect(Rc.Left, Rc.Bottom - S(1), Rc.Right - Rc.Left, SF(1.2), Fg);
    end;
  end;
  { meta line, at the bottom of the text column }
  if (FMeta <> '') and (H >= MinH + Step div 2) then
  begin
    F := MetaFont;
    G.Text(FMeta, TextL, BotY - Ceil(F.LineHeight) - S(2), TextR - TextL, Ceil(F.LineHeight) + S(2), F, clTextDim, 0, 0);
  end;
  { source column }
  F := UIFont(FontPx(12 - (1 - R) * 3));
  RowH := Math.Max(S(20), Round(F.LineHeight * 1.45));
  if FNotice <> '' then Rows[0] := FNotice else Rows[0] := FCodec;
  Rows[1] := '';
  Rows[2] := '';
  Rows[3] := '';
  if H >= MinH + Step then Rows[1] := FResolution;
  if H >= MinH + Step * 2 then Rows[2] := FChannels;
  for I := 0 to 2 do
  begin
    T := Rows[I];
    if T = '' then Continue;
    if (I = 0) and (FNotice = '') then
    begin
      BF := UIFont(FontPx(12 - (1 - R) * 3), True);
      G.Text(T, InfoL, SourceRowTop(I, BF), InfoR - InfoL, RowH, BF, clText, 2, 0);
    end
    else
      G.Text(T, InfoL, SourceRowTop(I, F), InfoR - InfoL, RowH, F, clTextDim, 2, 0);
  end;
  Rc := FRects[bhRate];
  if Rc.Right > Rc.Left then
  begin
    if FHot = bhRate then Fg := clAccentText else Fg := clTextDim;
    G.Text(FRate, InfoL, Rc.Top, InfoR - InfoL, RowH, F, Fg, 2, 0);
    if FHot = bhRate then G.FillRect(Rc.Left, Rc.Top + Ceil(F.LineHeight) - S(1), Rc.Right - Rc.Left, SF(1.2), Fg);
  end;
  PaintMarks(G);
end;

{ the lines of the column, each in its place (LayoutColumn) }
procedure TNowPlayingBanner.PaintColumn(G: TGfx);
var
  F, FR: TGfxFont;
  I, NameW, RoleX, RoleDY: Integer;
  Rc: TRect;

  { a line that is clicked: in the accent colour and underlined under the pointer }
  procedure Link(const T: string; const R: TRect; AFont: TGfxFont; AHot: Boolean; AColor: TARGB);
  begin
    if R.Right <= R.Left then Exit;
    if AHot then AColor := clAccentText;
    G.Text(T, R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top + S(2), AFont, AColor, 0, 0);
    if AHot then
      G.FillRect(R.Left, R.Top + Ceil(AFont.LineHeight) - S(1), R.Right - R.Left, SF(1.2), AColor);
  end;

begin
  G.Text(FTitle, FTitleRect.Left, FTitleRect.Top, FTitleRect.Right - FTitleRect.Left,
    FTitleRect.Bottom - FTitleRect.Top + S(1), UITitleFont(FontPx(16)), clText, 0, 0, tfWrap);
  Link(FAlbum, FRects[bhAlbum], UIFont(FontPx(13), True), FHot = bhAlbum, clText);
  F := UIFont(FontPx(12));
  G.Text(FGenre, FGenreRect.Left, FGenreRect.Top, FGenreRect.Right - FGenreRect.Left,
    FGenreRect.Bottom - FGenreRect.Top + S(2), F, clTextDim, 0, 0);
  FR := RoleFont;
  RoleDY := Round(F.Baseline - FR.Baseline);
  for I := 0 to High(FArtistRects) do
  begin
    Rc := FArtistRects[I];
    NameW := Math.Min(Rc.Right - Rc.Left, Ceil(TextWidth(FPeople[I].Name, F)));
    Link(FPeople[I].Name, Rect(Rc.Left, Rc.Top, Rc.Left + NameW, Rc.Bottom), F, (FHot = bhArtist) and (FHotArtist = I), clText);
    RoleX := Rc.Left + NameW + S(RoleGap);
    if (FPeople[I].Roles <> '') and (Rc.Right - RoleX > S(16)) then
      G.Text(FPeople[I].Roles, RoleX, Rc.Top + RoleDY, Rc.Right - RoleX, Rc.Bottom - Rc.Top + S(2), FR, clTextDim, 0, 0);
  end;
  if FRects[bhMoreArtists].Right > 0 then
    Link(MoreText, FRects[bhMoreArtists], F, FHot = bhMoreArtists, clTextDim);
  G.Text(FMeta, FMetaRect.Left, FMetaRect.Top, FMetaRect.Right - FMetaRect.Left,
    FMetaRect.Bottom - FMetaRect.Top + S(2), UIFont(FontPx(10)), clTextDim, 0, 0);
  F := UIFont(FontPx(11));
  G.Text(FSourceText, FSourceRect.Left, FSourceRect.Top, FSourceRect.Right - FSourceRect.Left,
    FSourceRect.Bottom - FSourceRect.Top + S(2), F, clText, 0, 0);
  Link(FRate, FRects[bhRate], F, FHot = bhRate, clTextDim);
end;

{ badge, booklet, heart }
procedure TNowPlayingBanner.PaintMarks(G: TGfx);
var
  Rc: TRect;
  C: TARGB;

  procedure HotBack(HB: TBannerHot);
  var
    RR: TRect;
  begin
    RR := FRects[HB];
    if FHot = HB then
      G.FillRound(RR.Left, RR.Top, RR.Right - RR.Left, RR.Bottom - RR.Top, S(6), WithAlpha(clText, 22));
  end;

begin
  Rc := FRects[bhBadge];
  if Rc.Right > Rc.Left then
  begin
    if FBadge = bbBitPerfect then C := clGood else C := clWarn;
    G.FillRound(Rc.Left, Rc.Top, Rc.Right - Rc.Left, Rc.Bottom - Rc.Top, (Rc.Bottom - Rc.Top) / 2,
      Blend(GradBottom, C, IfThen(FHot = bhBadge, 0.30, 0.18)));
    { a tick or a dot: the state does not rest on the colour alone }
    if FBadge = bbBitPerfect then DrawIcon(G, icCheck, Rc.Left + S(11), (Rc.Top + Rc.Bottom) / 2, S(11), C)
    else G.FillCircle(Rc.Left + S(11), (Rc.Top + Rc.Bottom) / 2, SF(3.2), C);
    G.Text(BADGE_TITLE, Rc.Left + S(19), Rc.Top, Rc.Right - Rc.Left - S(22), Rc.Bottom - Rc.Top, UIFont(11.5, True), C, 0, 1);
  end;
  Rc := FRects[bhBooklet];
  if Rc.Right > Rc.Left then
  begin
    HotBack(bhBooklet);
    DrawIcon(G, icBook, (Rc.Left + Rc.Right) / 2, (Rc.Top + Rc.Bottom) / 2, S(18), IfC(FHot = bhBooklet, clText, clTextDim));
  end;
  Rc := FRects[bhHeart];
  if Rc.Right > Rc.Left then
  begin
    HotBack(bhHeart);
    if FFavorite then DrawIcon(G, icHeartFill, (Rc.Left + Rc.Right) / 2, (Rc.Top + Rc.Bottom) / 2, S(18), clAccentText)
    else DrawIcon(G, icHeart, (Rc.Left + Rc.Right) / 2, (Rc.Top + Rc.Bottom) / 2, S(18), IfC(FHot = bhHeart, clText, clTextDim));
  end;
end;

procedure TNowPlayingBanner.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  H: TBannerHot;
  A: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  H := HotAt(X, Y, A);
  if (H <> FHot) or (A <> FHotArtist) then
  begin
    FHot := H;
    FHotArtist := A;
    if H = bhNone then Cursor := crDefault else Cursor := crHandPoint;
    Invalidate;
  end;
end;

procedure TNowPlayingBanner.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  A: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button = mbLeft then FDown := HotAt(X, Y, A) else FDown := bhNone;
  if (Button = mbRight) and Assigned(FOnContext) then FOnContext(Self, ClientToScreen(Point(X, Y)));
end;

procedure TNowPlayingBanner.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  H: TBannerHot;
  A: Integer;
  Rc: TRect;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  H := HotAt(X, Y, A);
  if (H = bhNone) or (H <> FDown) then
  begin
    FDown := bhNone;
    Exit;
  end;
  FDown := bhNone;
  Rc := FRects[H];
  case H of
    bhCover: if Assigned(FOnCover) then FOnCover(Self);
    bhAlbum: if Assigned(FOnAlbum) then FOnAlbum(Self);
    bhArtist: if Assigned(FOnArtist) and (A >= 0) and (A < Length(FPeople)) then FOnArtist(Self, FPeople[A].Name);
    bhMoreArtists: if Assigned(FOnMoreArtists) then FOnMoreArtists(Self, ClientToScreen(Point(Rc.Left, Rc.Bottom + S(4))));
    bhRate: if Assigned(FOnRate) then FOnRate(Self, ClientToScreen(Point(Rc.Left, Rc.Bottom + S(4))));
    bhBadge: if Assigned(FOnBadge) then FOnBadge(Self, ClientToScreen(Point(Rc.Left, Rc.Bottom + S(4))));
    bhHeart: if Assigned(FOnHeart) then FOnHeart(Self);
    bhBooklet: if Assigned(FOnBooklet) then FOnBooklet(Self);
  end;
end;

procedure TNowPlayingBanner.MouseLeave;
begin
  inherited MouseLeave;
  FHot := bhNone;
  FHotArtist := -1;
  Cursor := crDefault;
  Invalidate;
end;

end.
