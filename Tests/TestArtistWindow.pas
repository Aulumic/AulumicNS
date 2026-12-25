unit TestArtistWindow;

{ ==============================================================================
  AulumicNS tests - TestArtistWindow
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Artist Info window: its two panes and the edge between them, the links
  shown without a biography, and a picture dropped on it. Nothing is looked up.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Types, Controls, Forms, fpcunit, testregistry, AuTheme, AuGfx, AuControls, AuForms,
  AuArtistInfo, uAppConsts, uAppStrings, uSettingsManager, TestHelpers;

type
  TTestArtistWindow = class(TTestCase)
  private
    F: TAuForm;
    FWasWidth: Integer;
    FWasCards: Boolean;
    FDir, FWasInfo: string;
    { the panes of F by their place: 0 the picture's, 1 the text's }
    function Pane(AIndex: Integer): TAuPanel;
    function Split: TAuSplitter;
    function Memo: TAuMemo;
    function LabelOf(const ACaption: string): TAuLabel;
    procedure Make(AWidth: Integer; const ABio: string; APicW, APicH: Integer; AEditing: Boolean = False);
    procedure CheckNothingOverlaps(APanel: TAuPanel; const AWhat: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ThePictureIsBesideTheText;
    procedure TheEdgeBetweenThemIsDragged;
    procedure TheEdgeFollowsTheMouseOnTheScreen;
    procedure ANarrowWindowHasThePictureAboveTheText;
    procedure WithoutAPictureTheTextHasTheWholeWindow;
    procedure TheLinksAreThereOnlyWithoutABiography;
    procedure TheLinksLeadToASearchForTheArtist;
    procedure ThePanesFollowTheSetting;
    procedure APictureIsDroppedWhereThereWasNone;
  end;

implementation

type
  TOpenSplitter = class(TAuSplitter);

function Picture(W, H: Integer): TGfxBitmap;
var
  G: TGfx;
begin
  G := TGfx.CreateBitmap(W, H);
  try
    G.FillRect(0, 0, W, H, TARGB($FF336699));
    Result := G.ToBitmap;
  finally
    G.Free;
  end;
end;

procedure TTestArtistWindow.SetUp;
begin
  F := nil;
  FWasWidth := AppSettings.Data.ArtistPicW;
  FWasCards := CardsOn;
  AppSettings.Data.ArtistPicW := 0;
  FDir := IncludeTrailingPathDelimiter(CreateTestDir);
  FWasInfo := AppMusicInfoDir;
  AppMusicInfoDir := FDir + 'MusicInfo' + DirectorySeparator;
end;

procedure TTestArtistWindow.TearDown;
begin
  FreeAndNil(F);
  AppSettings.Data.ArtistPicW := FWasWidth;
  CardsOn := FWasCards;
  AppMusicInfoDir := FWasInfo;
  RemoveTestDir(FDir);
end;

procedure TTestArtistWindow.Make(AWidth: Integer; const ABio: string; APicW, APicH: Integer; AEditing: Boolean);
var
  B: TGfxBitmap;
begin
  FreeAndNil(F);
  B := nil;
  if APicW > 0 then B := Picture(APicW, APicH);
  F := CreateArtistInfoDemo(nil, 'The Example Quartet', ABio, 'Library: 3 albums, 34 tracks', AEditing, B);
  F.ClientWidth := S(AWidth);
  F.ClientHeight := S(600);
end;

function TTestArtistWindow.Pane(AIndex: Integer): TAuPanel;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to F.Body.ControlCount - 1 do
    if F.Body.Controls[I] is TAuPanel then
    begin
      if AIndex = 0 then Exit(TAuPanel(F.Body.Controls[I]));
      Dec(AIndex);
    end;
  Fail('No such pane');
end;

function TTestArtistWindow.Split: TAuSplitter;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to F.Body.ControlCount - 1 do
    if F.Body.Controls[I] is TAuSplitter then Exit(TAuSplitter(F.Body.Controls[I]));
  Fail('No edge');
end;

function TTestArtistWindow.Memo: TAuMemo;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to Pane(1).ControlCount - 1 do
    if Pane(1).Controls[I] is TAuMemo then Exit(TAuMemo(Pane(1).Controls[I]));
  Fail('No text');
end;

function TTestArtistWindow.LabelOf(const ACaption: string): TAuLabel;
var
  I, K: Integer;
begin
  Result := nil;
  for K := 0 to 1 do
    for I := 0 to Pane(K).ControlCount - 1 do
      if (Pane(K).Controls[I] is TAuLabel) and (TAuLabel(Pane(K).Controls[I]).Caption = ACaption) then
        Exit(TAuLabel(Pane(K).Controls[I]));
  Fail('No label ' + ACaption);
end;

procedure TTestArtistWindow.CheckNothingOverlaps(APanel: TAuPanel; const AWhat: string);
var
  I, K: Integer;
  A, B, R: TRect;
begin
  for I := 0 to APanel.ControlCount - 1 do
  begin
    if not APanel.Controls[I].Visible then Continue;
    A := APanel.Controls[I].BoundsRect;
    AssertTrue(AWhat + ': inside ' + APanel.Controls[I].ClassName,
      (A.Left >= 0) and (A.Top >= 0) and (A.Right <= APanel.Width) and (A.Bottom <= APanel.Height));
    for K := I + 1 to APanel.ControlCount - 1 do
    begin
      if not APanel.Controls[K].Visible then Continue;
      B := APanel.Controls[K].BoundsRect;
      AssertFalse(AWhat + ': one over the other', IntersectRect(R, A, B));
    end;
  end;
end;

procedure TTestArtistWindow.ThePictureIsBesideTheText;
var
  P: TControl;
begin
  Make(900, 'A text', 800, 600);
  AssertTrue(Pane(0).Visible and Split.Visible and Pane(1).Visible);
  AssertEquals('The standard width', S(300), Pane(0).Width);
  AssertEquals('The edge is right beside it', Pane(0).Left + Pane(0).Width, Split.Left);
  AssertEquals('Then the text', Split.Left + Split.Width, Pane(1).Left);
  AssertEquals('The same height', Pane(0).Height, Pane(1).Height);
  AssertEquals('Up to the right side', F.ClientWidth - S(CARD_GAP), Pane(1).Left + Pane(1).Width);
  P := Pane(0).Controls[0];
  AssertTrue('Its shape', Abs(P.Height - P.Width * 3 / 4) <= 1);
  CheckNothingOverlaps(Pane(0), 'Picture');
  CheckNothingOverlaps(Pane(1), 'Text');
  { a tall one is never higher than its pane }
  Make(900, 'A text', 200, 2000);
  CheckNothingOverlaps(Pane(0), 'A tall picture');
  AssertEquals('A. Photographer (CC BY-SA 4.0)', Copy(LabelOf('Picture: A. Photographer (CC BY-SA 4.0)').Caption, 10, 99));
end;

procedure TTestArtistWindow.TheEdgeBetweenThemIsDragged;
begin
  Make(900, 'A text', 800, 600);
  { what the splitter does while it is dragged, and at the end }
  Pane(0).Width := S(420);
  Pane(0).OnResize(Pane(0));
  AssertEquals(S(420), Pane(0).Width);
  AssertEquals('The edge follows', Pane(0).Left + S(420), Split.Left);
  AssertEquals('So does the text', Split.Left + Split.Width, Pane(1).Left);
  AssertEquals('Nothing is stored yet', 0, AppSettings.Data.ArtistPicW);
  Split.OnMoved(Split);
  AssertEquals(420, AppSettings.Data.ArtistPicW);
  AssertTrue('Room for the text at the widest', F.ClientWidth - 3 * S(CARD_GAP) - Split.MaxSize >= S(280));
  { the next window has it }
  Make(1000, 'A text', 800, 600);
  AssertEquals(S(420), Pane(0).Width);
  { a smaller window takes what it can give, and forgets nothing }
  AppSettings.Data.ArtistPicW := 2000;
  Make(720, 'A text', 800, 600);
  AssertEquals(Split.MaxSize, Pane(0).Width);
  AssertEquals(2000, AppSettings.Data.ArtistPicW);
  AppSettings.Data.ArtistPicW := 5;
  Make(900, 'A text', 800, 600);
  AssertEquals(S(140), Pane(0).Width);
end;

{ a window on the screen, its edge taken and moved as the mouse does it }
procedure TTestArtistWindow.TheEdgeFollowsTheMouseOnTheScreen;
var
  Sp: TOpenSplitter;
  X, W: Integer;

  procedure Check(AWidth: Integer);
  begin
    AssertEquals(AWidth, Pane(0).Width);
    AssertEquals('The edge', Pane(0).Left + AWidth, Sp.Left);
    AssertEquals('The text', Sp.Left + Sp.Width, Pane(1).Left);
    AssertEquals('To the right side', F.ClientWidth - S(CARD_GAP), Pane(1).Left + Pane(1).Width);
    AssertEquals('The picture', Pane(0).Width - 2 * S(12), Pane(0).Controls[0].Width);
  end;

begin
  Make(900, 'A text', 800, 600);
  F.Show;
  Sp := TOpenSplitter(Split);
  W := Pane(0).Width;
  X := Sp.Width div 2;
  Sp.MouseDown(mbLeft, [ssLeft], X, 20);
  Sp.MouseMove([ssLeft], X + S(60), 20);
  if GpuPaintAllowed then Check(W + S(60));
  { the place of the pointer counts from the edge, which has moved with it }
  Sp.MouseUp(mbLeft, [], X, 20);
  Check(W + S(60));
  AssertEquals(Round((W + S(60)) / UIScale), AppSettings.Data.ArtistPicW);
  { much too far: the text keeps its room }
  Sp.MouseDown(mbLeft, [ssLeft], X, 20);
  Sp.MouseMove([ssLeft], X + S(3000), 20);
  Sp.MouseUp(mbLeft, [], X, 20);
  Check(Sp.MaxSize);
end;

procedure TTestArtistWindow.ANarrowWindowHasThePictureAboveTheText;
const
  NARROW: array[0..2] of Integer = (400, 550, 699);
var
  W: Integer;
begin
  for W in NARROW do
  begin
    Make(W, 'A text', 800, 600);
    AssertFalse('No edge to drag', Split.Visible);
    AssertEquals(Pane(0).Left, Pane(1).Left);
    AssertEquals(Pane(0).Top + Pane(0).Height + S(CARD_GAP), Pane(1).Top);
    AssertTrue('Room for the text', Pane(1).Height >= S(100));
    AssertTrue('Inside the window', Pane(1).Top + Pane(1).Height <= F.BodyHeight);
    CheckNothingOverlaps(Pane(0), 'Picture');
    CheckNothingOverlaps(Pane(1), 'Text');
  end;
  { made wider, they are side by side }
  F.ClientWidth := S(900);
  AssertTrue(Split.Visible);
  AssertEquals(Pane(0).Top, Pane(1).Top);
end;

procedure TTestArtistWindow.WithoutAPictureTheTextHasTheWholeWindow;
begin
  Make(900, 'A text', 0, 0);
  AssertFalse(Pane(0).Visible);
  AssertFalse(Split.Visible);
  AssertEquals(S(CARD_GAP), Pane(1).Left);
  AssertEquals(F.ClientWidth - 2 * S(CARD_GAP), Pane(1).Width);
  { while editing there is a place to click, to drop on and to paste into }
  Make(900, '', 0, 0, True);
  AssertTrue(Pane(0).Visible and Split.Visible);
  AssertTrue(Pane(0).Controls[0].Height >= S(100));
  AssertEquals('', Memo.Text);
  CheckNothingOverlaps(Pane(1), 'Editing');
  Make(420, '', 0, 0, True);
  CheckNothingOverlaps(Pane(1), 'Editing in a narrow window');
end;

procedure TTestArtistWindow.TheLinksAreThereOnlyWithoutABiography;
const
  WIDTHS: array[0..2] of Integer = (400, 700, 900);
var
  W: Integer;
begin
  Make(900, 'A text', 0, 0);
  AssertFalse(LabelOf(LBL_ARTIST_SEARCH).Visible);
  AssertFalse(LabelOf('Discogs').Visible);
  Make(900, '', 0, 0, True);
  AssertFalse('Not while editing', LabelOf('Discogs').Visible);
  Make(900, '', 0, 0);
  AssertEquals(LBL_BIO_UNAVAILABLE, Memo.Text);
  AssertTrue(LabelOf(LBL_ARTIST_SEARCH).Visible);
  AssertTrue('For the keyboard too', LabelOf('AllMusic').Link and LabelOf('AllMusic').TabStop);
  AssertEquals('One line', LabelOf('the web').Top, LabelOf('AllMusic').Top);
  AssertTrue('Right after the message', LabelOf('the web').Top < S(80));
  { beside a picture and in a narrow window }
  for W in WIDTHS do
  begin
    AppSettings.Data.ArtistPicW := 2000;
    Make(W, '', 800, 600);
    AssertTrue(LabelOf('AllMusic').Visible);
    CheckNothingOverlaps(Pane(1), 'Width ' + IntToStr(W));
  end;
end;

procedure TTestArtistWindow.TheLinksLeadToASearchForTheArtist;
var
  I: Integer;
begin
  AssertEquals('https://www.google.com/search?q=AC%2FDC%20biography', ArtistSearchUrl(0, 'AC/DC'));
  AssertEquals('https://en.wikipedia.org/w/index.php?fulltext=1&search=Sigur%20R%C3%B3s', ArtistSearchUrl(1, 'Sigur R'#$C3#$B3's'));
  AssertEquals('https://www.discogs.com/search/?type=artist&q=Simon%20%26%20Co', ArtistSearchUrl(2, ' Simon & Co '));
  AssertEquals('https://bandcamp.com/search?item_type=b&q=One', ArtistSearchUrl(3, 'One; Two'));
  AssertEquals('https://www.allmusic.com/search/artists/What%3F', ArtistSearchUrl(4, 'What?'));
  for I := 0 to ARTIST_SEARCH_COUNT - 1 do AssertEquals('', ArtistSearchUrl(I, ' '));
  AssertEquals('', ArtistSearchUrl(-1, 'One'));
  AssertEquals('', ArtistSearchUrl(ARTIST_SEARCH_COUNT, 'One'));
end;

procedure TTestArtistWindow.ThePanesFollowTheSetting;
var
  I: Integer;
begin
  CardsOn := True;
  Make(900, 'A text', 800, 600);
  AssertTrue(Pane(0).Card and Pane(1).Card and Split.Quiet);
  CardsOn := False;
  Make(900, 'A text', 800, 600);
  AssertFalse(Pane(0).Card or Pane(1).Card or Split.Quiet);
  FreeAndNil(F);
  { the window that is open }
  ShowArtistInfo(nil, nil, 'Nobody At All');
  try
    for I := 0 to Screen.CustomFormCount - 1 do
      if (Screen.CustomForms[I] is TAuForm) and (Screen.CustomForms[I].Caption = 'Artist Info') then
        F := TAuForm(Screen.CustomForms[I]);
    AssertTrue(F <> nil);
    AssertFalse(Pane(1).Card);
    CardsOn := True;
    ArtistInfoCardsChanged;
    AssertTrue(Pane(0).Card and Pane(1).Card and Split.Quiet);
    CardsOn := False;
    ArtistInfoCardsChanged;
    AssertFalse(Pane(0).Card or Pane(1).Card or Split.Quiet);
  finally
    F := nil;
    CloseArtistInfo;
  end;
  ArtistInfoCardsChanged;
end;

procedure TTestArtistWindow.APictureIsDroppedWhereThereWasNone;
var
  B: TGfxBitmap;
  Place: string;
begin
  F := CreateArtistInfoFor(nil, 'Nobody At All');
  F.ClientWidth := S(900);
  AssertFalse(Pane(0).Visible);
  Place := AppMusicInfoDir + 'Nobody At All' + DirectorySeparator;
  { what is no picture changes nothing }
  with TStringList.Create do
  try
    Text := 'no picture';
    SaveToFile(FDir + 'fake.jpg');
  finally
    Free;
  end;
  F.OnDropFiles(F, [FDir + 'fake.jpg']);
  AssertFalse(Pane(0).Visible);
  AssertEquals(LBL_FETCHING_INFO, Memo.Text);
  AssertFalse(LabelOf('Discogs').Visible);
  B := Picture(400, 200);
  try
    AssertTrue(SaveBitmapJpeg(B, FDir + 'good.jpg'));
  finally
    DisposeBitmap(B);
  end;
  F.OnDropFiles(F, [FDir + 'fake.jpg', FDir + 'good.jpg']);
  AssertTrue('Its pane opens', Pane(0).Visible and Split.Visible);
  AssertTrue('Its shape', Abs(Pane(0).Controls[0].Height * 2 - Pane(0).Controls[0].Width) <= 2);
  AssertTrue(FileExists(Place + FILE_ARTIST_IMAGE));
  AssertTrue('Marked as chosen: a refresh keeps it', FileExists(Place + FILE_ARTIST_IMAGE_USER));
  AssertEquals('The text is still looked up', LBL_FETCHING_INFO, Memo.Text);
  AssertFalse('... so there are no links yet', LabelOf('Discogs').Visible);
end;

initialization
  RegisterTest(TTestArtistWindow);
end.
