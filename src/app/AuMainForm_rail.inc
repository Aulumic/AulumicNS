{%MainUnit AuMainForm.pas}
{ ==============================================================================
  AulumicNS - AuMainForm_rail.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  AuMainForm_rail.inc - TMainForm: the library as a rail (LibraryRail):
    ApplyRail, UpdateRailItems, SetLibraryRail, MnLibraryRail, LibRailClick,
    RailPick, OpenRail, RailItemNow, CloseRail, FitRailLibrary, LibResized,
    RailStep, UserInput, RailKey

  It is the same library pane in both forms. As a pane it is aligned to the
  left; with the rail it is hidden, or lies over the left part of the
  playlist, which keeps its place and size. What is open is FRail.OpenItem.
  =============================================================================}

const
  RAIL_SLIDE = 24;             // how far the library slides as it opens (unscaled)
  RAIL_PLAYLIST_REST = 160;    // of the playlist at least this much stays in view (unscaled)

{ the rail or the pane, as the setting says }
procedure TMainForm.ApplyRail;
var
  Rail, HadFocus: Boolean;
begin
  Rail := AppSettings.Data.LibraryRail;
  HadFocus := (ActiveControl <> nil) and (FLib.IsParentOf(ActiveControl) or FRail.IsParentOf(ActiveControl));
  AnimSet(FRailAnim, 0);
  UpdateRailItems;
  FMid.DisableAlign;
  try
    FRail.OpenItem := RAIL_NONE;
    FRailEdge.Visible := False;
    FLib.BtnRail.Visible := not Rail;
    FLib.LayoutTop;
    if Rail then
    begin
      if HadFocus and FPl.List.CanFocus then FPl.List.SetFocus;
      FLib.Visible := False;
      FMainSplit.Visible := False;
      FLib.Align := alNone;
      FRail.Visible := True;
    end
    else
    begin
      FRail.Visible := False;
      FLib.Align := alLeft;
      FLib.Left := 0;
      FMainSplit.Left := FLib.Width + S(20);     // right of it
      FLib.Visible := True;
      FMainSplit.Visible := True;
    end;
  finally
    FMid.EnableAlign;
  end;
  MidResize(nil);
  if HadFocus and not Rail then FLib.FocusList;
  { with the rail a narrower window has room for the cover column }
  if (FLayoutNow >= 0) and (LayoutForWidth(AppSettings.Data.WindowLayout, ClientWidth, Rail) <> FLayoutNow) then
  begin
    ApplyLayout;
    ApplyCards;
  end;
end;

procedure TMainForm.UpdateRailItems;
begin
  with AppSettings.Data do
    FRail.ShowItems(ShowLibArtist, ShowLibComposer, ShowLibAlbum, ShowLibGenre);
end;

procedure TMainForm.SetLibraryRail(AOn: Boolean);
begin
  if AOn = AppSettings.Data.LibraryRail then Exit;
  AppSettings.Data.LibraryRail := AOn;
  ApplyRail;
end;

procedure TMainForm.MnLibraryRail(Sender: TObject);
begin
  SetLibraryRail(not AppSettings.Data.LibraryRail);
end;

{ the button at the left of the library's search }
procedure TMainForm.LibRailClick(Sender: TObject);
begin
  SetLibraryRail(True);
end;

{ an icon of the rail: the one that is open closes it again }
procedure TMainForm.RailPick(Sender: TObject; AItem: Integer);
begin
  if AItem = RAIL_FULL then SetLibraryRail(False)
  else if AItem = FRail.OpenItem then CloseRail
  else OpenRail(AItem);
end;

{ A group shows the tree and the last icon the tiles, whichever of the two
  the library showed before; the search keeps the view. }
procedure TMainForm.OpenRail(AItem: Integer);
var
  WasOpen: Boolean;
begin
  if not AppSettings.Data.LibraryRail or (AItem = RAIL_NONE) then Exit;
  WasOpen := FRail.OpenItem <> RAIL_NONE;
  { (LibTileMode marks the icon of the new view while one is open) }
  if AItem <> RAIL_SEARCH then FLib.SetTileMode(AItem = RAIL_TILES, True);
  FRail.OpenItem := AItem;
  if not WasOpen then
  begin
    AnimSet(FRailAnim, 1);
    FitRailLibrary;
    FRailEdge.BringToFront;
    FLib.BringToFront;
    FRail.BringToFront;        // the library comes out from under it
    FLib.Visible := True;
    FRailEdge.Visible := True;
    AnimTo(FRailAnim, 0, ANIM_NORMAL, FLib, @RailStep);
    FitRailLibrary;
  end;
  if AItem = RAIL_SEARCH then
  begin
    if FLib.Search.CanFocus then FLib.Search.SetFocus;
    FLib.Search.SelectAll;
  end
  else
  begin
    if RailCategory(AItem) <> lcNone then FLib.GoToGroup(RailCategory(AItem));
    FLib.FocusList;
  end;
end;

{ the icon for what the library shows just now }
function TMainForm.RailItemNow: Integer;
begin
  if FLib.TileMode then Exit(RAIL_TILES);
  for Result := RAIL_FOLDERS to RAIL_GENRES do
    if RailCategory(Result) = FLib.FocusedGroup then Exit;
  Result := RAIL_FOLDERS;
end;

procedure TMainForm.CloseRail;
begin
  if FRail.OpenItem = RAIL_NONE then Exit;
  if (ActiveControl <> nil) and (FLib.IsParentOf(ActiveControl) or FRail.IsParentOf(ActiveControl)) and
     FPl.List.CanFocus then FPl.List.SetFocus;
  FRail.OpenItem := RAIL_NONE;
  AnimSet(FRailAnim, 0);
  FLib.Visible := False;
  FRailEdge.Visible := False;
end;

{ the open library over the playlist: as wide as the pane, within the same
  limits, but never over the whole playlist. While its edge is dragged it
  keeps the width of the drag. }
procedure TMainForm.FitRailLibrary;
var
  X, W, MaxW: Integer;
begin
  X := FRail.BorderSpacing.Left + FRail.Width + FRail.BorderSpacing.Right;
  MaxW := Max(S(MIN_LPANEL_WIDTH), Min(S(MAX_LPANEL_WIDTH), FMid.ClientWidth - X - S(RAIL_PLAYLIST_REST)));
  FRailEdge.MinSize := S(MIN_LPANEL_WIDTH);
  FRailEdge.MaxSize := MaxW;
  if FRailEdge.Dragging then W := Min(FLib.Width, MaxW)
  else W := EnsureRange(S(FLibWanted), S(MIN_LPANEL_WIDTH), MaxW);
  Dec(X, Round(FRailAnim.Value * S(RAIL_SLIDE)));
  FLib.SetBounds(X, 0, W, FMid.ClientHeight);
  FRailEdge.SetBounds(X + W, 0, FRailEdge.Width, FMid.ClientHeight);
end;

{ the edge follows the open library while it is dragged }
procedure TMainForm.LibResized(Sender: TObject);
begin
  if (FRailEdge <> nil) and (FLib.Align = alNone) then FRailEdge.Left := FLib.Left + FLib.Width;
end;

procedure TMainForm.RailStep(Sender: TObject; ADone: Boolean);
begin
  if FShuttingDown or (FRail.OpenItem = RAIL_NONE) then Exit;
  UseDpiOf(Self);
  FitRailLibrary;
end;

{ a click on the playlist closes the open library; a drag from it to the
  playlist is no click there }
procedure TMainForm.UserInput(Sender: TObject; Msg: Cardinal);
begin
  if (FRail = nil) or FShuttingDown or (FRail.OpenItem = RAIL_NONE) then Exit;
  case Msg of
    LM_LBUTTONDOWN, LM_RBUTTONDOWN, LM_MBUTTONDOWN, LM_LBUTTONDBLCLK:
      if (Sender is TControl) and ((Sender = FPl) or FPl.IsParentOf(TControl(Sender))) then CloseRail;
  end;
end;

{ Escape closes the open library (a search text is cleared first), and so do
  the keys that move in the playlist. True: the key is used up. }
function TMainForm.RailKey(Key: Word; Shift: TShiftState): Boolean;
begin
  Result := False;
  if (FRail.OpenItem = RAIL_NONE) or (Shift - [ssShift] <> []) then Exit;
  if Key = VK_ESCAPE then
  begin
    { a search is ended first }
    if (FLib.Search.Text <> '') and (FLib.Search.Focused or FLib.ListFocused) then Exit;
    CloseRail;
    Result := True;
  end
  else if (Key in [VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT, VK_HOME, VK_END, VK_RETURN]) and FPl.List.Focused then
    CloseRail;
end;

{$IFDEF DEBUG}
function DwmFlush: HRESULT; stdcall; external 'dwmapi.dll';

{ --test-rail=<report>: the rail in the window on the screen, one step per
  tick, with what must be true after each; writes the report and closes. The
  exit code is the number of failures. }
procedure TMainForm.RailTestTick(Sender: TObject);

  procedure Check(AOk: Boolean; const AWhat: string);
  begin
    if AOk then FViewTestLog.Add('ok    ' + AWhat)
    else
    begin
      FViewTestLog.Add('FAIL  ' + AWhat);
      Inc(FViewTestFails);
    end;
  end;

  procedure ClickOn(C: TWinControl; X, Y: Integer);
  begin
    SendMessage(C.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(X, Y));
    SendMessage(C.Handle, WM_LBUTTONUP, 0, MakeLParam(X, Y));
  end;

  { the edge pressed, moved in two steps and let go }
  procedure DragEdge(C: TAuSplitter; ABy: Integer);
  var
    P0, P: TPoint;
    I: Integer;
  begin
    P0 := C.ClientToScreen(Point(C.Width div 2, S(60)));
    SendMessage(C.Handle, WM_LBUTTONDOWN, MK_LBUTTON, MakeLParam(C.Width div 2, S(60)));
    { each place twice: after the edge has moved under the pointer Windows
      sends another move, and the LCL passes over one at the same place of
      the control }
    for I := 2 to 5 do
    begin
      P := C.ScreenToClient(Point(P0.X + ABy * (I div 2) div 2, P0.Y));
      SendMessage(C.Handle, WM_MOUSEMOVE, MK_LBUTTON, LPARAM(MakeLong(Word(SmallInt(P.X)), Word(SmallInt(P.Y)))));
    end;
    P := C.ScreenToClient(Point(P0.X + ABy, P0.Y));
    SendMessage(C.Handle, WM_LBUTTONUP, 0, LPARAM(MakeLong(Word(SmallInt(P.X)), Word(SmallInt(P.Y)))));
  end;

  procedure Press(AKey: Word; AShift: TShiftState);
  var
    K: Word;
  begin
    K := AKey;
    KeyDown(K, AShift);
  end;

  { as the window is: closed, open or the whole pane }
  procedure CheckState(const AWhat: string; ARail, AOpen: Boolean);
  begin
    Check(AppSettings.Data.LibraryRail = ARail, AWhat + ': the setting');
    Check(FRail.Visible = ARail, AWhat + ': the rail');
    Check(FMainSplit.Visible = not ARail, AWhat + ': the splitter');
    Check(FLib.Visible = (AOpen or not ARail), AWhat + ': the library');
    Check((FRail.OpenItem <> RAIL_NONE) = AOpen, AWhat + ': what is open');
    if ARail then
      Check(FPl.Left = FRail.Left + FRail.Width + FRail.BorderSpacing.Right,
        AWhat + ': the playlist begins right of the rail')
    else
      Check((FLib.Left + FLib.Width <= FMainSplit.Left) and (FMainSplit.Left + FMainSplit.Width <= FPl.Left),
        AWhat + ': library, splitter, playlist from the left');
    if AOpen then
    begin
      Check((FLib.Left = FPl.Left) and (FLib.Top = FPl.Top) and (FLib.Height = FPl.Height),
        AWhat + ': the library lies over the left of the playlist');
      Check(FLib.Width < FPl.Width - S(100), AWhat + ': a part of the playlist stays in view');
      Check(GetWindow(FLib.Handle, GW_HWNDPREV) = FRail.Handle, AWhat + ': it is below the rail only');
    end;
  end;

  { on the screen itself: the playlist, painted by the graphics card, must
    not paint over the open library }
  procedure CheckOnScreen(const AWhat: string);
  var
    DC: HDC;
    P: TPoint;
    X, Y, N, K, Changed, Hidden, Colours: Integer;
    Before: array[0..399] of COLORREF;
  begin
    BringWindowToTop(Handle);
    Self.Update;
    DwmFlush;
    DC := GetDC(0);
    try
      Changed := 0;
      Hidden := 0;
      Colours := 0;
      for N := 0 to 799 do
      begin
        if N = 400 then
        begin
          FPl.List.Invalidate;
          FPl.List.Update;
          FPl.Invalidate;
          FPl.Update;
          DwmFlush;
          DwmFlush;
        end;
        X := 4 + (N mod 20) * (FLib.Width - 8) div 20;
        Y := 4 + ((N div 20) mod 20) * (FLib.Height - 8) div 20;
        P := FLib.ClientToScreen(Point(X, Y));
        if N < 400 then
        begin
          Before[N] := GetPixel(DC, P.X, P.Y);
          K := 0;
          while (K < N) and (Before[K] <> Before[N]) do Inc(K);
          if K = N then Inc(Colours);
          if GetAncestor(WindowFromPoint(P), GA_ROOT) <> Handle then Inc(Hidden);
        end
        else if GetPixel(DC, P.X, P.Y) <> Before[N - 400] then Inc(Changed);
      end;
      Check(Hidden = 0, Format('%s: the window is in front (%d of 400 points hidden)', [AWhat, Hidden]));
      { an empty picture would pass every comparison }
      Check(Colours >= 4, Format('%s: the library is on the screen (%d colours)', [AWhat, Colours]));
      Check(Changed = 0, Format('%s: the playlist does not paint over the library (%d of 400 points)', [AWhat, Changed]));
    finally
      ReleaseDC(0, DC);
    end;
  end;

var
  PlW, W0: Integer;
begin
  Inc(FViewTestStep);
  PlW := FPl.Width;
  case FViewTestStep of
    1: begin
         AppSettings.Data.LibraryRail := False;
         ApplyRail;
         CheckState('at first', False, False);
         ClickOn(FLib.BtnRail, 5, 5);
       end;
    2: begin
         CheckState('after the pane''s button', True, False);
         ClickOn(FRail.Button(RAIL_ARTISTS), 5, 5);
       end;
    3: begin
         CheckState('Artists', True, True);
         Check(FPl.Width = PlW, 'the playlist keeps its width');
         CheckOnScreen('Artists');
         Check(FLib.Tree.Focused, 'the tree has the focus');
         Check((FLib.Tree.FocusedNode <> nil) and (FLib.Category(FLib.Tree.FocusedNode) = lcArtists) and
           FLib.Tree.FocusedNode.Expanded, 'the group Artists is open');
         ClickOn(FRail.Button(RAIL_GENRES), 5, 5);
       end;
    4: begin
         CheckState('Genres while open', True, True);
         Check((FLib.Tree.FocusedNode <> nil) and (FLib.Category(FLib.Tree.FocusedNode) = lcGenres),
           'the group Genres is open');
         ClickOn(FRail.Button(RAIL_GENRES), 5, 5);
       end;
    5: begin
         CheckState('the same icon again', True, False);
         Check(FPl.List.Focused, 'the playlist has the focus');
         Press(Ord('F'), [ssCtrl]);
       end;
    6: begin
         CheckState('Ctrl+F', True, True);
         Check(FLib.Search.Focused, 'the search has the focus');
         FLib.Search.Text := 'x';
         Press(VK_ESCAPE, []);
         Check(FLib.Visible, 'Escape leaves a search text to the search');
         FLib.Search.Text := '';
         Press(VK_ESCAPE, []);
       end;
    7: begin
         CheckState('Escape', True, False);
         Press(VK_TAB, [ssCtrl]);
       end;
    8: begin
         CheckState('Ctrl+Tab', True, True);
         ClickOn(FPl.List, FPl.List.Width - S(60), S(90));
       end;
    9: begin
         CheckState('a click on the playlist', True, False);
         Press(Ord('G'), [ssCtrl]);
       end;
    10: begin
         CheckState('Ctrl+G', True, True);
         Check(FLib.TileMode, 'the tiles are shown');
         Check(FRail.Button(RAIL_TILES).Visible and FRail.Button(RAIL_ARTISTS).Visible, 'all icons are there');
         Check(FRail.OpenItem = RAIL_TILES, 'the icon of the tiles is marked');
         ClickOn(FRail.Button(RAIL_TILES), 5, 5);
         CheckState('the tiles closed', True, False);
         Check(FRail.Button(RAIL_TILES).Visible and FRail.Button(RAIL_ARTISTS).Visible, 'and still all icons');
         ClickOn(FRail.Button(RAIL_ARTISTS), 5, 5);
         AnimSet(FRailAnim, 0);                   // the slide is not waited for
         FitRailLibrary;
         CheckState('Artists from the tiles', True, True);
         Check(not FLib.TileMode and (FLib.FocusedGroup = lcArtists) and (FRail.OpenItem = RAIL_ARTISTS), 'the tree with Artists');
         ClickOn(FRail.Button(RAIL_TILES), 5, 5);
         Check(FLib.TileMode and (FRail.OpenItem = RAIL_TILES) and FLib.Visible, 'the tiles from the tree, still open');
         ClickOn(FRail.Button(RAIL_GENRES), 5, 5);
         Check(not FLib.TileMode and (FLib.FocusedGroup = lcGenres) and FLib.Visible, 'the tree again from the open tiles');
         Press(Ord('G'), [ssCtrl]);
         Press(Ord('G'), [ssCtrl]);
       end;
    11: begin
         CheckState('Ctrl+G again', True, True);
         Check(not FLib.TileMode and FRail.Button(RAIL_ARTISTS).Visible, 'the tree and the groups are back');
         W0 := FLib.Width;
         DragEdge(FRailEdge, S(90));
         Check(FLib.Width = W0 + S(90), Format('dragged 90 wider: %d to %d', [W0, FLib.Width]));
         Check(FRailEdge.Left = FLib.Left + FLib.Width, 'the edge went along');
         Check(FLibWanted = Round(FLib.Width / UIScale), 'the width is remembered');
         CheckState('after the drag', True, True);
         DragEdge(FRailEdge, -S(2000));
         Check(FLib.Width = S(MIN_LPANEL_WIDTH), Format('the least width: %d', [FLib.Width]));
         DragEdge(FRailEdge, S(4000));
         Check((FLib.Width <= S(MAX_LPANEL_WIDTH)) and (FLib.Width <= FPl.Width - S(100)),
           Format('the greatest width: %d of %d', [FLib.Width, FPl.Width]));
         SetBounds(Left, Top, Width - S(120), Height - S(60));
         CheckState('a smaller window', True, True);
         DragEdge(FRailEdge, W0 - FLib.Width);         Press(Ord('B'), [ssCtrl]);
       end;
    12: begin
         CheckState('Ctrl+B', False, False);
         Check(FLib.Tree.Focused, 'the tree has the focus');
         AppSettings.Data.WindowLayout := LAYOUT_COVER_COLUMN;
         SetBounds(Left, Top, S(COVER_COLUMN_MIN_WINDOW - 60), Height);
         ApplyLayout;
         ApplyCards;
         Check(not FBanner.Column, 'too narrow for the column beside the whole library');
         Press(Ord('B'), [ssCtrl]);
       end;
    13: begin
         CheckState('Ctrl+B, narrow', True, False);
         Check(FBanner.Column, 'the column has room beside the rail');
         ClickOn(FRail.Button(RAIL_FOLDERS), 5, 5);
       end;
    14: begin
         CheckState('Folders beside the column', True, True);
         ClickOn(FRail.Button(RAIL_FULL), 5, 5);
       end;
    15: begin
         { the Layout menus, with the library open over the playlist }
         CheckState('the rail''s first icon', False, False);
         MainMenuPopup(nil);
         Check(FLayoutMenu.Item(1).Checked and (Pos('narrow', FLayoutMenu.Item(1).Caption) > 0),
           'the column is chosen, and the menu says that the window is too narrow');
         SetBounds(Left, Top, S(COVER_COLUMN_MIN_WINDOW + 200), Height);
         Check(FBanner.Column, 'a wider window has the column');
         MainMenuPopup(nil);
         Check(FLayoutMenu.Item(1).Caption = 'Cover column', 'the menu says no more than the name');
         Press(Ord('B'), [ssCtrl]);
         ClickOn(FRail.Button(RAIL_ARTISTS), 5, 5);
         AnimSet(FRailAnim, 0);
         FitRailLibrary;
       end;
    16: begin
         CheckState('Artists beside the column', True, True);
         for W0 := 0 to FLayoutMenu.Count - 1 do
         begin
           MainMenuPopup(nil);
           FLayoutMenu.Item(W0).OnClick(FLayoutMenu.Item(W0));
           MainMenuPopup(nil);
           Check(FLayoutMenu.Item(W0).Checked and (FLayoutNow = LAYOUT_ORDER[W0]), 'chosen from the menu: ' + FLayoutMenu.Item(W0).Caption);
           CheckState(FLayoutMenu.Item(W0).Caption + ', the library open', True, True);
         end;
         MainMenuPopup(nil);
         FLayoutMenu.Item(0).OnClick(FLayoutMenu.Item(0));
         { the font, and back }
         for W0 := FFontMenu.Count - 1 downto 0 do
         begin
           FFontMenu.Item(W0).OnClick(FFontMenu.Item(W0));
           MainMenuPopup(nil);
           Check(FFontMenu.Item(W0).Checked and (UIFontKind = FFontMenu.Item(W0).Tag) and
             (AppSettings.Data.UIFont = UIFontKind), 'the font chosen from the menu: ' + FFontMenu.Item(W0).Caption);
         end;
         Check(UIFontKind = UIFONT_STANDARD, 'Standard again');
         { the ticks of the View menu are at their own entries }
         for W0 := 0 to FMainViewMenu.Count - 1 do
           if FMainViewMenu.Item(W0).Caption = 'Library as a rail' then
             Check(FMainViewMenu.Item(W0).Checked = AppSettings.Data.LibraryRail, 'the tick of the rail')
           else if FMainViewMenu.Item(W0).Caption = 'Compact rows' then
             Check(FMainViewMenu.Item(W0).Checked = AppSettings.Data.CompactRows, 'the tick of the compact rows')
           else if FMainViewMenu.Item(W0).Caption = 'Waveform in the seek bar' then
             Check(FMainViewMenu.Item(W0).Checked = AppSettings.Data.WaveformSeekBar, 'the tick of the waveform');
         Press(Ord('B'), [ssCtrl]);
       end;
  else
    FViewTestTimer.Enabled := False;
    CheckState('the rail''s first icon', False, False);
    Check(not FBanner.Column, 'Classic again');
    FViewTestLog.Add(Format('%d failures', [FViewTestFails]));
    try
      FViewTestLog.SaveToFile(FViewTestFile);
    except
    end;
    FreeAndNil(FViewTestLog);
    ExitCode := FViewTestFails;
    Close;
  end;
end;
{$ENDIF}
