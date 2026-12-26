unit TestHelpTree;

{ ==============================================================================
  AulumicNS tests - TestHelpTree
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The topic list of the help as a tree: the group lines of the help text, the
  rows the list shows for the open groups and the topic being read, and the
  help text itself - every topic in one of its eight groups, and the list
  short enough to be seen whole while the group of the topic read is the only
  one open.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, AuHelp;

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

initialization
  RegisterTest(TTestHelpTree);

end.
