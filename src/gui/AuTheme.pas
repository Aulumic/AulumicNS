unit AuTheme;

{ ==============================================================================
  AulumicNS - AuTheme
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Colour palette (dark / light; six accents, the accent of Windows and a
  custom one made from a hue), DPI scaling, fonts and the
  theme-change broadcast. Controls never cache colours: they read the
  palette variables while painting, so a theme switch only needs a repaint.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, SysUtils, Classes, Graphics, Forms, Controls, ExtCtrls, Registry, AuGfx;

type
  { A timer whose handler runs at the scaling of the window its owner (a
    control or a form) is on. A timer does not run inside a message of that
    window, so S() would take the scaling of whichever window of the program
    handled a message last. }
  TAuTimer = class(TTimer)
  protected
    procedure DoOnTimer; override;
  end;

  TAuThemeMode = (tmDark, tmLight, tmSystem);

  { colour roles - used by controls that store a colour so that a theme switch
    re-maps them automatically }
  TAuRole = (crInherit, crBg, crPanel, crSurface, crCard, crInput, crHover, crPressed,
    crBorder, crText, crTextDim, crTextFaint, crAccent, crSelection, crGood, crBad, crWarn, crCanvas);

var
  clBg: TARGB;          // content background
  { the floating look: the parts of a window as cards on clCanvas, and lists
    with round corners. A window made of cards asks for it when it is made }
  CardsOn: Boolean = False;
  clCanvas: TARGB;      // behind the panes that are cards (one step from every card)
  clPanel: TARGB;       // navigation rail / side panels
  clSurface: TARGB;     // player bar
  clCard: TARGB;        // cards, popups, menus
  clInput: TARGB;       // edit boxes, combo boxes
  { the outline of an input (and under the pointer): stronger than clBorder, so
    an input stands out on a card as well as on the page }
  clInputLine: TARGB;
  clInputLineHi: TARGB;
  clHover: TARGB;
  clPressed: TARGB;
  clBorder: TARGB;
  clBorderHi: TARGB;
  clText: TARGB;
  clTextDim: TARGB;
  clTextFaint: TARGB;
  clAccent: TARGB;
  clAccentHi: TARGB;    // hover of accent fills
  clAccentLo: TARGB;    // pressed accent fill
  clAccentText: TARGB;  // accent coloured text / icons (readable on clBg)
  clOnAccent: TARGB;    // text drawn on an accent fill
  clSelection: TARGB;
  clSelectionDim: TARGB; // selection of an unfocused list
  clTextSelection: TARGB; // behind selected text in an input field
  clGood: TARGB;
  clBad: TARGB;
  clWarn: TARGB;
  clShadow: TARGB;
  clThumb: TARGB;       // scroll bar thumb
  clThumbHi: TARGB;

  ThemeMode: TAuThemeMode = tmDark;
  ThemeIsDark: Boolean = True;
  AccentIndex: Integer = 0;
  { True while the user navigates with the keyboard: focus rings are only
    drawn then (like :focus-visible in a browser) }
  KeyboardCues: Boolean = False;

type
  { What is kept of a window from one opening to the next (TAuForm.RememberIn).
    W, H: its size in 96-DPI units, as TAuForm.SizeToRemember gives it (0 =
    none kept); Left, Top: its top left corner in pixels (WINDOW_NO_PLACE =
    none kept). }
  TAuWindowMemory = record
    W, H, Left, Top: Integer;
  end;
  PAuWindowMemory = ^TAuWindowMemory;
  TWorkAreas = array of TRect;

const
  WINDOW_NO_PLACE = -1;
  { a floating card (unscaled): its corners, how far its contents stay from
    its edges - at least 0.3 of the radius, or a square corner of a list
    sticks out of the round one -, and the space between two cards }
  CARD_RADIUS = 10;
  CARD_INSET = 4;
  CARD_GAP = 8;
  AccentCount = 6;
  { six hue families around the colour wheel, pastel in the
    dark theme, chosen to stay apart for colour blindness.
    Checked by simulating protanopia, deuteranopia and
    tritanopia (Machado 2009): the closest two stay >= 8 apart (CIEDE2000)
    - see AccentDark / AccentLight. }
  AccentNames: array[0..AccentCount - 1] of string = ('Blue', 'Mint', 'Yellow', 'Peach', 'Rose', 'Lilac');
  { two more kinds of accent behind the six: the accent colour of Windows,
    and a colour of the user's own, kept as its hue (AccentHue) }
  ACCENT_WINDOWS = AccentCount;
  ACCENT_CUSTOM = AccentCount + 1;
  AccentKinds = AccentCount + 2;
  { the colour profiles: the tint of the backgrounds, lines and dim texts, each
    with one tint for the dark and one for the light theme }
  PROFILE_COUNT = 6;
  ProfileNames: array[0..PROFILE_COUNT - 1] of string = ('Slate', 'Graphite', 'Ocean', 'Walnut', 'Moss', 'Plum');

type
  { answers with the accent colour of Windows; False when there is none }
  TWindowsAccentReader = function(out AColour: TARGB): Boolean;

var
  { the hue of the custom accent in whole degrees, 0 .. 359 (the hue of
    OKLCH: about 30 red, 90 yellow, 145 green, 255 blue, 330 pink); -1 while
    none was picked: choosing the custom accent then takes the hue of the
    accent in use, so the colour does not jump }
  AccentHue: Integer = -1;
  { the colour profile in use, 0 .. PROFILE_COUNT - 1 (SetTheme puts it to work) }
  ColourProfile: Integer = 0;
  { nil: the accent colour is read from the settings of Windows }
  WindowsAccentReader: TWindowsAccentReader = nil;

var
  { DPI used by S() / SF() / UIFont(). Every window keeps its own DPI (its
    PixelsPerInch, per-monitor aware); controls switch CurDpi to the DPI of
    their window before they handle any message, so painting, layout and hit
    testing always use the scale of the monitor the window is on. }
  CurDpi: Integer = 96;
  { > 0: every window uses this DPI instead of the DPI of its monitor
    (screenshot mode of the debug build renders any scaling on any screen) }
  ForcedDpi: Integer = 0;
  { the work area every window opens in, in pixels, for looking at windows as
    another screen shows them; 0 = the real screen }
  ForcedWorkW: Integer = 0;
  ForcedWorkH: Integer = 0;

function S(V: Integer): Integer;
function SF(V: Single): Single;
{ the line width of a focused input's accent ring: whole pixels, so it stays
  crisp (1 at 100 / 125 %, 2 from 150 %, 3 from 300 %) }
function FocusLineW: Single;
function UIScale: Single;
procedure UseDpiOf(C: TControl);
function MonitorDpiAt(X, Y: Integer): Integer;
function WindowDpi(H: HWND): Integer;
{ The work area a new tool window is sized for and the scaling its size is
  divided by: the primary monitor's area and the scaling in use - or, when the
  main window is on a monitor with another scaling than the primary one, that
  monitor's area and scaling. }
procedure OpeningWorkArea(out AWidth, AHeight: Integer; out AScale: Single);
{ the work area of a monitor (ForcedWorkW x ForcedWorkH when that is set) }
function WorkAreaOf(M: TMonitor): TRect;
{ the work areas of the screens that are there now }
function MonitorWorkAreas: TWorkAreas;
{ Whether a window that was at R opens there again. It does not when its screen
  is gone (less than a quarter of the window would be seen) or when it is too
  large for the screen it is on (by more than a tenth) - the window then opens
  with its standard size at its standard place. One that lies across two
  screens and is seen whole is not too large. Without areas (nothing known of
  the screens) the answer is yes. }
function PlaceStillThere(const AAreas: array of TRect; const R: TRect): Boolean;
{ A window's left or top edge as it is stored: the one value that means "no
  place kept" (WINDOW_NO_PLACE) is stored as the pixel beside it. }
function PlaceToStore(AValue: Integer): Integer;
{ the choice OpeningWorkArea makes, from the numbers handed in }
procedure ChooseOpeningArea(APrimaryW, APrimaryH, APrimaryDpi, AMainW, AMainH, AMainDpi: Integer;
  ACurScale: Single; out AWidth, AHeight: Integer; out AScale: Single);
const
  ROW_DENSITY_COMPACT = 0.82;

{ the user's text size (1 = normal), applied by the UIFont functions }
var
  FontScale: Single = 1.0;
  { the row height of the lists (playlist, library tree) as a part of the
    normal one: 1 = normal, ROW_DENSITY_COMPACT = compact rows }
  RowDensity: Single = 1.0;

{ how much wider a place must be for its text at a larger text size than the
  normal one (never narrower: 1 up to the normal size) }
function TextGrowth: Single;
function UIFont(Size: Single = 13; Bold: Boolean = False): TGfxFont;
{ the title of a track or an album where it stands large or as a heading: the
  font Book has a font of its own for it }
function UITitleFont(Size: Single; Bold: Boolean = True): TGfxFont;
function UIFontI(Size: Single = 13): TGfxFont;
function MonoFont(Size: Single = 12; Bold: Boolean = False): TGfxFont;
function ToTColor(C: TARGB): TColor;
function RoleColor(R: TAuRole): TARGB;
function AccentSample(I: Integer): TARGB;
{ the name of an accent kind as menus show it }
function AccentKindName(I: Integer): string;
{ The accent of one kind (the six, ACCENT_WINDOWS, ACCENT_CUSTOM) for the
  dark or the light theme. Without an accent colour in Windows,
  ACCENT_WINDOWS gives the first of the six. }
function AccentColourOf(AKind: Integer; ADark: Boolean): TARGB;
{ An accent of this hue (degrees, any number) for the dark or the light
  theme. Lightness and strength follow the six accents - at the hue of one
  of them the result is that accent -, and the lightness is then moved until
  the colour stands out enough from the theme's background. }
function AccentForHue(AHue: Double; ADark: Boolean): TARGB;
{ The accent of a lightness (0 .. 1), strength and hue of OKLCH: made
  lighter (dark theme) or darker (light theme) until it stands out enough
  from the theme's background, its strength lowered to what a screen shows. }
function AccentOfLightness(ALightness, AStrength, AHue: Double; ADark: Boolean): TARGB;
{ the same for the hue of a colour; a grey gives a grey accent }
function AccentForColour(AColour: TARGB; ADark: Boolean): TARGB;
{ the hue of a colour in whole degrees, 0 .. 359 }
function AccentHueOf(AColour: TARGB): Integer;
{ The accent colour of Windows: from WindowsAccentReader, else from the
  settings of Windows. Kept until RefreshWindowsAccent (SetTheme calls it). }
function WindowsAccentColour(out AColour: TARGB): Boolean;
procedure RefreshWindowsAccent;
{ the accent in the palette Windows keeps (eight colours of four bytes -
  red, green, blue, unused -, light to dark: the fourth is the accent) }
function WindowsAccentFromPalette(const ABytes: array of Byte; out AColour: TARGB): Boolean;
{ the accent in the number the window manager keeps (alpha, blue, green, red) }
function WindowsAccentFromDwm(AValue: Cardinal): TARGB;
function SystemPrefersDark: Boolean;
{ AFade: every window fades from a picture of how it looked (OnThemeChanging);
  without it the new colours are simply painted - for a colour that changes
  many times a second, as while the custom accent's slider is dragged }
procedure SetTheme(AMode: TAuThemeMode; AAccent: Integer; AFade: Boolean = True);
{ the text / icon colour on an accent fill: white or near-black, whichever
  stands out more }
function OnAccentFor(A: TARGB): TARGB;
{ the WCAG contrast of two colours, 1 (the same) .. 21 }
function ContrastOf(A, B: TARGB): Double;
{ The colour behind selected text in an input field: the field's background
  with as much of the accent mixed in as leaves the text on it readable. A
  row of a list is marked with clSelection, a much weaker tint: behind a few
  letters, and on a field that is lighter than the window, that tint is
  hardly seen. }
function TextSelectionFor(ABack, AAccent, AText: TARGB): TARGB;
procedure ApplyTitleBar(H: HWND);

const
  { posted to itself by a window that was shown cloaked (TAuForm, TAuPopup) }
  AUM_UNCLOAK = WM_USER + $2A1;
  { posted to a window when the screen changed: see TAuForm.StayOnScreen }
  AUM_STAYONSCREEN = WM_USER + $2A2;

{ DWM cloaking (Windows 8 and later; nothing on older systems): a cloaked
  window is not drawn by the compositor. Windows are shown cloaked and
  uncloaked once they have painted (PaintAndUncloak), so a dark window never
  shows its empty, white surface first. }
procedure SetWindowCloak(H: HWND; ACloak: Boolean);
{ paints the window and all its controls now, then uncloaks it }
procedure PaintAndUncloak(H: HWND);

var
  { called by SetTheme before the colours change (AuForms
    takes a picture of every window then, to fade over from) }
  OnThemeChanging: TProcedure = nil;

procedure RefreshAllForms;
procedure AddThemeListener(E: TNotifyEvent);
procedure RemoveThemeListener(E: TNotifyEvent);
function HashColor(const Key: string): TARGB;
{ colour choice without the Integer / Int64 overloads of Math.IfThen }
function IfC(Cond: Boolean; A, B: TARGB): TARGB; inline;

implementation

uses
  Math, MultiMon;

function IfC(Cond: Boolean; A, B: TARGB): TARGB; inline;
begin
  if Cond then Result := A else Result := B;
end;

var
  Listeners: array of TNotifyEvent;

const
  { the dark theme: pastel (CIE LCh L 61..88, C 30..42), contrast on the
    background 5.9 .. 13.2; the light theme: the same hues darker, contrast
    on white 3.2 (Yellow) .. 8.1. Closest pair (CIEDE2000) with normal sight
    / protanopia / deuteranopia / tritanopia: dark 20.1 / 11.3 / 8.2 / 11.1,
    light 20.2 / 9.8 / 9.8 / 10.6. }
  AccentDark: array[0..AccentCount - 1] of TARGB = ($FF75A3E1, $FF6CE0BD, $FFF0DC94, $FFECAA81, $FFCD7A98, $FFE2C7FD);
  AccentLight: array[0..AccentCount - 1] of TARGB = ($FF006DCA, $FF069463, $FFB48B07, $FFBE6243, $FF9C466A, $FF584584);

{ the WCAG relative luminance, 0 .. 1 }
function RelLuminance(C: TARGB): Double;

  function Ch(V: Integer): Double;
  begin
    Result := V / 255;
    if Result <= 0.04045 then Result := Result / 12.92
    else Result := Power((Result + 0.055) / 1.055, 2.4);
  end;

begin
  Result := 0.2126 * Ch((C shr 16) and $FF) + 0.7152 * Ch((C shr 8) and $FF) + 0.0722 * Ch(C and $FF);
end;

{ the text / icon colour on an accent fill: white or near-black, whichever
  stands out more (the pastel accents take near-black) }
function OnAccentFor(A: TARGB): TARGB;
var
  L: Double;
begin
  L := RelLuminance(A);
  if 1.05 / (L + 0.05) >= (L + 0.05) / (RelLuminance($FF111317) + 0.05) then Result := $FFFFFFFF
  else Result := $FF111317;
end;

function ContrastOf(A, B: TARGB): Double;
var
  LA, LB: Double;
begin
  LA := RelLuminance(A);
  LB := RelLuminance(B);
  if LA >= LB then Result := (LA + 0.05) / (LB + 0.05)
  else Result := (LB + 0.05) / (LA + 0.05);
end;

{ ---- accents made from a hue ---- }

const
  { the content backgrounds of the two palettes: what an accent must stand
    out from }
  DARK_BG = TARGB($FF111317);
  LIGHT_BG = TARGB($FFFAFAFB);
  { the least contrast of an accent with its background; the weakest of the
    six come to 6.05 (dark) and 3.03 (light) }
  ACCENT_MIN_DARK = 5.9;
  ACCENT_MIN_LIGHT = 3.0;
  ACCENT_L_STEP = 0.004;
  { below this strength a colour counts as a grey: it has no hue to keep }
  ACCENT_GREY_CHROMA = 0.02;

type
  { a colour as lightness (0 .. 1), strength and hue (degrees) of OKLCH }
  TOkLch = record
    L, C, H: Double;
  end;
  TAccentAnchors = array[0..AccentCount - 1] of TOkLch;

var
  AnchorsMade: Boolean = False;
  AnchorsDark, AnchorsLight: TAccentAnchors;   // the six, in the order of their hues
  WinAccentKnown: Boolean = False;
  WinAccentOk: Boolean = False;
  WinAccent: TARGB = 0;

function LinOf(V: Integer): Double;
begin
  Result := V / 255;
  if Result <= 0.04045 then Result := Result / 12.92
  else Result := Power((Result + 0.055) / 1.055, 2.4);
end;

function CubeRoot(X: Double): Double;
begin
  if X <= 0 then Result := 0 else Result := Power(X, 1 / 3);
end;

function ToOkLch(Col: TARGB): TOkLch;
var
  R, G, B, L, M, S, A, BB: Double;
begin
  R := LinOf((Col shr 16) and $FF);
  G := LinOf((Col shr 8) and $FF);
  B := LinOf(Col and $FF);
  L := CubeRoot(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
  M := CubeRoot(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
  S := CubeRoot(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
  Result.L := 0.2104542553 * L + 0.7936177850 * M - 0.0040720468 * S;
  A := 1.9779984951 * L - 2.4285922050 * M + 0.4505937099 * S;
  BB := 0.0259040371 * L + 0.7827717662 * M - 0.8086757660 * S;
  Result.C := Sqrt(A * A + BB * BB);
  if Result.C < 1e-9 then Result.H := 0
  else
  begin
    Result.H := ArcTan2(BB, A) * 180 / Pi;
    if Result.H < 0 then Result.H := Result.H + 360;
  end;
end;

{ the linear red, green and blue of an OKLCH colour; False when one of them
  lies outside what the screen can show }
function OkLchToLinear(const K: TOkLch; out R, G, B: Double): Boolean;
const
  EPS = 0.0005;
var
  A, BB, L, M, S: Double;
begin
  A := K.C * Cos(K.H * Pi / 180);
  BB := K.C * Sin(K.H * Pi / 180);
  L := K.L + 0.3963377774 * A + 0.2158037573 * BB;
  M := K.L - 0.1055613458 * A - 0.0638541728 * BB;
  S := K.L - 0.0894841775 * A - 1.2914855480 * BB;
  L := L * L * L;
  M := M * M * M;
  S := S * S * S;
  R := 4.0767416621 * L - 3.3077115913 * M + 0.2309699292 * S;
  G := -1.2684380046 * L + 2.6097574011 * M - 0.3413193965 * S;
  B := -0.0041960863 * L - 0.7034186147 * M + 1.7076147010 * S;
  Result := (R >= -EPS) and (R <= 1 + EPS) and (G >= -EPS) and (G <= 1 + EPS) and
    (B >= -EPS) and (B <= 1 + EPS);
end;

function ByteOfLinear(X: Double): Cardinal;
begin
  if X <= 0 then Exit(0);
  if X >= 1 then Exit(255);
  if X <= 0.0031308 then X := X * 12.92
  else X := 1.055 * Power(X, 1 / 2.4) - 0.055;
  Result := Cardinal(Round(X * 255));
  if Result > 255 then Result := 255;
end;

{ the colour of the screen for an OKLCH colour; a strength the screen cannot
  show at this lightness and hue is lowered until it can }
function OkLchToColour(K: TOkLch): TARGB;
var
  R, G, B, Lo, Hi: Double;
  I: Integer;
begin
  if not OkLchToLinear(K, R, G, B) then
  begin
    Lo := 0;
    Hi := K.C;
    for I := 1 to 24 do
    begin
      K.C := (Lo + Hi) / 2;
      if OkLchToLinear(K, R, G, B) then Lo := K.C else Hi := K.C;
    end;
    K.C := Lo;
    OkLchToLinear(K, R, G, B);
  end;
  Result := TARGB($FF000000) or (ByteOfLinear(R) shl 16) or (ByteOfLinear(G) shl 8) or ByteOfLinear(B);
end;

procedure MakeAnchors;

  procedure Fill(const ACols: array of TARGB; out AOut: TAccentAnchors);
  var
    I, J: Integer;
    T: TOkLch;
  begin
    for I := 0 to AccentCount - 1 do AOut[I] := ToOkLch(ACols[I]);
    for I := 1 to AccentCount - 1 do
    begin
      T := AOut[I];
      J := I - 1;
      while (J >= 0) and (AOut[J].H > T.H) do
      begin
        AOut[J + 1] := AOut[J];
        Dec(J);
      end;
      AOut[J + 1] := T;
    end;
  end;

begin
  if AnchorsMade then Exit;
  Fill(AccentDark, AnchorsDark);
  Fill(AccentLight, AnchorsLight);
  AnchorsMade := True;
end;

{ lightness and strength at a hue: those of the two accents it lies between,
  by its distance to each }
procedure AnchorAt(AHue: Double; ADark: Boolean; out L, C: Double);
var
  I, J: Integer;
  Span, T: Double;
  A: ^TAccentAnchors;
begin
  MakeAnchors;
  if ADark then A := @AnchorsDark else A := @AnchorsLight;
  { the first accent at or above the hue; before the first and behind the
    last it lies between the last and the first, around the circle }
  J := 0;
  while (J < AccentCount) and (A^[J].H < AHue) do Inc(J);
  if J = AccentCount then J := 0;
  I := (J + AccentCount - 1) mod AccentCount;
  Span := A^[J].H - A^[I].H;
  if Span <= 0 then Span := Span + 360;
  T := AHue - A^[I].H;
  if T < 0 then T := T + 360;
  T := T / Span;
  L := A^[I].L + (A^[J].L - A^[I].L) * T;
  C := A^[I].C + (A^[J].C - A^[I].C) * T;
end;

{ the accent of this lightness, strength and hue, lighter (dark theme) or
  darker (light theme) by as much as its background asks for }
function FitAccent(K: TOkLch; ADark: Boolean): TARGB;
begin
  repeat
    Result := OkLchToColour(K);
    if ADark then
    begin
      if ContrastOf(Result, DARK_BG) >= ACCENT_MIN_DARK then Exit;
      K.L := K.L + ACCENT_L_STEP;
    end
    else
    begin
      if ContrastOf(Result, LIGHT_BG) >= ACCENT_MIN_LIGHT then Exit;
      K.L := K.L - ACCENT_L_STEP;
    end;
  until (K.L <= 0) or (K.L >= 1);
end;

function AccentOfLightness(ALightness, AStrength, AHue: Double; ADark: Boolean): TARGB;
var
  K: TOkLch;
begin
  K.L := EnsureRange(ALightness, 0.0, 1.0);
  K.C := EnsureRange(AStrength, 0.0, 0.4);
  K.H := AHue;
  Result := FitAccent(K, ADark);
end;

function AccentForHue(AHue: Double; ADark: Boolean): TARGB;
var
  K: TOkLch;
begin
  if IsNan(AHue) or IsInfinite(AHue) then AHue := 0;
  AHue := AHue - 360 * Floor(AHue / 360);
  if AHue >= 360 then AHue := 0;
  K.H := AHue;
  AnchorAt(AHue, ADark, K.L, K.C);
  Result := FitAccent(K, ADark);
end;

function AccentForColour(AColour: TARGB; ADark: Boolean): TARGB;
var
  K: TOkLch;
  I: Integer;
  A: ^TAccentAnchors;
begin
  K := ToOkLch(AColour);
  if K.C >= ACCENT_GREY_CHROMA then Exit(AccentForHue(K.H, ADark));
  { a grey: the middle lightness of the six, no colour }
  MakeAnchors;
  if ADark then A := @AnchorsDark else A := @AnchorsLight;
  K.L := 0;
  for I := 0 to AccentCount - 1 do K.L := K.L + A^[I].L / AccentCount;
  K.C := 0;
  K.H := 0;
  Result := FitAccent(K, ADark);
end;

function AccentHueOf(AColour: TARGB): Integer;
begin
  Result := Round(ToOkLch(AColour).H);
  if (Result < 0) or (Result >= 360) then Result := 0;
end;

function WindowsAccentFromPalette(const ABytes: array of Byte; out AColour: TARGB): Boolean;
const
  ACCENT_AT = 12;             // the fourth colour of four bytes
begin
  Result := Length(ABytes) >= ACCENT_AT + 4;
  if Result then
    AColour := TARGB($FF000000) or (Cardinal(ABytes[ACCENT_AT]) shl 16) or
      (Cardinal(ABytes[ACCENT_AT + 1]) shl 8) or Cardinal(ABytes[ACCENT_AT + 2])
  else
    AColour := 0;
end;

function WindowsAccentFromDwm(AValue: Cardinal): TARGB;
begin
  Result := TARGB($FF000000) or ((AValue and $FF) shl 16) or (AValue and $FF00) or ((AValue shr 16) and $FF);
end;

function ReadWindowsAccent(out AColour: TARGB): Boolean;
const
  PALETTE_KEY = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Accent';
  PALETTE_VALUE = 'AccentPalette';
  DWM_KEY = 'Software\Microsoft\Windows\DWM';
  DWM_VALUE = 'AccentColor';
  PALETTE_MAX = 256;
var
  R: TRegistry;
  Buf: array of Byte;
  N: Integer;
begin
  Result := False;
  AColour := 0;
  R := TRegistry.Create(KEY_READ);
  try
    try
      R.RootKey := HKEY_CURRENT_USER;
      if R.OpenKeyReadOnly(PALETTE_KEY) then
      begin
        if R.ValueExists(PALETTE_VALUE) then
        begin
          N := R.GetDataSize(PALETTE_VALUE);
          if (N > 0) and (N <= PALETTE_MAX) then
          begin
            SetLength(Buf, N);
            if R.ReadBinaryData(PALETTE_VALUE, Buf[0], N) = N then
              Result := WindowsAccentFromPalette(Buf, AColour);
          end;
        end;
        R.CloseKey;
      end;
      if (not Result) and R.OpenKeyReadOnly(DWM_KEY) then
      begin
        if R.ValueExists(DWM_VALUE) then
        begin
          AColour := WindowsAccentFromDwm(Cardinal(R.ReadInteger(DWM_VALUE)));
          Result := True;
        end;
        R.CloseKey;
      end;
    except
      Result := False;
    end;
  finally
    R.Free;
  end;
end;

procedure RefreshWindowsAccent;
begin
  WinAccentKnown := False;
end;

function WindowsAccentColour(out AColour: TARGB): Boolean;
begin
  if not WinAccentKnown then
  begin
    if Assigned(WindowsAccentReader) then WinAccentOk := WindowsAccentReader(WinAccent)
    else WinAccentOk := ReadWindowsAccent(WinAccent);
    WinAccentKnown := True;
  end;
  AColour := WinAccent;
  Result := WinAccentOk;
end;

function AccentKindName(I: Integer): string;
begin
  case I of
    0 .. AccentCount - 1: Result := AccentNames[I];
    ACCENT_WINDOWS: Result := 'Windows accent';
    ACCENT_CUSTOM: Result := 'Custom';
  else
    Result := '';
  end;
end;

function AccentColourOf(AKind: Integer; ADark: Boolean): TARGB;
var
  W: TARGB;
begin
  if AKind = ACCENT_CUSTOM then Exit(AccentForHue(AccentHue, ADark));
  if (AKind = ACCENT_WINDOWS) and WindowsAccentColour(W) then Exit(AccentForColour(W, ADark));
  if (AKind < 0) or (AKind >= AccentCount) then AKind := 0;
  if ADark then Result := AccentDark[AKind] else Result := AccentLight[AKind];
end;

function TextSelectionFor(ABack, AAccent, AText: TARGB): TARGB;
const
  MIX_MOST = 0.55;            // the strongest tint
  MIX_LEAST = 0.30;
  MIX_STEP = 0.01;
  TEXT_CONTRAST = 4.5;        // the text on the tint (WCAG AA)
var
  M: Double;
begin
  { a pastel accent of the dark theme is bright: less of it, until the light
    text stands out enough }
  M := MIX_MOST;
  repeat
    Result := Blend(ABack, AAccent, M);
    if ContrastOf(AText, Result) >= TEXT_CONTRAST then Exit;
    M := M - MIX_STEP;
  until M < MIX_LEAST;
end;

function UIScale: Single;
begin
  if CurDpi < 48 then CurDpi := 96;
  Result := CurDpi / 96;
end;

procedure UseDpiOf(C: TControl);
var
  F: TCustomForm;
begin
  F := GetParentForm(C);
  if (F <> nil) and (F.PixelsPerInch >= 48) then CurDpi := F.PixelsPerInch;
end;

function MonitorDpiAt(X, Y: Integer): Integer;
var
  M: TMonitor;
begin
  Result := 0;
  if Screen <> nil then
  begin
    M := Screen.MonitorFromPoint(Point(X, Y), mdNearest);
    if M <> nil then Result := M.PixelsPerInch;
  end;
  if Result < 48 then
  begin
    if Screen <> nil then Result := Screen.PixelsPerInch else Result := 96;
  end;
end;

function WindowDpi(H: HWND): Integer;
type
  TGetDpiForWindow = function(Wnd: HWND): UINT; stdcall;
var
  F: TGetDpiForWindow;
begin
  Result := 0;
  F := TGetDpiForWindow(GetProcAddress(GetModuleHandle('user32.dll'), 'GetDpiForWindow'));
  if Assigned(F) and (H <> 0) then Result := F(H);
end;

procedure TAuTimer.DoOnTimer;
begin
  if Owner is TControl then UseDpiOf(TControl(Owner));
  inherited DoOnTimer;
end;

procedure ChooseOpeningArea(APrimaryW, APrimaryH, APrimaryDpi, AMainW, AMainH, AMainDpi: Integer;
  ACurScale: Single; out AWidth, AHeight: Integer; out AScale: Single);
begin
  if (APrimaryDpi >= 48) and (AMainDpi >= 48) and (AMainDpi <> APrimaryDpi) and (AMainW > 0) and (AMainH > 0) then
  begin
    AWidth := AMainW;
    AHeight := AMainH;
    AScale := AMainDpi / 96;
  end
  else
  begin
    AWidth := APrimaryW;
    AHeight := APrimaryH;
    AScale := ACurScale;
  end;
end;

function WorkAreaOf(M: TMonitor): TRect;
var
  MI: MultiMon.TMonitorInfo;
begin
  Result := M.WorkareaRect;
  { asked anew: the LCL keeps what the screen had when it last looked, and a
    change of the resolution or of the taskbar reaches it late or not at all }
  MI.cbSize := SizeOf(MI);
  if MultiMon.GetMonitorInfo(M.Handle, @MI) then Result := MI.rcWork;
  if (ForcedWorkW > 0) and (ForcedWorkH > 0) then Result := Bounds(Result.Left, Result.Top, ForcedWorkW, ForcedWorkH);
end;

function MonitorWorkAreas: TWorkAreas;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Screen.MonitorCount);
  for I := 0 to Screen.MonitorCount - 1 do Result[I] := WorkAreaOf(Screen.Monitors[I]);
end;

function PlaceStillThere(const AAreas: array of TRect; const R: TRect): Boolean;
var
  I, Best: Integer;
  W, H, SeenW, SeenH, Seen, Most, All: Int64;
begin
  if Length(AAreas) = 0 then Exit(True);
  Result := False;
  W := Int64(R.Right) - R.Left;
  H := Int64(R.Bottom) - R.Top;
  if (W <= 0) or (H <= 0) then Exit;
  Best := -1;
  Most := 0;
  All := 0;
  for I := 0 to High(AAreas) do
  begin
    SeenW := Int64(Min(R.Right, AAreas[I].Right)) - Max(R.Left, AAreas[I].Left);
    SeenH := Int64(Min(R.Bottom, AAreas[I].Bottom)) - Max(R.Top, AAreas[I].Top);
    if (SeenW <= 0) or (SeenH <= 0) then Continue;
    Seen := SeenW * SeenH;
    All := All + Seen;
    if Seen > Most then
    begin
      Most := Seen;
      Best := I;
    end;
  end;
  if (Best < 0) or (All * 4 < W * H) then Exit;
  if All * 50 >= W * H * 49 then Exit(True);
  Result := (W * 10 <= Int64(AAreas[Best].Right - AAreas[Best].Left) * 11) and
    (H * 10 <= Int64(AAreas[Best].Bottom - AAreas[Best].Top) * 11);
end;

function PlaceToStore(AValue: Integer): Integer;
begin
  Result := AValue;
  if Result = WINDOW_NO_PLACE then Dec(Result);
end;

procedure OpeningWorkArea(out AWidth, AHeight: Integer; out AScale: Single);
var
  M, P: TMonitor;
  R: TRect;
  PW, PH: Integer;
  K: Single;
begin
  PW := Screen.WorkAreaWidth;
  PH := Screen.WorkAreaHeight;
  if (ForcedWorkW > 0) and (ForcedWorkH > 0) then
  begin
    PW := ForcedWorkW;
    PH := ForcedWorkH;
  end;
  K := UIScale;
  AWidth := PW;
  AHeight := PH;
  AScale := K;
  { the screenshot mode keeps its scaling on any screen }
  if (ForcedDpi > 0) or (Application.MainForm = nil) or not Application.MainForm.HandleAllocated then Exit;
  M := Screen.MonitorFromWindow(Application.MainForm.Handle);
  P := Screen.PrimaryMonitor;
  if (M = nil) or (P = nil) then Exit;
  R := WorkAreaOf(M);
  ChooseOpeningArea(PW, PH, P.PixelsPerInch, R.Right - R.Left, R.Bottom - R.Top, M.PixelsPerInch,
    K, AWidth, AHeight, AScale);
end;

function S(V: Integer): Integer;
begin
  Result := Round(V * UIScale);
end;

function SF(V: Single): Single;
begin
  Result := V * UIScale;
end;

function FocusLineW: Single;
begin
  Result := S(1);
  if Result < 1 then Result := 1;
end;

{ the cut of Segoe UI Variable for a text size (unscaled, as
  Windows 11 uses them: Small for captions up to 12, Text for normal text,
  Display from 20 on) }
function OpticalFor(ASize: Single): Integer;
begin
  if ASize < 12.5 then Result := foSmall
  else if ASize < 20 then Result := foText
  else Result := foDisplay;
end;

function TextGrowth: Single;
begin
  if FontScale > 1 then Result := FontScale else Result := 1;
end;

function UIFont(Size: Single; Bold: Boolean): TGfxFont;
begin
  Result := GetFont(Round(SF(Size * FontScale) * 2) / 2, Bold, False, False, OpticalFor(Size * FontScale));
end;

function UITitleFont(Size: Single; Bold: Boolean): TGfxFont;
begin
  Result := GetFont(Round(SF(Size * FontScale) * 2) / 2, Bold, False, False, OpticalFor(Size * FontScale), True);
end;

function UIFontI(Size: Single): TGfxFont;
begin
  Result := GetFont(Round(SF(Size * FontScale) * 2) / 2, False, False, True, OpticalFor(Size * FontScale));
end;

function MonoFont(Size: Single; Bold: Boolean): TGfxFont;
begin
  Result := GetFont(Round(SF(Size * FontScale) * 2) / 2, Bold, True);
end;

function ToTColor(C: TARGB): TColor;
begin
  Result := TColor(((C shr 16) and $FF) or (C and $FF00) or ((C and $FF) shl 16));
end;

function RoleColor(R: TAuRole): TARGB;
begin
  case R of
    crBg: Result := clBg;
    crPanel: Result := clPanel;
    crSurface: Result := clSurface;
    crCard: Result := clCard;
    crInput: Result := clInput;
    crHover: Result := clHover;
    crPressed: Result := clPressed;
    crBorder: Result := clBorder;
    crText: Result := clText;
    crTextDim: Result := clTextDim;
    crTextFaint: Result := clTextFaint;
    crAccent: Result := clAccentText;
    crSelection: Result := clSelection;
    crGood: Result := clGood;
    crBad: Result := clBad;
    crWarn: Result := clWarn;
    crCanvas: Result := clCanvas;
  else
    Result := 0;
  end;
end;

function AccentSample(I: Integer): TARGB;
begin
  Result := AccentColourOf(I, ThemeIsDark);
end;

function SystemPrefersDark: Boolean;
var
  R: TRegistry;
begin
  Result := True;
  R := TRegistry.Create(KEY_READ);
  try
    R.RootKey := HKEY_CURRENT_USER;
    if R.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') then
    begin
      if R.ValueExists('AppsUseLightTheme') then Result := R.ReadInteger('AppsUseLightTheme') = 0;
      R.CloseKey;
    end;
  except
    Result := True;
  end;
  R.Free;
end;

{ Deterministic, pleasant colour from a string (album / artist placeholders). }
{$PUSH}{$Q-}{$R-}
function HashColor(const Key: string): TARGB;
var
  H: Cardinal;
  I: Integer;
  Hue, Sat, Lig, C, X, M, R, G, B: Single;
  HI: Integer;
begin
  H := 2166136261;
  for I := 1 to Length(Key) do
    H := (H xor Ord(Key[I])) * 16777619;
  Hue := (H mod 360);
  if ThemeIsDark then begin Sat := 0.38; Lig := 0.36; end
  else begin Sat := 0.42; Lig := 0.62; end;
  C := (1 - Abs(2 * Lig - 1)) * Sat;
  HI := Trunc(Hue / 60);
  X := C * (1 - Abs(Frac(Hue / 120) * 2 - 1));
  case HI of
    0: begin R := C; G := X; B := 0; end;
    1: begin R := X; G := C; B := 0; end;
    2: begin R := 0; G := C; B := X; end;
    3: begin R := 0; G := X; B := C; end;
    4: begin R := X; G := 0; B := C; end;
  else
    begin R := C; G := 0; B := X; end;
  end;
  M := Lig - C / 2;
  Result := $FF000000 or (Cardinal(Round((R + M) * 255)) shl 16) or
    (Cardinal(Round((G + M) * 255)) shl 8) or Cardinal(Round((B + M) * 255));
end;
{$POP}

type
  TProfileTint = record
    DarkHue, DarkC: Double;       // hue (degrees) and strength in the dark theme
    { the light theme: near white a tint hardly shows, so the canvas and the
      surfaces have a lightness of their own beside the hue and strength }
    LightHue, CanvasL, CanvasC, SurfaceL, SurfaceC: Double;
  end;

const
  { Slate is the palette as it is written below. The light canvases differ in
    lightness too, not by hue alone }
  PROFILE_TINTS: array[1..PROFILE_COUNT - 1] of TProfileTint = (
    { Graphite }
    (DarkHue: 0; DarkC: 0; LightHue: 0; CanvasL: 0.850; CanvasC: 0; SurfaceL: 0.950; SurfaceC: 0),
    { Ocean }
    (DarkHue: 245; DarkC: 0.036; LightHue: 240; CanvasL: 0.880; CanvasC: 0.048; SurfaceL: 0.970; SurfaceC: 0.018),
    { Walnut }
    (DarkHue: 58; DarkC: 0.020; LightHue: 78; CanvasL: 0.895; CanvasC: 0.045; SurfaceL: 0.972; SurfaceC: 0.026),
    { Moss }
    (DarkHue: 158; DarkC: 0.024; LightHue: 148; CanvasL: 0.830; CanvasC: 0.046; SurfaceL: 0.948; SurfaceC: 0.022),
    { Plum }
    (DarkHue: 320; DarkC: 0.030; LightHue: 325; CanvasL: 0.820; CanvasC: 0.042; SurfaceL: 0.942; SurfaceC: 0.018)
  );
  { the backgrounds of the light palette as it is written: a colour's place
    between them is its place between the profile's canvas and surface }
  LIGHT_CANVAS_L = 0.931;
  LIGHT_SURFACE_L = 1.0;
  TEXT_L_STEP = 0.005;

{ a text of the light theme, darker by as much as it takes to stand out from
  ABack as the text asks for }
procedure DarkenFor(var C: TARGB; ABack: TARGB; AContrast: Double);
var
  K: TOkLch;
begin
  if ContrastOf(C, ABack) >= AContrast then Exit;
  K := ToOkLch(C);
  while (K.L > 0.2) and (ContrastOf(C, ABack) < AContrast) do
  begin
    K.L := K.L - TEXT_L_STEP;
    C := OkLchToColour(K);
  end;
end;

{ the backgrounds, lines and dim texts of the palette in the tint of the
  colour profile }
procedure TintPalette;
var
  P: TProfileTint;

  procedure Dark(var C: TARGB; AStrength: Double);
  var
    K: TOkLch;
  begin
    K := ToOkLch(C);
    K.H := P.DarkHue;
    K.C := P.DarkC * AStrength;
    C := OkLchToColour(K);
  end;

  procedure Light(var C: TARGB);
  var
    K: TOkLch;
    T: Double;
  begin
    K := ToOkLch(C);
    { 0 at the surface, 1 at the canvas, more for lines and pressed parts }
    T := (LIGHT_SURFACE_L - K.L) / (LIGHT_SURFACE_L - LIGHT_CANVAS_L);
    K.H := P.LightHue;
    if T <= 1 then
    begin
      K.L := P.SurfaceL + (P.CanvasL - P.SurfaceL) * T;
      K.C := P.SurfaceC + (P.CanvasC - P.SurfaceC) * T;
    end
    else
    begin
      K.L := K.L * P.CanvasL / LIGHT_CANVAS_L;
      K.C := P.CanvasC;
    end;
    C := OkLchToColour(K);
  end;

  procedure LightText(var C: TARGB);
  var
    K: TOkLch;
  begin
    K := ToOkLch(C);
    K.H := P.LightHue;
    K.C := P.CanvasC * 0.6;
    C := OkLchToColour(K);
  end;

begin
  if (ColourProfile < 1) or (ColourProfile >= PROFILE_COUNT) then Exit;
  P := PROFILE_TINTS[ColourProfile];
  if ThemeIsDark then
  begin
    Dark(clCanvas, 1.0);
    Dark(clBg, 0.8);
    Dark(clPanel, 0.9);
    Dark(clSurface, 0.8);
    Dark(clCard, 1.0);
    Dark(clInput, 1.0);
    Dark(clInputLine, 1.0);
    Dark(clInputLineHi, 1.0);
    Dark(clHover, 1.1);
    Dark(clPressed, 1.2);
    Dark(clBorder, 1.1);
    Dark(clBorderHi, 1.1);
    Dark(clThumb, 1.1);
    Dark(clThumbHi, 1.1);
    Dark(clTextDim, 0.7);
    Dark(clTextFaint, 0.7);
    Exit;
  end;
  Light(clCanvas);
  Light(clBg);
  Light(clPanel);
  Light(clSurface);
  Light(clCard);
  Light(clInput);
  Light(clInputLine);
  Light(clInputLineHi);
  Light(clHover);
  Light(clPressed);
  Light(clBorder);
  Light(clBorderHi);
  Light(clThumb);
  Light(clThumbHi);
  LightText(clTextDim);
  LightText(clTextFaint);
  DarkenFor(clTextDim, clCanvas, 4.6);
  DarkenFor(clTextFaint, clSurface, ContrastOf($FF969DA8, $FFFFFFFF));
  DarkenFor(clGood, clSurface, 4.4);
  DarkenFor(clBad, clSurface, 4.4);
  DarkenFor(clWarn, clSurface, 4.0);
end;

procedure SetDarkPalette;
begin
  clBg := DARK_BG;
  clCanvas := $FF0B0D10;
  clPanel := $FF15171C;
  clSurface := $FF181B21;
  clCard := $FF1E2229;
  clInput := $FF282D37;
  clInputLine := $FF454C58;
  clInputLineHi := $FF5E6674;
  clHover := $FF272C35;
  clPressed := $FF30363F;
  clBorder := $FF2A2F38;
  clBorderHi := $FF3B414C;
  clText := $FFE8EAED;
  clTextDim := $FF9AA2AD;
  clTextFaint := $FF646C78;
  clGood := $FF4FD1C5;
  clBad := $FFF0524A;
  clWarn := $FFF2A02E;
  clShadow := $60000000;
  clThumb := $FF353B45;
  clThumbHi := $FF4C5360;
end;

procedure SetLightPalette;
begin
  clBg := LIGHT_BG;
  clCanvas := $FFE6E8EC;
  clPanel := $FFF2F3F5;
  clSurface := $FFFFFFFF;
  clCard := $FFFFFFFF;
  clInput := $FFFFFFFF;
  clInputLine := $FFBEC4CD;
  clInputLineHi := $FF969DA8;
  clHover := $FFE9EBEF;
  clPressed := $FFDDE0E6;
  clBorder := $FFE0E3E8;
  clBorderHi := $FFC6CBD3;
  clText := $FF16191D;
  clTextDim := $FF5A6270;
  clTextFaint := $FF969DA8;
  clGood := $FF0A8578;
  clBad := $FFD93A32;
  clWarn := $FFB56E00;
  clShadow := $30000000;
  clThumb := $FFCDD1D8;
  clThumbHi := $FFAEB4BE;
end;

procedure SetTheme(AMode: TAuThemeMode; AAccent: Integer; AFade: Boolean);
var
  A: TARGB;
begin
  if AFade and Assigned(OnThemeChanging) then OnThemeChanging();
  ThemeMode := AMode;
  if (AAccent < 0) or (AAccent >= AccentKinds) then AAccent := 0;
  { the custom accent without a hue of its own starts at the hue of the
    accent in use (clAccent still holds it here) }
  if (AAccent = ACCENT_CUSTOM) and ((AccentHue < 0) or (AccentHue > 359)) then
    AccentHue := AccentHueOf(clAccent);
  AccentIndex := AAccent;
  RefreshWindowsAccent;
  case AMode of
    tmDark: ThemeIsDark := True;
    tmLight: ThemeIsDark := False;
  else
    ThemeIsDark := SystemPrefersDark;
  end;
  if ThemeIsDark then
  begin
    SetDarkPalette;
    TintPalette;
    A := AccentColourOf(AAccent, True);
    clAccent := A;
    clAccentHi := Blend(A, $FFFFFFFF, 0.14);
    clAccentLo := Blend(A, $FF000000, 0.18);
    clAccentText := A;              // pastel: readable as it is
    clSelection := Blend(clBg, A, 0.26);
    clSelectionDim := Blend(clBg, clText, 0.10);
    clTextSelection := TextSelectionFor(clInput, A, clText);
  end
  else
  begin
    SetLightPalette;
    TintPalette;
    A := AccentColourOf(AAccent, False);
    clAccent := A;
    clAccentHi := Blend(A, $FF000000, 0.10);
    clAccentLo := Blend(A, $FF000000, 0.22);
    clAccentText := A;
    { on the tinted backgrounds (clBg is the darkest that holds texts in this
      colour) as clear as the accent is on white }
    if ColourProfile > 0 then DarkenFor(clAccentText, clBg, Math.Min(4.5, ContrastOf(A, $FFFFFFFF)));
    clSelection := Blend(clBg, A, 0.16);
    clSelectionDim := Blend(clBg, clText, 0.08);
    clTextSelection := TextSelectionFor(clInput, A, clText);
  end;
  clOnAccent := OnAccentFor(clAccent);
  RefreshAllForms;
end;

procedure ApplyTitleBar(H: HWND);
type
  TDwmSet = function(Wnd: HWND; Attr: DWORD; PV: Pointer; CB: DWORD): HRESULT; stdcall;
var
  Lib: HMODULE;
  F: TDwmSet;
  V: BOOL;
  Col: DWORD;
begin
  if H = 0 then Exit;
  Lib := GetModuleHandle('dwmapi.dll');
  if Lib = 0 then Lib := LoadLibrary('dwmapi.dll');
  if Lib = 0 then Exit;
  F := TDwmSet(GetProcAddress(Lib, 'DwmSetWindowAttribute'));
  if not Assigned(F) then Exit;
  V := ThemeIsDark;
  if F(H, 20, @V, SizeOf(V)) <> 0 then F(H, 19, @V, SizeOf(V));   // immersive dark mode
  Col := ToTColor(clPanel);
  F(H, 35, @Col, SizeOf(Col));        // caption colour (Windows 11)
  Col := ToTColor(clBorder);
  F(H, 34, @Col, SizeOf(Col));        // border colour (Windows 11)
  Col := ToTColor(clTextDim);
  F(H, 36, @Col, SizeOf(Col));        // caption text colour (Windows 11)
end;

procedure SetWindowCloak(H: HWND; ACloak: Boolean);
type
  TDwmSet = function(Wnd: HWND; Attr: DWORD; PV: Pointer; CB: DWORD): HRESULT; stdcall;
const
  DWMWA_CLOAK = 13;
var
  Lib: HMODULE;
  F: TDwmSet;
  V: BOOL;
begin
  if H = 0 then Exit;
  Lib := GetModuleHandle('dwmapi.dll');
  if Lib = 0 then Lib := LoadLibrary('dwmapi.dll');
  if Lib = 0 then Exit;
  F := TDwmSet(GetProcAddress(Lib, 'DwmSetWindowAttribute'));
  if not Assigned(F) then Exit;
  V := ACloak;
  F(H, DWMWA_CLOAK, @V, SizeOf(V));
end;

procedure PaintAndUncloak(H: HWND);

var
  { called by SetTheme before the colours change (AuForms
    takes a picture of every window then, to fade over from) }
  OnThemeChanging: TProcedure = nil;

begin
  if H = 0 then Exit;
  if IsWindowVisible(H) then
    RedrawWindow(H, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_FRAME or RDW_ALLCHILDREN or RDW_UPDATENOW);
  SetWindowCloak(H, False);
end;

procedure RefreshAllForms;
var
  I: Integer;
  F: TCustomForm;
  L: array of TNotifyEvent;
begin
  if Screen = nil then Exit;
  for I := 0 to Screen.CustomFormCount - 1 do
  begin
    F := Screen.CustomForms[I];
    F.Color := ToTColor(clBg);
    if F.HandleAllocated then
    begin
      ApplyTitleBar(F.Handle);
      RedrawWindow(F.Handle, nil, 0, RDW_INVALIDATE or RDW_ERASE or RDW_ALLCHILDREN or RDW_FRAME);
    end;
  end;
  L := Copy(Listeners);
  for I := 0 to High(L) do L[I](nil);
end;

procedure AddThemeListener(E: TNotifyEvent);
var
  N: Integer;
begin
  N := Length(Listeners);
  SetLength(Listeners, N + 1);
  Listeners[N] := E;
end;

procedure RemoveThemeListener(E: TNotifyEvent);
var
  I, J: Integer;
begin
  for I := High(Listeners) downto 0 do
    if (TMethod(Listeners[I]).Code = TMethod(E).Code) and (TMethod(Listeners[I]).Data = TMethod(E).Data) then
    begin
      for J := I to High(Listeners) - 1 do Listeners[J] := Listeners[J + 1];
      SetLength(Listeners, Length(Listeners) - 1);
    end;
end;

initialization
  if Screen <> nil then CurDpi := Screen.PixelsPerInch;
  SetDarkPalette;
  clAccent := AccentDark[0];
  clAccentHi := Blend(clAccent, $FFFFFFFF, 0.14);
  clAccentLo := Blend(clAccent, $FF000000, 0.18);
  clAccentText := clAccent;
  clOnAccent := OnAccentFor(clAccent);
  clSelection := Blend(clBg, clAccent, 0.26);
  clSelectionDim := Blend(clBg, clText, 0.10);
  clTextSelection := TextSelectionFor(clInput, clAccent, clText);

end.
