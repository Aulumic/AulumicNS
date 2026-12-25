unit ACSettingsPane;

{ ==============================================================================
  Aulumic Converter - ACSettingsPane
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The column of settings beside the file list, in three tabs: Format (the
  target format with the options of that format only), Save to (where the new
  files go, with an example of one, and what happens to files that are there)
  and Options (the settings that are set once). The Start button below them
  is the Cancel button while a job runs.

  The pane knows no job: it hands out TJobSettings (JobSettings) and calls
  OnStart / OnCancel; the window says when a job runs (Running).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, Controls, IniFiles,
  ALAudioTypes, AuTheme, AuIcons, AuControls, ALDecApe, ACConvert, ACJobs, ACExample, ACFlacWriter;

type
  { TConvertSettingsPane }

  TConvertSettingsPane = class(TAuPanel)
  private
    FScroll: TAuScrollBox;
    FFoot: TAuPanel;
    FTabs: TAuTabs;
    FFormatLabel, FRateLabel, FBitsLabel, FLevelLabel, FApeLabel, FDsdLabel, FPlaceLabel, FFolderText, FSubLabel: TAuLabel;
    FFormat, FRate, FBits, FLevel, FApe, FDsd, FPlace, FSame: TAuCombo;
    FSameLabel: TAuLabel;
    FFolderNote, FExampleLabel: TAuLabel;
    FExample: TPlaceExample;
    FSubName: TAuEdit;
    FChoose, FStart: TAuButton;
    FClip, FTags, FStereo, FExtras: TAuSwitch;
    FDsdGainLabel, FExistsLabel, FQualityLabel, FThreadsLabel: TAuLabel;
    FDsdGain, FExists, FQuality, FThreads: TAuCombo;
    FFolder: string;
    FPad: Integer;                 // the room at both sides (unscaled)
    FRunning: Boolean;
    FSetting: Boolean;             // the program sets the controls: nobody chose anything
    FOnStart, FOnCancel, FOnChange: TNotifyEvent;
    function NewLabel(const ACaption: string): TAuLabel;
    function NewCombo(const AItems: array of string): TAuCombo;
    function NewSwitch(const ACaption: string): TAuSwitch;
    procedure FillBits;
    procedure Changed(Sender: TObject);
    procedure TabChanged(Sender: TObject);
    procedure FormatChanged(Sender: TObject);
    procedure PlaceChanged(Sender: TObject);
    procedure ChooseClick(Sender: TObject);
    procedure StartClick(Sender: TObject);
    procedure PaneResize(Sender: TObject);
    procedure SetRunning(V: Boolean);
    procedure SetFolder(const V: string);
    procedure ShowFolder;
    function FolderTextWidth(const AText: string): Single;
    function Target: TConvertTarget;
    function StoredFormat: Integer;
    procedure ShowFormat(AStored: Integer);
    function StoredRate: Integer;
    procedure ShowRate(AStored: Integer);
    function StoredPlace: Integer;
    procedure ShowPlace(AStored: Integer);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Layout;
    { the settings as they stand; False with AWhy when they cannot be used yet }
    function JobSettings(out ASettings: TJobSettings; out AWhy: string): Boolean;
    { the options of the conversion as the column shows them (also before a folder was chosen) }
    function Options: TConvertOptions;
    procedure LoadFrom(AIni: TCustomIniFile);
    procedure SaveTo(AIni: TCustomIniFile);
    { for pictures of the window: a format (its stored position), a tab
      (PANE_TAB_...), and '' or a folder for "In another folder" }
    procedure ShowAs(AFormat, ATab: Integer; const AFolder: string);
    { asks for the folder of "In another folder"; False when none was chosen }
    function ChooseFolder: Boolean;
    { The example shows where the new file of AItems[AIndex] goes and what it
      is called; a made-up song when there is no such file. ANameOf: the names
      of new files without reading one (ACJobs.PlanItems). }
    procedure ShowExample(const AItems: array of TJobItem; AIndex: Integer; ANameOf: TNewNameFunc);
    { the height a tab needs as the settings stand, with the Start button (unscaled) }
    function NeededHeight(ATab: Integer): Integer;
    { what the new files of these sources will be and where they go, as one
      sentence, with a second one when some of them will get a number in
      their name ('' for no sources) }
    function SummaryOf(const AItems: array of TJobItem): string;
    { the same for files that were added together }
    function Summary(const APaths: array of string): string;
    property Running: Boolean read FRunning write SetRunning;
    property Folder: string read FFolder write SetFolder;
    { the choice of "Save the new files" as the box shows it }
    property PlaceBox: TAuCombo read FPlace;
    property StartButton: TAuButton read FStart;
    { the box "Files that are FLAC already" and its label }
    property SameBox: TAuCombo read FSame;
    property SameLabel: TAuLabel read FSameLabel;
    property ExtrasSwitch: TAuSwitch read FExtras;
    property Example: TPlaceExample read FExample;
    property OnStart: TNotifyEvent read FOnStart write FOnStart;
    property OnCancel: TNotifyEvent read FOnCancel write FOnCancel;
    { a setting was changed by the person }
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
  end;

const
  PANE_TAB_FORMAT = 0;
  PANE_TAB_SAVE = 1;
  PANE_TAB_OPTIONS = 2;
  { the limits of the sample rate box, right after "Same as the original" -
    stored as RATE_LIMIT_STORED + position: a new limit goes at the end }
  PANE_LIMITS: array[0..2] of Integer = (48000, 96000, 192000);
  RATE_LIMIT_STORED = 101;
  { the rates behind them - stored as 1 + position: a new rate goes at the end }
  PANE_RATES: array[0..9] of Integer = (44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000, 705600, 768000);
  PANE_DSD: array[0..3] of Integer = (64, 128, 256, 512);
  { the choices of "Save the new files", as they are stored }
  PLACE_BESIDE = 0;
  PLACE_FOLDER = 1;
  PLACE_SUB = 2;

{ The theme a start uses: --theme and --accent of the command line (Aulumic
  hands over its own; the mode in TAuThemeMode's order) win over the stored
  ones; a value out of range is passed over, and nothing valid at all gives
  the standard look (dark, the first accent). }
procedure ChooseStartTheme(const AThemeOpt, AAccentOpt: string; AStoredMode, AStoredAccent: Integer;
  out AMode, AAccent: Integer);
{ The hue of the custom accent a start uses: --accent-hue (Aulumic hands over
  its own) wins over the stored one; -1 when neither is a hue (0 .. 359). }
function ChooseStartHue(const AHueOpt: string; AStoredHue: Integer): Integer;
{ The same for a choice of ACount (the colour profile, the font): the command
  line's, else the stored one, else the first. }
function ChooseStartKind(const AOpt: string; AStored, ACount: Integer): Integer;
{ A remembered window (ALeft .. AHeight in pixels of now) on the work areas
  that are there now: False when its screen is gone or too small for it
  (AuTheme.PlaceStillThere), or when the numbers cannot be right. One that is a
  little larger than its area is made as large as that and moved into it, and
  the title bar is never above the screen. }
function PlaceOnScreen(const AAreas: array of TRect; var ALeft, ATop, AWidth, AHeight: Integer): Boolean;
{ The settings file: read as a whole, changed in memory (AChange), and put in
  the place of the old one only when it is written completely. False when it
  could not be read or written; the old one is then as it was. }
type
  TIniChangeEvent = procedure(AIni: TCustomIniFile) of object;
function ChangeIniFile(const AFile: string; AChange: TIniChangeEvent): Boolean;

implementation

uses
  Types, AuAudioTypes, AuFolderPicker, uOSUtils, AuGfx, ACFileList;

const
  SEC = 'Convert';
  PAD = 16;
  GAP = 6;
  ROW_GAP = 12;
  LABEL_H = 20;
  BOX_H = 32;
  SWITCH_H = 28;
  { a switch with a description under it }
  CLIP_H = 80;
  EXTRAS_H = 62;
  FOOT_H = 68;
  TABS_H = 38;
  BTN_H = 40;

  { the rows of "Save the new files", as the PLACE_ values they stand for: the
    two next to the originals first }
  PLACE_ROWS: array[0..2] of Integer = (PLACE_BESIDE, PLACE_SUB, PLACE_FOLDER);
  { stored by position: a new format goes at the end }
  FORMATS: array[0..5] of TConvertTarget = (ctFlac, ctWav, ctAiff, ctDsf, ctApe, ctAlac);
  { the rows of the box Convert to, as positions of FORMATS: the lossless
    formats that compress first }
  FORMAT_ROWS: array[0..5] of Integer = (0, 4, 5, 1, 2, 3);
  FORMAT_TEXTS: array[0..5] of string = ('FLAC (lossless, smaller files)', 'APE (lossless, smallest files)',
    'ALAC (lossless, for Apple devices)',
    'WAV (uncompressed)', 'AIFF (uncompressed)', 'DSF (DSD)');
  APE_LEVELS: array[0..3] of Integer = (APE_LEVEL_FAST, APE_LEVEL_NORMAL, APE_LEVEL_HIGH, APE_LEVEL_EXTRA_HIGH);
  APE_STANDARD = 1;
  { Ultra high (32-bit precision): measured about 2 % slower than High, as the
    long filters run as FFTs - the best costs next to nothing in a converter }
  QUALITY_STANDARD = 0;
  DSD_GAINS: array[0..2] of Integer = (0, 3, 6);

function ChooseStartHue(const AHueOpt: string; AStoredHue: Integer): Integer;
begin
  Result := StrToIntDef(AHueOpt, -1);
  if (Result < 0) or (Result > 359) then Result := AStoredHue;
  if (Result < 0) or (Result > 359) then Result := -1;
end;

function ChooseStartKind(const AOpt: string; AStored, ACount: Integer): Integer;
begin
  Result := StrToIntDef(AOpt, -1);
  if (Result < 0) or (Result >= ACount) then Result := AStored;
  if (Result < 0) or (Result >= ACount) then Result := 0;
end;

function PlaceOnScreen(const AAreas: array of TRect; var ALeft, ATop, AWidth, AHeight: Integer): Boolean;
const
  FAR_OUT = 100000;
var
  I, Best: Integer;
  Seen, Most: Int64;
  A, X: TRect;
begin
  Result := False;
  if (AWidth <= 0) or (AHeight <= 0) or (AWidth > FAR_OUT) or (AHeight > FAR_OUT) or
     (ALeft < -FAR_OUT) or (ALeft > FAR_OUT) or (ATop < -FAR_OUT) or (ATop > FAR_OUT) then Exit;
  if not PlaceStillThere(AAreas, Bounds(ALeft, ATop, AWidth, AHeight)) then Exit;
  Result := True;
  { the screen that shows most of it }
  Best := -1;
  Most := 0;
  for I := 0 to High(AAreas) do
  begin
    X := Default(TRect);
    if not IntersectRect(X, AAreas[I], Bounds(ALeft, ATop, AWidth, AHeight)) then Continue;
    Seen := Int64(X.Right - X.Left) * (X.Bottom - X.Top);
    if Seen <= Most then Continue;
    Most := Seen;
    Best := I;
  end;
  if Best < 0 then Exit;
  A := AAreas[Best];
  if AWidth > A.Right - A.Left then
  begin
    AWidth := A.Right - A.Left;
    ALeft := A.Left;
  end;
  if AHeight > A.Bottom - A.Top then
  begin
    AHeight := A.Bottom - A.Top;
    ATop := A.Top;
  end;
  if ATop < A.Top then ATop := A.Top;
end;

function ChangeIniFile(const AFile: string; AChange: TIniChangeEvent): Boolean;
var
  Ini: TMemIniFile;
  L: TStringList;
  M: TMemoryStream;
  Tries: Integer;
begin
  Result := False;
  L := TStringList.Create;
  M := TMemoryStream.Create;
  { (without a name it writes no file of its own) }
  Ini := TMemIniFile.Create('');
  try
    { held for a moment by another program: tried again }
    for Tries := 1 to 5 do
      try
        if FileExists(AFile) then L.LoadFromFile(AFile);
        Break;
      except
        if Tries = 5 then Exit;
        Sleep(50);
      end;
    Ini.SetStrings(L);
    AChange(Ini);
    L.Clear;
    Ini.GetStrings(L);
    L.SaveToStream(M);
    M.Position := 0;
    Result := SaveStreamAtomic(M, AFile);
  finally
    Ini.Free;
    M.Free;
    L.Free;
  end;
end;

procedure ChooseStartTheme(const AThemeOpt, AAccentOpt: string; AStoredMode, AStoredAccent: Integer;
  out AMode, AAccent: Integer);
  function ModeOk(M: Integer): Boolean;
  begin
    Result := (M >= Ord(Low(TAuThemeMode))) and (M <= Ord(High(TAuThemeMode)));
  end;

  function AccentOk(A: Integer): Boolean;
  begin
    Result := (A >= 0) and (A < AccentKinds);
  end;

var
  M, A: Integer;
begin
  M := StrToIntDef(AThemeOpt, -1);
  if not ModeOk(M) then M := AStoredMode;
  if not ModeOk(M) then M := Ord(tmDark);
  A := StrToIntDef(AAccentOpt, -1);
  if not AccentOk(A) then A := AStoredAccent;
  if not AccentOk(A) then A := 0;
  AMode := M;
  AAccent := A;
end;

function RateText(ARate: Integer): string;
begin
  if ARate mod 1000 = 0 then Result := Format('%d kHz', [ARate div 1000])
  else Result := FormatFloat('0.0', ARate / 1000, DefaultFormatSettings) + ' kHz';
end;

{ TConvertSettingsPane }

constructor TConvertSettingsPane.Create(AOwner: TComponent);
var
  Behind: TAuRole;
  Items: array of string;
  I: Integer;
begin
  inherited Create(AOwner);
  { a pane of its own on the window's canvas, or part of the window }
  if CardsOn then
  begin
    Behind := crSurface;
    FPad := PAD - CARD_INSET;
    Card := True;
  end
  else
  begin
    Behind := crBg;
    FPad := PAD;
  end;
  BackRole := Behind;
  BorderSides := 0;
  TabStop := False;

  { the Start button stays at the foot, whatever the column shows }
  FFoot := TAuPanel.Create(Self);
  FFoot.Parent := Self;
  FFoot.Align := alBottom;
  FFoot.Height := S(FOOT_H);
  FFoot.BackRole := Behind;
  FFoot.BorderSides := 0;
  FFoot.TabStop := False;
  FStart := TAuButton.Create(Self);
  FStart.Parent := FFoot;
  FStart.Kind := bkPrimary;
  FStart.Caption := 'Start';
  FStart.Icon := icPlay;
  FStart.Hint := 'Convert the files of the list.';
  FStart.ShowHint := True;
  FStart.OnClick := @StartClick;

  FScroll := TAuScrollBox.Create(Self);
  FScroll.Parent := Self;
  FScroll.Align := alClient;
  FScroll.BackRole := Behind;

  FTabs := TAuTabs.Create(Self);
  FTabs.Parent := FScroll.Content;
  FTabs.AddTab('Format');
  FTabs.AddTab('Save to');
  FTabs.AddTab('Options');
  FTabs.TabIndex := PANE_TAB_FORMAT;
  FTabs.OnChange := @TabChanged;

  { ---- Format ---- }
  FFormatLabel := NewLabel('Convert to');
  FFormat := NewCombo(FORMAT_TEXTS);
  FFormat.OnChange := @FormatChanged;

  Items := nil;
  SetLength(Items, 1 + Length(PANE_LIMITS) + Length(PANE_RATES));
  Items[0] := 'Same as the original';
  for I := 0 to High(PANE_LIMITS) do Items[1 + I] := 'At most ' + RateText(PANE_LIMITS[I]);
  for I := 0 to High(PANE_RATES) do Items[1 + Length(PANE_LIMITS) + I] := RateText(PANE_RATES[I]);
  FRateLabel := NewLabel('Sample rate');
  FRate := NewCombo(Items);
  FRate.Hint := 'At most: only files with a higher sample rate are changed, the others keep their own.';
  FBitsLabel := NewLabel('Bit depth');
  FBits := NewCombo(['Same as the original']);
  FLevelLabel := NewLabel('FLAC compression');
  FLevel := NewCombo(['0 (fastest)', '1', '2', '3', '4', '5 (standard)', '6', '7', '8 (smallest)']);
  FLevel.ItemIndex := FLAC_LEVEL_DEFAULT;
  FLevel.Hint := 'Only the size and the time change; the sound is the same at every level.';
  FApeLabel := NewLabel('APE compression');
  FApe := NewCombo(['Fast', 'Normal (standard)', 'High', 'Extra high (smallest)']);
  FApe.ItemIndex := APE_STANDARD;
  FApe.Hint := 'Only the size and the time change; the sound is the same at every level.';
  FDsdLabel := NewLabel('DSD rate');
  FDsd := NewCombo(['Same as the original (others: DSD64)', 'DSD64', 'DSD128', 'DSD256', 'DSD512']);

  FSameLabel := NewLabel('');
  FSame := NewCombo(['Keep them as they are', 'Convert them again']);
  FSame.Hint := 'Only those that have the wanted sample rate and bit depth too. When the new files go into another folder, they are copied unchanged.';

  { ---- Save to ---- }
  FPlaceLabel := NewLabel('Save the new files');
  { the rows of PLACE_ROWS }
  FPlace := NewCombo(['Next to the originals', 'In a new folder next to the originals', 'In another folder']);
  FPlace.OnChange := @PlaceChanged;
  FFolderText := NewLabel('');
  FFolderText.TextRole := crTextDim;
  FChoose := TAuButton.Create(Self);
  FChoose.Parent := FScroll.Content;
  FChoose.Caption := 'Choose...';
  FChoose.Icon := icFolder;
  FChoose.Hint := 'Choose the folder for the new files.';
  FChoose.ShowHint := True;
  FChoose.OnClick := @ChooseClick;
  FFolderNote := NewLabel('Every album keeps its own folder in it.');
  FSubLabel := NewLabel('Name of the new folder');
  FSubName := TAuEdit.Create(Self);
  FSubName.Parent := FScroll.Content;
  FSubName.Text := DEFAULT_SUB_FOLDER;
  FSubName.Placeholder := DEFAULT_SUB_FOLDER;
  FSubName.Hint := 'It is made next to each original file, or used when it is there already.';
  FSubName.ShowHint := True;
  FSubName.OnChange := @Changed;
  FExampleLabel := NewLabel('Example');
  FExample := TPlaceExample.Create(Self);
  FExample.Parent := FScroll.Content;
  FExample.TabStop := False;
  FExample.ShowHint := True;
  FExistsLabel := NewLabel('If the new file is there already');
  FExists := NewCombo(['Skip this file', 'Replace it', 'Keep both: the new one gets (2)']);
  FExists.Hint := 'An original is never replaced: a new file that would take its name gets (2).';

  FExtras := NewSwitch('Copy covers and booklets too');
  FExtras.Description := 'The pictures and PDF files in the folder of an album.';
  FExtras.Hint := 'Only for an album with all its files in the list. What is in the new folder already stays as it is.';

  { ---- Options ---- }
  FClip := NewSwitch('Prevent clipping');
  { said under the switch: the second pass is seen in the list and takes time }
  FClip.Description := 'A file or album that clips is converted a second time, a little quieter. That takes extra time.';
  FClip.Hint := 'A file or album that would go above full scale is made a second time, lowered by what it needs.';
  FTags := NewSwitch('Copy the tags (title, artist, cover)');
  FStereo := NewSwitch('Mix surround to stereo');
  FStereo.Hint := 'Off: files with more than two channels keep them where nothing is resampled.';
  FDsdGainLabel := NewLabel('Volume of DSD files');
  FDsdGain := NewCombo(['0 dB', '+3 dB', '+6 dB (usual)']);
  FDsdGain.Hint := 'When a DSD file becomes FLAC, WAV or another PCM format. +6 dB is as loud as most players play it.';
  FQualityLabel := NewLabel('Resampler quality');
  FQuality := NewCombo(['Ultra high (32-bit precision)', 'Very high (28-bit precision)', 'High (24-bit precision)',
    'Medium (20-bit precision)', 'Standard (16-bit precision)']);
  FThreadsLabel := NewLabel('Processor cores');
  SetLength(Items, MAX_JOB_THREADS + 1);
  Items[0] := Format('Automatic (%d)', [DefaultJobThreads]);
  for I := 1 to MAX_JOB_THREADS do Items[I] := IntToStr(I);
  FThreads := NewCombo(Items);
  FThreads.Hint := 'Each core converts one file. More is faster but uses more CPU.';

  { the standard settings }
  FClip.Checked := True;
  FTags.Checked := True;
  FExtras.Checked := True;
  FDsdGain.ItemIndex := 2;
  FQuality.ItemIndex := QUALITY_STANDARD;
  FillBits;
  ShowExample([], -1, nil);

  OnResize := @PaneResize;
end;

function TConvertSettingsPane.NewLabel(const ACaption: string): TAuLabel;
begin
  Result := TAuLabel.Create(Self);
  Result.Parent := FScroll.Content;
  Result.Caption := ACaption;
  Result.FontSize := 12;
  Result.TextRole := crTextDim;
end;

function TConvertSettingsPane.NewCombo(const AItems: array of string): TAuCombo;
var
  I: Integer;
begin
  Result := TAuCombo.Create(Self);
  Result.Parent := FScroll.Content;
  for I := 0 to High(AItems) do Result.Items.Add(AItems[I]);
  Result.ItemIndex := 0;
  Result.ShowHint := True;
  Result.OnChange := @Changed;
end;

function TConvertSettingsPane.NewSwitch(const ACaption: string): TAuSwitch;
begin
  Result := TAuSwitch.Create(Self);
  Result.Parent := FScroll.Content;
  Result.Caption := ACaption;
  Result.ShowHint := True;
  Result.OnChange := @Changed;
end;

function TConvertSettingsPane.Target: TConvertTarget;
begin
  Result := FORMATS[StoredFormat];
end;

{ The chosen format as its position in FORMATS - what the settings file holds }
function TConvertSettingsPane.StoredFormat: Integer;
begin
  Result := FORMAT_ROWS[EnsureRange(FFormat.ItemIndex, 0, High(FORMAT_ROWS))];
end;

procedure TConvertSettingsPane.ShowFormat(AStored: Integer);
var
  R: Integer;
begin
  for R := 0 to High(FORMAT_ROWS) do
    if FORMAT_ROWS[R] = AStored then
    begin
      FFormat.ItemIndex := R;
      Exit;
    end;
  FFormat.ItemIndex := 0;
end;

{ The chosen rate as the settings file holds it: 0 the original's, 1 .. the
  rates, from RATE_LIMIT_STORED on the limits }
function TConvertSettingsPane.StoredRate: Integer;
begin
  Result := Math.Max(0, FRate.ItemIndex);
  if Result = 0 then Exit;
  if Result <= Length(PANE_LIMITS) then Result := RATE_LIMIT_STORED + Result - 1
  else Result := Result - Length(PANE_LIMITS);
end;

procedure TConvertSettingsPane.ShowRate(AStored: Integer);
begin
  if (AStored >= 1) and (AStored <= Length(PANE_RATES)) then FRate.ItemIndex := AStored + Length(PANE_LIMITS)
  else if (AStored >= RATE_LIMIT_STORED) and (AStored < RATE_LIMIT_STORED + Length(PANE_LIMITS)) then
    FRate.ItemIndex := AStored - RATE_LIMIT_STORED + 1
  else FRate.ItemIndex := 0;
end;

{ The chosen place as the settings file holds it (PLACE_...) }
function TConvertSettingsPane.StoredPlace: Integer;
begin
  Result := PLACE_ROWS[EnsureRange(FPlace.ItemIndex, 0, High(PLACE_ROWS))];
end;

procedure TConvertSettingsPane.ShowPlace(AStored: Integer);
var
  R: Integer;
begin
  for R := 0 to High(PLACE_ROWS) do
    if PLACE_ROWS[R] = AStored then
    begin
      FPlace.ItemIndex := R;
      Exit;
    end;
  FPlace.ItemIndex := 0;
end;

procedure TConvertSettingsPane.ShowExample(const AItems: array of TJobItem; AIndex: Integer; ANameOf: TNewNameFunc);
var
  Settings: TJobSettings;
  Why: string;
  Rows: TExampleRows;
begin
  JobSettings(Settings, Why);
  if (AIndex >= 0) and (AIndex <= High(AItems)) then Rows := ExampleRows(AItems, AIndex, Settings, ANameOf)
  else Rows := ExampleRowsOfNothing(Settings);
  if FExample.SetRows(Rows) then Layout;
end;

{ FLAC, APE and ALAC hold 16 or 24 bits; WAV and AIFF also 32 }
procedure TConvertSettingsPane.FillBits;
const
  HINT_SAME = 'MP3, AAC, Ogg Vorbis and Opus files have no bit depth: they become 16 bit. DSD files become 24 bit.';
var
  Was: Integer;
begin
  Was := FBits.ItemIndex;
  FBits.Items.Clear;
  if Target in [ctFlac, ctApe, ctAlac] then
  begin
    FBits.Items.Add('Same as the original');
    FBits.Items.Add('16 bit');
    FBits.Items.Add('24 bit');
    if Target = ctFlac then FBits.Hint := HINT_SAME + ' FLAC holds 16 or 24 bit: a 32-bit file becomes 24 bit.'
    else FBits.Hint := HINT_SAME + ' ' + TargetName(Target) + ' holds 16 or 24 bit here: a 32-bit file becomes 24 bit.';
  end
  else
  begin
    FBits.Hint := HINT_SAME;
    FBits.Items.Add('Same as the original');
    FBits.Items.Add('16 bit');
    FBits.Items.Add('24 bit');
    FBits.Items.Add('32 bit');
  end;
  if (Was < 0) or (Was >= FBits.Items.Count) then Was := 0;
  FBits.ItemIndex := -1;
  FBits.ItemIndex := Was;
end;

procedure TConvertSettingsPane.Changed(Sender: TObject);
begin
  if FSetting then Exit;
  if Assigned(FOnChange) then FOnChange(Self);
end;

procedure TConvertSettingsPane.TabChanged(Sender: TObject);
begin
  if FSetting then Exit;
  Layout;
  FScroll.ScrollTo(0);
end;

procedure TConvertSettingsPane.FormatChanged(Sender: TObject);
begin
  if FSetting then Exit;
  FillBits;
  Layout;
  Changed(Sender);
end;

procedure TConvertSettingsPane.PlaceChanged(Sender: TObject);
begin
  { a box that the program sets tells of it like one a person changed: only
    a person is asked for the folder }
  if FSetting then Exit;
  if (StoredPlace = PLACE_FOLDER) and (FFolder = '') then
    if not ChooseFolder then ShowPlace(PLACE_BESIDE);
  Layout;
  Changed(Sender);
end;

procedure TConvertSettingsPane.ChooseClick(Sender: TObject);
begin
  if ChooseFolder then Changed(Sender);
end;

function TConvertSettingsPane.ChooseFolder: Boolean;
var
  Dir: string;
begin
  Dir := FFolder;
  Result := AuPickFolder('Folder for the new files', Dir);
  if Result then Folder := IncludeTrailingPathDelimiter(Dir);
end;

procedure TConvertSettingsPane.SetFolder(const V: string);
begin
  FFolder := V;
  FFolderText.Hint := ExcludeTrailingPathDelimiter(FFolder);
  FFolderText.ShowHint := FFolder <> '';
  ShowFolder;
end;

{ the end of the folder's path: that is what tells folders apart }
procedure TConvertSettingsPane.ShowFolder;
begin
  if FFolder = '' then FFolderText.Caption := 'No folder chosen'
  else FFolderText.Caption := PathTail(ExcludeTrailingPathDelimiter(FFolder), FFolderText.Width - 2, @FolderTextWidth);
end;

function TConvertSettingsPane.FolderTextWidth(const AText: string): Single;
begin
  Result := TextWidth(AText, FFolderText.Font);
end;

procedure TConvertSettingsPane.StartClick(Sender: TObject);
begin
  if FRunning then
  begin
    if Assigned(FOnCancel) then FOnCancel(Self);
  end
  else if Assigned(FOnStart) then FOnStart(Self);
end;

procedure TConvertSettingsPane.SetRunning(V: Boolean);
var
  I: Integer;
begin
  FRunning := V;
  if V then
  begin
    FStart.Caption := 'Cancel';
    FStart.Icon := icClose;
    FStart.Kind := bkNormal;
    FStart.Hint := 'Stop. Files that are done stay; the one being written is taken away.';
  end
  else
  begin
    FStart.Caption := 'Start';
    FStart.Icon := icPlay;
    FStart.Kind := bkPrimary;
    FStart.Hint := 'Convert the files of the list.';
  end;
  FStart.Invalidate;
  { the settings stay as the job was started with; the tabs can still be looked at }
  for I := 0 to FScroll.Content.ControlCount - 1 do
    if FScroll.Content.Controls[I] <> FTabs then
      FScroll.Content.Controls[I].Enabled := not V;
end;

procedure TConvertSettingsPane.PaneResize(Sender: TObject);
begin
  Layout;
end;

function TConvertSettingsPane.NeededHeight(ATab: Integer): Integer;
var
  Was: Integer;
begin
  Was := FTabs.TabIndex;
  FSetting := True;
  try
    FTabs.TabIndex := ATab;
    Layout;
    Result := Round(FScroll.ContentHeight / UIScale) + FOOT_H;
    FTabs.TabIndex := Was;
    Layout;
  finally
    FSetting := False;
  end;
end;

procedure TConvertSettingsPane.Layout;
var
  Y, W, X: Integer;

  procedure Put(C: TControl; H: Integer; AAfter: Integer);
  begin
    if not C.Visible then Exit;
    C.SetBounds(X, Y, W, S(H));
    Inc(Y, S(H) + S(AAfter));
  end;

  procedure Pair(L: TAuLabel; C: TControl; AOn: Boolean);
  begin
    L.Visible := AOn;
    C.Visible := AOn;
    Put(L, LABEL_H, 2);
    Put(C, BOX_H, ROW_GAP);
  end;

  procedure Single(C: TControl; AOn: Boolean; AAfter: Integer; AHeight: Integer = SWITCH_H);
  begin
    C.Visible := AOn;
    Put(C, AHeight, AAfter);
  end;

var
  Fmt, Sav, Opt, Pcm, InFolder, InSub: Boolean;
  BW: Integer;
begin
  if FScroll = nil then Exit;
  X := S(FPad);
  { the scroll bar lies in the room at the right: the boxes and the Start
    button have one width, whether it is there or not }
  W := Math.Max(S(120), FScroll.Width - 2 * S(FPad));
  Y := S(4);
  Fmt := FTabs.TabIndex = PANE_TAB_FORMAT;
  Sav := FTabs.TabIndex = PANE_TAB_SAVE;
  Opt := FTabs.TabIndex = PANE_TAB_OPTIONS;
  Pcm := Target <> ctDsf;
  InFolder := Sav and (StoredPlace = PLACE_FOLDER);
  InSub := Sav and (StoredPlace = PLACE_SUB);

  FTabs.SetBounds(X, Y, W, S(TABS_H));
  Inc(Y, S(TABS_H) + S(ROW_GAP));

  Pair(FFormatLabel, FFormat, Fmt);
  Pair(FRateLabel, FRate, Fmt and Pcm);
  Pair(FBitsLabel, FBits, Fmt and Pcm);
  Pair(FLevelLabel, FLevel, Fmt and (Target = ctFlac));
  Pair(FApeLabel, FApe, Fmt and (Target = ctApe));
  Pair(FDsdLabel, FDsd, Fmt and not Pcm);
  FSameLabel.Caption := Format('Files that are %s already', [TargetName(Target)]);
  Pair(FSameLabel, FSame, Fmt);

  FPlaceLabel.Visible := Sav;
  FPlace.Visible := Sav;
  Put(FPlaceLabel, LABEL_H, 2);
  if InFolder or InSub then Put(FPlace, BOX_H, GAP) else Put(FPlace, BOX_H, ROW_GAP);
  FFolderText.Visible := InFolder;
  FFolderNote.Visible := InFolder;
  FChoose.Visible := InFolder;
  if InFolder then
  begin
    BW := Math.Max(S(100), FChoose.PreferredWidth);
    FFolderText.SetBounds(X, Y + S(6), W - BW - S(GAP), S(LABEL_H));
    FChoose.SetBounds(X + W - BW, Y, BW, S(BOX_H));
    ShowFolder;
    Inc(Y, S(BOX_H) + S(2));
  end;
  Put(FFolderNote, LABEL_H, ROW_GAP);
  FSubLabel.Visible := InSub;
  FSubName.Visible := InSub;
  Put(FSubLabel, LABEL_H, 2);
  Put(FSubName, BOX_H, ROW_GAP);
  FExampleLabel.Visible := Sav;
  FExample.Visible := Sav;
  Put(FExampleLabel, LABEL_H, 2);
  Put(FExample, FExample.WantedHeight, ROW_GAP);
  Pair(FExistsLabel, FExists, Sav);
  Single(FExtras, InFolder or InSub, ROW_GAP, EXTRAS_H);

  Single(FClip, Opt, GAP + 2, CLIP_H);
  Single(FTags, Opt, GAP + 2);
  Single(FStereo, Opt, ROW_GAP);
  Pair(FDsdGainLabel, FDsdGain, Opt);
  Pair(FQualityLabel, FQuality, Opt);
  Pair(FThreadsLabel, FThreads, Opt);

  FScroll.ContentHeight := Y;
  FScroll.Relayout;

  FStart.SetBounds(X, (FFoot.Height - S(BTN_H)) div 2, W, S(BTN_H));
end;

procedure TConvertSettingsPane.ShowAs(AFormat, ATab: Integer; const AFolder: string);
begin
  FSetting := True;
  try
    ShowFormat(EnsureRange(AFormat, 0, High(FORMATS)));
    FillBits;
    FTabs.TabIndex := EnsureRange(ATab, PANE_TAB_FORMAT, PANE_TAB_OPTIONS);
    if AFolder <> '' then
    begin
      Folder := IncludeTrailingPathDelimiter(AFolder);
      ShowPlace(PLACE_FOLDER);
    end;
  finally
    FSetting := False;
  end;
  Layout;
end;

function TConvertSettingsPane.JobSettings(out ASettings: TJobSettings; out AWhy: string): Boolean;
var
  O: TConvertOptions;
begin
  AWhy := '';
  ASettings := DefaultJobSettings;
  O := ASettings.Options;
  O.Target := Target;
  O.SampleRate := 0;
  O.RateAtMost := StoredRate >= RATE_LIMIT_STORED;
  if O.RateAtMost then O.SampleRate := PANE_LIMITS[StoredRate - RATE_LIMIT_STORED]
  else if StoredRate > 0 then O.SampleRate := PANE_RATES[StoredRate - 1];
  O.Bits := 0;
  case FBits.ItemIndex of
    1: O.Bits := 16;
    2: O.Bits := 24;
    3: O.Bits := 32;
  end;
  O.FlacLevel := EnsureRange(FLevel.ItemIndex, 0, 8);
  O.ApeLevel := APE_LEVELS[EnsureRange(FApe.ItemIndex, 0, High(APE_LEVELS))];
  O.DsdRate := 0;
  if FDsd.ItemIndex > 0 then O.DsdRate := PANE_DSD[FDsd.ItemIndex - 1];
  O.PreventClipping := FClip.Checked;
  O.CopyTags := FTags.Checked;
  O.Stereo := FStereo.Checked;
  O.DsdGainDB := DSD_GAINS[EnsureRange(FDsdGain.ItemIndex, 0, High(DSD_GAINS))];
  O.IfExists := TIfExists(EnsureRange(FExists.ItemIndex, 0, Ord(High(TIfExists))));
  O.Resampler.Quality := EnsureRange(FQuality.ItemIndex, 0, 4);
  ASettings.Options := O;
  ASettings.Threads := FThreads.ItemIndex;
  ASettings.KeepSame := FSame.ItemIndex = 0;
  ASettings.CopyExtras := FExtras.Checked and (StoredPlace <> PLACE_BESIDE);
  case StoredPlace of
    PLACE_FOLDER:
      begin
        ASettings.Place := opFolder;
        ASettings.Folder := FFolder;
        if FFolder = '' then AWhy := 'Choose the folder for the new files first.';
      end;
    PLACE_SUB:
      begin
        ASettings.Place := opSubFolder;
        ASettings.SubFolder := CleanFolderName(FSubName.Text);
      end;
  else
    ASettings.Place := opBeside;
  end;
  Result := AWhy = '';
end;

function TConvertSettingsPane.Options: TConvertOptions;
var
  Settings: TJobSettings;
  Why: string;
begin
  JobSettings(Settings, Why);
  Result := Settings.Options;
end;

function TConvertSettingsPane.Summary(const APaths: array of string): string;
var
  Items: TJobItems;
  Root: string;
  I: Integer;
begin
  Items := nil;
  SetLength(Items, Length(APaths));
  Root := RootOf(APaths);
  for I := 0 to High(APaths) do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := APaths[I];
    Items[I].Root := Root;
  end;
  Result := SummaryOf(Items);
end;

function TConvertSettingsPane.SummaryOf(const AItems: array of TJobItem): string;
var
  Settings: TJobSettings;
  Fmt, AFmt, Twin, ATwin, What, Where_, Sub, Why: string;
  ACount, Same, Stay, Copied, I: Integer;

  { those that are not converted }
  function Others: string;
  begin
    Result := '';
    if Stay = 1 then Result := Result + Format(' 1 file is %s file already and stays as it is.', [AFmt])
    else if Stay > 1 then Result := Result + Format(' %d are %s files already and stay as they are.', [Stay, Fmt]);
    if Copied = 1 then Result := Result + Format(' 1 file is %s file already and is copied unchanged.', [AFmt])
    else if Copied > 1 then Result := Result + Format(' %d are %s files already and are copied unchanged.', [Copied, Fmt]);
  end;

begin
  Result := '';
  if Length(AItems) = 0 then Exit;
  JobSettings(Settings, Why);
  Stay := 0;
  Copied := 0;
  if Settings.KeepSame then
    for I := 0 to High(AItems) do
      if AItems[I].Same then
      begin
        if LandsBeside(AItems[I], Settings) then Inc(Stay) else Inc(Copied);
      end;
  ACount := Length(AItems) - Stay - Copied;
  Fmt := TargetName(Target);
  if Target in [ctAiff, ctApe, ctAlac] then AFmt := 'an ' + Fmt else AFmt := 'a ' + Fmt;
  if ACount = 0 then
  begin
    if Copied = 0 then
    begin
      if Stay = 1 then Result := Format('Nothing to convert: the file is %s file already.', [AFmt])
      else Result := Format('Nothing to convert: all %d files are %s files already.', [Stay, Fmt]);
      Exit;
    end;
  end
  else if ACount = 1 then
    Result := '1 file becomes ' + AFmt + ' file'
  else
    Result := Format('%d files become %s files', [ACount, Fmt]);
  if Target = ctDsf then
  begin
    if FDsd.ItemIndex <= 0 then What := 'same rate for DSD files, DSD64 for PCM files'
    else What := Format('DSD%d', [PANE_DSD[FDsd.ItemIndex - 1]]);
  end
  else if (FRate.ItemIndex <= 0) and (FBits.ItemIndex <= 0) then
    What := 'same sample rate and bit depth'
  else
  begin
    if FRate.ItemIndex <= 0 then What := 'same sample rate'
    else if StoredRate >= RATE_LIMIT_STORED then What := 'at most ' + RateText(PANE_LIMITS[StoredRate - RATE_LIMIT_STORED])
    else What := RateText(PANE_RATES[StoredRate - 1]);
    if FBits.ItemIndex <= 0 then What := What + ', same bit depth'
    else What := What + ', ' + FBits.Items[FBits.ItemIndex];
  end;
  case StoredPlace of
    PLACE_FOLDER:
      if FFolder = '' then Where_ := 'in a folder still to be chosen'
      else Where_ := 'in ' + ExcludeTrailingPathDelimiter(FFolder);
    PLACE_SUB:
      begin
        Sub := CleanFolderName(FSubName.Text);
        if ACount = 1 then Where_ := Format('in a new folder "%s" next to the original', [Sub])
        else Where_ := Format('in a new folder "%s" next to the originals', [Sub]);
      end;
  else
    if ACount = 1 then Where_ := 'next to the original'
    else Where_ := 'next to the originals';
  end;
  if ACount = 0 then
  begin
    if Copied = 1 then Result := Format('The file is %s file already: it is copied unchanged, %s.', [AFmt, Where_])
    else Result := Format('All %d files are %s files already: they are copied unchanged, %s.', [Copied, Fmt, Where_]);
    if Stay > 0 then
      Result := Format('%d files are %s files already: %d stay as they are, %d are copied unchanged, %s.',
        [Stay + Copied, Fmt, Stay, Copied, Where_]);
    Exit;
  end;
  Result := Result + ', ' + What + ', ' + Where_ + '.';
  { a new file never takes the name of an original: one of the same format
    that would land in the original's folder gets " (2)" }
  Same := 0;
  for I := 0 to High(AItems) do
    if (not IsCuePath(AItems[I].Source)) and SameText(ExtractFileExt(AItems[I].Source), TargetExtension(Target)) and
       LandsBeside(AItems[I], Settings) and not (AItems[I].Same and Settings.KeepSame) then Inc(Same);
  Twin := Fmt;
  ATwin := AFmt;
  if Target = ctAlac then
  begin
    { an .m4a file may be AAC as well: it is the name that is taken }
    Twin := 'M4A';
    ATwin := 'an M4A';
  end;
  if Same = 1 then
  begin
    if ACount = 1 then Result := Result + Format(' It is %s file already, so the new one gets "(2)" in its name.', [ATwin])
    else Result := Result + Format(' One of them is %s file already: its new file gets "(2)" in its name.', [ATwin]);
  end
  else if Same > 1 then
    Result := Result + Format(' %d of them are %s files already: their new files get "(2)" in their names.', [Same, Twin]);
  Result := Result + Others;
end;

procedure TConvertSettingsPane.LoadFrom(AIni: TCustomIniFile);

  procedure Pick(C: TAuCombo; const AKey: string; ADefault: Integer);
  var
    V: Integer;
  begin
    V := AIni.ReadInteger(SEC, AKey, ADefault);
    if (V < 0) or (V >= C.Items.Count) then V := ADefault;
    C.ItemIndex := V;
  end;

var
  F: Integer;
begin
  FSetting := True;
  try
  F := AIni.ReadInteger(SEC, 'Format', 0);
  if (F < 0) or (F > High(FORMATS)) then F := 0;
  ShowFormat(F);
  FillBits;
  ShowRate(AIni.ReadInteger(SEC, 'Rate', 0));
  Pick(FBits, 'Bits', 0);
  Pick(FLevel, 'FlacLevel', FLAC_LEVEL_DEFAULT);
  Pick(FApe, 'ApeLevel', APE_STANDARD);
  Pick(FDsd, 'DsdRate', 0);
  Pick(FSame, 'SameFormat', 0);
  Folder := AIni.ReadString(SEC, 'Folder', '');
  ShowPlace(AIni.ReadInteger(SEC, 'Place', PLACE_BESIDE));
  if (StoredPlace = PLACE_FOLDER) and (FFolder = '') then ShowPlace(PLACE_BESIDE);
  FSubName.Text := CleanFolderName(AIni.ReadString(SEC, 'SubFolder', DEFAULT_SUB_FOLDER));
  FClip.Checked := AIni.ReadBool(SEC, 'PreventClipping', True);
  FTags.Checked := AIni.ReadBool(SEC, 'CopyTags', True);
  FExtras.Checked := AIni.ReadBool(SEC, 'CopyExtras', True);
  FStereo.Checked := AIni.ReadBool(SEC, 'Stereo', False);
  Pick(FDsdGain, 'DsdGain', 2);
  Pick(FExists, 'IfExists', 0);
  Pick(FQuality, 'Quality', QUALITY_STANDARD);
  Pick(FThreads, 'Threads', 0);
  finally
    FSetting := False;
  end;
  ShowExample([], -1, nil);
  Layout;
end;

procedure TConvertSettingsPane.SaveTo(AIni: TCustomIniFile);
begin
  AIni.WriteInteger(SEC, 'Format', StoredFormat);
  AIni.WriteInteger(SEC, 'Rate', StoredRate);
  AIni.WriteInteger(SEC, 'Bits', FBits.ItemIndex);
  AIni.WriteInteger(SEC, 'FlacLevel', FLevel.ItemIndex);
  AIni.WriteInteger(SEC, 'ApeLevel', FApe.ItemIndex);
  AIni.WriteInteger(SEC, 'DsdRate', FDsd.ItemIndex);
  AIni.WriteInteger(SEC, 'SameFormat', FSame.ItemIndex);
  AIni.WriteInteger(SEC, 'Place', StoredPlace);
  AIni.WriteString(SEC, 'Folder', FFolder);
  AIni.WriteString(SEC, 'SubFolder', CleanFolderName(FSubName.Text));
  AIni.WriteBool(SEC, 'PreventClipping', FClip.Checked);
  AIni.WriteBool(SEC, 'CopyTags', FTags.Checked);
  AIni.WriteBool(SEC, 'CopyExtras', FExtras.Checked);
  AIni.WriteBool(SEC, 'Stereo', FStereo.Checked);
  AIni.WriteInteger(SEC, 'DsdGain', FDsdGain.ItemIndex);
  AIni.WriteInteger(SEC, 'IfExists', FExists.ItemIndex);
  AIni.WriteInteger(SEC, 'Quality', FQuality.ItemIndex);
  AIni.WriteInteger(SEC, 'Threads', FThreads.ItemIndex);
end;

end.
