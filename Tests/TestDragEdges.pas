{ =============================================================================
  AulumicNS tests - TestDragEdges
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  An edge that is dragged ends where the button or the finger was let go, also
  when the last movement in front of that never arrived: Windows leaves out
  movements while a window is busy. The messages are sent to the control as
  Windows sends them.
  =============================================================================}
unit TestDragEdges;

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Types, Forms, Controls, fpcunit, testregistry,
  AuTheme, AuControls, AuLists, AuForms;

type
  TTestDragEdges = class(TTestCase)
  private
    FForm: TAuForm;
    FMoves: Integer;
    procedure Moved(Sender: TObject);
    procedure Send(C: TWinControl; AMsg: UINT; AKeys: WPARAM; const AScreen: TPoint);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure APaneEndsWhereTheButtonWasLetGo;
    procedure APaneStopsAtItsLimits;
    procedure AClickOnThePanesEdgeChangesNothing;
    procedure AColumnEndsWhereTheButtonWasLetGo;
  end;

implementation

procedure TTestDragEdges.SetUp;
begin
  CurDpi := 96;
  FMoves := 0;
  FForm := TAuForm.CreateAu(nil, 'Edges', 600, 300);
  FForm.Position := poDesigned;
  FForm.SetBounds(-4000, 0, FForm.Width, FForm.Height);
end;

procedure TTestDragEdges.TearDown;
begin
  FreeAndNil(FForm);
end;

procedure TTestDragEdges.Moved(Sender: TObject);
begin
  Inc(FMoves);
end;

{ a mouse message at a place of the screen }
procedure TTestDragEdges.Send(C: TWinControl; AMsg: UINT; AKeys: WPARAM; const AScreen: TPoint);
var
  P: TPoint;
begin
  P := C.ScreenToClient(AScreen);
  SendMessage(C.Handle, AMsg, AKeys, MakeLParam(Word(SmallInt(P.X)), Word(SmallInt(P.Y))));
end;

procedure MakePane(F: TAuForm; AMoved: TNotifyEvent; out APane: TAuPanel; out ASplit: TAuSplitter);
begin
  APane := TAuPanel.Create(F);
  APane.Parent := F.Body;
  APane.Align := alLeft;
  APane.Width := S(200);
  ASplit := TAuSplitter.Create(F);
  ASplit.Parent := F.Body;
  ASplit.Left := APane.Width + 1;
  ASplit.Align := alLeft;
  ASplit.Target := APane;
  ASplit.MinSize := S(100);
  ASplit.MaxSize := S(400);
  ASplit.OnMoved := AMoved;
  F.Show;
  Application.ProcessMessages;
end;

procedure TTestDragEdges.APaneEndsWhereTheButtonWasLetGo;
var
  Pane: TAuPanel;
  Split: TAuSplitter;
  P: TPoint;
  W, Way: Integer;
begin
  MakePane(FForm, @Moved, Pane, Split);
  for Way := 0 to 1 do
  begin
    W := Pane.Width;
    P := Split.ClientToScreen(Point(1, 50));
    Send(Split, WM_LBUTTONDOWN, MK_LBUTTON, P);
    { the movements stop 40 px in front of the end (the second time none comes) }
    if Way = 0 then Send(Split, WM_MOUSEMOVE, MK_LBUTTON, Point(P.X + 20, P.Y));
    Send(Split, WM_LBUTTONUP, 0, Point(P.X + 60, P.Y));
    AssertEquals(Format('Way %d: the pane', [Way]), W + 60, Pane.Width);
    AssertFalse('The drag is over', Split.Dragging);
    AssertEquals('Said once', Way + 1, FMoves);
  end;
end;

procedure TTestDragEdges.APaneStopsAtItsLimits;
var
  Pane: TAuPanel;
  Split: TAuSplitter;
  P: TPoint;
begin
  MakePane(FForm, nil, Pane, Split);
  P := Split.ClientToScreen(Point(1, 50));
  Send(Split, WM_LBUTTONDOWN, MK_LBUTTON, P);
  Send(Split, WM_LBUTTONUP, 0, Point(P.X + 900, P.Y));
  AssertEquals('The widest', Split.MaxSize, Pane.Width);
  P := Split.ClientToScreen(Point(1, 50));
  Send(Split, WM_LBUTTONDOWN, MK_LBUTTON, P);
  Send(Split, WM_LBUTTONUP, 0, Point(P.X - 900, P.Y));
  AssertEquals('The narrowest', Split.MinSize, Pane.Width);
end;

procedure TTestDragEdges.AClickOnThePanesEdgeChangesNothing;
var
  Pane: TAuPanel;
  Split: TAuSplitter;
  P: TPoint;
  W: Integer;
begin
  MakePane(FForm, nil, Pane, Split);
  W := Pane.Width;
  P := Split.ClientToScreen(Point(1, 50));
  Send(Split, WM_LBUTTONDOWN, MK_LBUTTON, P);
  Send(Split, WM_LBUTTONUP, 0, P);
  AssertEquals(W, Pane.Width);
  { a button let go that was not pressed here }
  Send(Split, WM_LBUTTONUP, 0, Point(P.X + 50, P.Y));
  AssertEquals(W, Pane.Width);
end;

procedure TTestDragEdges.AColumnEndsWhereTheButtonWasLetGo;
var
  L: TAuListView;
  P: TPoint;
begin
  L := TAuListView.Create(FForm);
  L.Parent := FForm.Body;
  L.Align := alClient;
  L.AddColumn('One', 120);
  L.AddColumn('Two', 120);
  L.OnColumnsChanged := @Moved;
  FForm.Show;
  Application.ProcessMessages;
  P := L.ClientToScreen(Point(L.ColumnLeft(1), S(8)));
  Send(L, WM_LBUTTONDOWN, MK_LBUTTON, P);
  Send(L, WM_MOUSEMOVE, MK_LBUTTON, Point(P.X + 10, P.Y));
  Send(L, WM_LBUTTONUP, 0, Point(P.X + 45, P.Y));
  AssertEquals('The column', 120 + 45, L.Column(0).Width);
  AssertEquals('Said once', 1, FMoves);
end;

initialization
  RegisterTest(TTestDragEdges);
end.
