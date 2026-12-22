unit TestThemeColours;

{$mode ObjFPC}{$H+}

{ ==============================================================================
  AulumicNS tests - TestThemeColours
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The colour behind selected text in an input field, for every accent in the
  dark and the light theme: it stands out from the field, clearly more than
  the tint that marks a row of a list would, and the text on it stays
  readable. And the accents made from a hue - the custom accent and the one
  of Windows: readable at every hue in both themes, the six at their own
  hues, a Windows colour of any kind.
  =============================================================================}

interface

uses
  Classes, SysUtils, Math, fpcunit, testregistry, AuGfx, AuTheme;

type
  TTestThemeColours = class(TTestCase)
  private
    FMode: TAuThemeMode;
    FAccent: Integer;
    FHue, FProfile: Integer;
    FReader: TWindowsAccentReader;
    procedure CheckNear(const AWhere: string; AWant, AGot: TARGB; AWithin: Integer);
    procedure CheckTheme(AMode: TAuThemeMode; const AName: string; AMinOnField: Double);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ContrastIsTheWcagRatio;
    procedure SelectedTextShowsInTheDarkTheme;
    procedure SelectedTextShowsInTheLightTheme;
    procedure AtTheHueOfOneOfTheSixTheAccentIsThatOne;
    procedure EveryHueIsReadableInBothThemes;
    procedure TheHueAskedForIsTheHueGiven;
    procedure NeighbouringHuesGiveNeighbouringColours;
    procedure AnAccentTooCloseToItsBackgroundIsMoved;
    procedure AnyNumberIsAHue;
    procedure AGreyGivesAGreyAccent;
    procedure TheWindowsPaletteNamesItsAccent;
    procedure AWindowsAccentOfAnyKindIsReadable;
    procedure WithoutAWindowsAccentTheFirstOfTheSixIsUsed;
    procedure TheWindowsAccentIsReadAgainAtEveryThemeChange;
    procedure CustomStartsAtTheHueOfTheAccentBefore;
    procedure EveryKindHasAName;
    procedure EveryColourProfileIsReadableInBothThemes;
    procedure EveryColourProfileLooksLikeItselfInEachTheme;
  end;

implementation

procedure TTestThemeColours.SetUp;
begin
  FMode := ThemeMode;
  FAccent := AccentIndex;
  FHue := AccentHue;
  FProfile := ColourProfile;
  ColourProfile := 0;
  FReader := WindowsAccentReader;
end;

procedure TTestThemeColours.TearDown;
begin
  AccentHue := FHue;
  ColourProfile := FProfile;
  WindowsAccentReader := FReader;
  SetTheme(FMode, FAccent);
end;

procedure TTestThemeColours.ContrastIsTheWcagRatio;
begin
  AssertEquals('Black on white', 21.0, ContrastOf($FF000000, $FFFFFFFF), 0.01);
  AssertEquals('The order does not matter', 21.0, ContrastOf($FFFFFFFF, $FF000000), 0.01);
  AssertEquals('The same colour', 1.0, ContrastOf($FF336699, $FF336699), 0.0001);
end;

procedure TTestThemeColours.CheckTheme(AMode: TAuThemeMode; const AName: string; AMinOnField: Double);
var
  I: Integer;
  Where: string;
begin
  for I := 0 to AccentCount - 1 do
  begin
    SetTheme(AMode, I);
    Where := AName + ', ' + AccentNames[I] + ': ';
    AssertTrue(Where + Format('the selection on the field is %.2f', [ContrastOf(clTextSelection, clInput)]),
      ContrastOf(clTextSelection, clInput) >= AMinOnField);
    AssertTrue(Where + Format('the text on the selection is %.2f', [ContrastOf(clText, clTextSelection)]),
      ContrastOf(clText, clTextSelection) >= 4.5);
    AssertTrue(Where + 'clearer than the tint of a list row',
      ContrastOf(clTextSelection, clInput) > ContrastOf(clSelection, clInput) + 0.3);
  end;
end;

procedure TTestThemeColours.SelectedTextShowsInTheDarkTheme;
begin
  CheckTheme(tmDark, 'dark', 2.0);
end;

procedure TTestThemeColours.SelectedTextShowsInTheLightTheme;
begin
  CheckTheme(tmLight, 'light', 1.7);
end;

{ ---- accents made from a hue ---- }

const
  { the six, as the theme unit holds them }
  SIX_DARK: array[0..AccentCount - 1] of TARGB = ($FF75A3E1, $FF6CE0BD, $FFF0DC94, $FFECAA81, $FFCD7A98, $FFE2C7FD);
  SIX_LIGHT: array[0..AccentCount - 1] of TARGB = ($FF006DCA, $FF069463, $FFB48B07, $FFBE6243, $FF9C466A, $FF584584);
  MIN_DARK = 5.9;             // an accent on the dark background
  MIN_LIGHT = 3.0;            // an accent on the light background
  { the text on an accent fill is white or near-black, whichever stands out
    more: between the two no colour can do better than 4.31, and the six
    come to 4.4 and more }
  ON_FILL = 4.3;
  { the most a colour channel moves from one degree of hue to the next }
  HUE_STEP = 12;

var
  FakeAccent: TARGB = 0;
  FakeAccentThere: Boolean = False;
  FakeAccentReads: Integer = 0;

function FakeReader(out AColour: TARGB): Boolean;
begin
  Inc(FakeAccentReads);
  AColour := FakeAccent;
  Result := FakeAccentThere;
end;

function ChannelGap(A, B: TARGB): Integer;
begin
  Result := Max(Abs(Integer((A shr 16) and $FF) - Integer((B shr 16) and $FF)),
    Max(Abs(Integer((A shr 8) and $FF) - Integer((B shr 8) and $FF)),
      Abs(Integer(A and $FF) - Integer(B and $FF))));
end;

{ the distance of two hues around the circle, in degrees }
function HueGap(A, B: Integer): Integer;
begin
  Result := Abs(A - B) mod 360;
  if Result > 180 then Result := 360 - Result;
end;

procedure TTestThemeColours.CheckNear(const AWhere: string; AWant, AGot: TARGB; AWithin: Integer);
begin
  AssertTrue(Format('%s: wanted %.8x, got %.8x', [AWhere, Int64(AWant), Int64(AGot)]),
    ChannelGap(AWant, AGot) <= AWithin);
end;

procedure TTestThemeColours.AtTheHueOfOneOfTheSixTheAccentIsThatOne;
var
  I: Integer;
begin
  for I := 0 to AccentCount - 1 do
  begin
    CheckNear(AccentNames[I] + ', dark', SIX_DARK[I], AccentForColour(SIX_DARK[I], True), 1);
    CheckNear(AccentNames[I] + ', light', SIX_LIGHT[I], AccentForColour(SIX_LIGHT[I], False), 1);
    AssertEquals(AccentNames[I] + ' is still itself, dark', Int64(SIX_DARK[I]), Int64(AccentColourOf(I, True)));
    AssertEquals(AccentNames[I] + ' is still itself, light', Int64(SIX_LIGHT[I]), Int64(AccentColourOf(I, False)));
  end;
end;

{ With AULUMIC_WRITE_ACCENTS set to a file name, the accent of every hue is
  written there for Tools\CheckAccentColours.ps1 -Mode hues. }
procedure WriteAccentList;
var
  Name: string;
  L: TStringList;
  H: Integer;
begin
  Name := GetEnvironmentVariable('AULUMIC_WRITE_ACCENTS');
  if Name = '' then Exit;
  L := TStringList.Create;
  try
    for H := 0 to 359 do
      L.Add(Format('dark %d %.6x', [H, Int64(AccentForHue(H, True) and $FFFFFF)]));
    for H := 0 to 359 do
      L.Add(Format('light %d %.6x', [H, Int64(AccentForHue(H, False) and $FFFFFF)]));
    L.SaveToFile(Name);
  finally
    L.Free;
  end;
end;

procedure TTestThemeColours.EveryHueIsReadableInBothThemes;
var
  H: Integer;
  Dark: Boolean;
  Where: string;
  Least: Double;
begin
  WriteAccentList;
  for Dark := False to True do
    for H := 0 to 359 do
    begin
      AccentHue := H;
      if Dark then SetTheme(tmDark, ACCENT_CUSTOM) else SetTheme(tmLight, ACCENT_CUSTOM);
      AssertEquals('The custom accent stays chosen', ACCENT_CUSTOM, AccentIndex);
      if Dark then
      begin
        Where := Format('dark, hue %d: ', [H]);
        Least := MIN_DARK;
      end
      else
      begin
        Where := Format('light, hue %d: ', [H]);
        Least := MIN_LIGHT;
      end;
      AssertEquals(Where + 'the accent in use is the one of the hue',
        Int64(AccentForHue(H, Dark)), Int64(clAccent));
      AssertTrue(Where + Format('the accent on the background is %.2f', [ContrastOf(clAccent, clBg)]),
        ContrastOf(clAccent, clBg) >= Least);
      AssertTrue(Where + Format('the text on an accent fill is %.2f', [ContrastOf(clOnAccent, clAccent)]),
        ContrastOf(clOnAccent, clAccent) >= ON_FILL);
      AssertTrue(Where + Format('the text on the selection is %.2f', [ContrastOf(clText, clTextSelection)]),
        ContrastOf(clText, clTextSelection) >= 4.5);
      AssertTrue(Where + Format('the selection on the field is %.2f', [ContrastOf(clTextSelection, clInput)]),
        ContrastOf(clTextSelection, clInput) >= 1.7);
    end;
end;

procedure TTestThemeColours.TheHueAskedForIsTheHueGiven;
var
  H: Integer;
begin
  for H := 0 to 359 do
  begin
    AssertTrue(Format('dark, hue %d came out as %d', [H, AccentHueOf(AccentForHue(H, True))]),
      HueGap(H, AccentHueOf(AccentForHue(H, True))) <= 3);
    AssertTrue(Format('light, hue %d came out as %d', [H, AccentHueOf(AccentForHue(H, False))]),
      HueGap(H, AccentHueOf(AccentForHue(H, False))) <= 3);
  end;
end;

procedure TTestThemeColours.NeighbouringHuesGiveNeighbouringColours;
var
  H: Integer;
begin
  { also from 359 to 0: the circle has no seam }
  for H := 0 to 359 do
  begin
    AssertTrue(Format('dark, hue %d to the next: %d', [H,
      ChannelGap(AccentForHue(H, True), AccentForHue((H + 1) mod 360, True))]),
      ChannelGap(AccentForHue(H, True), AccentForHue((H + 1) mod 360, True)) <= HUE_STEP);
    AssertTrue(Format('light, hue %d to the next: %d', [H,
      ChannelGap(AccentForHue(H, False), AccentForHue((H + 1) mod 360, False))]),
      ChannelGap(AccentForHue(H, False), AccentForHue((H + 1) mod 360, False)) <= HUE_STEP);
  end;
end;

procedure TTestThemeColours.AnAccentTooCloseToItsBackgroundIsMoved;
const
  HUES: array[0..5] of Integer = (30, 95, 145, 200, 256, 320);
var
  I: Integer;
  D, L: TARGB;
begin
  for I := 0 to High(HUES) do
  begin
    { a dark colour asked for in the dark theme, a pale one in the light theme }
    D := AccentOfLightness(0.45, 0.10, HUES[I], True);
    L := AccentOfLightness(0.90, 0.10, HUES[I], False);
    AssertTrue(Format('dark, hue %d: %.2f', [HUES[I], ContrastOf(D, $FF111317)]),
      ContrastOf(D, $FF111317) >= MIN_DARK);
    AssertTrue(Format('light, hue %d: %.2f', [HUES[I], ContrastOf(L, $FFFAFAFB)]),
      ContrastOf(L, $FFFAFAFB) >= MIN_LIGHT);
    { moved no further than needed }
    AssertTrue(Format('dark, hue %d: no lighter than needed, %.2f', [HUES[I], ContrastOf(D, $FF111317)]),
      ContrastOf(D, $FF111317) < MIN_DARK + 0.35);
    AssertTrue(Format('light, hue %d: no darker than needed, %.2f', [HUES[I], ContrastOf(L, $FFFAFAFB)]),
      ContrastOf(L, $FFFAFAFB) < MIN_LIGHT + 0.2);
    AssertTrue('The hue is kept, dark', HueGap(HUES[I], AccentHueOf(D)) <= 4);
    AssertTrue('The hue is kept, light', HueGap(HUES[I], AccentHueOf(L)) <= 4);
  end;
  { one that stands out already stays as asked }
  AssertTrue('Light enough already: not made lighter still',
    ContrastOf(AccentOfLightness(0.80, 0.08, 256, True), $FF111317) <
    ContrastOf(AccentOfLightness(0.84, 0.08, 256, True), $FF111317));
  AssertTrue('Dark enough already: not made darker still',
    ContrastOf(AccentOfLightness(0.50, 0.08, 256, False), $FFFAFAFB) <
    ContrastOf(AccentOfLightness(0.46, 0.08, 256, False), $FFFAFAFB));
  AssertTrue('Numbers out of range raise nothing', AccentOfLightness(7, -3, 1e9, True) <> 0);
end;

procedure TTestThemeColours.AnyNumberIsAHue;
begin
  AssertEquals('A turn more', Int64(AccentForHue(40, True)), Int64(AccentForHue(400, True)));
  AssertEquals('Two turns more', Int64(AccentForHue(40, False)), Int64(AccentForHue(760, False)));
  AssertEquals('Below nought', Int64(AccentForHue(330, True)), Int64(AccentForHue(-30, True)));
  AssertEquals('A full turn is nought', Int64(AccentForHue(0, True)), Int64(AccentForHue(360, True)));
  AssertEquals('No number', Int64(AccentForHue(0, False)), Int64(AccentForHue(NaN, False)));
  AssertEquals('No end', Int64(AccentForHue(0, False)), Int64(AccentForHue(Infinity, False)));
  AssertEquals('The hue of the first accent', 256, AccentHueOf(SIX_DARK[0]));
  AssertEquals('Black has no hue', 0, AccentHueOf($FF000000));
end;

procedure TTestThemeColours.AGreyGivesAGreyAccent;
const
  GREYS: array[0..3] of TARGB = ($FF000000, $FF808080, $FFFFFFFF, $FF7A7C80);
var
  I: Integer;
  D, L: TARGB;
begin
  for I := 0 to High(GREYS) do
  begin
    D := AccentForColour(GREYS[I], True);
    L := AccentForColour(GREYS[I], False);
    AssertTrue(Format('dark, from %.8x: %.8x is a grey', [Int64(GREYS[I]), Int64(D)]),
      ChannelGap(D, $FF000000 or (((D shr 8) and $FF) * $010101)) <= 2);
    AssertTrue(Format('light, from %.8x: %.8x is a grey', [Int64(GREYS[I]), Int64(L)]),
      ChannelGap(L, $FF000000 or (((L shr 8) and $FF) * $010101)) <= 2);
    AssertTrue('The grey stands out on the dark background', ContrastOf(D, $FF111317) >= MIN_DARK);
    AssertTrue('The grey stands out on the light background', ContrastOf(L, $FFFAFAFB) >= MIN_LIGHT);
  end;
end;

procedure TTestThemeColours.TheWindowsPaletteNamesItsAccent;
const
  PALETTE: array[0..31] of Byte = ($99, $EB, $FF, 0, $4C, $C2, $FF, 0, $00, $91, $F8, 0, $00, $78, $D4, 0,
    $00, $67, $C0, 0, $00, $3E, $92, 0, $00, $1A, $68, 0, $88, $17, $98, 0);
  SHORT: array[0..14] of Byte = (1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3);
var
  C: TARGB;
begin
  AssertTrue('The palette is read', WindowsAccentFromPalette(PALETTE, C));
  AssertEquals('Its fourth colour', Int64($FF0078D4), Int64(C));
  AssertFalse('A palette that ends inside the fourth colour', WindowsAccentFromPalette(SHORT, C));
  AssertFalse('No palette', WindowsAccentFromPalette([], C));
  AssertEquals('The window manager keeps blue first', Int64($FF0078D7), Int64(WindowsAccentFromDwm($FFD77800)));
  AssertEquals('Red is its lowest byte', Int64($FFFF0000), Int64(WindowsAccentFromDwm($000000FF)));
end;

procedure TTestThemeColours.AWindowsAccentOfAnyKindIsReadable;
const
  { very dark, very pale, a grey, a full red, the blue of Windows, black, white }
  COLOURS: array[0..6] of TARGB = ($FF000020, $FFF0F8FF, $FF808080, $FFFF0000, $FF0078D4, $FF000000, $FFFFFFFF);
var
  I: Integer;
  Where: string;
begin
  WindowsAccentReader := @FakeReader;
  FakeAccentThere := True;
  for I := 0 to High(COLOURS) do
  begin
    FakeAccent := COLOURS[I];
    Where := Format('Windows accent %.8x, ', [Int64(COLOURS[I])]);
    SetTheme(tmDark, ACCENT_WINDOWS);
    AssertEquals(Where + 'dark: the accent of Windows stays chosen', ACCENT_WINDOWS, AccentIndex);
    AssertTrue(Where + Format('dark: on the background %.2f', [ContrastOf(clAccent, clBg)]),
      ContrastOf(clAccent, clBg) >= MIN_DARK);
    AssertTrue(Where + 'dark: the text on a fill', ContrastOf(clOnAccent, clAccent) >= ON_FILL);
    AssertTrue(Where + 'dark: the text on the selection', ContrastOf(clText, clTextSelection) >= 4.5);
    SetTheme(tmLight, ACCENT_WINDOWS);
    AssertTrue(Where + Format('light: on the background %.2f', [ContrastOf(clAccent, clBg)]),
      ContrastOf(clAccent, clBg) >= MIN_LIGHT);
    AssertTrue(Where + 'light: the text on a fill', ContrastOf(clOnAccent, clAccent) >= ON_FILL);
    AssertTrue(Where + 'light: the text on the selection', ContrastOf(clText, clTextSelection) >= 4.5);
  end;
  { the blue of Windows keeps its hue }
  FakeAccent := $FF0078D4;
  SetTheme(tmDark, ACCENT_WINDOWS);
  AssertTrue('The blue of Windows stays that blue', HueGap(AccentHueOf($FF0078D4), AccentHueOf(clAccent)) <= 3);
  AssertEquals('The sample is the accent in use', Int64(clAccent), Int64(AccentSample(ACCENT_WINDOWS)));
end;

procedure TTestThemeColours.WithoutAWindowsAccentTheFirstOfTheSixIsUsed;
begin
  WindowsAccentReader := @FakeReader;
  FakeAccentThere := False;
  FakeAccent := $FFFF0000;
  SetTheme(tmDark, ACCENT_WINDOWS);
  AssertEquals('The choice stays', ACCENT_WINDOWS, AccentIndex);
  AssertEquals('Dark: the first accent', Int64(SIX_DARK[0]), Int64(clAccent));
  SetTheme(tmLight, ACCENT_WINDOWS);
  AssertEquals('Light: the first accent', Int64(SIX_LIGHT[0]), Int64(clAccent));
  SetTheme(tmDark, AccentKinds);
  AssertEquals('A kind that is none is the first accent', 0, AccentIndex);
  SetTheme(tmDark, -1);
  AssertEquals('So is a number below nought', 0, AccentIndex);
end;

procedure TTestThemeColours.TheWindowsAccentIsReadAgainAtEveryThemeChange;
var
  First: TARGB;
  Reads: Integer;
begin
  WindowsAccentReader := @FakeReader;
  FakeAccentThere := True;
  FakeAccent := $FF0078D4;
  SetTheme(tmDark, ACCENT_WINDOWS);
  First := clAccent;
  { between two theme changes Windows is asked once, however often the
    colour is wanted }
  Reads := FakeAccentReads;
  AccentSample(ACCENT_WINDOWS);
  AccentSample(ACCENT_WINDOWS);
  AccentColourOf(ACCENT_WINDOWS, False);
  AssertEquals('Not asked again for a sample', Reads, FakeAccentReads);
  FakeAccent := $FFC0392B;
  SetTheme(tmDark, ACCENT_WINDOWS);
  AssertTrue('The new colour of Windows is in use', clAccent <> First);
  AssertTrue('It is a red', HueGap(AccentHueOf($FFC0392B), AccentHueOf(clAccent)) <= 3);
end;

procedure TTestThemeColours.CustomStartsAtTheHueOfTheAccentBefore;
begin
  SetTheme(tmDark, 3);
  AccentHue := -1;
  SetTheme(tmDark, ACCENT_CUSTOM);
  AssertEquals('The hue of Peach is taken', AccentHueOf(SIX_DARK[3]), AccentHue);
  CheckNear('The colour does not jump', SIX_DARK[3], clAccent, 1);
  { a hue picked before stays }
  AccentHue := 140;
  SetTheme(tmLight, 0);
  SetTheme(tmLight, ACCENT_CUSTOM);
  AssertEquals('A hue of its own stays', 140, AccentHue);
  AccentHue := 500;
  SetTheme(tmDark, 1);
  SetTheme(tmDark, ACCENT_CUSTOM);
  AssertEquals('A hue out of range counts as none', AccentHueOf(SIX_DARK[1]), AccentHue);
  { another accent leaves the custom hue alone }
  AccentHue := 77;
  SetTheme(tmDark, 2);
  AssertEquals('Kept for the next time', 77, AccentHue);
end;

procedure TTestThemeColours.EveryKindHasAName;
var
  I: Integer;
begin
  for I := 0 to AccentCount - 1 do AssertEquals(AccentNames[I], AccentKindName(I));
  AssertEquals('Windows accent', AccentKindName(ACCENT_WINDOWS));
  AssertEquals('Custom', AccentKindName(ACCENT_CUSTOM));
  AssertEquals('', AccentKindName(AccentKinds));
end;

{ Texts and accents stand out in every profile about as much as in Slate, on
  every background they are drawn on }
procedure TTestThemeColours.EveryColourProfileIsReadableInBothThemes;
var
  P, A, B: Integer;
  M: TAuThemeMode;
  Backs: array[0..3] of TARGB;
  Where: string;
  Need: Double;
begin
  for M := tmDark to tmLight do
    for P := 0 to PROFILE_COUNT - 1 do
      for A := 0 to AccentCount - 1 do
      begin
        ColourProfile := P;
        SetTheme(M, A);
        Backs[0] := clBg;
        Backs[1] := clCanvas;
        Backs[2] := clSurface;
        Backs[3] := clCard;
        for B := 0 to High(Backs) do
        begin
          Where := Format('%s, theme %d, %s, background %d: ', [ProfileNames[P], Ord(M), AccentNames[A], B]);
          if B = 1 then Need := 9 else Need := 12;
          AssertTrue(Where + Format('text %.2f', [ContrastOf(clText, Backs[B])]), ContrastOf(clText, Backs[B]) >= Need);
          AssertTrue(Where + Format('dim text %.2f', [ContrastOf(clTextDim, Backs[B])]), ContrastOf(clTextDim, Backs[B]) >= 4.5);
          { on the canvas stand the title bar and the status line: no accent text }
          if B = 1 then Need := 2.0 else if M = tmDark then Need := 4.5 else Need := 3.0;
          AssertTrue(Where + Format('accent %.2f', [ContrastOf(clAccentText, Backs[B])]),
            ContrastOf(clAccentText, Backs[B]) >= Need);
        end;
        AssertTrue(Where + 'text on its selection', ContrastOf(clText, clTextSelection) >= 4.5);
      end;
end;

{ With AULUMIC_WRITE_PROFILES set to a file name, the canvas and the surface
  of every profile are written there, to measure how far they are apart. }
procedure WriteProfileList;
var
  L: TStringList;
  P: Integer;
  M: TAuThemeMode;
begin
  if GetEnvironmentVariable('AULUMIC_WRITE_PROFILES') = '' then Exit;
  L := TStringList.Create;
  try
    for M := tmDark to tmLight do
      for P := 0 to PROFILE_COUNT - 1 do
      begin
        ColourProfile := P;
        SetTheme(M, 0);
        L.Add(Format('%d %s %.6x %.6x', [Ord(M), ProfileNames[P], Int64(clCanvas and $FFFFFF), Int64(clSurface and $FFFFFF)]));
      end;
    L.SaveToFile(GetEnvironmentVariable('AULUMIC_WRITE_PROFILES'));
  finally
    L.Free;
  end;
end;

{ no two profiles give the same window, dark or light, and Graphite is grey }
procedure TTestThemeColours.EveryColourProfileLooksLikeItselfInEachTheme;
var
  P, Q: Integer;
  M: TAuThemeMode;
  Seen: array[0..PROFILE_COUNT - 1] of TARGB;
begin
  WriteProfileList;
  for M := tmDark to tmLight do
    for P := 0 to PROFILE_COUNT - 1 do
    begin
      ColourProfile := P;
      SetTheme(M, 0);
      Seen[P] := clCanvas;
      AssertTrue(ProfileNames[P] + ': a card stands off the canvas', clSurface <> clCanvas);
      for Q := 0 to P - 1 do
        AssertTrue(ProfileNames[P] + ' is not ' + ProfileNames[Q], Seen[P] <> Seen[Q]);
      if P = 1 then
        AssertTrue('Graphite is a plain grey', ((clCanvas shr 16) and $FF = (clCanvas shr 8) and $FF) and
          ((clCanvas shr 8) and $FF = clCanvas and $FF));
    end;
end;

initialization
  RegisterTest(TTestThemeColours);

end.