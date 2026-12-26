unit TestLargeText;

{ ==============================================================================
  AulumicNS tests - TestLargeText
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The windows at the largest text size, in every font of the interface: no text
  of the program is cut off, and at the normal size every part keeps its place.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, fpcunit, testregistry, AuGfx, AuTheme, AuControls, AuForms, AuPrefs,
  uAppStrings;

type
  TTestLargeText = class(TTestCase)
  private
    FMode: TAuThemeMode;
    FAccent: Integer;
    FCards: Boolean;
    FWhere, FPicture: string;
    procedure Look(AForm: TAuForm; const AName: string);
    procedure LookAndFree(AForm: TAuForm; const AName: string);
    procedure Preferences;
    procedure Properties_(AWidth, AHeight: Integer);
    procedure Rest;
    procedure Spectrogram_;
    procedure EveryLook(ARun: TThreadMethod);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure PreferencesHasRoomForItsTexts;
    procedure PropertiesHasRoomForItsTexts;
    procedure TheOtherWindowsHaveRoomForTheirTexts;
    procedure EveryChoiceOfABoxFits;
    procedure ASearchFieldLeavesOutItsKeyWhenItIsNarrow;
    procedure ALabelGetsTheHeightOfItsText;
    procedure TheSmallestSpectrogramHasRoomForItsTexts;
    procedure TheNormalSizeChangesNothing;
  end;

  { every window that can be resized, as small as it can be made }
  TTestLeastSize = class(TTestCase)
  private
    FCards: Boolean;
    FSeen: Integer;
    procedure Check(AForm: TAuForm; const AName: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure NothingLiesOverSomethingElse;
  end;

implementation

uses
  uPlaylistStore, AuPlaylistManager, AuPlaylistEditor, AuFormatBoxes, AuSignalPath, AuFileCheckForm,
  AuReplayGainForm, AuPropertiesForm, AuTagLoader, AuHelp, AuSpectrogramForm, Types, Forms, ALMetadata, AuBooklet, AuCoverViewer,
  AuLogForm, AuLibraryCheck, AuArtistInfo, AuVirtualFolderForm, AuFolderPicker, AuDebugQueue;

procedure TTestLargeText.SetUp;
begin
  FMode := ThemeMode;
  FAccent := AccentIndex;
  FCards := CardsOn;
  SetTheme(tmDark, 0);
  CurDpi := 96;
  FontScale := 1;
  UIFontKind := UIFONT_STANDARD;
  FPicture := IncludeTrailingPathDelimiter(GetTempDir(False)) + Format('AulumicLargeText_%d.png', [GetProcessID]);
end;

procedure TTestLargeText.TearDown;
begin
  FreeAndNil(GfxCutTexts);
  CurDpi := 96;
  FontScale := 1;
  UIFontKind := UIFONT_STANDARD;
  CardsOn := FCards;
  SetTheme(FMode, FAccent);
  DeleteFile(FPicture);
end;

{ gives the aligned parts of a window that is not shown their places (the LCL
  waits with that until it is shown) }
type
  TOpenControl = class(TWinControl);     // (AdjustClientRect)

procedure PlaceParts(AParent: TWinControl);
var
  R: TRect;
  I: Integer;
  C: TControl;
begin
  R := Rect(0, 0, AParent.ClientWidth, AParent.ClientHeight);
  TOpenControl(AParent).AdjustClientRect(R);
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if not C.Visible then Continue;
    case C.Align of
      alTop: begin C.SetBounds(R.Left, R.Top, R.Right - R.Left, C.Height); Inc(R.Top, C.Height); end;
      alBottom: begin C.SetBounds(R.Left, R.Bottom - C.Height, R.Right - R.Left, C.Height); Dec(R.Bottom, C.Height); end;
      alLeft: begin C.SetBounds(R.Left, R.Top, C.Width, R.Bottom - R.Top); Inc(R.Left, C.Width); end;
      alRight: begin C.SetBounds(R.Right - C.Width, R.Top, C.Width, R.Bottom - R.Top); Dec(R.Right, C.Width); end;
    end;
  end;
  for I := 0 to AParent.ControlCount - 1 do
  begin
    C := AParent.Controls[I];
    if C.Visible and (C.Align = alClient) then

      C.SetBounds(R.Left + C.BorderSpacing.Left, R.Top, R.Right - R.Left - C.BorderSpacing.Left - C.BorderSpacing.Right,
        R.Bottom - R.Top - C.BorderSpacing.Bottom);
    if C is TWinControl then PlaceParts(TWinControl(C));
  end;
end;

{ draws the window and reads which texts were cut; a path is shortened on purpose }
procedure TTestLargeText.Look(AForm: TAuForm; const AName: string);
var
  I: Integer;
begin
  AForm.HandleNeeded;          // (not shown: the parts get their places)
  GfxCutTexts := TStringList.Create;
  try
    AForm.SaveImage(FPicture);
    for I := 0 to GfxCutTexts.Count - 1 do
      if Pos('\', GfxCutTexts[I]) = 0 then
        Fail(Format('%s, %s: %s', [AName, FWhere, GfxCutTexts[I]]));
  finally
    FreeAndNil(GfxCutTexts);
  end;
end;

procedure TTestLargeText.LookAndFree(AForm: TAuForm; const AName: string);
begin
  try
    Look(AForm, AName);
  finally
    AForm.Free;
  end;
end;

procedure TTestLargeText.EveryLook(ARun: TThreadMethod);
var
  Font, Dpi: Integer;
begin
  for Dpi in [96, 144] do
    for Font := 0 to UIFONT_COUNT - 1 do
    begin
      CurDpi := Dpi;
      UIFontKind := Font;
      FontScale := 1.2;
      FWhere := Format('font %d, %d dpi', [Font, Dpi]);
      ARun;
    end;
end;

procedure TTestLargeText.Preferences;
var
  Folders, Tabs: TStringList;
  F: TAuForm;
  P, T: Integer;
begin
  Folders := TStringList.Create;
  Tabs := TStringList.Create;
  F := nil;
  try
    F := CreatePrefsForm(nil, Folders, 0);
    for P := 0 to PREFS_SHORTCUTS do
    begin
      F.Free;
      F := nil;
      F := CreatePrefsForm(nil, Folders, P);
      Tabs.CommaText := PrefsTabsOfPage(F, P);
      if Tabs.Count = 0 then Look(F, Format('Preferences %d', [P]));
      for T := 0 to Tabs.Count - 1 do
      begin
        PrefsShowTab(F, Tabs[T]);
        Look(F, Format('Preferences %d, %s', [P, Tabs[T]]));
      end;
    end;
  finally
    F.Free;
    Tabs.Free;
    Folders.Free;
  end;
end;

procedure TTestLargeText.PreferencesHasRoomForItsTexts;
begin
  EveryLook(@Preferences);
end;

procedure TTestLargeText.Properties_(AWidth, AHeight: Integer);
var
  Data: TList;
  D: PTagEditNodeData;
  I: Integer;
  F: TAuForm;
begin
  Data := TList.Create;
  for I := 1 to 2 do
  begin
    New(D);
    D^ := Default(TTagEditNodeData);
    D^.FilePath := Format('C:\No Such Folder\%d.flac', [I]);
    D^.Current.Title := Format('Title %d', [I]);
    D^.Current.DateStr := Format('201%d', [I]);
    D^.Current.Track := I;
    D^.Current.Disc := I;
    D^.Original := D^.Current;
    Data.Add(D);
  end;
  F := CreatePropertiesForm(nil, Data, nil);
  Data.Free;                 // (nil when the form took the list over)
  try
    F.ClientWidth := Max(S(AWidth), F.Constraints.MinWidth);
    F.ClientHeight := S(AHeight);
    PropertiesSelectRows(F, [0, 1]);
    Look(F, Format('Properties %d x %d', [AWidth, AHeight]));
  finally
    F.Free;
  end;
end;

procedure TTestLargeText.PropertiesHasRoomForItsTexts;
var
  Font: Integer;
begin
  FontScale := 1.2;
  for Font := 0 to UIFONT_COUNT - 1 do
  begin
    UIFontKind := Font;
    FWhere := Format('font %d', [Font]);
    Properties_(1000, 640);
    Properties_(100, 520);       // the page scrolls
    Properties_(100, 640);       // as narrow as it can be made
    Properties_(100, 900);
  end;
end;

procedure TTestLargeText.Rest;
var
  A, B: TFormatBoxes;
  F: TAuForm;
  Cards: Boolean;
  Help: TStringList;
begin
  LookAndFree(CreatePlaylistManagerForm(nil, nil, ''), 'Playlist Manager');
  LookAndFree(CreatePlaylistEditorForm(nil, 'Evening', 0, '', '', '%genre% IS Jazz', True, True), 'Auto-playlist');
  LookAndFree(CreatePlaylistEditorForm(nil, 'Evening', 0, '', '', '', False, False), 'Playlist');
  LookAndFree(CreateFormatsForm(nil, 'Evening', '', '', '%album%', '%title%', True, True, A, B), 'Formats');
  F := CreateSignalPathDemo(nil);
  PlaceParts(F);
  LookAndFree(F, 'Signal Path');
  LookAndFree(CreateFileCheckDemo(nil, True), 'Check files');
  LookAndFree(CreateReplayGainDemo(nil, False), 'ReplayGain scanner');
  Help := TStringList.Create;
  try
    Help.LoadFromFile(ExpandFileName(ExtractFilePath(ParamStr(0)) + '..\..\..\help\AulumicNS_help.md'));
    for Cards := False to True do
    begin
      CardsOn := Cards;
      FontScale := 1;
      F := CreateHelpForm(nil, '');
      FontScale := 1.2;
      RelayoutAllForms;          // as when the size is chosen while it is open
      HelpFormReads(F, Help.Text);
      F.ClientHeight := 2200;    // the whole list
      PlaceParts(F);
      LookAndFree(F, 'Help');
    end;
  finally
    Help.Free;
  end;
end;

procedure TTestLargeText.TheOtherWindowsHaveRoomForTheirTexts;
begin
  EveryLook(@Rest);
end;

{ not only the choice that is shown; the boxes grow to the left }
procedure TTestLargeText.EveryChoiceOfABoxFits;

  function RightEdge(AForm: TAuForm): Integer;
  var
    I: Integer;
  begin
    Result := 0;
    for I := 0 to AForm.ComponentCount - 1 do
      if AForm.Components[I] is TAuCombo then
        Result := Max(Result, TAuCombo(AForm.Components[I]).Left + TAuCombo(AForm.Components[I]).Width);
  end;

var
  Edge: Integer;
  Folders: TStringList;
  F: TAuForm;
  C: TAuCombo;
  Font, P, I, K, Seen: Integer;
begin
  Folders := TStringList.Create;
  try
    F := CreatePrefsForm(nil, Folders, 0);
    Edge := RightEdge(F);
    F.Free;
    FontScale := 1.2;
    Seen := 0;
    for Font := 0 to UIFONT_COUNT - 1 do
    begin
      UIFontKind := Font;
      for P in [PREFS_OUTPUT, PREFS_DSD, PREFS_RESAMPLER, PREFS_VOLUME] do
      begin
        F := CreatePrefsForm(nil, Folders, P);
        try
          for I := 0 to F.ComponentCount - 1 do
            if F.Components[I] is TAuCombo then
            begin
              C := TAuCombo(F.Components[I]);
              if (C.Items.Count = 0) or (C.Width < S(200)) then Continue;
              for K := 0 to C.Items.Count - 1 do
              begin
                Inc(Seen);
                AssertTrue(Format('Font %d: %s', [Font, C.Items[K]]), TextWidth(C.Items[K], UIFont(13)) <= C.Width - S(40));
              end;
            end;
          AssertEquals('The right edge stays', Edge, RightEdge(F));
        finally
          F.Free;
        end;
      end;
    end;
    AssertTrue(Format('Choices were looked at (%d)', [Seen]), Seen > 200);
  finally
    Folders.Free;
  end;
end;

procedure TTestLargeText.ASearchFieldLeavesOutItsKeyWhenItIsNarrow;
var
  F: TAuForm;
  E: TAuEdit;
  W: Integer;

  function Cut: string;
  begin
    GfxCutTexts := TStringList.Create;
    try
      F.SaveImage(FPicture);
      Result := Trim(GfxCutTexts.Text);
    finally
      FreeAndNil(GfxCutTexts);
    end;
  end;

begin
  F := TAuForm.CreateAu(nil, 'Test', 500, 100);
  try
    E := TAuEdit.Create(F);
    E.Parent := F.Body;
    E.Placeholder := 'Search the library (Ctrl+F)';
    W := Ceil(TextWidth(E.Placeholder, UIFont(13)));
    E.SetBounds(0, 0, W + 100, 32);
    AssertEquals('Room for all', E.Placeholder, E.PlaceholderShown);
    E.Width := W;
    AssertEquals('The key is left out', 'Search the library', E.PlaceholderShown);
    AssertEquals('', Cut);
    E.Placeholder := 'A long text that has no key at its end';
    E.Width := 100;
    AssertEquals('Nothing to leave out', E.Placeholder, E.PlaceholderShown);
  finally
    F.Free;
  end;
end;

procedure TTestLargeText.ALabelGetsTheHeightOfItsText;
var
  F: TAuForm;
  L: TAuLabel;
  One, Two: Integer;
begin
  F := TAuForm.CreateAu(nil, 'Test', 500, 200);
  try
    L := F.AddLabel(F, 'One line', 0, 0, 300);
    One := F.FitHeight(L, 0);
    AssertEquals('At least what was asked for', 60, F.FitHeight(L, 60));
    AssertEquals(S(60), L.Height);
    L.Caption := HINT_PLM_LIST;
    Two := F.FitHeight(L, 0);
    AssertTrue('More lines are higher', Two > One + 10);
    AssertEquals(S(Two), L.Height);
    L.Width := 100;
    AssertTrue('Narrower is higher', F.FitHeight(L, 0) > Two);
  finally
    F.Free;
  end;
end;

procedure TTestLargeText.Spectrogram_;
var
  F: TAuForm;
begin
  F := CreateSpectrogramDemo(nil, False);
  try
    F.HandleNeeded;
    F.Width := F.Constraints.MinWidth;
    SpectrogramPointAt(F, -1, 0.5);      // the longer text: how to read a point
    Look(F, 'Spectrogram');
  finally
    F.Free;
  end;
end;

procedure TTestLargeText.TheSmallestSpectrogramHasRoomForItsTexts;
begin
  EveryLook(@Spectrogram_);
end;

procedure TTestLargeText.TheNormalSizeChangesNothing;
begin
  FontScale := 0.9;
  AssertEquals(1.0, TextGrowth, 0.0001);
  FontScale := 1;
  AssertEquals(1.0, TextGrowth, 0.0001);
  FontScale := 1.2;
  AssertEquals(1.2, TextGrowth, 0.0001);
end;

{ ---- TTestLeastSize ---- }

procedure TTestLeastSize.SetUp;
begin
  FCards := CardsOn;
  FSeen := 0;
  CurDpi := 96;
  FontScale := 1;
end;

procedure TTestLeastSize.TearDown;
begin
  CardsOn := FCards;
  CurDpi := 96;
  FontScale := 1;
end;

{ no control over another one beside it, none beyond the edge of what it is in }
procedure TTestLeastSize.Check(AForm: TAuForm; const AName: string);

  function Which(C: TControl): string;
  begin
    if C is TAuButton then Result := TAuButton(C).Caption
    else if C is TAuLabel then Result := TAuLabel(C).Caption
    else Result := C.Hint;
    Result := Format('%s "%s" (%d,%d %dx%d)', [C.ClassName, Result, C.Left, C.Top, C.Width, C.Height]);
  end;

  procedure LookIn(P: TWinControl);
  var
    I, K: Integer;
    C, D: TControl;
    R: TRect;
  begin
    for I := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[I];
      if not C.Visible or (C.Width <= 0) or (C.Height <= 0) then Continue;
      if (C.Left < -1) or (C.Left + C.Width > P.ClientWidth + 1) then
        Fail(Format('%s: %s is beyond the edge (%d)', [AName, Which(C), P.ClientWidth]));
      for K := I + 1 to P.ControlCount - 1 do
      begin
        D := P.Controls[K];
        if not D.Visible or (D.Width <= 0) or (D.Height <= 0) or (C.Align = alClient) or (D.Align = alClient) then Continue;
        if Types.IntersectRect(R, C.BoundsRect, D.BoundsRect) and (R.Right - R.Left > 2) and (R.Bottom - R.Top > 2) then
          Fail(Format('%s: %s and %s', [AName, Which(C), Which(D)]));
      end;
      if (C is TWinControl) and not (C is TAuScrollBox) then LookIn(TWinControl(C));
    end;
  end;

begin
  try
    AForm.Show;
    AForm.SetBounds(AForm.Left, AForm.Top, Max(200, AForm.Constraints.MinWidth), Max(200, AForm.Constraints.MinHeight));
    Application.ProcessMessages;
    AssertTrue(AName + ': it can be made this small', AForm.Width <= Max(200, AForm.Constraints.MinWidth));
    LookIn(AForm);
    Inc(FSeen);
  finally
    AForm.Free;
  end;
end;

procedure TTestLeastSize.NothingLiesOverSomethingElse;
var
  Way: Integer;
  Name: string;
  Paths: TStringList;
begin
  Paths := TStringList.Create;
  try
    Paths.Add('C:\No Such Folder\1.flac');
    for Way := 0 to 3 do
    begin
      CardsOn := Odd(Way);
      if Way > 1 then FontScale := 1.2 else FontScale := 1;
      Name := Format(' (way %d)', [Way]);
      Check(CreateHelpForm(nil, ''), 'Help' + Name);
      Check(CreateBookletWindow(nil), 'Booklet Viewer' + Name);
      Check(CreateLibraryCheckForm(nil, 'The whole library', nil), 'Tag consistency' + Name);
      Check(CreateLogWindow(nil), 'Log' + Name);
      Check(CreateCoverViewer(nil, Default(TAudioMetadata), ''), 'Cover Art Viewer' + Name);
      Check(CreateArtistInfoDemo(nil, 'The Example Quartet', 'A text.', '2 albums', False), 'Artist Info' + Name);
      Check(CreateArtistInfoDemo(nil, 'The Example Quartet', '', '2 albums', True), 'Artist Info, no text' + Name);
      Check(CreateVirtualFolderForm(nil, 'C:\No Such Folder', 'Favourites', Paths, False, nil), 'Virtual Folder' + Name);
      Check(CreateFolderPickerDemo('Choose a folder'), 'Folder dialog' + Name);
      Check(CreateDebugQueueDemo(nil, Paths, 'Evening', nil), 'Debug Play Queue' + Name);
      Check(CreateSpectrogramDemo(nil, False), 'Spectrogram' + Name);
      Check(CreateReplayGainDemo(nil, False), 'ReplayGain scanner' + Name);
      Check(CreateReplayGainDemo(nil, True), 'ReplayGain results' + Name);
    end;
    AssertEquals('Every window was looked at', 4 * 13, FSeen);
  finally
    Paths.Free;
  end;
end;

initialization
  RegisterTest(TTestLargeText);
  RegisterTest(TTestLeastSize);
end.
