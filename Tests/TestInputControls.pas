{ =============================================================================
  AulumicNS tests - TestInputControls
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The simple inputs of the program's windows - the number field, the switch,
  the row of choices, the circles of the accent colours, the slider of the
  custom colour, the drop-down list, the list of one choice - as the mouse and
  the keyboard reach them, and the place of a playlist whose rows get another
  height.
  =============================================================================}
unit TestInputControls;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, fpcunit, testregistry, AuTheme, AuControls, AuForms;

type
  TTestInputControls = class(TTestCase)
  private
    FHost: TForm;
    FChanges, FAsked, FDefault: Integer;
    FList: TAuCombo;
    procedure Changed(Sender: TObject);
    procedure FillList(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AKeyMovesTheCustomColourByOneHue;
    procedure TheWheelChangesTheColourOnlyWithTheFocus;
    procedure OnlyTheLeftButtonChooses;
    procedure ANumberFieldShowsTheNumberItStandsFor;
    procedure AnEmptyNumberFieldKeepsItsLastNumber;
    procedure ATextFieldIsLeftAsItIs;
    procedure ASwitchAndABoxTakeEveryClick;
    procedure AListIsFilledAsItOpens;
    procedure EnterOnTheLayoutDrawingsIsTheDefaultButton;
    procedure CtrlAndAnArrowChooseInAListOfOneChoice;
    procedure APlaylistKeepsItsPlaceWhenItsRowsChangeHeight;
    procedure APlaylistKeepsItsPlaceAtAnotherTextSize;
  end;

implementation

uses
  LCLType, AuLists, AuGroupList, AuLayoutPicker;

type
  TOpenControl = class(TAuControl);
  TOpenEdit = class(TAuEdit);
  TOpenForm = class(TAuForm);
  TOpenGroupList = class(TAuGroupList);

procedure TTestInputControls.SetUp;
begin
  FHost := TForm.CreateNew(nil);
  FHost.SetBounds(0, 0, 600, 400);
  FChanges := 0;
  FAsked := 0;
  FDefault := 0;
end;

procedure TTestInputControls.TearDown;
begin
  FHost.Free;
end;

procedure TTestInputControls.Changed(Sender: TObject);
begin
  Inc(FChanges);
end;

procedure TTestInputControls.DefaultClick(Sender: TObject);
begin
  Inc(FDefault);
end;

procedure Press(C: TControl; AKey: Word; AShift: TShiftState = []);
var
  K: Word;
begin
  K := AKey;
  TOpenControl(C).KeyDown(K, AShift);
end;

procedure Click(C: TControl; AButton: TMouseButton; X: Integer);
begin
  TOpenControl(C).FocusOnClick := False;
  TOpenControl(C).MouseDown(AButton, [], X, C.Height div 2);
  TOpenControl(C).MouseUp(AButton, [], X, C.Height div 2);
end;

procedure TTestInputControls.AKeyMovesTheCustomColourByOneHue;
var
  H: TAuHueSlider;
begin
  H := TAuHueSlider.Create(FHost);
  H.Parent := FHost;
  H.SetBounds(0, 0, 320, 32);
  H.Position := 200;
  Press(H, VK_RIGHT);
  AssertEquals('Right: one hue on', 201, H.Position);
  Press(H, VK_LEFT);
  Press(H, VK_LEFT);
  AssertEquals('Left: one hue back', 199, H.Position);
  Press(H, VK_PRIOR);
  AssertEquals('A page: ten', 10, Abs(H.Position - 199));
  H.Position := 200;
  Press(H, VK_RIGHT, [ssShift]);
  AssertEquals('Shift: ten as well', 210, H.Position);
end;

procedure TTestInputControls.TheWheelChangesTheColourOnlyWithTheFocus;
var
  H: TAuHueSlider;
begin
  H := TAuHueSlider.Create(FHost);
  H.Parent := FHost;
  H.SetBounds(0, 0, 320, 32);
  H.Position := 200;
  AssertFalse('Without the focus the page scrolls', TOpenControl(TAuControl(H)).DoMouseWheel([], 120, Point(10, 10)));
  AssertEquals(200, H.Position);
end;

procedure TTestInputControls.OnlyTheLeftButtonChooses;
var
  Seg: TAuSegmented;
  Sw: TAuSwatches;
  Tb: TAuTabs;
  B: TMouseButton;
begin
  Seg := TAuSegmented.Create(FHost);
  Seg.Parent := FHost;
  Seg.SetItems(['One', 'Two', 'Three']);
  Seg.SetBounds(0, 0, 300, 36);
  Seg.ItemIndex := 0;
  Sw := TAuSwatches.Create(FHost);
  Sw.Parent := FHost;
  Sw.SetBounds(0, 50, S(AccentKinds * 40), 40);
  Sw.ItemIndex := 0;
  Tb := TAuTabs.Create(FHost);
  Tb.Parent := FHost;
  Tb.AddTab('First');
  Tb.AddTab('Second');
  Tb.SetBounds(0, 100, 400, 40);
  Tb.TabIndex := 0;
  Seg.OnChange := @Changed;
  Sw.OnChange := @Changed;
  Tb.OnChange := @Changed;
  for B in [mbRight, mbMiddle] do
  begin
    Click(Seg, B, 250);
    Click(Sw, B, S(60));
    Click(Tb, B, S(90));
  end;
  AssertEquals('The right and the middle button choose nothing', 0, FChanges);
  Click(Seg, mbLeft, 250);
  Click(Sw, mbLeft, S(60));
  Click(Tb, mbLeft, S(90));
  AssertEquals(2, Seg.ItemIndex);
  AssertEquals(1, Sw.ItemIndex);
  AssertEquals(1, Tb.TabIndex);
end;

procedure TTestInputControls.ANumberFieldShowsTheNumberItStandsFor;

  procedure Check(const ATyped: string; ANumber: Integer);
  var
    E: TAuEdit;
  begin
    E := TAuEdit.Create(FHost);
    try
      E.Parent := FHost;
      E.Spin := True;
      E.Numeric := True;
      E.MinValue := 20;
      E.MaxValue := 500;
      E.Value := 100;
      E.Text := ATyped;
      AssertEquals('"' + ATyped + '" is read as', ANumber, E.Value);
      AssertEquals('"' + ATyped + '" while it is typed', ATyped, E.Text);
      E.OnChange := @Changed;
      FChanges := 0;
      TOpenEdit(E).DoExit;
      AssertEquals('"' + ATyped + '" when the field is left', IntToStr(ANumber), E.Text);
      AssertEquals('"' + ATyped + '": told once when the text changed', Ord(ATyped <> IntToStr(ANumber)), FChanges);
    finally
      E.Free;
    end;
  end;

begin
  Check('250', 250);
  Check('5', 20);
  Check('9999', 500);
  Check('0040', 40);
  Check('99999999999999999999999', 500);
  Check('', 100);
end;

procedure TTestInputControls.AnEmptyNumberFieldKeepsItsLastNumber;
var
  E: TAuEdit;
begin
  E := TAuEdit.Create(FHost);
  E.Parent := FHost;
  E.Spin := True;
  E.MinValue := 1;
  E.MaxValue := 99;
  E.Value := 10;
  E.Text := '42';
  E.CommitNumber;
  E.Text := '';
  AssertEquals('The number typed before it', 42, E.Value);
  E.CommitNumber;
  AssertEquals('42', E.Text);
  E.Text := '';
  Press(E, VK_UP);
  AssertEquals('An arrow goes on from it', 43, E.Value);
end;

procedure TTestInputControls.ATextFieldIsLeftAsItIs;
var
  E: TAuEdit;
begin
  E := TAuEdit.Create(FHost);
  E.Parent := FHost;
  E.Text := 'some name';
  TOpenEdit(E).DoExit;
  AssertEquals('some name', E.Text);
  E.Text := '';
  TOpenEdit(E).DoExit;
  AssertEquals('', E.Text);
end;

procedure TTestInputControls.ASwitchAndABoxTakeEveryClick;
begin
  AssertTrue('A switch', TAuSwitch.Create(FHost).EveryClick);
  AssertTrue('A check box', TAuCheckBox.Create(FHost).EveryClick);
end;

procedure TTestInputControls.FillList(Sender: TObject);
begin
  Inc(FAsked);
  { nothing in it: the list then does not open, and no window comes up here }
  FList.Items.Clear;
end;

procedure TTestInputControls.AListIsFilledAsItOpens;
begin
  FList := TAuCombo.Create(FHost);
  FList.Parent := FHost;
  FList.SetBounds(0, 0, 200, 32);
  FList.Items.Add('A');
  FList.OnDropDown := @FillList;
  AssertEquals('Nothing asked before', 0, FAsked);
  Press(FList, VK_SPACE);
  AssertEquals('Asked once as the list opens', 1, FAsked);
  Click(FList, mbLeft, 20);
  AssertEquals('Asked although the list was empty', 2, FAsked);
end;

procedure TTestInputControls.EnterOnTheLayoutDrawingsIsTheDefaultButton;
var
  F: TAuForm;
  P: TLayoutPicker;
  B: TAuButton;
  K: Word;
begin
  F := TAuForm.CreateAu(nil, 'Test', 700, 400);
  try
    P := TLayoutPicker.Create(F);
    P.Parent := F.Body;
    P.Width := 600;
    B := F.AddButton(F.Body, 'OK', 10, 300, 100);
    B.OnClick := @DefaultClick;
    F.DefaultButton := B;
    F.ActiveControl := P;
    K := VK_RETURN;
    TOpenForm(F).KeyDown(K, []);
    AssertEquals('OK is clicked', 1, FDefault);
  finally
    F.Free;
  end;
end;

procedure TTestInputControls.CtrlAndAnArrowChooseInAListOfOneChoice;
var
  L: TAuListView;
begin
  L := TAuListView.Create(FHost);
  L.Parent := FHost;
  L.SetBounds(0, 0, 200, 300);
  L.AddColumn('', 100, 0, True);
  L.RowCount := 5;
  L.MultiSelect := False;
  L.SelectOnly(1);
  Press(L, VK_DOWN, [ssCtrl]);
  AssertEquals(2, L.FocusedRow);
  AssertTrue('The row with the frame is the chosen one', L.Selected[2]);
  AssertFalse(L.Selected[1]);
  Press(L, VK_SPACE, [ssCtrl]);
  AssertTrue('Ctrl+Space takes nothing away', L.Selected[2]);
  L.MultiSelect := True;
  Press(L, VK_DOWN, [ssCtrl]);
  AssertEquals('A list of several: the frame alone moves', 3, L.FocusedRow);
  AssertTrue(L.Selected[2]);
  AssertFalse(L.Selected[3]);
end;

function MakePlaylist(AParent: TForm): TAuGroupList;
var
  A, I: Integer;
begin
  Result := TAuGroupList.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(0, 0, 500, 300);
  Result.BeginUpdate;
  for A := 0 to 39 do
  begin
    Result.AddHeader(A, 2);
    for I := 0 to 11 do Result.AddItem(A * 100 + I);
  end;
  Result.EndUpdate;
end;

procedure TTestInputControls.APlaylistKeepsItsPlaceWhenItsRowsChangeHeight;
var
  L: TAuGroupList;
  Before: Integer;
  Was: Single;
begin
  Was := RowDensity;
  L := MakePlaylist(FHost);
  try
    L.ScrollRowToTop(20 * 13 + 5);
    Before := L.TopRow;
    AssertEquals('A track in the middle of an album', 20 * 13 + 5, Before);
    RowDensity := 0.8;
    L.DpiChanged;
    AssertEquals('Compact rows', Before, L.TopRow);
    RowDensity := Was;
    L.DpiChanged;
    AssertEquals('And back', Before, L.TopRow);
    L.ScrollRowToTop(30 * 13);
    Before := L.TopRow;
    RowDensity := 0.8;
    L.DpiChanged;
    AssertEquals('An album at the top', Before, L.TopRow);
    L.ScrollTo(0);
    RowDensity := Was;
    L.DpiChanged;
    AssertEquals('At the start it stays at the start', 0, L.ScrollOffset);
  finally
    RowDensity := Was;
  end;
end;

procedure TTestInputControls.APlaylistKeepsItsPlaceAtAnotherTextSize;
var
  L: TAuGroupList;
  Before: Integer;
  Was: Single;
begin
  Was := FontScale;
  L := MakePlaylist(FHost);
  try
    L.ScrollRowToTop(20 * 13 + 5);
    Before := L.TopRow;
    L.TextSize := L.TextSize + 3;
    AssertEquals('Ctrl+Plus', Before, L.TopRow);
    L.TextSize := L.TextSize - 5;
    AssertEquals('Ctrl+Minus', Before, L.TopRow);
    { the text size of all windows: the list hears of it before and after }
    L.DpiChanging;
    FontScale := 1.25;
    L.DpiChanged;
    AssertEquals('The text size of all windows', Before, L.TopRow);
    { another scaling: the row height is set before the list is told }
    L.DpiChanging;
    FontScale := 1.5;
    TOpenGroupList(L).ScaleCached(1.2);
    L.DpiChanged;
    AssertEquals('Another scaling', Before, L.TopRow);
  finally
    FontScale := Was;
  end;
end;

initialization
  RegisterTest(TTestInputControls);
end.
