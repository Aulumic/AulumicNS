unit TestLayouts;

{ ==============================================================================
  AulumicNS tests - TestLayouts
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The layouts of the main window: the picker of Preferences and the setting.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Types, Controls, fpcunit, testregistry, AuTheme, AuBanner,
  AuLayoutPicker, AuMenus, AuLibraryRail, AuLibraryPane, AuTree, uSettingsManager;

type
  TTestLayouts = class(TTestCase)
  published
    procedure ThePickerChoosesByMouseAndKeys;
    procedure EveryLayoutIsShownOnceAndCanBeStored;
    procedure ANarrowWindowGetsClassicForTheColumn;
    procedure TheLayoutMenuMarksTheSettingAndSaysWhatHasNoRoom;
    procedure TheColumnFitsANarrowerWindowBesideTheRail;
    procedure TheRailHasTheIconsOfWhatTheLibraryShows;
    procedure AGroupIsOpenedOnceAndThenKeepsItsPlace;
    procedure TheRailIsStoredAndOffAtFirst;
    procedure TheColumnsPartsNeverLieOverEachOther;
    procedure TheColumnsCoverIsWideWhereTheHeightAllowsIt;
    procedure TheBannerIsAsBeforeAfterBeingAColumn;
  end;

implementation

type
  TOpenPicker = class(TLayoutPicker);

procedure TTestLayouts.ThePickerChoosesByMouseAndKeys;
var
  P: TOpenPicker;
  R: TRect;
  Key: Word;
begin
  CurDpi := 96;
  P := TOpenPicker.Create(nil);
  try
    P.SetBounds(0, 0, 616, LayoutPickerHeight);
    AssertEquals(LAYOUT_CLASSIC, P.Layout);
    R := P.ItemRect(1);
    AssertTrue('Four fit in a row of Preferences', P.ItemRect(3).Right <= 616);
    P.MouseDown(mbLeft, [], (R.Left + R.Right) div 2, 40);
    AssertEquals('A click', LAYOUT_ORDER[1], P.Layout);
    P.MouseDown(mbLeft, [], 610, 40);
    AssertEquals('Beside them: nothing', LAYOUT_ORDER[1], P.Layout);
    Key := 37;
    P.KeyDown(Key, []);
    AssertEquals('The left arrow', LAYOUT_CLASSIC, P.Layout);
    Key := 37;
    P.KeyDown(Key, []);
    AssertEquals('It ends there', LAYOUT_CLASSIC, P.Layout);
    Key := 39;
    P.KeyDown(Key, []);
    AssertEquals('The right arrow', LAYOUT_ORDER[1], P.Layout);
    P.Layout := 99;
    AssertEquals('An unknown number changes nothing', LAYOUT_ORDER[1], P.Layout);
  finally
    P.Free;
  end;
end;

procedure TTestLayouts.EveryLayoutIsShownOnceAndCanBeStored;
var
  I, K, N: Integer;
  S: TAppSettings;
  Ini: string;
begin
  { saved and read again: every number there is, and no other }
  Ini := IncludeTrailingPathDelimiter(GetTempDir(False)) + Format('AulumicLayoutTest_%d.ini', [GetProcessID]);
  try
    for I := 0 to LAYOUT_LAST + 1 do
    begin
      S := TAppSettings.CreateFor(Ini);
      try
        S.Load;
        S.Data.WindowLayout := I;
        AssertTrue(S.SaveValues);
      finally
        S.Free;
      end;
      S := TAppSettings.CreateFor(Ini);
      try
        S.Load;
        AssertEquals('Layout ' + IntToStr(I), Math.Min(I, LAYOUT_LAST), S.Data.WindowLayout);
      finally
        S.Free;
      end;
    end;
  finally
    DeleteFile(Ini);
    DeleteFile(Ini + '.bak');
  end;
  for I := 0 to LAYOUT_LAST do
  begin
    N := 0;
    for K := 0 to High(LAYOUT_ORDER) do
      if LAYOUT_ORDER[K] = I then Inc(N);
    AssertEquals(LAYOUT_NAMES[I], 1, N);
    AssertTrue(LAYOUT_NAMES[I] <> '');
  end;
  AssertEquals('Classic at first', LAYOUT_CLASSIC, AppSettings.DefaultData.WindowLayout);
end;

procedure TTestLayouts.ANarrowWindowGetsClassicForTheColumn;
begin
  CurDpi := 96;
  AssertEquals('Wide enough', LAYOUT_COVER_COLUMN, LayoutForWidth(LAYOUT_COVER_COLUMN, COVER_COLUMN_MIN_WINDOW));
  AssertEquals('Too narrow', LAYOUT_CLASSIC, LayoutForWidth(LAYOUT_COVER_COLUMN, COVER_COLUMN_MIN_WINDOW - 1));
  AssertEquals('The top bar fits every window', LAYOUT_TOP_BAR, LayoutForWidth(LAYOUT_TOP_BAR, 400));
  CurDpi := 144;
  try
    AssertEquals('At 150 % the same window in pixels is narrower', LAYOUT_CLASSIC, LayoutForWidth(LAYOUT_COVER_COLUMN, 1400));
    AssertEquals(LAYOUT_COVER_COLUMN, LayoutForWidth(LAYOUT_COVER_COLUMN, 1500));
  finally
    CurDpi := 96;
  end;
  AssertEquals('The width at first', ColumnDefaultWidth, AppSettings.DefaultData.CoverColumnWidth);
end;

function ColumnBanner(APeople: Integer): TNowPlayingBanner;
var
  Names: array of string;
  I: Integer;
begin
  CurDpi := 96;
  Result := TNowPlayingBanner.Create(nil);
  Result.Playing := True;
  Result.Title := 'Symphony No. 9 in D minor, Op. 125: IV. Presto - Allegro assai';
  Result.Album := 'First Light';
  Result.Genre := 'Classical';
  Result.Meta := 'Track 1 of 8 - 1:24 / 47:18';
  Result.Codec := 'FLAC';
  Result.Resolution := '24 bit / 192 kHz';
  Result.Channels := 'Stereo';
  Result.RateText := 'Bit-perfect: 192 kHz';
  Result.Badge := bbBitPerfect;
  Result.HasBooklet := True;
  SetLength(Names, APeople);
  for I := 0 to APeople - 1 do Names[I] := Format('Person %d', [I + 1]);
  Result.SetArtists(Names);
  Result.ShowMeter := True;
  Result.Column := True;
end;

procedure TTestLayouts.TheLayoutMenuMarksTheSettingAndSaysWhatHasNoRoom;
var
  M: TAuMenu;

  function Shown: string;
  var
    I: Integer;
  begin
    Result := '';
    for I := 0 to M.Count - 1 do
    begin
      AssertTrue('One of a group', M.Item(I).Radio);
      AssertEquals('The layout of the entry', LAYOUT_ORDER[I], M.Item(I).Tag);
      if M.Item(I).Checked then Result := Result + '*';
      Result := Result + M.Item(I).Caption + '|';
    end;
  end;

begin
  CurDpi := 96;
  M := TAuMenu.Create;
  try
    FillLayoutMenu(M, LAYOUT_TOP_BAR, 1400, False, nil);
    AssertEquals('Classic|Cover column|*Top bar|', Shown);
    FillLayoutMenu(M, LAYOUT_COVER_COLUMN, 900, False, nil);
    AssertEquals('Filled again, too narrow', 'Classic|*Cover column (window too narrow)|Top bar|', Shown);
    FillLayoutMenu(M, LAYOUT_CLASSIC, 900, False, nil);
    AssertEquals('It says so before it is chosen', '*Classic|Cover column (window too narrow)|Top bar|', Shown);
    FillLayoutMenu(M, LAYOUT_COVER_COLUMN, 900, True, nil);
    AssertEquals('Room beside the rail', 'Classic|*Cover column|Top bar|', Shown);
  finally
    M.Free;
  end;
end;

procedure TTestLayouts.TheColumnFitsANarrowerWindowBesideTheRail;
begin
  CurDpi := 96;
  AssertEquals(LAYOUT_COVER_COLUMN, LayoutForWidth(LAYOUT_COVER_COLUMN, COVER_COLUMN_MIN_WITH_RAIL, True));
  AssertEquals(LAYOUT_CLASSIC, LayoutForWidth(LAYOUT_COVER_COLUMN, COVER_COLUMN_MIN_WITH_RAIL - 1, True));
  AssertEquals('Not without it', LAYOUT_CLASSIC, LayoutForWidth(LAYOUT_COVER_COLUMN, COVER_COLUMN_MIN_WITH_RAIL, False));
end;

type
  TPickNote = class
    Item, Count: Integer;
    procedure Pick(Sender: TObject; AItem: Integer);
  end;

procedure TPickNote.Pick(Sender: TObject; AItem: Integer);
begin
  Item := AItem;
  Inc(Count);
end;

procedure TTestLayouts.TheRailHasTheIconsOfWhatTheLibraryShows;
var
  R: TLibraryRail;
  P: TPickNote;
  I, Last: Integer;
begin
  CurDpi := 96;
  P := TPickNote.Create;
  R := TLibraryRail.Create(nil);
  try
    R.OnPick := @P.Pick;
    R.ShowItems(True, False, True, True);
    AssertTrue(R.Button(RAIL_ARTISTS).Visible);
    AssertFalse('Composers are off', R.Button(RAIL_COMPOSERS).Visible);
    AssertTrue('The tiles are always there', R.Button(RAIL_TILES).Visible);
    { from the top down, none over another }
    Last := 0;
    for I := 0 to RAIL_LAST do
      if R.Button(I).Visible then
      begin
        AssertTrue(Format('Icon %d is below the one before', [I]), R.Button(I).Top >= Last);
        AssertTrue((R.Button(I).Left >= 0) and (R.Button(I).Left + R.Button(I).Width <= RAIL_WIDTH));
        Last := R.Button(I).Top + R.Button(I).Height;
      end;
    R.ShowItems(False, False, False, False);
    AssertTrue('Folders, search and tiles stay', R.Button(RAIL_FOLDERS).Visible and R.Button(RAIL_SEARCH).Visible and
      R.Button(RAIL_TILES).Visible);
    AssertFalse(R.Button(RAIL_GENRES).Visible);
    R.Button(RAIL_SEARCH).Click;
    AssertEquals(RAIL_SEARCH, P.Item);
    AssertEquals(1, P.Count);
    AssertEquals('The rail opens nothing by itself', RAIL_NONE, R.OpenItem);
    R.OpenItem := RAIL_SEARCH;
    AssertTrue(R.Button(RAIL_SEARCH).Active);
    R.OpenItem := RAIL_NONE;
    AssertFalse(R.Button(RAIL_SEARCH).Active);
  finally
    R.Free;
    P.Free;
  end;
end;

procedure TTestLayouts.AGroupIsOpenedOnceAndThenKeepsItsPlace;
var
  L: TLibraryPane;
  N: TAuTreeNode;
begin
  CurDpi := 96;
  L := TLibraryPane.Create(nil);
  try
    L.SetBounds(0, 0, 300, 400);
    L.FillDemo;
    L.GoToGroup(lcArtists);
    N := L.Tree.FocusedNode;
    AssertTrue(L.Category(N) = lcArtists);
    AssertTrue(N.Expanded and (L.FocusedGroup = lcArtists));
    if N.Count > 0 then
    begin
      L.Tree.SelectNode(N.Children[0]);
      AssertTrue('A node in the group belongs to it', L.FocusedGroup = lcArtists);
      L.GoToGroup(lcArtists);
      AssertTrue('The place is kept', L.Tree.FocusedNode = N.Children[0]);
    end;
    L.GoToGroup(lcGenres);
    AssertTrue('Another group', L.FocusedGroup = lcGenres);
    L.GoToGroup(lcArtists);
    AssertTrue(L.FocusedGroup = lcArtists);
  finally
    L.Free;
  end;
end;

procedure TTestLayouts.TheRailIsStoredAndOffAtFirst;
var
  S: TAppSettings;
  Ini: string;
begin
  Ini := IncludeTrailingPathDelimiter(GetTempDir(False)) + Format('AulumicRailTest_%d.ini', [GetProcessID]);
  try
    S := TAppSettings.CreateFor(Ini);
    try
      S.Load;
      AssertFalse('Off at first', S.Data.LibraryRail);
      S.Data.LibraryRail := True;
      AssertTrue(S.SaveValues);
    finally
      S.Free;
    end;
    S := TAppSettings.CreateFor(Ini);
    try
      S.Load;
      AssertTrue('Read again', S.Data.LibraryRail);
    finally
      S.Free;
    end;
  finally
    DeleteFile(Ini);
  end;
end;

procedure TTestLayouts.TheColumnsPartsNeverLieOverEachOther;
var
  B: TNowPlayingBanner;
  W, H, N, K: Integer;
  Where: string;
begin
  for N in [0, 1, 2, 9] do
  begin
    B := ColumnBanner(N);
    try
      for K := 0 to 1 do
      begin
        B.ShowSpectrum := K = 1;
        W := ColumnMinWidth;
        while W <= ColumnMaxWidth do
        begin
          H := 380;
          while H <= 1300 do
          begin
            B.SetBounds(0, 0, W, H);
            Where := Format('%d x %d, %d people, meter %d', [W, H, N, K]);
            AssertTrue(Where + ': the cover is inside', (B.CoverRect.Left >= 20) and (B.CoverRect.Right <= W - 20));
            AssertTrue(Where + ': the cover is square and can be seen',
              (B.CoverRect.Right - B.CoverRect.Left = B.CoverRect.Bottom - B.CoverRect.Top) and
              (B.CoverRect.Bottom - B.CoverRect.Top >= 100));
            AssertTrue(Where + ': the text ends above the source', B.TextBottom <= B.ColumnFootTop);
            AssertTrue(Where + ': the text begins below the cover', B.TextBottom > B.CoverRect.Bottom);
            if B.Spectrum.Visible then
              AssertTrue(Where + ': the spectrum is at the foot', (B.Spectrum.Top > B.ColumnFootTop) and
                (B.Spectrum.Top + B.Spectrum.Height <= H - 16));
            if B.Meter.Visible then
              AssertTrue(Where + ': the meter is beside the text', (B.Meter.Left >= B.TextRight) and
                (B.Meter.Top > B.CoverRect.Bottom) and (B.Meter.Top + B.Meter.Height <= H));
            AssertFalse(Where + ': one of the two', B.Spectrum.Visible and B.Meter.Visible);
            Inc(H, 23);
          end;
          Inc(W, 50);
        end;
      end;
    finally
      B.Free;
    end;
  end;
end;

procedure TTestLayouts.TheColumnsCoverIsWideWhereTheHeightAllowsIt;
var
  B: TNowPlayingBanner;
begin
  B := ColumnBanner(9);
  try
    B.SetBounds(0, 0, 340, 900);
    AssertEquals('As wide as the column', 300, B.CoverRect.Right - B.CoverRect.Left);
    AssertTrue('Some of the people are left for the menu', Length(B.OverflowPeople) < 9);
    B.SetBounds(0, 0, 340, 1300);
    AssertEquals('In a high window all of them are shown', 0, Length(B.OverflowPeople));
    B.SetBounds(0, 0, 340, 480);
    AssertTrue('In a low one the cover is smaller', B.CoverRect.Right - B.CoverRect.Left < 300);
  finally
    B.Free;
  end;
end;

procedure TTestLayouts.TheBannerIsAsBeforeAfterBeingAColumn;
var
  B: TNowPlayingBanner;
  Cover: TRect;
  TL, TR, TB: Integer;
begin
  B := ColumnBanner(3);
  try
    B.Column := False;
    B.SetBounds(0, 0, 1200, 200);
    Cover := B.CoverRect;
    TL := B.TextLeft;
    TR := B.TextRight;
    TB := B.TextBottom;
    B.Column := True;
    B.SetBounds(0, 0, 340, 800);
    B.Column := False;
    B.SetBounds(0, 0, 1200, 200);
    AssertTrue('The cover', EqualRect(Cover, B.CoverRect));
    AssertTrue('The text', (TL = B.TextLeft) and (TR = B.TextRight) and (TB = B.TextBottom));
  finally
    B.Free;
  end;
end;

initialization
  RegisterTest(TTestLayouts);
end.
