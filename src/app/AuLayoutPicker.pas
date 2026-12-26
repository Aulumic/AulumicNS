unit AuLayoutPicker;

{ ==============================================================================
  AulumicNS - AuLayoutPicker
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The layouts of the main window, and the control of Preferences that shows
  them: a small line drawing of each with its name below. The chosen one has
  a frame in the accent colour and a dot before its name (one of a group).

  A layout is stored by its number (LAYOUT_*): a new one gets the next number
  and its place in LAYOUT_ORDER, the order in which they are shown.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, LCLType, AuGfx, AuTheme, AuIcons, AuControls, AuMenus;

const
  LAYOUT_CLASSIC = 0;    // the banner at the top, the transport bar at the bottom
  LAYOUT_TOP_BAR = 1;    // the transport bar below the banner
  LAYOUT_COVER_COLUMN = 2;   // the banner as a column at the right (Classic in a narrow window)
  LAYOUT_LAST = LAYOUT_COVER_COLUMN;

  { narrower than this (unscaled) the window has no room for the column }
  COVER_COLUMN_MIN_WINDOW = 1000;
  { ... and with the library as a rail }
  COVER_COLUMN_MIN_WITH_RAIL = 840;

  LAYOUT_ORDER: array[0..LAYOUT_LAST] of Integer = (LAYOUT_CLASSIC, LAYOUT_COVER_COLUMN, LAYOUT_TOP_BAR);
  LAYOUT_NAMES: array[0..LAYOUT_LAST] of string = ('Classic', 'Top bar', 'Cover column');

  LayoutPickerHeight = 120;    // unscaled

type
  TLayoutPicker = class(TAuControl)
  private
    FLayout, FHoverIdx: Integer;
    FRail: Boolean;
    FOnChange: TNotifyEvent;
    procedure SetRail(V: Boolean);
    procedure SetLayout(V: Integer);
    function PlaceOf(ALayout: Integer): Integer;
    function ItemAt(X: Integer): Integer;
    procedure DrawLayout(G: TGfx; ALayout: Integer; X, Y, W, H: Single; AInk, AFill: TARGB);
  protected
    procedure DoPaint(G: TGfx); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    { the place of an item, in pixels of the control }
    function ItemRect(APlace: Integer): TRect;
    { the chosen layout, LAYOUT_* }
    property Layout: Integer read FLayout write SetLayout;
    { the drawings show the library as a rail }
    property Rail: Boolean read FRail write SetRail;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

{ the layout a window of that width (in pixels) gets with the setting ASetting;
  ARail: the library is a rail }
function LayoutForWidth(ASetting, AWidth: Integer; ARail: Boolean = False): Integer;

{ The entries of a Layout menu, in the order of LAYOUT_ORDER: the setting
  ASetting has the dot, and a layout that a window of that width has no room
  for says so. AClick finds the layout in the Tag of its sender. }
procedure FillLayoutMenu(AMenu: TAuMenu; ASetting, AWidth: Integer; ARail: Boolean; AClick: TNotifyEvent);

implementation

const
  ItemW = 145;      // a quarter of a row of Preferences, with the gaps
  ItemGap = 12;

function LayoutForWidth(ASetting, AWidth: Integer; ARail: Boolean): Integer;
var
  Least: Integer;
begin
  Result := ASetting;
  if ARail then Least := COVER_COLUMN_MIN_WITH_RAIL else Least := COVER_COLUMN_MIN_WINDOW;
  if (Result = LAYOUT_COVER_COLUMN) and (AWidth < S(Least)) then Result := LAYOUT_CLASSIC;
end;

procedure FillLayoutMenu(AMenu: TAuMenu; ASetting, AWidth: Integer; ARail: Boolean; AClick: TNotifyEvent);
var
  I, L: Integer;
  Name: string;
  It: TAuMenuItem;
begin
  AMenu.Clear;
  for I := 0 to High(LAYOUT_ORDER) do
  begin
    L := LAYOUT_ORDER[I];
    Name := LAYOUT_NAMES[L];
    if LayoutForWidth(L, AWidth, ARail) <> L then Name := Name + ' (window too narrow)';
    It := AMenu.Add(Name, AClick, icNone, '', L);
    It.Tag := L;
    It.Radio := True;
    It.Checked := L = ASetting;
  end;
end;

constructor TLayoutPicker.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  EnterIsDefault := True;
  Height := S(LayoutPickerHeight);
  FHoverIdx := -1;
  TabStop := True;
  FWantKeys := True;
end;

procedure TLayoutPicker.SetLayout(V: Integer);
begin
  if (V < 0) or (V > LAYOUT_LAST) or (V = FLayout) then Exit;
  FLayout := V;
  Invalidate;
  if Assigned(FOnChange) then FOnChange(Self);
end;

procedure TLayoutPicker.SetRail(V: Boolean);
begin
  if V = FRail then Exit;
  FRail := V;
  Invalidate;
end;

function TLayoutPicker.PlaceOf(ALayout: Integer): Integer;
begin
  for Result := 0 to High(LAYOUT_ORDER) do
    if LAYOUT_ORDER[Result] = ALayout then Exit;
  Result := 0;
end;

function TLayoutPicker.ItemRect(APlace: Integer): TRect;
begin
  Result.Left := S(APlace * (ItemW + ItemGap));
  Result.Top := 0;
  Result.Right := Result.Left + S(ItemW);
  Result.Bottom := Height;
end;

function TLayoutPicker.ItemAt(X: Integer): Integer;
var
  R: TRect;
begin
  for Result := 0 to High(LAYOUT_ORDER) do
  begin
    R := ItemRect(Result);
    if (X >= R.Left) and (X < R.Right) then Exit;
  end;
  Result := -1;
end;

{ the parts of the window as outlines; the one with the playing track filled }
procedure TLayoutPicker.DrawLayout(G: TGfx; ALayout: Integer; X, Y, W, H: Single; AInk, AFill: TARGB);
var
  Gap: Single;

  procedure Part(PX, PY, PW, PH: Single; APlaying: Boolean);
  begin
    if APlaying then G.FillRound(PX, PY, PW, PH, SF(3), AFill);
    G.StrokeRound(PX, PY, PW, PH, SF(3), SF(1.3), AInk);
  end;

  { the library and the playlist side by side }
  procedure Panes(PY, PH: Single; AW: Single);
  var
    LW: Single;
  begin
    if FRail then LW := S(8) else LW := Round(AW * 0.32);
    Part(X, PY, LW, PH, False);
    Part(X + LW + Gap, PY, AW - LW - Gap, PH, False);
  end;

  procedure Buttons(CX, CY: Single);
  begin
    G.FillCircle(CX - SF(9), CY, SF(1.8), AInk);
    G.FillCircle(CX, CY, SF(3.2), AInk);
    G.FillCircle(CX + SF(9), CY, SF(1.8), AInk);
  end;

var
  TopH, BarH, BarY, ColW: Single;
begin
  Gap := S(4);
  TopH := Round(H * 0.26);
  BarH := Round(H * 0.17);
  if ALayout = LAYOUT_COVER_COLUMN then
  begin
    ColW := Round(W * 0.3);
    Panes(Y, H - BarH - Gap, W - ColW - Gap);
    Part(X + W - ColW, Y, ColW, H - BarH - Gap, True);
    { the cover in it }
    G.StrokeRound(X + W - ColW + S(5), Y + S(5), ColW - S(10), ColW - S(10), SF(2), SF(1.3), AInk);
    Part(X, Y + H - BarH, W, BarH, False);
    Buttons(X + W / 2, Y + H - BarH / 2);
    Exit;
  end;
  Part(X, Y, W, TopH, True);
  if ALayout = LAYOUT_TOP_BAR then BarY := Y + TopH + Gap
  else BarY := Y + H - BarH;
  Part(X, BarY, W, BarH, False);
  Buttons(X + W / 2, BarY + BarH / 2);
  if ALayout = LAYOUT_TOP_BAR then Panes(BarY + BarH + Gap, H - TopH - BarH - 2 * Gap, W)
  else Panes(Y + TopH + Gap, H - TopH - BarH - 2 * Gap, W);
end;

procedure TLayoutPicker.DoPaint(G: TGfx);
var
  I, L: Integer;
  R: TRect;
  Ink, Fill, Frame: TARGB;
  CX, CY, TW, X0, NameH: Single;
  On_: Boolean;
  F: TGfxFont;
begin
  G.FillRect(0, 0, Width, Height, EffBack);
  F := UIFont(13);
  NameH := S(30);
  for I := 0 to High(LAYOUT_ORDER) do
  begin
    L := LAYOUT_ORDER[I];
    On_ := L = FLayout;
    R := ItemRect(I);
    if On_ then
    begin
      Ink := clAccentText;
      Frame := clAccentText;
      G.FillRound(R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, S(9), Blend(EffBack, clAccent, 0.08));
    end
    else
    begin
      Ink := clTextDim;
      if I = FHoverIdx then Frame := clInputLineHi else Frame := clBorderHi;
    end;
    Fill := WithAlpha(Ink, $38);
    G.StrokeRound(R.Left, R.Top, R.Right - R.Left, R.Bottom - R.Top, S(9), SF(IfThen(On_, 2, 1)), Frame);
    if On_ and ShowFocus then
      G.StrokeRound(R.Left + S(4), R.Top + S(4), R.Right - R.Left - S(8), R.Bottom - R.Top - S(8), S(6), SF(1.2), clText);
    DrawLayout(G, L, R.Left + S(12), R.Top + S(12), R.Right - R.Left - S(24),
      R.Bottom - R.Top - S(12) - NameH - S(4), Ink, Fill);
    { the dot of one of a group, and the name }
    TW := TextWidth(LAYOUT_NAMES[L], F);
    CX := (R.Left + R.Right) / 2;
    CY := R.Bottom - NameH / 2 - S(2);
    X0 := CX - (S(20) + TW) / 2;
    G.StrokeCircle(X0 + S(6), CY, SF(5.5), SF(1.4), Ink);
    if On_ then G.FillCircle(X0 + S(6), CY, SF(2.8), Ink);
    G.Text(LAYOUT_NAMES[L], X0 + S(20), CY - NameH / 2, TW + S(4), NameH, F, clText, 0, 1);
  end;
end;

procedure TLayoutPicker.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  I := ItemAt(X);
  if I >= 0 then Layout := LAYOUT_ORDER[I];
end;

procedure TLayoutPicker.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  I := ItemAt(X);
  if I = FHoverIdx then Exit;
  FHoverIdx := I;
  Invalidate;
end;

procedure TLayoutPicker.MouseLeave;
begin
  inherited MouseLeave;
  FHoverIdx := -1;
  Invalidate;
end;

procedure TLayoutPicker.KeyDown(var Key: Word; Shift: TShiftState);
var
  I: Integer;
begin
  inherited KeyDown(Key, Shift);
  I := PlaceOf(FLayout);
  case Key of
    VK_LEFT, VK_UP: Dec(I);
    VK_RIGHT, VK_DOWN: Inc(I);
  else
    Exit;
  end;
  Key := 0;
  if (I >= 0) and (I <= High(LAYOUT_ORDER)) then Layout := LAYOUT_ORDER[I];
end;

end.
