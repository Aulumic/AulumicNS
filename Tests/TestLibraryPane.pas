{ =============================================================================
  AulumicNS tests - TestLibraryPane
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The library pane's tree with a made-up library (no file is read): the tree
  keeps its opened nodes, its selection and its scroll position when it is
  built again from the library; a search that is emptied gives back the tree
  as it was before the search; a search on screen survives a rebuild.
  =============================================================================}
unit TestLibraryPane;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, LCLType, fpcunit, testregistry, AuControls,
  uLibraryTypes, uLibraryManager, uSettingsManager, AuTree, AuLibraryPane, AuLibraryTiles, TestHelpers;

type
  TTestLibraryPane = class(TTestCase)
  private
    FDir: string;
    FForm: TForm;
    FLib: TLibraryManager;
    FPane: TLibraryPane;
    FKept: TAppSettingsData;
    procedure Fill(AArtists: Integer);
    procedure FillFiles(const ARoots, AFiles: array of string);
    procedure Pick(const APaths: array of string);
    function Artists: TAuTreeNode;
    function Node(const APath: string): TAuTreeNode;
    function Open(const APath: string): TAuTreeNode;
    function PathOfTop: string;
    function SelectedPaths: string;
    procedure Search(const AText: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheOrderOfTheTilesComesBackWithItsDirection;
    procedure ARebuildKeepsOpenNodesSelectionAndScrollPosition;
    procedure ANodeThatIsGoneLeavesTheFocusOnItsParent;
    procedure AMenusNodeIsFoundAgainByItsPathAfterARebuild;
    procedure AnEmptiedSearchGivesTheTreeBack;
    procedure ASearchOnScreenSurvivesARebuild;
    procedure ATileSearchShowsTheAlbumsOfTheTracksFound;
    procedure TheNameListsAreAsAListSortsThem;
    procedure OneSwitchShowsAndChoosesTheView;
    procedure AFolderAndWhatIsInItGiveEachTrackOnce;
    procedure TwoLibraryFoldersOfOneNameAreToldApart;
    procedure AClosedNodeTakesOverTheSelection;
    procedure ANameInQuotationMarksKeepsItsPlace;
    procedure RefreshingLeavesWhatIsClosedClosed;
    procedure ASearchShowsOnlyTheGroupsOfTheTree;
    procedure ATileOfASearchIsShownInItsFolder;
    procedure DownAndEscapeInASearch;
    procedure ASpaceBelongsToANameBeingTyped;
    procedure AClickBesideTheTilesSelectsNothing;
  end;

implementation

type
  TControlAccess = class(TAuControl);

const
  SEP = #1;
  { the drives of the made-up libraries are not there }
  GONE = ' (not available)';

procedure TTestLibraryPane.SetUp;
begin
  FKept := AppSettings.Data;
  AppSettings.Data.ShowLibArtist := True;
  AppSettings.Data.ShowLibAlbum := True;
  AppSettings.Data.ShowLibGenre := False;
  AppSettings.Data.ShowLibComposer := False;
  FDir := CreateTestDir;
  FLib := TLibraryManager.Create(FDir + 'library.adb');
  FForm := TForm.CreateNew(nil);
  FForm.SetBounds(0, 0, 400, 500);
  FPane := TLibraryPane.Create(FForm);
  FPane.Parent := FForm;
  FPane.SetBounds(0, 0, 400, 500);
end;

procedure TTestLibraryPane.TearDown;
begin
  FreeAndNil(FForm);
  FreeAndNil(FLib);
  RemoveTestDir(FDir);
  AppSettings.Data := FKept;
end;

{ a start puts the stored order of the tiles back: every order, forwards and
  backwards, and leaves the settings as they were }
procedure TTestLibraryPane.TheOrderOfTheTilesComesBackWithItsDirection;
var
  I: Integer;
  Rev: Boolean;
  What: string;
begin
  Fill(3);
  for I := 0 to Ord(High(TTileSort)) do
    for Rev in [False, True] do
    begin
      What := Format('order %d, reverse %s', [I, BoolToStr(Rev, True)]);
      FreeAndNil(FPane);
      FPane := TLibraryPane.Create(FForm);
      FPane.Parent := FForm;
      AppSettings.Data.LibraryTileSort := I;
      AppSettings.Data.LibraryTileSortRev := Rev;
      FPane.Init(FLib);
      AssertEquals(What + ': the order', I, Ord(FPane.Tiles.Sort));
      AssertEquals(What + ': the direction', Rev, FPane.Tiles.Reverse);
      AssertEquals(What + ': the order stored', I, AppSettings.Data.LibraryTileSort);
      AssertEquals(What + ': the direction stored', Rev, AppSettings.Data.LibraryTileSortRev);
    end;
end;

{ the switch tree / tiles: one control of two parts in a wide pane, one
  button that switches to and fro in a narrow one; it always shows the view
  in use, however the view was changed }
procedure TTestLibraryPane.OneSwitchShowsAndChoosesTheView;
begin
  Fill(3);
  FPane.Init(FLib);
  { the top row is laid out by its width only on a window that is shown:
    shown off the screen, for a moment }
  FForm.SetBounds(-4000, -4000, 400, 500);
  FForm.Show;
  try
    AssertTrue('A wide pane shows the switch', FPane.ViewSwitch.Visible);
    AssertFalse('and not the single button', FPane.BtnTiles.Visible);
    AssertEquals('The tree is chosen', 0, FPane.ViewSwitch.ItemIndex);
    FPane.ViewSwitch.ItemIndex := 1;
    AssertTrue('Its second part shows the tiles', FPane.TileMode);
    AssertTrue('The choice is stored', AppSettings.Data.LibraryTiles);
    FPane.ViewSwitch.ItemIndex := 0;
    AssertFalse('Its first part the tree', FPane.TileMode);
    FPane.SetTileMode(True, False);
    AssertEquals('Another way to the tiles moves the switch too', 1, FPane.ViewSwitch.ItemIndex);
    AssertTrue('and marks the single button', FPane.BtnTiles.Active);
    FPane.SetTileMode(False, False);
    AssertEquals('and back', 0, FPane.ViewSwitch.ItemIndex);
    { narrow: the single button switches to and fro }
    FPane.Width := 200;
    AssertFalse('A narrow pane hides the switch', FPane.ViewSwitch.Visible);
    AssertTrue('and shows the single button', FPane.BtnTiles.Visible);
    FPane.BtnTiles.Click;
    AssertTrue('A click shows the tiles', FPane.TileMode);
    FPane.BtnTiles.Click;
    AssertFalse('the next the tree', FPane.TileMode);
    AssertEquals('The Tab order of the top row', 'rail@6 search@46 tiles@' + IntToStr(FPane.BtnTiles.Left) +
      ' rescan@' + IntToStr(FPane.BtnRescan.Left), FPane.TopTabOrder);
    FPane.Width := 400;
    AssertTrue('Wide again: the switch', FPane.ViewSwitch.Visible);
    AssertEquals('The Tab order of the top row', 'rail@6 search@46 view@' + IntToStr(FPane.ViewSwitch.Left) +
      ' rescan@' + IntToStr(FPane.BtnRescan.Left), FPane.TopTabOrder);
    AssertTrue('The search box ends before the switch', FPane.Search.Left + FPane.Search.Width < FPane.ViewSwitch.Left);
  finally
    FForm.Hide;
  end;
end;

{ AArtists artists "Artist 01" .., three albums each, two tracks per album }
procedure TTestLibraryPane.Fill(AArtists: Integer);
var
  A: TTrackInfoArray;
  T: TTrackInfo;
  I, Alb, Trk, N: Integer;
  Folders, Links: TStringList;
begin
  A := nil;
  SetLength(A, AArtists * 6);
  N := 0;
  for I := 1 to AArtists do
    for Alb := 1 to 3 do
      for Trk := 1 to 2 do
      begin
        T := Default(TTrackInfo);
        T.Artist := Format('Artist %.2d', [I]);
        T.AlbumArtist := T.Artist;
        T.Album := Format('Album %.2d-%d', [I, Alb]);
        T.Title := Format('Song %d', [Trk]);
        T.TrackNumber := Trk;
        T.FolderDir := Format('m:\%.2d\%d\', [I, Alb]);
        T.FilePath := T.FolderDir + Format('%.2d.flac', [Trk]);
        A[N] := T;
        Inc(N);
      end;
  Folders := TStringList.Create;
  Links := TStringList.Create;
  try
    Folders.Add('m:\');
    FLib.ReplaceContent(A, Folders, Links);
  finally
    Links.Free;
    Folders.Free;
  end;
end;

{ a library of these folders and files ("folder\file.flac|album|title") }
procedure TTestLibraryPane.FillFiles(const ARoots, AFiles: array of string);
var
  A: TTrackInfoArray;
  T: TTrackInfo;
  SL, Folders, Links: TStringList;
  I: Integer;
begin
  A := nil;
  SetLength(A, Length(AFiles));
  SL := TStringList.Create;
  Folders := TStringList.Create;
  Links := TStringList.Create;
  try
    SL.Delimiter := '|';
    SL.StrictDelimiter := True;
    SL.QuoteChar := #0;
    for I := 0 to High(AFiles) do
    begin
      SL.DelimitedText := AFiles[I];
      T := Default(TTrackInfo);
      T.Artist := 'Somebody';
      T.AlbumArtist := T.Artist;
      T.Genre := 'Jazz';
      T.Album := SL[1];
      T.Title := SL[2];
      T.TrackNumber := I + 1;
      T.FilePath := SL[0];
      T.FolderDir := ExtractFileDir(SL[0]);
      A[I] := T;
    end;
    for I := 0 to High(ARoots) do Folders.Add(ARoots[I]);
    FLib.ReplaceContent(A, Folders, Links);
  finally
    Links.Free;
    Folders.Free;
    SL.Free;
  end;
end;

{ exactly these nodes selected, the last one with the focus; a part of a path
  is a caption, or a caption, #2 and the folder where two are alike }
procedure TTestLibraryPane.Pick(const APaths: array of string);
var
  I: Integer;
  N: TAuTreeNode;
begin
  N := FPane.Tree.FindPath(APaths[High(APaths)], True);
  AssertEquals('found', APaths[High(APaths)][Length(APaths[High(APaths)])], N.Caption[Length(N.Caption)]);
  FPane.Tree.SelectNode(N);
  for I := 0 to High(APaths) - 1 do FPane.Tree.FindPath(APaths[I], True).Selected := True;
end;

{ a folder selected together with its tracks and a folder in it }
procedure TTestLibraryPane.AFolderAndWhatIsInItGiveEachTrackOnce;
var
  L: TTrackList;
  N, C: TAuTreeNode;
  I: Integer;
begin
  FillFiles(['m:\Music'], ['m:\Music\A\1.flac|A|One', 'm:\Music\A\2.flac|A|Two', 'm:\Music\A\Disc 2\1.flac|A|Three',
    'm:\Music\B\1.flac|B|Four']);
  FPane.Init(FLib);
  N := Open('Folders' + SEP + 'Music' + GONE + SEP + 'A');
  FPane.Tree.SelectNode(N);
  for I := 0 to N.Count - 1 do N[I].Selected := True;
  L := TTrackList.Create;
  try
    FPane.CollectTracks(FPane.ActionNodes, L);
    AssertEquals('Each track once', 3, L.Count);
    { the same tracks under another group of the tree }
    C := Open('Albums' + SEP + 'Somebody - B');
    C.Selected := True;
    C[0].Selected := True;
    Open('Artists' + SEP + 'Somebody').Selected := True;
    L.Clear;
    FPane.CollectTracks(FPane.ActionNodes, L);
    AssertEquals('The whole library, each track once', 4, L.Count);
    AssertEquals('the folder''s order first', 'm:\Music\A\1.flac m:\Music\A\2.flac m:\Music\A\Disc 2\1.flac',
      L[0]^.FilePath + ' ' + L[1]^.FilePath + ' ' + L[2]^.FilePath);
  finally
    L.Free;
  end;
end;

{ D:\Music and E:\Music: what is selected and opened in the second stays
  there when the tree is built again, at F5, in a search and at a restart }
procedure TTestLibraryPane.TwoLibraryFoldersOfOneNameAreToldApart;
const
  SECOND = 'Folders' + SEP + 'Music' + #2'n:\Music';
var
  What: string;

  procedure Check(const AWhat: string);
  var
    N: TAuTreeNode;
  begin
    What := AWhat + ': ';
    N := FPane.Tree.FocusedNode;
    AssertNotNull(What + 'a focus', N);
    AssertEquals(What + 'the album of the second folder', 'n:\Music\Same', N.Path);
    AssertTrue(What + 'selected', N.Selected);
    AssertEquals(What + 'alone', 1, FPane.Tree.SelCount);
    AssertTrue(What + 'opened', N.Expanded);
    AssertFalse(What + 'the first folder stays closed', FPane.Tree.FindPath('Folders', False)[0].Expanded);
  end;

begin
  FillFiles(['m:\Music', 'n:\Music'], ['m:\Music\Same\1.flac|Same|One', 'n:\Music\Same\1.flac|Same|Two']);
  FPane.Init(FLib);
  FPane.Tree.SelectNode(Open(SECOND + SEP + 'Same'));
  Check('Before');
  AssertEquals('The text to show has the names alone', 'Folders' + SEP + 'Music' + GONE + SEP + 'Same',
    PathCaptions(FPane.Tree.NodePath(FPane.Tree.FocusedNode)));
  FPane.RefreshLibrary;
  Check('Built again');
  FPane.RefreshCurrentFolder;
  Check('F5');
  Search('One');
  AssertTrue('A search', FPane.SearchActive);
  Search('');
  Check('After a search');
  FPane.SaveView;
  FreeAndNil(FPane);
  FPane := TLibraryPane.Create(FForm);
  FPane.Parent := FForm;
  FPane.SetBounds(0, 0, 400, 500);
  FPane.Init(FLib, True);
  Check('After a restart');
  { the settings of an earlier version hold the names alone }
  AppSettings.Data.LibraryExpanded := 'Folders||Folders|Music' + GONE;
  AppSettings.Data.LibrarySelection := 'Folders|Music' + GONE + '|Same';
  FPane.Init(FLib, True);
  AssertEquals('Names alone lead to the first', 'm:\Music\Same', FPane.Tree.FocusedNode.Path);
end;

{ what is selected in a branch that is closed is out of sight: the closed
  node is selected in its place }
procedure TTestLibraryPane.AClosedNodeTakesOverTheSelection;
const
  A1 = 'Artists' + SEP + 'Artist 01';
  A2 = 'Artists' + SEP + 'Artist 02';
begin
  Fill(3);
  FPane.Init(FLib);
  Pick([A2, A1 + SEP + 'Album 01-1', A1 + SEP + 'Album 01-2']);
  FPane.Tree.Collapse(Node(A1));
  AssertEquals('Closed', 'Artists > Artist 01 | Artists > Artist 02', SelectedPaths);
  AssertTrue('and has the focus', FPane.Tree.FocusedNode = Node(A1));

  Pick([A2, A1 + SEP + 'Album 01-1']);
  FPane.Tree.Collapse(Node(A2));
  AssertEquals('Another branch closed: nothing moves', 'Artists > Artist 01 > Album 01-1 | Artists > Artist 02',
    SelectedPaths);

  FPane.Tree.CollapseAll;
  AssertEquals('Collapse all', 'Artists', SelectedPaths);
  AssertTrue('the focus too', FPane.Tree.FocusedNode = Artists);

  Pick([A1 + SEP + 'Album 01-1']);
  FPane.Tree.Expand(Node(A1));
  FPane.Tree.Accordion := True;
  FPane.Tree.Expand(Node(A2));
  AssertEquals('Closed by itself when another is opened', 'Artists > Artist 01', SelectedPaths);
  AssertTrue(FPane.Tree.FocusedNode = Node(A1));
end;

procedure TTestLibraryPane.ANameInQuotationMarksKeepsItsPlace;
begin
  FillFiles(['m:\Music'], ['m:\Music\A\1.flac|"Heroes"|One', 'm:\Music\B\1.flac|Low|Two']);
  FPane.Init(FLib);
  FPane.Tree.SelectNode(Open('Artists' + SEP + 'Somebody' + SEP + '"Heroes"'));
  AssertEquals('Artists > Somebody > "Heroes"', SelectedPaths);
  FPane.RefreshLibrary;
  AssertEquals('Built again', 'Artists > Somebody > "Heroes"', SelectedPaths);
end;

procedure TTestLibraryPane.RefreshingLeavesWhatIsClosedClosed;
begin
  Fill(3);
  FPane.Init(FLib);
  FPane.Tree.SelectNode(Open('Folders')[0]);
  AssertFalse('closed', FPane.Tree.FocusedNode.Expanded);
  FPane.RefreshCurrentFolder;
  AssertFalse('F5 on a closed folder', FPane.Tree.FocusedNode.Expanded);
  FPane.Tree.Expand(FPane.Tree.FocusedNode);
  FPane.RefreshCurrentFolder;
  AssertTrue('F5 on an open folder', FPane.Tree.FocusedNode.Expanded);

  Search('Song');
  FPane.Tree.Collapse(Artists);
  FPane.RefreshLibrary;
  AssertFalse('A group closed in a search', Artists.Expanded);
  AssertTrue('and one that is open', FPane.Tree.FindPath('Albums', False).Expanded);
end;

procedure TTestLibraryPane.ASearchShowsOnlyTheGroupsOfTheTree;

  function Groups: string;
  var
    I: Integer;
  begin
    Result := '';
    for I := 0 to FPane.Tree.RootCount - 1 do Result := Result + FPane.Tree.Roots(I).Caption + ' ';
  end;

begin
  FillFiles(['m:\Music'], ['m:\Music\A\1.flac|A|One']);
  AppSettings.Data.ShowLibGenre := True;
  FPane.Init(FLib);
  Search('One');
  AssertEquals('Folders Artists Albums Genres Tracks ', Groups);
  AppSettings.Data.ShowLibArtist := False;
  AppSettings.Data.ShowLibAlbum := False;
  AppSettings.Data.ShowLibGenre := False;
  FPane.RefreshLibrary;
  AssertEquals('Folders Tracks ', Groups);
end;

{ "Show in tree" for a tile a search found: the search is left, the album's
  folder is shown, and of an album found in part the tracks found are
  selected }
procedure TTestLibraryPane.ATileOfASearchIsShownInItsFolder;
begin
  FillFiles(['m:\Music'], ['m:\Music\A\1.flac|A|Rain', 'm:\Music\A\2.flac|A|Sun', 'm:\Music\A\3.flac|A|Rain again',
    'm:\Music\B\1.flac|B|Snow']);
  FPane.Init(FLib);
  FPane.SetTileMode(True, False);
  Search('Rain');
  AssertEquals('One album', 1, FPane.Tiles.TileCount);
  FPane.ShowTileInTree(0);
  AssertFalse('The tree', FPane.TileMode);
  AssertFalse('without the search', FPane.SearchActive);
  AssertEquals('', FPane.Search.Text);
  AssertEquals('The tracks found', 'm:\Music\A\1.flac', FPane.Tree.SelectedNodes[0].Path);
  AssertEquals('both', 2, FPane.Tree.SelCount);
  AssertEquals('m:\Music\A\3.flac', FPane.Tree.SelectedNodes[1].Path);

  FPane.SetTileMode(True, False);
  Search('Snow');
  FPane.ShowTileInTree(0);
  AssertEquals('An album found whole: its folder', 1, FPane.Tree.SelCount);
  AssertEquals('m:\Music\B', FPane.Tree.FocusedNode.Path);
end;

{ the keyboard goes from the search box to what was found, and Escape in the
  list ends the search }
procedure TTestLibraryPane.DownAndEscapeInASearch;
var
  Key: Word;

  function Press(AControl: TAuControl; AKey: Word): Boolean;
  begin
    Key := AKey;
    TControlAccess(AControl).KeyDown(Key, []);
    Result := Key = 0;
  end;

begin
  Fill(3);
  FPane.Init(FLib);
  Pick(['Artists' + SEP + 'Artist 02']);
  FForm.SetBounds(-4000, -4000, 400, 500);
  FForm.Show;
  try
    FPane.Search.SetFocus;
    { typed just now: the search has not been made yet }
    FPane.Search.Text := 'Song 1';
    FPane.Search.OnChange(FPane.Search);
    AssertFalse(FPane.SearchActive);
    AssertTrue('Down is taken', Press(FPane.Search, VK_DOWN));
    AssertTrue('The search is made', FPane.SearchActive);
    AssertTrue('The first thing found is selected', FPane.Tree.FocusedNode = FPane.Tree.Roots(0)[0]);
    AssertEquals(1, FPane.Tree.SelCount);
    AssertTrue('The tree has the focus', FPane.Tree.Focused);
    AssertTrue('Escape is taken', Press(FPane.Tree, VK_ESCAPE));
    AssertFalse('The search is over', FPane.SearchActive);
    AssertEquals('', FPane.Search.Text);
    AssertEquals('The tree as before', 'Artists > Artist 02', SelectedPaths);
    AssertTrue('and still has the focus', FPane.Tree.Focused);
    AssertFalse('Without a search Escape is not taken', Press(FPane.Tree, VK_ESCAPE));

    FPane.Search.SetFocus;
    Search('No such thing');
    Press(FPane.Search, VK_RETURN);
    AssertTrue('Nothing found: the box keeps the focus', FPane.Search.Focused);

    FPane.SetTileMode(True, False);
    Search('Artist 03');
    Press(FPane.Search, VK_RETURN);
    AssertTrue('The tiles have the focus', FPane.Tiles.Grid.Focused);
    AssertEquals('The first tile', 1, FPane.Tiles.Grid.SelCount);
    Press(FPane.Tiles.Grid, VK_ESCAPE);
    AssertEquals('Escape in the tiles', '', FPane.Search.Text);
    AssertTrue('All albums of the node again', FPane.Tiles.TileCount <> 0);
  finally
    FForm.Hide;
  end;
end;

procedure TTestLibraryPane.AClickBesideTheTilesSelectsNothing;
begin
  Fill(1);
  FPane.Init(FLib);
  FPane.SetTileMode(True, False);
  FPane.Tiles.Grid.SelectOnly(1);
  AssertEquals('Below the tiles', -1, FPane.Tiles.Grid.IndexAt(5, 5000));
  TControlAccess(TAuControl(FPane.Tiles.Grid)).FocusOnClick := False;
  TControlAccess(TAuControl(FPane.Tiles.Grid)).MouseDown(mbLeft, [ssLeft], 5, 5000);
  AssertEquals('Nothing selected', 0, FPane.Tiles.Grid.SelCount);
  AssertEquals('The focus stays', 1, FPane.Tiles.Grid.FocusIndex);
end;

{ alone the space is Play / Pause (the main window asks TypingText) }
procedure TTestLibraryPane.ASpaceBelongsToANameBeingTyped;
var
  Ch: TUTF8Char;

  function Type_(AControl: TAuControl; const AText: string): Boolean;
  begin
    Ch := AText;
    TControlAccess(AControl).UTF8KeyPress(Ch);
    Result := Ch = '';
  end;

var
  Key: Word;
begin
  Fill(3);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  AssertFalse('Nothing typed', FPane.Tree.TypingText);
  AssertFalse('A space alone is left', Type_(FPane.Tree, ' '));
  Type_(FPane.Tree, 'a');
  Type_(FPane.Tree, 'rtist');
  AssertTrue('Within a name', FPane.Tree.TypingText);
  AssertTrue('the space is taken', Type_(FPane.Tree, ' '));
  Type_(FPane.Tree, '03');
  AssertEquals('Artists > Artist 03', SelectedPaths);
  Key := VK_UP;
  TControlAccess(TAuControl(FPane.Tree)).KeyDown(Key, []);
  AssertFalse('A key that moves ends the name', FPane.Tree.TypingText);
  Type_(FPane.Tree, 'a');
  Sleep(TYPE_AHEAD_MS + 50);
  AssertFalse('and so does a pause', FPane.Tree.TypingText);
  AssertFalse(Type_(FPane.Tree, ' '));

  FPane.SetTileMode(True, False);
  AssertFalse('Tiles: a space alone is left', Type_(FPane.Tiles.Grid, ' '));
  Type_(FPane.Tiles.Grid, 'a');
  AssertTrue(FPane.Tiles.Grid.TypingText);
  AssertTrue('Tiles: within a name', Type_(FPane.Tiles.Grid, ' '));
end;

function TTestLibraryPane.Artists: TAuTreeNode;
begin
  Result := FPane.Tree.FindPath('Artists', True);
  AssertNotNull('the Artists group', Result);
end;

{ the node of exactly this path, nil without one (FindPath gives the last
  part it finds) }
function TTestLibraryPane.Node(const APath: string): TAuTreeNode;
begin
  Result := FPane.Tree.FindPath(APath, False);
  if (Result <> nil) and (FPane.Tree.NodePath(Result) <> APath) then Result := nil;
end;

{ the node of this path, its parents opened, itself opened too }
function TTestLibraryPane.Open(const APath: string): TAuTreeNode;
begin
  Result := FPane.Tree.FindPath(APath, True);
  AssertNotNull(StringReplace(APath, SEP, ' > ', [rfReplaceAll]), Result);
  FPane.Tree.Expand(Result);
end;

function TTestLibraryPane.PathOfTop: string;
begin
  if FPane.Tree.TopNode = nil then Result := ''
  else Result := StringReplace(FPane.Tree.NodePath(FPane.Tree.TopNode), SEP, ' > ', [rfReplaceAll]);
end;

function TTestLibraryPane.SelectedPaths: string;
var
  A: TAuTreeNodeArray;
  I: Integer;
begin
  Result := '';
  A := FPane.Tree.SelectedNodes;
  for I := 0 to High(A) do
  begin
    if I > 0 then Result := Result + ' | ';
    Result := Result + StringReplace(FPane.Tree.NodePath(A[I]), SEP, ' > ', [rfReplaceAll]);
  end;
end;

{ the text typed and the wait for the search over }
procedure TTestLibraryPane.Search(const AText: string);
begin
  FPane.Search.Text := AText;
  FPane.PerformSearch;
end;

procedure TTestLibraryPane.ARebuildKeepsOpenNodesSelectionAndScrollPosition;
var
  N: TAuTreeNode;
  Top: string;
begin
  Fill(60);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  Open('Artists' + SEP + 'Artist 30');
  N := FPane.Tree.FindPath('Artists' + SEP + 'Artist 30' + SEP + 'Album 30-2', True);
  AssertNotNull('an album of the artist', N);
  FPane.Tree.SelectNode(N);
  { a second node selected, and the tree scrolled so that the selection is
    not at an edge }
  FPane.Tree.FindPath('Artists' + SEP + 'Artist 30' + SEP + 'Album 30-3', False).Selected := True;
  AssertTrue(FPane.Tree.ScrollNodeToTop(FPane.Tree.FindPath('Artists' + SEP + 'Artist 25', False)));
  Top := PathOfTop;
  AssertEquals('Artists > Artist 25', Top);

  FPane.RefreshLibrary;

  AssertTrue('the artist is open again', FPane.Tree.FindPath('Artists' + SEP + 'Artist 30', False).Expanded);
  AssertEquals('the same node in the first row', Top, PathOfTop);
  AssertEquals('both nodes selected',
    'Artists > Artist 30 > Album 30-2 | Artists > Artist 30 > Album 30-3', SelectedPaths);
  AssertEquals('the focus where it was', 'Album 30-2', FPane.Tree.FocusedNode.Caption);
end;

procedure TTestLibraryPane.ANodeThatIsGoneLeavesTheFocusOnItsParent;
var
  N: TAuTreeNode;
begin
  Fill(10);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  Open('Artists' + SEP + 'Artist 10');
  N := FPane.Tree.FindPath('Artists' + SEP + 'Artist 10' + SEP + 'Album 10-1', True);
  FPane.Tree.SelectNode(N);
  { the library without that artist }
  Fill(9);
  FPane.RefreshLibrary;
  AssertNotNull(FPane.Tree.FocusedNode);
  AssertEquals('Artists', FPane.Tree.FocusedNode.Caption);
  AssertTrue('the group is still open', Artists.Expanded);
end;

{ A context menu or a dialog of its entries may stay open while the tree is
  built again (a scan or a tag batch ends): its node is then freed. The main
  window keeps the path and asks for the node again - the new node, or none
  when it is gone, never its parent }
procedure TTestLibraryPane.AMenusNodeIsFoundAgainByItsPathAfterARebuild;
var
  N: TAuTreeNode;
  Kept, Gone: string;
begin
  Fill(10);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  N := Open('Artists' + SEP + 'Artist 05');
  Kept := FPane.Tree.NodePath(N);
  N := FPane.Tree.FindPath('Artists' + SEP + 'Artist 10' + SEP + 'Album 10-1', True);
  Gone := FPane.Tree.NodePath(N);
  Fill(9);
  FPane.RefreshLibrary;
  AssertTrue('The tree says that nodes left it', FPane.Tree.Removals > 0);
  N := FPane.Tree.NodeAtPath(Kept, True);
  AssertNotNull('A node that is still there is found', N);
  AssertEquals('By its own path', Kept, FPane.Tree.NodePath(N));
  AssertNull('A node that is gone gives nil, not its parent', FPane.Tree.NodeAtPath(Gone, True));
end;

procedure TTestLibraryPane.AnEmptiedSearchGivesTheTreeBack;
var
  Top: string;
begin
  Fill(60);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  Open('Artists' + SEP + 'Artist 40');
  FPane.Tree.SelectNode(FPane.Tree.FindPath('Artists' + SEP + 'Artist 40' + SEP + 'Album 40-1', True));
  AssertTrue(FPane.Tree.ScrollNodeToTop(FPane.Tree.FindPath('Artists' + SEP + 'Artist 35', False)));
  Top := PathOfTop;

  { two searches in a row: the letters typed one after the other }
  Search('Artist 15');
  AssertNull('what was found is another tree', Node('Artists' + SEP + 'Artist 40'));
  Search('Artist 12');
  Search('');

  AssertNotNull(Node('Artists' + SEP + 'Artist 40'));
  AssertTrue('the artist is open again', Node('Artists' + SEP + 'Artist 40').Expanded);
  AssertEquals('the same node in the first row', Top, PathOfTop);
  AssertEquals('the selection', 'Artists > Artist 40 > Album 40-1', SelectedPaths);

  { the same through the button that empties the box }
  Search('Artist 12');
  FPane.ClearSearch;
  AssertEquals('', FPane.Search.Text);
  AssertEquals('again the same node in the first row', Top, PathOfTop);
  AssertEquals('Artists > Artist 40 > Album 40-1', SelectedPaths);
end;

procedure TTestLibraryPane.ASearchOnScreenSurvivesARebuild;
var
  N: TAuTreeNode;
begin
  Fill(60);
  FPane.Init(FLib);
  FPane.Tree.Expand(Artists);
  Open('Artists' + SEP + 'Artist 40');
  Search('Artist 15');
  N := Node('Artists' + SEP + 'Artist 15');
  AssertNotNull('found', N);
  FPane.Tree.SelectNode(N);

  FPane.RefreshLibrary;

  AssertEquals('the search is still in the box', 'Artist 15', FPane.Search.Text);
  AssertNotNull('and its results in the tree', Node('Artists' + SEP + 'Artist 15'));
  AssertNull('not the whole tree', Node('Artists' + SEP + 'Artist 40'));
  AssertEquals('the selection in the results', 'Artists > Artist 15', SelectedPaths);
  { and emptying it still leads back to the tree before the search }
  Search('');
  AssertNotNull(Node('Artists' + SEP + 'Artist 40'));
  AssertTrue(Node('Artists' + SEP + 'Artist 40').Expanded);
end;

procedure TTestLibraryPane.ATileSearchShowsTheAlbumsOfTheTracksFound;
var
  Found, Albums: TTrackList;
  A, B, C, D: TStringList;
  I, Hits: Integer;
begin
  Fill(20);
  { the library's part: the albums of the tracks found, each whole }
  Found := TTrackList.Create;
  Albums := TTrackList.Create;
  A := TStringList.Create;
  B := TStringList.Create;
  C := TStringList.Create;
  D := TStringList.Create;
  try
    { one album by its name: both of its tracks are found }
    FLib.SearchLibrary('Album 07-2', A, B, C, D, Found);
    AssertEquals(2, Found.Count);
    FLib.GetAlbumsOfTracks(Found, Albums);
    AssertEquals('that album and no other', 2, Albums.Count);
    for I := 0 to Albums.Count - 1 do AssertEquals('Album 07-2', Albums[I]^.Album);

    { tracks of each album of an artist (both of the first, one of the
      others): the three albums whole - and not the other albums of the
      genre or of the folders above }
    FLib.SearchLibrary('Artist 07 Song 1', A, B, C, D, Found);
    AssertEquals('four of the six tracks', 4, Found.Count);
    FLib.GetAlbumsOfTracks(Found, Albums);
    AssertEquals('three albums of two tracks', 6, Albums.Count);
    for I := 0 to Albums.Count - 1 do AssertEquals('Artist 07', Albums[I]^.AlbumArtist);

    { nothing found: nothing }
    Found.Clear;
    FLib.GetAlbumsOfTracks(Found, Albums);
    AssertEquals(0, Albums.Count);
  finally
    D.Free;
    C.Free;
    B.Free;
    A.Free;
    Albums.Free;
    Found.Free;
  end;

  { and the pane: a tile per album that has a track found }
  FPane.Init(FLib);
  FPane.SetTileMode(True, False);
  AssertEquals('all albums before the search', 60, FPane.Tiles.TileCount);
  Search('Artist 07 Song 1');
  AssertEquals('the three albums of that artist', 3, FPane.Tiles.TileCount);
  Hits := 0;
  for I := 0 to FPane.Tiles.TileCount - 1 do Inc(Hits, FPane.Tiles.Tile(I)^.Found);
  AssertEquals('the tiles count the tracks found', 4, Hits);
  Search('');
  AssertEquals('all albums again', 60, FPane.Tiles.TileCount);
end;

{ the names of the Artists, Albums and Genres groups: each name once (two
  spellings that a sorted list takes for the same name: the one met first),
  in the order of a sorted list that compares as Windows does - whatever way
  the library builds them }
procedure TTestLibraryPane.TheNameListsAreAsAListSortsThem;
const
  NAMES: array[0..22] of string = ('The Beatles', 'the beatles', 'Bj'#$C3#$B6'rk', 'Bjork', 'bjork', '10cc', '2Pac',
    'AC/DC', 'a-ha', 'A Perfect Circle', #$C3#$89'dith Piaf', 'Edith Piaf', 'Zappa', 'zappa; Beefheart', '  Beck ',
    'Beck', 'M'#$C3#$B6't'#$C3#$B6'rhead', 'Motorhead', 'Sigur R'#$C3#$B3's', '!!!', '...And You Will Know Us',
    #$C3#$93'lafur Arnalds', 'Olafur Arnalds');
var
  A: TTrackInfoArray;
  T: TTrackInfo;
  I, P: Integer;
  Folders, Links, Got, Want: TStringList;
  Raw, Item: string;
begin
  A := nil;
  SetLength(A, Length(NAMES) * 2);
  for I := 0 to High(A) do
  begin
    T := Default(TTrackInfo);
    T.AlbumArtist := NAMES[I mod Length(NAMES)];
    T.Artist := T.AlbumArtist;
    T.Album := 'Album of ' + NAMES[(I * 7) mod Length(NAMES)];
    T.Genre := NAMES[(I * 3) mod Length(NAMES)];
    T.Title := Format('Song %d', [I]);
    T.FolderDir := Format('m:\%.2d\', [I]);
    T.FilePath := T.FolderDir + '01.flac';
    A[I] := T;
  end;
  Folders := TStringList.Create;
  Links := TStringList.Create;
  Got := TStringList.Create;
  Want := TStringList.Create;
  try
    Folders.Add('m:\');
    FLib.ReplaceContent(A, Folders, Links);
    { the plain way: every item of every track into a sorted list }
    Want.Sorted := True;
    Want.Duplicates := dupIgnore;
    for I := 0 to High(A) do
    begin
      Raw := A[I].AlbumArtist;
      repeat
        P := Pos(';', Raw);
        if P > 0 then
        begin
          Item := Trim(Copy(Raw, 1, P - 1));
          Raw := Copy(Raw, P + 1, MaxInt);
        end
        else
          Item := Trim(Raw);
        if Item <> '' then Want.Add(Item);
      until P = 0;
    end;
    FLib.GetUniqueArtists(Got);
    AssertEquals('the artists, each once and in the list''s order', Want.CommaText, Got.CommaText);

    Want.Clear;
    for I := 0 to High(A) do
    begin
      Raw := A[I].Genre;
      repeat
        P := Pos(';', Raw);
        if P > 0 then
        begin
          Item := Trim(Copy(Raw, 1, P - 1));
          Raw := Copy(Raw, P + 1, MaxInt);
        end
        else
          Item := Trim(Raw);
        if Item <> '' then Want.Add(Item);
      until P = 0;
    end;
    FLib.GetUniqueGenres(Got);
    AssertEquals('the genres', Want.CommaText, Got.CommaText);

    Want.Clear;
    for I := 0 to High(A) do
      Want.Add(Trim(A[I].AlbumArtist) + ' - ' + Trim(A[I].Album));
    FLib.GetUniqueAlbums(Got);
    AssertEquals('the albums', Want.CommaText, Got.CommaText);

    { and again after the library changed (the lists are built anew): a
      track more, of an artist that sorts into the middle }
    SetLength(A, Length(A) + 1);
    T := Default(TTrackInfo);
    T.AlbumArtist := 'Kraftwerk';
    T.Artist := T.AlbumArtist;
    T.Album := 'Autobahn';
    T.Genre := 'Electronic';
    T.Title := 'One more';
    T.FolderDir := 'm:\more\';
    T.FilePath := T.FolderDir + '01.flac';
    A[High(A)] := T;
    FLib.ReplaceContent(A, Folders, Links);
    Want.Clear;
    for I := 0 to High(A) do
    begin
      Raw := A[I].AlbumArtist;
      repeat
        P := Pos(';', Raw);
        if P > 0 then
        begin
          Item := Trim(Copy(Raw, 1, P - 1));
          Raw := Copy(Raw, P + 1, MaxInt);
        end
        else
          Item := Trim(Raw);
        if Item <> '' then Want.Add(Item);
      until P = 0;
    end;
    FLib.GetUniqueArtists(Got);
    AssertEquals('the artists after a change of the library: still each once and in order',
      Want.CommaText, Got.CommaText);
    AssertTrue('the new artist is among them', Got.IndexOf('Kraftwerk') >= 0);
  finally
    Want.Free;
    Got.Free;
    Links.Free;
    Folders.Free;
  end;
end;

initialization
  RegisterTest(TTestLibraryPane);

end.
