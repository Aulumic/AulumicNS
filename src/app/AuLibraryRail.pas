unit AuLibraryRail;

{ ==============================================================================
  AulumicNS - AuLibraryRail
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The library as a rail: a narrow strip of icons in the place of the library
  pane. The first icon brings the whole pane back, the others open it over
  the playlist: the search, one for each group of the tree, and one for the
  album tiles. They are all there in both views of the library: a group
  shows the tree, the last icon the tiles.

  The rail only shows its icons and says which one was clicked (OnPick); what
  happens then is the main window's part (AuMainForm_rail.inc).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, AuTheme, AuIcons, AuControls, AuLibraryPane;

const
  RAIL_WIDTH = 48;       // unscaled

  { the icons, from the top }
  RAIL_NONE = -1;
  RAIL_FULL = 0;         // the whole library back
  RAIL_SEARCH = 1;
  RAIL_FOLDERS = 2;
  RAIL_ARTISTS = 3;
  RAIL_COMPOSERS = 4;
  RAIL_ALBUMS = 5;
  RAIL_GENRES = 6;
  RAIL_TILES = 7;
  RAIL_LAST = RAIL_TILES;

type
  TRailPickEvent = procedure(Sender: TObject; AItem: Integer) of object;

  TLibraryRail = class(TAuPanel)
  private
    FButtons: array[0..RAIL_LAST] of TAuIconButton;
    FOpenItem: Integer;
    FOnPick: TRailPickEvent;
    procedure ButtonClick(Sender: TObject);
    procedure SetOpenItem(V: Integer);
    procedure Place;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    { the groups the tree shows (Folders is always there) }
    procedure ShowItems(AArtists, AComposers, AAlbums, AGenres: Boolean);
    function Button(AItem: Integer): TAuIconButton;
    { the icon whose part of the library is open (RAIL_NONE: closed) }
    property OpenItem: Integer read FOpenItem write SetOpenItem;
    property OnPick: TRailPickEvent read FOnPick write FOnPick;
  end;

{ the group of the tree an icon stands for (lcNone: no group) }
function RailCategory(AItem: Integer): TLibCategory;

implementation

const
  RAIL_ICONS: array[0..RAIL_LAST] of TAuIcon = (icSidebar, icSearch, icFolder, icArtist, icComposer,
    icAlbum, icGenre, icGrid);
  RAIL_HINTS: array[0..RAIL_LAST] of string = ('Show the whole library (Ctrl+B)',
    'Search the library (Ctrl+F)', NODE_FOLDERS, NODE_ARTISTS, NODE_COMPOSERS, NODE_ALBUMS,
    NODE_GENRES, 'Album tiles');

  BTN_W = 36;
  BTN_H = 34;
  BTN_STEP = 40;

function RailCategory(AItem: Integer): TLibCategory;
begin
  case AItem of
    RAIL_FOLDERS: Result := lcFolders;
    RAIL_ARTISTS: Result := lcArtists;
    RAIL_COMPOSERS: Result := lcComposers;
    RAIL_ALBUMS: Result := lcAlbums;
    RAIL_GENRES: Result := lcGenres;
  else
    Result := lcNone;
  end;
end;

constructor TLibraryRail.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(AOwner);
  BackRole := crPanel;
  FOpenItem := RAIL_NONE;
  for I := 0 to RAIL_LAST do
  begin
    FButtons[I] := TAuIconButton.Create(Self);
    FButtons[I].Parent := Self;
    FButtons[I].Icon := RAIL_ICONS[I];
    FButtons[I].IconSize := 18;
    FButtons[I].ShowLine := True;
    FButtons[I].Hint := RAIL_HINTS[I];
    FButtons[I].ShowHint := True;
    FButtons[I].Tag := I;
    FButtons[I].TabOrder := I;
    FButtons[I].OnClick := @ButtonClick;
    { the second of two quick clicks closes again: it is a click of its own }
    FButtons[I].ControlStyle := FButtons[I].ControlStyle - [csDoubleClicks];
  end;
  Width := S(RAIL_WIDTH);
  Place;
end;

function TLibraryRail.Button(AItem: Integer): TAuIconButton;
begin
  Result := FButtons[AItem];
end;

{ The first icon is where the library pane has its own button for the rail,
  so that a second click on the same place goes back. }
procedure TLibraryRail.Place;
var
  I, Y: Integer;
begin
  Y := S(9);
  for I := 0 to RAIL_LAST do
  begin
    if (FButtons[I] = nil) or not FButtons[I].Visible then Continue;
    if I = RAIL_TILES then Inc(Y, S(6));
    FButtons[I].SetBounds((Width - S(BTN_W)) div 2, Y, S(BTN_W), S(BTN_H));
    Inc(Y, S(BTN_STEP));
    if I = RAIL_FULL then Inc(Y, S(6));
  end;
end;

procedure TLibraryRail.Resize;
begin
  inherited Resize;
  Place;
end;

procedure TLibraryRail.ShowItems(AArtists, AComposers, AAlbums, AGenres: Boolean);
begin
  FButtons[RAIL_ARTISTS].Visible := AArtists;
  FButtons[RAIL_COMPOSERS].Visible := AComposers;
  FButtons[RAIL_ALBUMS].Visible := AAlbums;
  FButtons[RAIL_GENRES].Visible := AGenres;
  Place;
end;

procedure TLibraryRail.SetOpenItem(V: Integer);
var
  I: Integer;
begin
  FOpenItem := V;
  for I := 0 to RAIL_LAST do FButtons[I].Active := I = V;
end;

procedure TLibraryRail.ButtonClick(Sender: TObject);
begin
  if Assigned(FOnPick) then FOnPick(Self, TControl(Sender).Tag);
end;

end.
