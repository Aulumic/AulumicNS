unit TestPanelPaint;

{ ==============================================================================
  AulumicNS tests - TestPanelPaint
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  A panel paints its colour, border and rounded corners straight onto the
  window (TAuPanel.PaintFlat): the picture must be the one of DoPaint, and
  no panel may hold a render target on the graphics card for it.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, Classes, SysUtils, Math, Types, Forms, Controls, fpcunit, testregistry,
  AuGfx, AuTheme, AuControls, AuForms;

type
  TTestPanelPaint = class(TTestCase)
  private
    FForm: TAuForm;
    procedure Compare(APanel: TAuPanel; ATolerance: Integer; const AWhat: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ACardIsTheSamePicture;
    procedure APlainPanelIsTheSamePicture;
    procedure OtherPicturesAreLeftToDoPaint;
    procedure APanelHoldsNoGraphicsMemory;
  end;

implementation

type
  { opens the protected parts }
  TPanelAccess = class(TAuPanel)
  end;

  TControlAccess = class(TAuControl)
  end;

  TPicturePanel = class(TAuPanel)
  protected
    procedure DoPaint(G: TGfx); override;
  end;

procedure TPicturePanel.DoPaint(G: TGfx);
begin
  inherited DoPaint(G);
  G.FillRect(10, 10, 20, 20, clAccent);
end;

procedure TTestPanelPaint.SetUp;
begin
  CurDpi := 96;
  FontScale := 1;
  SetTheme(tmDark, 0, False);
  FForm := TAuForm.CreateNew(nil);
  FForm.SetBounds(0, 0, 1200, 800);
end;

procedure TTestPanelPaint.TearDown;
begin
  FreeAndNil(FForm);
  CurDpi := 96;
  SetTheme(tmDark, 0, False);
end;

{ the two ways of painting APanel, pixel by pixel }
procedure TTestPanelPaint.Compare(APanel: TAuPanel; ATolerance: Integer; const AWhat: string);
var
  BI: Windows.BITMAPINFO;
  DC: HDC;
  Bmp, Old: HGDIOBJ;
  Bits: PByte;
  G: TGfx;
  Want: TGfxBitmap;
  X, Y, K, Off, Worst, Edges: Integer;
  P, Q: PByte;
begin
  BI := Default(Windows.BITMAPINFO);
  BI.bmiHeader.biSize := SizeOf(BI.bmiHeader);
  BI.bmiHeader.biWidth := APanel.Width;
  BI.bmiHeader.biHeight := -APanel.Height;
  BI.bmiHeader.biPlanes := 1;
  BI.bmiHeader.biBitCount := 32;
  DC := CreateCompatibleDC(0);
  Bits := nil;
  Bmp := CreateDIBSection(DC, BI, DIB_RGB_COLORS, Pointer(Bits), 0, 0);
  Old := SelectObject(DC, Bmp);
  Want := nil;
  try
    { (a colour no panel has: a place that is not painted is found) }
    FillChar(Bits^, Int64(APanel.Width) * APanel.Height * 4, $7B);
    AssertTrue(AWhat + ': painted flat', TPanelAccess(APanel).PaintFlat(DC));
    GdiFlush;
    G := TGfx.CreateBitmap(APanel.Width, APanel.Height, True);
    try
      TPanelAccess(APanel).DoPaint(G);
      Want := G.ToBitmap;
    finally
      G.Free;
    end;
    Worst := 0;
    Edges := 0;
    for Y := 0 to APanel.Height - 1 do
    begin
      P := Bits + Int64(Y) * APanel.Width * 4;
      Q := PByte(Want.Row(Y));
      for X := 0 to APanel.Width - 1 do
      begin
        Off := 0;
        for K := 0 to 2 do Off := Max(Off, Abs(P[4 * X + K] - Q[4 * X + K]));
        if Off > 0 then Inc(Edges);
        Worst := Max(Worst, Off);
      end;
    end;
    AssertTrue(Format('%s: off by %d (%d pixels)', [AWhat, Worst, Edges]), Worst <= ATolerance);
  finally
    Want.Free;
    SelectObject(DC, Old);
    DeleteObject(Bmp);
    DeleteDC(DC);
  end;
end;

procedure TTestPanelPaint.ACardIsTheSamePicture;
const
  DPIS: array[0..3] of Integer = (96, 120, 144, 288);
var
  P: TAuPanel;
  D, M, T: Integer;
begin
  for T := 0 to 1 do
    for D in DPIS do
      for M := 0 to 2 do
      begin
        if T = 0 then SetTheme(tmDark, 0, False) else SetTheme(tmLight, 0, False);
        CurDpi := D;
        P := TAuPanel.Create(nil);
        try
          P.Parent := FForm;
          P.BackRole := crCard;
          case M of
            1: P.CardMargin := Rect(6, 0, 12, 7);
            2: P.CardMargin := Rect(0, 12, 0, 0);
          end;
          P.Card := True;
          P.SetBounds(0, 0, 331 + 40 * M, 217);
          Compare(P, 2, Format('card, theme %d, %d dpi, margins %d', [T, D, M]));
        finally
          P.Free;
        end;
      end;
end;

procedure TTestPanelPaint.APlainPanelIsTheSamePicture;
var
  P: TAuPanel;
  Sides, T: Integer;
begin
  for T := 0 to 1 do
  begin
    if T = 0 then SetTheme(tmDark, 0, False) else SetTheme(tmLight, 0, False);
    P := TAuPanel.Create(nil);
    try
      P.Parent := FForm;
      P.SetBounds(0, 0, 90, 41);
      Compare(P, 0, 'the colour of its parent');
      P.BackRole := crCard;
      Compare(P, 0, 'a colour of its own');
      P.BorderRole := crBorder;
      for Sides := 0 to 15 do
      begin
        P.BorderSides := Sides;
        Compare(P, 0, Format('border sides %d', [Sides]));
      end;
    finally
      P.Free;
    end;
  end;
end;

procedure TTestPanelPaint.OtherPicturesAreLeftToDoPaint;
var
  P: TAuPanel;
  DC: HDC;
begin
  DC := CreateCompatibleDC(0);
  try
    P := TPicturePanel.Create(nil);
    try
      P.Parent := FForm;
      P.SetBounds(0, 0, 500, 500);
      AssertFalse('a panel with a picture of its own', TPanelAccess(P).PaintFlat(DC));
      P.Card := True;
      AssertFalse('the same as a card', TPanelAccess(P).PaintFlat(DC));
    finally
      P.Free;
    end;
    P := TAuPanel.Create(nil);
    try
      P.Parent := FForm;
      P.SetBounds(0, 0, 500, 500);
      P.Radius := 8;
      AssertFalse('a rounded panel', TPanelAccess(P).PaintFlat(DC));
      P.Radius := 0;
      P.Card := True;
      P.SetBounds(0, 0, 500, 5);
      AssertFalse('a card without room for its corners', TPanelAccess(P).PaintFlat(DC));
    finally
      P.Free;
    end;
  finally
    DeleteDC(DC);
  end;
end;

procedure TTestPanelPaint.APanelHoldsNoGraphicsMemory;
var
  P: TAuPanel;
  C: TAuControl;
  Was: Boolean;
begin
  Was := GpuPaintAllowed;
  GpuPaintAllowed := True;
  P := TAuPanel.Create(nil);
  C := TAuControl.Create(nil);
  try
    C.Parent := FForm;
    C.SetBounds(0, 0, 600, 500);
    C.HandleNeeded;
    TControlAccess(C).Paint;
    AssertTrue('a large control has a target of its own', TControlAccess(C).FWinTarget <> nil);
    P.Parent := FForm;
    P.SetBounds(0, 0, 600, 500);
    P.HandleNeeded;
    TControlAccess(TAuControl(P)).Paint;
    AssertTrue('a panel', TControlAccess(TAuControl(P)).FWinTarget = nil);
    P.Card := True;
    TControlAccess(TAuControl(P)).Paint;
    AssertTrue('a card', TControlAccess(TAuControl(P)).FWinTarget = nil);
    P.Card := False;
    P.Radius := 8;
    TControlAccess(TAuControl(P)).Paint;
    AssertTrue('a rounded panel has one', TControlAccess(TAuControl(P)).FWinTarget <> nil);
    P.Radius := 0;
    TControlAccess(TAuControl(P)).Paint;
    AssertTrue('and gives it back', TControlAccess(TAuControl(P)).FWinTarget = nil);
  finally
    C.Free;
    P.Free;
    GpuPaintAllowed := Was;
  end;
end;

initialization
  RegisterTest(TTestPanelPaint);
end.
