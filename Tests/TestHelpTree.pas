unit TestHelpTree;

{ ==============================================================================
  AulumicNS tests - TestHelpTree
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The topic list of the help as a tree: the group lines of the help text, the
  rows the list shows for the open groups and the topic being read, and the
  help text itself - every topic in one of its eight groups, and the list
  short enough to be seen whole while the group of the topic read is the only
  one open. And windows that are minimized, from both of their states: the help, with
  the panes as cards and without, and the middle of the main window, with a flat
  playlist and with its search line. The layout must come to rest and be the same
  afterwards.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, LCLType, LCLIntf, Windows, fpcunit, testregistry, AuTheme, AuControls, AuForms, AuPlaylistPane, uAppConsts, AuHelp;

type
  TOpenGroups = set of 0..31;

  TTestHelpTree = class(TTestCase)
  private
    FView: TMdView;
    function RowsOf(AOpen: TOpenGroups; ACur: Integer): THelpRows;
    function RowsText(AOpen: TOpenGroups; ACur: Integer): string;
    function IndexOf(const ATitle: string): Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AGroupLineNamesTheGroupOfTheTopicsThatFollow;
    procedure TheOpenGroupsShowTheirTopics;
    procedure OnlyTheTopicBeingReadShowsItsSections;
    procedure AGroupOfOneTopicWithItsNameStandsForIt;
    procedure ATextWithoutGroupsListsEverything;
    procedure ARowIsFoundForWhatIsShown;
    procedure TheHelpHasItsEightGroups;
    procedure TheListIsSeenWholeWithOneGroupOpen;
  end;

  TTestHelpMinimized = class(TTestCase)
  private
    FErrors: string;
    FCards: Boolean;
    FOldException: TExceptionEvent;
    procedure CatchError(Sender: TObject; E: Exception);
    procedure Pump;
    function Places(AParent: TWinControl): string;
    procedure MinimizeFrom(ACommand: Integer);
    procedure MinimizeMainParts(AFlat, ASearch: Boolean);
    procedure EverySize(APanel: TWinControl; const AWhat: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AMinimizedHelpKeepsItsLayout;
    procedure AMinimizedHelpWithoutCardsKeepsItsLayout;
    procedure AMaximizedHelpIsMinimizedWithoutAnError;
    procedure AHelpClosedWhileMinimizedOpensAgain;
    procedure AWindowThatOpensMinimizedIsLaidOutWhenItComesBack;
    procedure AChangeWhileMinimizedIsLaidOutWhenItComesBack;
    procedure AFlatPlaylistIsMinimizedWithoutAnError;
    procedure AnOpenSearchLineIsMinimizedWithoutAnError;
    procedure TheDividerStaysBetweenLibraryAndPlaylist;
    procedure AWindowWithoutRoomKeepsItsLayout;
    procedure TheHelpComesToRestAtEverySize;
    procedure TheMainPartsComeToRestAtEverySize;
    procedure AWindowFarBelowItsLeastSizeKeepsItsLayout;
    procedure AStripNarrowerThanTheLibraryComesToRest;
  end;

implementation

const
  LF = #10;
  SAMPLE =
    '# Before' + LF + 'text' + LF +
    '## Before part' + LF + 'text' + LF +
    '<!-- group: First -->' + LF +
    '# Alpha' + LF + 'text' + LF +
    '## Alpha one' + LF + 'text' + LF +
    '## Alpha two' + LF + 'text' + LF +
    '# Beta' + LF + 'text' + LF +
    '<!-- an ordinary comment -->' + LF +
    '<!--' + LF + 'group: Not this' + LF + '-->' + LF +
    '<!-- GROUP:  Solo  -->' + LF +
    '# Solo' + LF + 'text' + LF +
    '## Solo one' + LF + 'text' + LF +
    '## Solo two' + LF + 'text' + LF +
    '<!-- group: Last -->' + LF +
    '# Gamma' + LF + 'text' + LF +
    '## Gamma one' + LF + 'text' + LF;

procedure TTestHelpTree.SetUp;
begin
  FView := TMdView.Create(nil);
  FView.LoadMarkdown(SAMPLE);
end;

procedure TTestHelpTree.TearDown;
begin
  FreeAndNil(FView);
end;

function TTestHelpTree.IndexOf(const ATitle: string): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FView.Topics) do
    if FView.Topics[I].Title = ATitle then Exit(I);
  Result := -1;
end;

function TTestHelpTree.RowsOf(AOpen: TOpenGroups; ACur: Integer): THelpRows;
var
  O: array of Boolean;
  I: Integer;
begin
  SetLength(O, Length(FView.Groups));
  for I := 0 to High(O) do O[I] := I in AOpen;
  Result := HelpListRows(FView.Topics, FView.Groups, O, ACur);
end;

{ the rows as text: "[Group]" for a group, the title with a dot in front for
  each level of indent }
function TTestHelpTree.RowsText(AOpen: TOpenGroups; ACur: Integer): string;
var
  R: THelpRows;
  I: Integer;
begin
  Result := '';
  R := RowsOf(AOpen, ACur);
  for I := 0 to High(R) do
  begin
    if I > 0 then Result := Result + ' | ';
    if R[I].Kind = hrGroup then Result := Result + '[' + FView.Groups[R[I].Index] + ']'
    else Result := Result + StringOfChar('.', R[I].Level) + FView.Topics[R[I].Index].Title;
  end;
end;

procedure TTestHelpTree.AGroupLineNamesTheGroupOfTheTopicsThatFollow;
begin
  AssertEquals('Three groups: a comment of several lines or with other words is none', 3, Length(FView.Groups));
  AssertEquals('First', FView.Groups[0]);
  AssertEquals('Capitals and spaces around the name do not count', 'Solo', FView.Groups[1]);
  AssertEquals('Last', FView.Groups[2]);
  AssertEquals('In front of the first group line: in no group', -1, FView.Topics[IndexOf('Before')].Group);
  AssertEquals(-1, FView.Topics[IndexOf('Before part')].Group);
  AssertEquals(0, FView.Topics[IndexOf('Alpha')].Group);
  AssertEquals('A section has the group of its topic', 0, FView.Topics[IndexOf('Alpha two')].Group);
  AssertEquals('An ordinary comment starts no group', 0, FView.Topics[IndexOf('Beta')].Group);
  AssertEquals(1, FView.Topics[IndexOf('Solo')].Group);
  AssertEquals(2, FView.Topics[IndexOf('Gamma one')].Group);
  AssertEquals('The topic of a section', IndexOf('Alpha'), HelpTopicOf(FView.Topics, IndexOf('Alpha two')));
  AssertEquals('The topic of a topic is itself', IndexOf('Beta'), HelpTopicOf(FView.Topics, IndexOf('Beta')));
  AssertEquals('Out of range', -1, HelpTopicOf(FView.Topics, 99));
end;

procedure TTestHelpTree.TheOpenGroupsShowTheirTopics;
begin
  AssertEquals('Every group closed', 'Before | [First] | [Solo] | [Last]', RowsText([], -1));
  AssertEquals('The first open', 'Before | [First] | .Alpha | .Beta | [Solo] | [Last]', RowsText([0], -1));
  AssertEquals('The last open', 'Before | [First] | [Solo] | [Last] | .Gamma', RowsText([2], -1));
  AssertEquals('Two open', 'Before | [First] | .Alpha | .Beta | [Solo] | [Last] | .Gamma', RowsText([0, 2], -1));
  AssertEquals('Every group open, one topic read: its sections alone',
    'Before | [First] | .Alpha | .Beta | [Solo] | .Solo one | .Solo two | [Last] | .Gamma | ..Gamma one',
    RowsText([0, 1, 2], IndexOf('Gamma')));
end;

procedure TTestHelpTree.OnlyTheTopicBeingReadShowsItsSections;
begin
  AssertEquals('Alpha is read', 'Before | [First] | .Alpha | ..Alpha one | ..Alpha two | .Beta | [Solo] | [Last]',
    RowsText([0], IndexOf('Alpha')));
  AssertEquals('Beta is read: no sections of Alpha', 'Before | [First] | .Alpha | .Beta | [Solo] | [Last]',
    RowsText([0], IndexOf('Beta')));
  AssertEquals('Its group closed: the sections go with it', 'Before | [First] | [Solo] | [Last]',
    RowsText([], IndexOf('Alpha')));
  AssertEquals('The topic in front of the groups', 'Before | .Before part | [First] | [Solo] | [Last]',
    RowsText([], IndexOf('Before')));
end;

procedure TTestHelpTree.AGroupOfOneTopicWithItsNameStandsForIt;
begin
  AssertEquals('Solo stands for its topic', IndexOf('Solo'), HelpSoloTopic(FView.Topics, FView.Groups, 1));
  AssertEquals('A group of two topics', -1, HelpSoloTopic(FView.Topics, FView.Groups, 0));
  AssertEquals('One topic of another name', -1, HelpSoloTopic(FView.Topics, FView.Groups, 2));
  AssertEquals('No such group', -1, HelpSoloTopic(FView.Topics, FView.Groups, 7));
  AssertEquals('Open: its sections right under it, no row of the topic, whichever topic is read',
    'Before | [First] | [Solo] | .Solo one | .Solo two | [Last]', RowsText([1], -1));
  AssertEquals('Before | [First] | [Solo] | .Solo one | .Solo two | [Last]', RowsText([1], IndexOf('Solo')));
end;

procedure TTestHelpTree.ATextWithoutGroupsListsEverything;
var
  V: TMdView;
  R: THelpRows;
begin
  V := TMdView.Create(nil);
  try
    V.LoadMarkdown('# One' + LF + 'text' + LF + '## One a' + LF + 'text' + LF + '# Two' + LF + 'text' + LF);
    AssertEquals(0, Length(V.Groups));
    R := HelpListRows(V.Topics, V.Groups, [], -1);
    AssertEquals('Every topic and section', 3, Length(R));
    AssertEquals('A topic at the edge', 0, R[0].Level);
    AssertEquals('A section indented', 1, R[1].Level);
    AssertEquals(2, R[2].Index);
  finally
    V.Free;
  end;
end;

procedure TTestHelpTree.ARowIsFoundForWhatIsShown;
var
  R: THelpRows;
begin
  R := RowsOf([0], IndexOf('Alpha'));
  AssertEquals('A topic of the open group', 2, HelpRowOf(R, FView.Topics, FView.Groups, IndexOf('Alpha')));
  AssertEquals('A section of the topic being read', 4, HelpRowOf(R, FView.Topics, FView.Groups, IndexOf('Alpha two')));
  AssertEquals('A topic of a closed group', -1, HelpRowOf(R, FView.Topics, FView.Groups, IndexOf('Gamma')));
  AssertEquals('The topic a closed group stands for: the group''s row', 6,
    HelpRowOf(R, FView.Topics, FView.Groups, IndexOf('Solo')));
  AssertEquals('Its section while the group is closed', -1, HelpRowOf(R, FView.Topics, FView.Groups, IndexOf('Solo one')));
  AssertEquals('Out of range', -1, HelpRowOf(R, FView.Topics, FView.Groups, 99));
end;

{ ---- the help text of the program ---- }

const
  GROUPS: array[0..7] of string = ('Start', 'Using Aulumic', 'Sound', 'Library and playlists', 'Tools',
    'Viewers', 'Preferences', 'Help and data');
  { the most rows the topic list shows without scrolling in the window as it opens }
  ROWS_IN_VIEW = 23;

procedure TTestHelpTree.TheHelpHasItsEightGroups;
var
  SL: TStringList;
  I, Topics: Integer;
begin
  SL := TStringList.Create;
  try
    { the test program is in Tests\lib\<target>, the help text in help }
    SL.LoadFromFile(ExpandFileName(ExtractFilePath(ParamStr(0)) + '..\..\..\help\AulumicNS_help.md'));
    FView.LoadMarkdown(SL.Text);
  finally
    SL.Free;
  end;
  AssertEquals('Eight groups', Length(GROUPS), Length(FView.Groups));
  for I := 0 to High(GROUPS) do AssertEquals(GROUPS[I], FView.Groups[I]);
  Topics := 0;
  for I := 0 to High(FView.Topics) do
  begin
    AssertTrue('In no group: ' + FView.Topics[I].Title, FView.Topics[I].Group >= 0);
    if FView.Topics[I].Level = 1 then Inc(Topics);
  end;
  AssertEquals('The topics', 29, Topics);
  AssertEquals('The first topic', 'Aulumic overview', FView.Topics[0].Title);
  { the three tools of the Tools menus that work on many files: a group of their own }
  AssertEquals('Check files is with the tools', 4, FView.Topics[IndexOf('Check files')].Group);
  AssertEquals('Tag consistency too', 4, FView.Topics[IndexOf('Tag consistency')].Group);
  AssertEquals('And the ReplayGain scanner', 4, FView.Topics[IndexOf('ReplayGain scanner')].Group);
  AssertEquals('Properties stays with the library', 3, FView.Topics[IndexOf('Properties')].Group);
  AssertEquals('The converter is with the tools', 4, FView.Topics[IndexOf('Aulumic Converter')].Group);
  AssertEquals('The Signal Path is with the sound', 2, FView.Topics[IndexOf('Signal Path')].Group);
  AssertEquals('Bit-perfect playback too', 2, FView.Topics[IndexOf('Configuring bit-perfect playback')].Group);
  AssertEquals('The requirements are at the start', 0, FView.Topics[IndexOf('System requirements')].Group);
  AssertEquals('Preferences stands for its one topic', IndexOf('Preferences'),
    HelpSoloTopic(FView.Topics, FView.Groups, 6));
  AssertEquals('A page of Preferences is a section of it', IndexOf('Preferences'),
    HelpTopicOf(FView.Topics, IndexOf('8. System page')));
  AssertTrue('The shortcuts have three sections', (IndexOf('In other windows') >= 0) and
    (IndexOf('Shortcuts in dialogs') < 0) and (IndexOf('Playback and navigation') >= 0));
  AssertEquals('The sections that left the list', -1, IndexOf('Managing playlists'));
  AssertEquals(-1, IndexOf('Minimum requirements'));
  AssertEquals(-1, IndexOf('Third-party acknowledgements'));
end;

procedure TTestHelpTree.TheListIsSeenWholeWithOneGroupOpen;
var
  SL: TStringList;
  I, H1, Most: Integer;
  R: THelpRows;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(ExpandFileName(ExtractFilePath(ParamStr(0)) + '..\..\..\help\AulumicNS_help.md'));
    FView.LoadMarkdown(SL.Text);
  finally
    SL.Free;
  end;
  Most := 0;
  for I := 0 to High(FView.Topics) do
  begin
    H1 := HelpTopicOf(FView.Topics, I);
    R := RowsOf([FView.Topics[H1].Group], H1);
    if Length(R) > Most then Most := Length(R);
    AssertTrue(Format('"%s": %d rows, %d fit', [FView.Topics[I].Title, Length(R), ROWS_IN_VIEW]),
      Length(R) <= ROWS_IN_VIEW);
    AssertTrue('Its row is among them: ' + FView.Topics[I].Title,
      HelpRowOf(R, FView.Topics, FView.Groups, I) >= 0);
  end;
  AssertTrue('The longest list is far shorter than every topic and section', Most < Length(FView.Topics) div 2);
end;

{ ---- TTestHelpMinimized ---- }

procedure TTestHelpMinimized.SetUp;
begin
  FErrors := '';
  FCards := CardsOn;
  FOldException := Application.OnException;
  Application.OnException := @CatchError;
end;

procedure TTestHelpMinimized.TearDown;
begin
  CloseHelpWindow;
  CardsOn := FCards;
  Application.OnException := FOldException;
end;

procedure TTestHelpMinimized.CatchError(Sender: TObject; E: Exception);
begin
  FErrors := FErrors + E.ClassName + ': ' + E.Message + ' ';
end;

procedure TTestHelpMinimized.Pump;
var
  I: Integer;
begin
  for I := 1 to 5 do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
end;

{ class and bounds of every control in the window that is shown }
function TTestHelpMinimized.Places(AParent: TWinControl): string;
var
  I: Integer;
  C: TControl;
begin
  Result := '';
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if not C.Visible then Continue;
    Result := Result + Format('%s %d,%d %dx%d'#10, [C.ClassName, C.Left, C.Top, C.Width, C.Height]);
    if C is TWinControl then Result := Result + Places(TWinControl(C));
  end;
end;

procedure TTestHelpMinimized.MinimizeFrom(ACommand: Integer);
var
  Before: string;
begin
  ShowHelpWindow('');
  Pump;
  if ACommand <> SW_SHOWNORMAL then
  begin
    Windows.ShowWindow(HelpWindow.Handle, ACommand);
    Pump;
  end;
  Before := Places(HelpWindow);
  Windows.ShowWindow(HelpWindow.Handle, SW_SHOWMINNOACTIVE);
  Pump;
  AssertTrue('Minimized', Windows.IsIconic(HelpWindow.Handle));
  AssertEquals('No error while it is minimized', '', FErrors);
  Windows.ShowWindow(HelpWindow.Handle, SW_RESTORE);
  Pump;
  AssertFalse('Back on the screen', Windows.IsIconic(HelpWindow.Handle));
  AssertEquals('No error when it comes back', '', FErrors);
  AssertEquals('Everything is where it was', Before, Places(HelpWindow));
end;

procedure TTestHelpMinimized.AMinimizedHelpKeepsItsLayout;
begin
  CardsOn := True;
  MinimizeFrom(SW_SHOWNORMAL);
end;

procedure TTestHelpMinimized.AMinimizedHelpWithoutCardsKeepsItsLayout;
begin
  CardsOn := False;
  MinimizeFrom(SW_SHOWNORMAL);
end;

procedure TTestHelpMinimized.AMaximizedHelpIsMinimizedWithoutAnError;
begin
  CardsOn := True;
  MinimizeFrom(SW_SHOWMAXIMIZED);
end;

procedure TTestHelpMinimized.AHelpClosedWhileMinimizedOpensAgain;
var
  Before: string;
begin
  CardsOn := True;
  ShowHelpWindow('');
  Pump;
  Before := Places(HelpWindow);
  Windows.ShowWindow(HelpWindow.Handle, SW_SHOWMINNOACTIVE);
  Pump;
  HelpWindow.Close;
  Pump;
  AssertFalse('Closed: hidden', HelpWindow.Visible);
  ShowHelpWindow('');
  Pump;
  AssertEquals('No error', '', FErrors);
  AssertTrue('Shown', HelpWindow.Visible);
  AssertFalse('Not as a minimized window', Windows.IsIconic(HelpWindow.Handle));
  AssertEquals('Everything is where it was', Before, Places(HelpWindow));
end;

type
  TOpenForm = class(TAuForm);

{ a window with a panel at the bottom and one that takes the rest }
procedure MakeTwoPanels(out F: TAuForm; out ABottom, ARest: TAuPanel);
begin
  F := TAuForm.CreateAu(nil, 'Two panels', 500, 400);
  F.BorderStyle := bsSizeable;
  ABottom := TAuPanel.Create(F);
  ABottom.Parent := F.Body;
  ABottom.Align := alBottom;
  ABottom.Height := 50;
  ARest := TAuPanel.Create(F);
  ARest.Parent := F.Body;
  ARest.Align := alClient;
end;

procedure TTestHelpMinimized.AWindowThatOpensMinimizedIsLaidOutWhenItComesBack;
var
  F: TAuForm;
  B, R: TAuPanel;
begin
  MakeTwoPanels(F, B, R);
  try
    F.WindowState := wsMinimized;
    F.Show;
    Pump;
    AssertTrue('Minimized', Windows.IsIconic(F.Handle));
    Windows.ShowWindow(F.Handle, SW_RESTORE);
    Pump;
    AssertEquals('No error', '', FErrors);
    AssertEquals('As wide as the window', F.ClientWidth, F.Body.Width);
    AssertEquals('Down to its edge', F.ClientHeight, F.Body.Top + F.Body.Height);
    AssertEquals('The panel at the bottom', F.Body.ClientHeight, B.Top + B.Height);
    AssertEquals('The rest above it', B.Top, R.Top + R.Height);
    AssertTrue('A real size', R.Height > 200);
  finally
    F.Free;
  end;
end;

procedure TTestHelpMinimized.AChangeWhileMinimizedIsLaidOutWhenItComesBack;
var
  F: TAuForm;
  B, R: TAuPanel;
begin
  MakeTwoPanels(F, B, R);
  try
    F.Show;
    Pump;
    Windows.ShowWindow(F.Handle, SW_SHOWMINNOACTIVE);
    Pump;
    B.Height := 90;
    Pump;
    Windows.ShowWindow(F.Handle, SW_SHOWMAXIMIZED);
    Pump;
    AssertEquals('No error', '', FErrors);
    AssertEquals('As wide as the maximized window', F.ClientWidth, F.Body.Width);
    AssertEquals('Down to its edge', F.ClientHeight, F.Body.Top + F.Body.Height);
    AssertEquals('The new height', 90, B.Height);
    AssertEquals('The panel at the bottom', F.Body.ClientHeight, B.Top + B.Height);
    AssertEquals('The rest above it', B.Top, R.Top + R.Height);
  finally
    F.Free;
  end;
end;

{ the middle of the main window: a pane, the divider and the playlist side by
  side in a panel, as cards }
procedure MakeMainParts(F: TForm; AFlat: Boolean; out Mid, Pane: TAuPanel; out Split: TAuSplitter; out Pl: TPlaylistPane);
begin
  Mid := TAuPanel.Create(F);
  Mid.Parent := F;
  Mid.Align := alClient;
  Pane := TAuPanel.Create(F);
  Pane.Parent := Mid;
  Pane.Align := alLeft;
  Pane.Width := S(300);
  Pane.Card := True;
  Pane.BorderSpacing.Left := S(CARD_GAP);
  Split := TAuSplitter.Create(F);
  Split.Parent := Mid;
  Split.Align := alLeft;
  Split.Left := Pane.Left + Pane.Width + 1;
  Split.Width := S(CARD_GAP);
  Pl := TPlaylistPane.Create(F);
  Pl.Parent := Mid;
  Pl.Align := alClient;
  Pl.Card := True;
  Pl.BorderSpacing.Right := S(CARD_GAP);
  if AFlat then Pl.SetView(gmFlat, '', '', '', False);
end;

procedure TTestHelpMinimized.MinimizeMainParts(AFlat, ASearch: Boolean);
const
  STATES: array[0..3] of Integer = (SW_SHOWMAXIMIZED, SW_SHOWNORMAL, SW_SHOWMAXIMIZED, SW_SHOWMAXIMIZED);
var
  F: TAuForm;
  Mid, Pane: TAuPanel;
  Split: TAuSplitter;
  Pl: TPlaylistPane;
  I: Integer;
  Before, Way: string;
begin
  CardsOn := True;
  F := TAuForm.CreateNew(nil);
  try
    F.EnableCustomFrame;
    F.SetBounds(60, 60, S(1000), S(700));
    MakeMainParts(F, AFlat, Mid, Pane, Split, Pl);
    F.Show;
    Pump;
    if ASearch then Pl.OpenFind;
    for I := 0 to High(STATES) do
    begin
      Way := Format('Way %d: ', [I]);
      Windows.ShowWindow(F.Handle, STATES[I]);
      Pump;
      AssertTrue(Way + 'the divider is right of the pane', Split.Left >= Pane.Left + Pane.Width);
      AssertTrue(Way + 'the playlist is right of the divider', Pl.Left >= Split.Left + Split.Width);
      Before := Places(F);
      Windows.ShowWindow(F.Handle, SW_MINIMIZE);
      Pump;
      AssertEquals(Way + 'no error while it is minimized', '', FErrors);
      Windows.ShowWindow(F.Handle, SW_RESTORE);
      Pump;
      AssertEquals(Way + 'no error when it comes back', '', FErrors);
      AssertEquals(Way + 'everything is where it was', Before, Places(F));
    end;
  finally
    F.Free;
  end;
end;

procedure TTestHelpMinimized.AFlatPlaylistIsMinimizedWithoutAnError;
begin
  MinimizeMainParts(True, False);
end;

procedure TTestHelpMinimized.AnOpenSearchLineIsMinimizedWithoutAnError;
begin
  MinimizeMainParts(False, True);
end;

procedure TTestHelpMinimized.TheDividerStaysBetweenLibraryAndPlaylist;
begin
  MinimizeMainParts(False, False);
end;

{ The panel in every size from nothing on, and back to its own each time: its
  parts must come to rest (no ELayoutException) and be where they were. In a
  plain window, which hands every size on. }
procedure TTestHelpMinimized.EverySize(APanel: TWinControl; const AWhat: string);
const
  SIDES: array[0..13] of Integer = (0, 1, 3, 7, 8, 9, 16, 17, 25, 40, 64, 90, 200, 445);
var
  W, H, X, Y: Integer;
  Before: string;
begin
  W := S(980);
  H := S(640);
  APanel.Align := alNone;
  APanel.SetBounds(0, 0, W, H);
  Pump;
  AssertEquals(AWhat + ': the size to come back to', W, APanel.Width);
  AssertEquals(AWhat + ': the height to come back to', H, APanel.Height);
  Before := Places(APanel);
  for X in SIDES do
    for Y in SIDES do
    begin
      try
        APanel.SetBounds(0, 0, X, Y);
        APanel.SetBounds(0, 0, W, Y);
        APanel.SetBounds(0, 0, X, H);
      except
        on E: Exception do Fail(Format('%s at %d x %d: %s', [AWhat, X, Y, E.Message]));
      end;
      APanel.SetBounds(0, 0, W, H);
      Application.ProcessMessages;
      AssertEquals(Format('%s after %d x %d: nothing raised', [AWhat, X, Y]), '', FErrors);
      AssertEquals(Format('%s after %d x %d', [AWhat, X, Y]), Before, Places(APanel));
    end;
end;

procedure TTestHelpMinimized.TheHelpComesToRestAtEverySize;
var
  Host: TForm;
  Body, Home: TWinControl;
begin
  CardsOn := True;
  ShowHelpWindow('');
  Pump;
  Host := TForm.CreateNew(nil);
  try
    Host.SetBounds(60, 60, S(1300), S(900));
    Host.Show;
    Body := HelpWindow.Body;
    Home := Body.Parent;
    Body.Parent := Host;
    try
      EverySize(Body, 'The help');
    finally
      Body.Parent := Home;
    end;
  finally
    Host.Free;
  end;
end;

procedure TTestHelpMinimized.TheMainPartsComeToRestAtEverySize;
var
  Host: TForm;
  Mid, Pane: TAuPanel;
  Split: TAuSplitter;
  Pl: TPlaylistPane;
  I: Integer;
begin
  for I := 0 to 3 do
  begin
    CardsOn := True;
    Host := TForm.CreateNew(nil);
    try
      Host.SetBounds(60, 60, S(1000), S(700));
      MakeMainParts(Host, Odd(I), Mid, Pane, Split, Pl);
      Host.Show;
      Pump;
      if I > 1 then Pl.OpenFind;
      EverySize(Mid, Format('Way %d', [I]));
    finally
      Host.Free;
    end;
  end;
end;

{ What a large scaling makes of a window on its way back: a strip narrower than
  the library alone, in which the playlist gets no width and no height }
procedure TTestHelpMinimized.AStripNarrowerThanTheLibraryComesToRest;
var
  Host: TForm;
  Mid, Pane: TAuPanel;
  Split: TAuSplitter;
  Pl: TPlaylistPane;
  X, Y: Integer;
  Before: string;
begin
  CardsOn := True;
  Host := TForm.CreateNew(nil);
  try
    Host.SetBounds(20, 20, 2000, 1200);
    Host.Show;
    Pump;
    Host.DisableAutoSizing;
    try
      MakeMainParts(Host, False, Mid, Pane, Split, Pl);
      Mid.Align := alNone;
      Mid.SetBounds(0, 0, 1900, 1000);
      Pane.Width := 647;
    finally
      Host.EnableAutoSizing;
    end;
    Pump;
    Pl.SetView(gmFlat, '', '', '', False);
    Pump;
    Before := Places(Mid);
    for X := 440 to 480 do
      for Y in [0, 1, 5, 20, 60] do
      begin
        try
          Mid.SetBounds(0, 0, X, Y);
        except
          on E: Exception do Fail(Format('%d x %d: %s', [X, Y, E.Message]));
        end;
        Mid.SetBounds(0, 0, 1900, 1000);
        Application.ProcessMessages;
        AssertEquals(Format('%d x %d: nothing raised', [X, Y]), '', FErrors);
        AssertEquals(Format('After %d x %d', [X, Y]), Before, Places(Mid));
      end;
  finally
    Host.Free;
  end;
end;

{ Windows keeps a window from getting smaller than its least size; a client
  area far below it is not the window's own }
procedure TTestHelpMinimized.AWindowFarBelowItsLeastSizeKeepsItsLayout;
var
  F: TAuForm;
  B, R: TAuPanel;
  Before: string;
  Room: TRect;
begin
  MakeTwoPanels(F, B, R);
  try
    F.Constraints.MinWidth := 400;
    F.Constraints.MinHeight := 300;
    F.Show;
    Pump;
    Before := Places(F);
    Room := Classes.Rect(0, 0, 190, 290);
    TOpenForm(F).AlignControls(nil, Room);
    AssertEquals('Too narrow', Before, Places(F));
    Room := Classes.Rect(0, 0, 390, 140);
    TOpenForm(F).AlignControls(nil, Room);
    AssertEquals('Too low', Before, Places(F));
    Room := Classes.Rect(0, 0, 390, 290);
    TOpenForm(F).AlignControls(nil, Room);
    AssertEquals('About its least size: laid out', 390, F.Body.Width);
  finally
    F.Free;
  end;
end;

{ On its way back a window is not minimized any more and still has the client area
  of a minimized one for a moment: nothing, or a strip lower than its title bar. }
procedure TTestHelpMinimized.AWindowWithoutRoomKeepsItsLayout;
var
  F: TAuForm;
  B, R: TAuPanel;
  Before: string;
  Room: TRect;
  I: Integer;
begin
  MakeTwoPanels(F, B, R);
  try
    F.Show;
    Pump;
    Before := Places(F);
    for I := 0 to 3 do
    begin
      case I of
        0: Room := Classes.Rect(0, 0, 0, 0);
        1: Room := Classes.Rect(0, 0, 0, 300);
        2: Room := Classes.Rect(0, 0, 400, 0);
        3: Room := Classes.Rect(0, 0, 400, F.TitleBar.Height div 2);
      end;
      TOpenForm(F).AlignControls(nil, Room);
      AssertEquals(Format('Room %d', [I]), Before, Places(F));
    end;
    Room := Classes.Rect(0, 0, F.ClientWidth, F.ClientHeight);
    F.Body.Width := 100;
    TOpenForm(F).AlignControls(nil, Room);
    AssertEquals('With room it is laid out', F.ClientWidth, F.Body.Width);
  finally
    F.Free;
  end;
end;

initialization
  RegisterTest(TTestHelpMinimized);
  RegisterTest(TTestHelpTree);

end.
