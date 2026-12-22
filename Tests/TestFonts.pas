unit TestFonts;

{ ==============================================================================
  AulumicNS tests - TestFonts
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The fonts of the interface: which font a text gets, digits of one width,
  and a font Windows has not got.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, fpcunit, testregistry, AuGfx, AuTheme, AuControls, AuForms, AuMenus, AuPrefs,
  uSettingsManager;

type
  TTestFonts = class(TTestCase)
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure EveryFontOfWindowsIsThere;
    procedure TheDigitsOfTheOtherFontsHaveOneWidth;
    procedure AFeatureKeepsTheKerning;
    procedure BookChangesTitlesOnly;
    procedure EachFontKeepsItsOwnTextsInTheCache;
    procedure TheLinesKeepTheirHeight;
    procedure WithoutTheFontStandardIsDrawn;
    procedure ANewFontLaysTheWindowsOutAgain;
    procedure TheSettingKnowsEveryFont;
    procedure TheFontMenuMarksTheFontAndLeavesOutAMissingOne;
  end;

implementation

const
  SAMPLE = 'Morning Over the Bridge 1987';

procedure TTestFonts.SetUp;
begin
  CurDpi := 96;
  FontScale := 1;
  UIFontKind := UIFONT_STANDARD;
end;

procedure TTestFonts.TearDown;
begin
  UIFontKind := UIFONT_STANDARD;
  GfxTestMissingFont := '';
end;

procedure TTestFonts.EveryFontOfWindowsIsThere;
var
  K: Integer;
begin
  for K := 0 to UIFONT_COUNT - 1 do AssertTrue(Format('Font %d', [K]), UIFontAvailable(K));
  AssertFalse(UIFontAvailable(UIFONT_COUNT));
  AssertFalse(UIFontAvailable(-1));
end;

{ (Segoe UI Variable, the standard font of Windows 11, has narrow ones) }
procedure TTestFonts.TheDigitsOfTheOtherFontsHaveOneWidth;
var
  K, D: Integer;
  F: TGfxFont;
  W: Single;
begin
  for K := UIFONT_TECHNICAL to UIFONT_SOFT do
  begin
    UIFontKind := K;
    for D := 0 to 1 do
    begin
      F := UIFont(13, D = 1);
      W := TextWidth('0000', F);
      AssertEquals(Format('Font %d', [K]), W, TextWidth('1111', F), 0.01);
      AssertEquals(Format('Font %d', [K]), W, TextWidth('7777', F), 0.01);
    end;
  end;
end;

{ letters that move together do so with the digits' feature on as well }
procedure TTestFonts.AFeatureKeepsTheKerning;
var
  F: TGfxFont;
begin
  UIFontKind := UIFONT_TECHNICAL;
  F := UIFont(40);
  AssertTrue('It has the feature', F.Features <> nil);
  AssertTrue('AV is narrower than A and V', TextWidth('AVAVAV', F) < 3 * TextWidth('A', F) + 3 * TextWidth('V', F) - 1);
end;

procedure TTestFonts.BookChangesTitlesOnly;
var
  F, T: TGfxFont;
begin
  F := UIFont(16, True);
  AssertTrue('Standard: a title is as any text', F = UITitleFont(16));
  UIFontKind := UIFONT_BOOK;
  AssertTrue('Book: the text stays', F = UIFont(16, True));
  T := UITitleFont(16);
  AssertTrue('and a title is another font', F <> T);
  AssertTrue('with other widths', Abs(TextWidth(SAMPLE, F) - TextWidth(SAMPLE, T)) > 1);
  UIFontKind := UIFONT_SOFT;
  AssertTrue('Soft: a title is as any text', UIFont(16, True) = UITitleFont(16));
end;

procedure TTestFonts.EachFontKeepsItsOwnTextsInTheCache;
var
  K: Integer;
  F: array[0..UIFONT_COUNT - 1] of TGfxFont;
  M: TGfxFont;
begin
  M := MonoFont(12);
  for K := 0 to UIFONT_COUNT - 1 do
  begin
    UIFontKind := K;
    F[K] := UITitleFont(14);
    AssertTrue('The log keeps its font', M = MonoFont(12));
  end;
  AssertTrue((F[0] <> F[1]) and (F[1] <> F[2]) and (F[2] <> F[3]) and (F[3] <> F[0]));
  UIFontKind := UIFONT_TECHNICAL;
  AssertTrue('Asked again: the one made before', F[1] = UITitleFont(14));
end;

{ rows are made for Segoe UI: no font may need higher ones, and none may be
  so much wider that texts are cut off }
procedure TTestFonts.TheLinesKeepTheirHeight;
var
  K, Px: Integer;
  H, W: array[Boolean] of Single;
begin
  for Px in [12, 13, 16, 24] do
  begin
    UIFontKind := UIFONT_STANDARD;
    H[False] := UIFont(Px).LineHeight;
    W[False] := TextWidth(SAMPLE, UIFont(Px));
    H[True] := UITitleFont(Px).LineHeight;
    W[True] := TextWidth(SAMPLE, UITitleFont(Px));
    for K := 1 to UIFONT_COUNT - 1 do
    begin
      UIFontKind := K;
      AssertTrue(Format('Font %d at %d: line %.2f of %.2f', [K, Px, UIFont(Px).LineHeight, H[False]]), UIFont(Px).LineHeight <= H[False] * 1.03);
      AssertTrue(Format('Title %d at %d: line %.2f of %.2f', [K, Px, UITitleFont(Px).LineHeight, H[True]]), UITitleFont(Px).LineHeight <= H[True] * 1.03);
      AssertTrue(Format('Font %d at %d: %.1f of %.1f wide', [K, Px, TextWidth(SAMPLE, UIFont(Px)), W[False]]), TextWidth(SAMPLE, UIFont(Px)) <= W[False] * 1.05);
      AssertTrue(Format('Title %d at %d: %.1f of %.1f wide', [K, Px, TextWidth(SAMPLE, UITitleFont(Px)), W[True]]), TextWidth(SAMPLE, UITitleFont(Px)) <= W[True] * 1.05);
    end;
  end;
end;

procedure TTestFonts.WithoutTheFontStandardIsDrawn;
var
  F, T: TGfxFont;
begin
  F := UIFont(13);
  T := UITitleFont(16);
  UIFontKind := UIFONT_TECHNICAL;
  GfxTestMissingFont := 'Bahnschrift';
  AssertFalse(UIFontAvailable(UIFONT_TECHNICAL));
  AssertTrue('Standard', F = UIFont(13));
  UIFontKind := UIFONT_BOOK;
  AssertTrue('Sitka is another font', T <> UITitleFont(16));
  GfxTestMissingFont := 'Sitka Subheading';
  AssertTrue('Titles too', T = UITitleFont(16));
end;

type
  TSeen = class(TAuControl)
  public
    Times: Integer;
    procedure DpiChanged; override;
  end;

procedure TSeen.DpiChanged;
begin
  inherited DpiChanged;
  Inc(Times);
end;

procedure TTestFonts.ANewFontLaysTheWindowsOutAgain;
var
  F: TAuForm;
  P: TAuPanel;
  C: TSeen;
begin
  F := TAuForm.CreateAu(nil, 'Test', 300, 200);
  try
    P := TAuPanel.Create(F);
    P.Parent := F.Body;
    C := TSeen.Create(F);
    C.Parent := P;
    C.Times := 0;
    SetUIFont(UIFONT_SOFT);
    AssertEquals(UIFONT_SOFT, UIFontKind);
    AssertEquals('Laid out once', 1, C.Times);
    SetUIFont(UIFONT_SOFT);
    AssertEquals('The same font: nothing to do', 1, C.Times);
    SetUIFont(99);
    AssertEquals('No font: Standard', UIFONT_STANDARD, UIFontKind);
  finally
    F.Free;
  end;
end;

{ saved and read again: every number there is, and no other }
procedure TTestFonts.TheSettingKnowsEveryFont;
var
  I: Integer;
  S: TAppSettings;
  Ini: string;
begin
  Ini := IncludeTrailingPathDelimiter(GetTempDir(False)) + Format('AulumicFontTest_%d.ini', [GetProcessID]);
  try
    for I := 0 to UIFONT_COUNT do
    begin
      S := TAppSettings.CreateFor(Ini);
      try
        S.Load;
        if I = 0 then AssertEquals('At first', UIFONT_STANDARD, S.Data.UIFont);
        S.Data.UIFont := I;
        AssertTrue(S.SaveValues);
      finally
        S.Free;
      end;
      S := TAppSettings.CreateFor(Ini);
      try
        S.Load;
        AssertEquals('Font ' + IntToStr(I), Min(I, UIFONT_COUNT - 1), S.Data.UIFont);
      finally
        S.Free;
      end;
    end;
  finally
    DeleteFile(Ini);
    DeleteFile(Ini + '.bak');
  end;
end;

procedure TTestFonts.TheFontMenuMarksTheFontAndLeavesOutAMissingOne;
var
  M: TAuMenu;

  function Shown(AKind: Integer): string;
  var
    I: Integer;
  begin
    FillFontMenu(M, AKind, nil);
    Result := '';
    for I := 0 to M.Count - 1 do
    begin
      AssertTrue('One of a group', M.Item(I).Radio);
      if M.Item(I).Checked then Result := Result + '*';
      Result := Result + IntToStr(M.Item(I).Tag) + '|';
    end;
  end;

begin
  M := TAuMenu.Create;
  try
    AssertEquals('*0|1|2|3|', Shown(UIFONT_STANDARD));
    AssertEquals('0|1|2|*3|', Shown(UIFONT_BOOK));
    AssertEquals('Its name', 'Book (titles in Sitka)', M.Item(3).Caption);
    GfxTestMissingFont := 'Bahnschrift';
    AssertEquals('Not there: Standard is shown', '*0|2|3|', Shown(UIFONT_TECHNICAL));
    AssertEquals('0|*2|3|', Shown(UIFONT_SOFT));
  finally
    M.Free;
  end;
end;

initialization
  RegisterTest(TTestFonts);
end.
