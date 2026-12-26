{ =============================================================================
  AulumicNS tests - TestQuickClicks
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Two quick clicks on a button: Windows calls the second one a double click.
  A button that goes one step on or switches something to and fro takes both;
  one that deletes, starts or opens something takes only the first. The
  messages are sent to the buttons as Windows sends them, and every button of
  a window is looked at.
  =============================================================================}
unit TestQuickClicks;

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Types, Forms, Controls, fpcunit, testregistry,
  AuTheme, AuControls, AuForms;

type
  TTestQuickClicks = class(TTestCase)
  private
    FHost: TForm;
    FClicks: Integer;
    FError: string;
    FSeen: string;                       // the buttons CheckButtons looked at
    procedure Counted(Sender: TObject);
    procedure Failed(Sender: TObject; E: Exception);
    function QuickClicks(C: TWinControl; ACount: Integer): Integer;
    procedure CheckButtons(const AWhere: string; ARoot: TWinControl; const ASteps: array of string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AButtonTakesEveryClickOnlyWhenItIsToldTo;
    procedure TheTransportButtons;
    procedure TheFullScreenViewAndTheMiniPlayer;
    procedure ThePlaylist;
    procedure TheLibrary;
    procedure TheVolumePopup;
    procedure TheViewers;
    procedure TheFolderDialog;
    procedure TheHelp;
    procedure AFilterBelowTheDeletedOneStays;
  end;

implementation

uses
  uAppStrings, ALMetadata, AuTransport, AuNowView, AuPlaylistPane, AuLibraryPane, AuLibraryTiles,
  AuLibraryRail, AuVolumePopup, AuCoverViewer, AuBooklet, AuFolderPicker, AuHelp, AuToneForm;

procedure TTestQuickClicks.SetUp;
begin
  CurDpi := 96;
  FClicks := 0;
  FError := '';
  FSeen := '';
  { an error inside a window message goes here, not into a message box }
  Application.OnException := @Failed;
  FHost := TForm.CreateNew(nil);
  FHost.SetBounds(0, 0, 1000, 700);
end;

procedure TTestQuickClicks.TearDown;
begin
  Application.OnException := nil;
  FreeAndNil(FHost);
end;

procedure TTestQuickClicks.Failed(Sender: TObject; E: Exception);
begin
  FError := E.ClassName + ': ' + E.Message;
end;

procedure TTestQuickClicks.Counted(Sender: TObject);
begin
  Inc(FClicks);
end;

{ ACount clicks at one place without a pause; the clicks that arrived. The
  window is not shown, so the button must not ask for the focus }
function TTestQuickClicks.QuickClicks(C: TWinControl; ACount: Integer): Integer;
var
  LP: LPARAM;
  I: Integer;
  Msg: UINT;
begin
  FClicks := 0;
  TAuControl(C).FocusOnClick := False;
  LP := MakeLParam(Word(C.Width div 2), Word(C.Height div 2));
  for I := 1 to ACount do
  begin
    if Odd(I) then Msg := WM_LBUTTONDOWN else Msg := WM_LBUTTONDBLCLK;
    SendMessage(C.Handle, Msg, MK_LBUTTON, LP);
    SendMessage(C.Handle, WM_LBUTTONUP, 0, LP);
  end;
  AssertEquals('An error while clicking', '', FError);
  Result := FClicks;
end;

{ every button below ARoot: the ones named in ASteps (hint, or caption) take
  two quick clicks, all the others one }
procedure TTestQuickClicks.CheckButtons(const AWhere: string; ARoot: TWinControl;
  const ASteps: array of string);
var
  Found: array of Boolean;
  I: Integer;

  procedure Look(P: TWinControl);
  var
    K, J, Want, Got: Integer;
    C: TControl;
    B: TAuControl;
    N: string;
  begin
    for K := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[K];
      if (C is TAuButton) or (C is TAuIconButton) then
      begin
        B := TAuControl(C);
        N := B.Hint;
        if (C is TAuButton) and (N = '') then N := TAuButton(C).Caption;
        FSeen := FSeen + '|' + N;
        Want := 1;
        for J := 0 to High(ASteps) do
          if ASteps[J] = N then
          begin
            Want := 2;
            Found[J] := True;
          end;
        if C is TAuButton then TAuButton(C).ModalResult := mrNone;
        B.OnClick := @Counted;
        B.Enabled := True;
        Got := QuickClicks(B, 2);
        AssertEquals(AWhere + ', "' + N + '": the clicks taken', Want, Got);
      end
      else if C is TWinControl then Look(TWinControl(C));
    end;
  end;

begin
  SetLength(Found, Length(ASteps));
  for I := 0 to High(Found) do Found[I] := False;
  Look(ARoot);
  for I := 0 to High(Found) do
    AssertTrue(AWhere + ' has no button "' + ASteps[I] + '"', Found[I]);
end;

procedure TTestQuickClicks.AButtonTakesEveryClickOnlyWhenItIsToldTo;
var
  B: TAuButton;
  I: TAuIconButton;
begin
  B := TAuButton.Create(FHost);
  B.Parent := FHost;
  B.OnClick := @Counted;
  I := TAuIconButton.Create(FHost);
  I.Parent := FHost;
  I.OnClick := @Counted;
  AssertEquals('A button with a caption', 1, QuickClicks(B, 2));
  AssertEquals('An icon', 1, QuickClicks(I, 2));
  B.EveryClick := True;
  I.EveryClick := True;
  AssertTrue('It says so', B.EveryClick and I.EveryClick);
  AssertEquals('A button with a caption that takes them all', 2, QuickClicks(B, 2));
  AssertEquals('An icon that takes them all', 2, QuickClicks(I, 2));
  AssertEquals('Five in a row', 5, QuickClicks(I, 5));
  I.EveryClick := False;
  AssertEquals('Switched off again', 1, QuickClicks(I, 2));
end;

procedure TTestQuickClicks.TheTransportButtons;
var
  T: TTransportBar;
begin
  T := TTransportBar.Create(FHost);
  T.Parent := FHost;
  T.SetBounds(0, 0, 1000, 90);
  CheckButtons('The transport bar', T, [HINT_SHUFFLE_OFF, 'Previous track', 'Play / pause (Space)',
    'Next track', HINT_REPEAT_OFF]);
end;

procedure TTestQuickClicks.TheFullScreenViewAndTheMiniPlayer;
var
  F: TNowForm;
begin
  F := TFullScreenForm.CreateView(nil);
  try
    CheckButtons('Full screen', F, ['Previous track', 'Play (Space)', 'Next track']);
  finally
    F.Free;
  end;
  F := TMiniPlayerForm.CreateView(nil);
  try
    CheckButtons('The mini player', F, ['Previous track', 'Play (Space)', 'Next track']);
  finally
    F.Free;
  end;
end;

procedure TTestQuickClicks.ThePlaylist;
var
  P: TPlaylistPane;
begin
  P := TPlaylistPane.Create(FHost);
  P.Parent := FHost;
  P.SetBounds(0, 0, 800, 600);
  CheckButtons('The playlist', P, ['Reverse the order', 'Search the playlist (Ctrl+Shift+F)',
    'Previous (Shift+F3)', 'Next (F3)']);
end;

procedure TTestQuickClicks.TheLibrary;
var
  L: TLibraryPane;
  R: TLibraryRail;
  I: Integer;
begin
  L := TLibraryPane.Create(FHost);
  L.Parent := FHost;
  L.SetBounds(0, 0, 400, 600);
  CheckButtons('The library', L, ['Reverse the order',
    'Switch between the tree and the album tiles (Ctrl+G)']);
  R := TLibraryRail.Create(FHost);
  R.Parent := FHost;
  R.SetBounds(0, 0, 48, 600);
  for I := 0 to R.ControlCount - 1 do
    if R.Controls[I] is TAuIconButton then
    begin
      TAuIconButton(R.Controls[I]).OnClick := @Counted;
      AssertEquals('The rail, icon ' + IntToStr(I), 2, QuickClicks(TWinControl(R.Controls[I]), 2));
    end;
end;

procedure TTestQuickClicks.TheVolumePopup;
var
  P: TVolumePopup;
begin
  P := TVolumePopup.CreateVolume(nil);
  try
    CheckButtons('The volume', P, ['Mute (Ctrl+M)']);
  finally
    P.Free;
  end;
end;

procedure TTestQuickClicks.TheViewers;
var
  F: TAuForm;
begin
  F := CreateCoverViewer(nil, Default(TAudioMetadata), '');
  try
    CheckButtons('The cover viewer', F.Body, [HINT_COVER_PREV, HINT_COVER_NEXT]);
  finally
    F.Free;
  end;
  F := CreateBookletWindow(nil);
  try
    CheckButtons('The booklet viewer', F.Body, ['Previous page (Left)', 'Next page (Right)',
      'Zoom out (-)', 'Zoom in (+)']);
  finally
    F.Free;
  end;
end;

procedure TTestQuickClicks.TheFolderDialog;
var
  F: TAuForm;
begin
  F := CreateFolderPickerDemo('Folders');
  try
    CheckButtons('The folder dialog', F.Body, ['Up one folder (Backspace)']);
  finally
    F.Free;
  end;
end;

procedure TTestQuickClicks.TheHelp;
var
  F: TAuForm;
begin
  F := CreateHelpForm(nil, '');
  try
    CheckButtons('The help', F.Body, ['A+', 'A-']);
  finally
    F.Free;
  end;
end;

{ the row below a deleted filter moves up under the pointer: the second click
  would delete that one too }
procedure TTestQuickClicks.AFilterBelowTheDeletedOneStays;
var
  F: TAuToneForm;
begin
  F := TAuToneForm.CreateTone(nil);
  try
    CheckButtons('The EQ', F.Body, []);
    AssertTrue('The buttons that delete a filter were looked at', Pos('|Delete this filter', FSeen) > 0);
  finally
    F.Free;
  end;
end;

initialization
  RegisterTest(TTestQuickClicks);

end.
