unit TestSettings;

{$mode ObjFPC}{$H+}

{ ==============================================================================
  AulumicNS tests - TestSettings
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The Last.fm key file (uSettingsManager.ReadLastFmKeyFile): the key is the
  first line that is not empty and not a comment; a byte order mark, spaces
  and line ends around it are ignored; anything that is not 16 to 64 letters
  and digits, a missing file and an oversized file give no key.
  Only files in a temporary folder are used.

  A remembered window position (uSettingsManager.FitWindowToWorkAreas) with
  made-up monitor layouts: a window inside a work area is left alone; one
  that hangs over an edge, lies in a corner no monitor shows, or was on a
  monitor that is gone comes wholly onto the monitor it covers most or the
  nearest one; a window larger than the work area is made as small as it.

  The settings as a first start has them (DefaultData), and what "Reset this
  page" of Preferences puts back: the settings of that page and no others,
  never the output device, the volume lock or the Last.fm key.

  The settings file in a temporary folder: a save that fails, a file cut
  off, held by another program or written by another version, the save of
  a change once it has come to rest; and the question of Scan now in
  Preferences before a folder leaves the library.
  =============================================================================}

interface

uses
  Classes, SysUtils, IniFiles, Forms, fpcunit, testregistry, uSettingsManager, uTonePresets, uEqStore, uLibraryManager, AuForms,
  AuPrefs, AuGfx, AuTheme, uPlaybackManager, uAppConsts, uAppStrings, uPlaylistFormat, uAudioUtils, TestHelpers;

type
  TTestLastFmKeyFile = class(TTestCase)
  private
    FDir: string;
    function KeyOf(const AContent: string): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure APlainKeyIsRead;
    procedure SpacesLineEndsAndTheByteOrderMarkAreIgnored;
    procedure CommentsAndEmptyLinesAreSkipped;
    procedure OnlyTheFirstLineCounts;
    procedure WhatIsNoKeyGivesNone;
    procedure AMissingFileGivesNone;
    procedure AnOversizedFileGivesNone;
    procedure ASettingsFileInUseIsNotReplacedByItsBackup;
  end;

  { What a save of the settings file answers when the file cannot be replaced }
  TTestSettingsStore = class(TTestCase)
  private
    FDir: string;
    procedure MakeDefaultFile(const AFile: string; AKeys: TStrings);
    procedure ReadAndSave(const AFile: string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ASaveThatFailsSaysSoAndWhy;
    procedure TheFileIsReadAgainAfterWaitingForAnotherCopy;
    procedure ACutOffFileLosesToItsBackup;
    procedure AFailedSaveIsNotWrittenInPlaceAtTheEnd;
    procedure ASaveKeepsWhatThisVersionDoesNotKnow;
    procedure ASettingsFileInUseAtTheStartIsNotAnError;
    procedure AValueOfALaterBuildIsKeptAsItWasRead;
    procedure AFileOfAnEarlierVersionGetsItsBuildKeyFirst;
    procedure AChangeIsSavedOnceItHasSettled;
    procedure APreviewOfTheLooksIsNotSaved;
    procedure TheSilenceAtTheStartIsStoredAndChecked;
    procedure TheDeemphasisSwitchIsStored;
    procedure TheSecondLanguageIsStoredAndChecked;
    procedure TheSoundChoicesAreStoredAndChecked;
    procedure TheAccentAndItsHueAreStoredAndChecked;
    procedure EverySettingIsWrittenAndReadBack;
    procedure NoDamagedValueStopsTheStartOrStays;
    procedure DamagedFileNumbersChangeNoSetting;
    procedure TheLibraryWidthDoesNotDependOnTheWindow;
    procedure TextsComeBackAsTheyWere;
    procedure TheWindowsComeBackFromTheFile;
    procedure ADamagedWindowInTheFileIsForgottenAlone;
    procedure TheMainWindowWithoutItsScreenOpensAsAtAFirstStart;
    procedure AFileOfTheVersionBeforeKeepsItsWindowSizes;
    procedure ACutOffFileGivesTheWindowsOfItsBackup;
    procedure AMovedWindowIsSavedByItself;
    procedure TheTextSizesAreCheckedAndStored;
  end;

  { Scan now in Preferences > Library applies the folder list at once: a
    folder that would leave the library that way is asked about first }
  TTestPrefsFolders = class(TTestCase)
  private
    FDir: string;
    FLib: TLibraryManager;
    FScans: Integer;
    procedure TakeFolders(AFolders: TStrings; FullRebuild: Boolean);
    procedure ApplyFolders(AFolders: TStrings);
    function StoredFolders: string;
    procedure ClickScanWith(const AFolders: array of string);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure WhichFoldersAListTakesOut;
    procedure ScanAsksBeforeAFolderLeavesTheLibrary;
    procedure OkAndApplyAskBeforeAFolderLeavesTheLibrary;
  end;

  { A setting that is changed elsewhere while Preferences is open }
  TTestPrefsOpen = class(TTestCase)
  private
    FKept: TAppSettingsData;
    FLooks: Integer;                 // how often a look was handed over
    procedure LooksShown;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheResampleAnswerSurvivesOkOfAnOpenDialog;
    procedure TheDeemphasisSwitchIsShownAndStored;
    procedure OkKeepsEverySettingThatWasNotTouched;
    procedure ResetMeansThePageShown;
    procedure TheResetQuestionSaysWhatIsKept;
    procedure ApplyShowsTheNumberThatIsStored;
    procedure AnotherTextSizeMakesRoomForTheTexts;
    procedure ADeviceSwitchedOnLaterIsInTheListThatOpens;
    procedure TheTabKeyReadsEveryPageFromTheTop;
    procedure EveryLookIsShownAtOnce;
    procedure AResetOfTheLooksIsShownOnce;
    procedure TheOtherPagesWaitForApply;
    procedure ANumberBeingTypedIsNoLook;
    procedure ApplyKeepsTheLooksThatWereShown;
    procedure TheWindowTakesOverRoundedPanes;
  end;

  { The tabs of a page of Preferences: one tab's rows at a time, and the
    "Related settings" buttons that lead to a tab }
  TTestPrefsTabs = class(TTestCase)
  private
    FKept: TAppSettingsData;
    FMode: TAuThemeMode;
    FAccent, FHue: Integer;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure APageShowsTheRowsOfOneTab;
    procedure EveryTabHasAnIdOfItsOwn;
    procedure EveryLinkLeadsToAPageAndATabThatAreThere;
    procedure ALinkToATabShowsThatTab;
    procedure TheTabsShownAreRememberedWhileTheProgramRuns;
    procedure TheDialogCanBeMadeWithATabShown;
    procedure TheCustomColourRowIsThereOnlyForCustom;
    procedure AColourProfileIsPreviewedAndStored;
    procedure AFontIsPreviewedAndStored;
    procedure AFontThatIsMissingIsNotOfferedAndNotForgotten;
    procedure OpeningPreferencesKeepsTheColours;
    procedure TheCustomColourIsStoredWithOk;
    procedure DraggingTheColourPaintsAtAPaceAndWithoutAFade;
  end;
  TTestWindowFit = class(TTestCase)
  private
    function Fit(const AAreas: array of TRect; L, T, W, H: Integer): string;
  published
    procedure AWindowInsideIsLeftAlone;
    procedure AWindowOverAnEdgeComesBack;
    procedure AWindowOfAMonitorThatIsGoneGoesToTheNearest;
    procedure ACornerNoMonitorShowsIsNoPlace;
    procedure AWindowLargerThanTheScreenIsMadeToFit;
    procedure AMonitorLeftOfThePrimaryHasNegativePositions;
    procedure WithoutMonitorsNothingChanges;
    procedure APlaceIsUsedOnlyOnAScreenThatShowsIt;
    procedure AnEQWindowOrMiniPlayerWithoutItsScreenHasNoPlace;
  end;

  TTestSettingsDefaults = class(TTestCase)
  private
    FKept: TAppSettingsData;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TheDefaultsAreThoseOfAFirstStart;
    procedure AskingForTheDefaultsChangesNothing;
    procedure AResetTouchesOnlyItsPage;
    procedure AResetKeepsDeviceVolumeLockAndKey;
    procedure TheShortcutsPageHasNothingToReset;
    procedure EveryPageHasItsTopicInTheHelp;
  end;

implementation

uses
  LCLType, Types, Math, Controls, AuControls, AuLists, AuLayoutPicker;

{ ---- TTestSettingsDefaults ---- }

procedure TTestSettingsDefaults.SetUp;
begin
  FKept := AppSettings.Data;
end;

procedure TTestSettingsDefaults.TearDown;
begin
  AppSettings.Data := FKept;
end;

procedure TTestSettingsDefaults.TheDefaultsAreThoseOfAFirstStart;
var
  D: TAppSettingsData;
begin
  D := AppSettings.DefaultData;
  AssertFalse('No check for updates at start', D.CheckUpdatesAtStart);
  AssertEquals('Nothing skipped', '', D.SkippedVersion);
  AssertTrue('Work headings on', D.WorkHeadings);
  AssertFalse('Composers group off', D.ShowLibComposer);
  AssertEquals('The plain album', '%album%', D.DefaultHeaderFormat);
  AssertEquals('The plain title', '%title%', D.DefaultTrackFormat);
  AssertEquals('PCM buffer', 250, D.Audio.PCMBufferMs);
  AssertEquals('No silence when playback starts', 0, D.Audio.StartSilenceMs);
  AssertTrue('Marked tracks are de-emphasised', D.Audio.Deemphasis);
  AssertEquals('DSD buffer', 500, D.Audio.DSDBufferMs);
  AssertTrue('Automatic headroom', D.Audio.AutoHeadroom);
  AssertFalse('Volume not locked', D.Audio.VolumeLocked);
end;

procedure TTestSettingsDefaults.AskingForTheDefaultsChangesNothing;
var
  D: TAppSettingsData;
begin
  AppSettings.Data.CheckUpdatesAtStart := True;
  AppSettings.Data.Audio.PCMBufferMs := 1000;
  AppSettings.Data.DefaultHeaderFormat := '[%year% • ]%album%';
  D := AppSettings.DefaultData;
  AssertFalse('The defaults', D.CheckUpdatesAtStart);
  AssertTrue('The settings in use are as they were', AppSettings.Data.CheckUpdatesAtStart);
  AssertEquals(1000, AppSettings.Data.Audio.PCMBufferMs);
  AssertEquals('[%year% • ]%album%', AppSettings.Data.DefaultHeaderFormat);
end;

procedure TTestSettingsDefaults.AResetTouchesOnlyItsPage;
var
  Def, D: TAppSettingsData;
begin
  Def := AppSettings.DefaultData;
  D := Def;
  D.Audio.ResamplePCM := not Def.Audio.ResamplePCM;
  D.Audio.ResampleQuality := Def.Audio.ResampleQuality + 1;
  D.Audio.PCMBufferMs := 1000;
  D.Audio.StartSilenceMs := 500;
  D.Audio.Deemphasis := False;
  D.Audio.DSDBufferMs := 1000;
  D.CheckUpdatesAtStart := True;
  D.ArtistInfoLanguage := 'nl';
  D.RemoteEnabled := True;
  D.RemotePort := 9000;
  D.ShowLibComposer := True;
  D.DefaultHeaderFormat := '[%year% • ]%album%';
  CopyPageDefaults(PREFS_RESAMPLER, Def, D);
  AssertEquals('The resampler is back', Def.Audio.ResamplePCM, D.Audio.ResamplePCM);
  AssertEquals(Def.Audio.ResampleQuality, D.Audio.ResampleQuality);
  AssertEquals('The Output page is untouched', 1000, D.Audio.PCMBufferMs);
  AssertEquals('Its silence too', 500, D.Audio.StartSilenceMs);
  AssertFalse('And its de-emphasis', D.Audio.Deemphasis);
  AssertEquals('The DSD page', 1000, D.Audio.DSDBufferMs);
  AssertTrue('The Network page', D.CheckUpdatesAtStart);
  AssertEquals('nl', D.ArtistInfoLanguage);
  CopyPageDefaults(PREFS_NETWORK, Def, D);
  AssertEquals('The second language is back on automatic', 'auto', D.ArtistInfoLanguage);
  AssertFalse(D.CheckUpdatesAtStart);
  D.CheckUpdatesAtStart := True;
  AssertTrue('The Appearance page', D.ShowLibComposer);
  AssertEquals('The Playlists page', '[%year% • ]%album%', D.DefaultHeaderFormat);
  CopyPageDefaults(PREFS_OUTPUT, Def, D);
  AssertEquals('Now the PCM buffer', Def.Audio.PCMBufferMs, D.Audio.PCMBufferMs);
  AssertEquals('And the silence when playback starts', 0, D.Audio.StartSilenceMs);
  AssertTrue('And the de-emphasis', D.Audio.Deemphasis);
  AssertEquals('Not the DSD buffer', 1000, D.Audio.DSDBufferMs);
  CopyPageDefaults(PREFS_DSD, Def, D);
  AssertEquals(Def.Audio.DSDBufferMs, D.Audio.DSDBufferMs);
  CopyPageDefaults(PREFS_SYSTEM, Def, D);
  AssertTrue('Not with the System page', D.CheckUpdatesAtStart);
  AssertFalse('The remote control is off unless it is switched on', Def.RemoteEnabled);
  AssertTrue('Not with the System page either', D.RemoteEnabled);
  CopyPageDefaults(PREFS_NETWORK, Def, D);
  AssertFalse(D.CheckUpdatesAtStart);
  AssertTrue('Not with the Network page: the remote control has its own', D.RemoteEnabled);
  CopyPageDefaults(PREFS_REMOTE, Def, D);
  AssertFalse('The remote control', D.RemoteEnabled);
  AssertEquals('Its port', Def.RemotePort, D.RemotePort);
  CopyPageDefaults(PREFS_APPEARANCE, Def, D);
  AssertTrue('Not with the Appearance page: the tree is on the Library page', D.ShowLibComposer);
  CopyPageDefaults(PREFS_LIBRARY, Def, D);
  AssertFalse(D.ShowLibComposer);
  D.ColourProfile := 3;
  D.UIFont := UIFONT_BOOK;
  D.WindowLayout := 1;
  D.WaveformSeekBar := not Def.WaveformSeekBar;
  D.ShowPeakmeter := not Def.ShowPeakmeter;
  CopyPageDefaults(PREFS_APPEARANCE, Def, D);
  AssertEquals('The colour profile', 0, D.ColourProfile);
  AssertEquals('The font', UIFONT_STANDARD, D.UIFont);
  AssertEquals('The layout', 0, D.WindowLayout);
  AssertTrue('The waveform and the meter are its layout', (D.WaveformSeekBar = Def.WaveformSeekBar) and (D.ShowPeakmeter = Def.ShowPeakmeter));
  CopyPageDefaults(PREFS_PLAYLISTS, Def, D);
  AssertEquals(Def.DefaultHeaderFormat, D.DefaultHeaderFormat);
end;

procedure TTestSettingsDefaults.AResetKeepsDeviceVolumeLockAndKey;
var
  Def, D: TAppSettingsData;
  P: Integer;
begin
  Def := AppSettings.DefaultData;
  D := Def;
  D.OutputApi := 1;
  D.WasapiDeviceID := 'a device';
  D.AsioDriverID := 'a driver';
  D.Audio.VolumeLocked := not Def.Audio.VolumeLocked;
  D.LastFmApiKey := 'a key';
  D.RemoteCode := '135790';
  D.RemoteDevices := 'a device line';
  for P := PREFS_LIBRARY to PREFS_SHORTCUTS do CopyPageDefaults(P, Def, D);
  AssertEquals('The code of the remote control', '135790', D.RemoteCode);
  AssertEquals('Its devices', 'a device line', D.RemoteDevices);
  AssertEquals('The output interface', 1, D.OutputApi);
  AssertEquals('The device', 'a device', D.WasapiDeviceID);
  AssertEquals('The driver', 'a driver', D.AsioDriverID);
  AssertTrue('The volume lock', D.Audio.VolumeLocked <> Def.Audio.VolumeLocked);
  AssertEquals('The Last.fm key', 'a key', D.LastFmApiKey);
end;

procedure TTestSettingsDefaults.TheShortcutsPageHasNothingToReset;
var
  P: Integer;
begin
  for P := PREFS_LIBRARY to PREFS_REMOTE do AssertTrue(PageHasSettings(P));
  AssertFalse(PageHasSettings(PREFS_SHORTCUTS));
  AssertFalse(PageHasSettings(-1));
end;

{ the help button of Preferences and F1 open the help at a heading named
  by PrefsPageTopic: each page's heading must be in the help text as it is }
procedure TTestSettingsDefaults.EveryPageHasItsTopicInTheHelp;
var
  Help: TStringList;
  P: Integer;
begin
  Help := TStringList.Create;
  try
    { the test program is in Tests\lib\<target>, the help text in help }
    Help.LoadFromFile(ExpandFileName(ExtractFilePath(ParamStr(0)) + '..\..\..\help\AulumicNS_help.md'));
    for P := 0 to PREFS_PAGE_COUNT - 1 do
      AssertTrue('the help has no heading ' + PrefsPageTopic(P), Help.IndexOf('## ' + PrefsPageTopic(P)) >= 0);
    AssertEquals('1. Library page', PrefsPageTopic(PREFS_LIBRARY));
    AssertEquals('3. Playlists page', PrefsPageTopic(PREFS_PLAYLISTS));
    AssertEquals('10. Remote control page', PrefsPageTopic(PREFS_REMOTE));
    AssertEquals('11. Shortcuts page', PrefsPageTopic(PREFS_SHORTCUTS));
  finally
    Help.Free;
  end;
end;

const
  SAMPLE_KEY = '0123456789abcdef0123456789ABCDEF';

procedure TTestLastFmKeyFile.SetUp;
begin
  FDir := CreateTestDir;
end;

procedure TTestLastFmKeyFile.TearDown;
begin
  RemoveTestDir(FDir);
end;

function TTestLastFmKeyFile.KeyOf(const AContent: string): string;
var
  B: TBytes;
begin
  B := nil;
  SetLength(B, Length(AContent));
  if Length(AContent) > 0 then Move(AContent[1], B[0], Length(AContent));
  WriteFileBytes(FDir + 'LastFmKey.txt', B);
  Result := ReadLastFmKeyFile(FDir + 'LastFmKey.txt');
end;

procedure TTestLastFmKeyFile.APlainKeyIsRead;
begin
  AssertEquals(SAMPLE_KEY, KeyOf(SAMPLE_KEY));
end;

procedure TTestLastFmKeyFile.SpacesLineEndsAndTheByteOrderMarkAreIgnored;
begin
  AssertEquals('line end', SAMPLE_KEY, KeyOf(SAMPLE_KEY + #13#10));
  AssertEquals('spaces', SAMPLE_KEY, KeyOf('  ' + SAMPLE_KEY + '  ' + #10));
  AssertEquals('byte order mark', SAMPLE_KEY, KeyOf(#$EF#$BB#$BF + SAMPLE_KEY + #13#10));
end;

procedure TTestLastFmKeyFile.CommentsAndEmptyLinesAreSkipped;
begin
  AssertEquals(SAMPLE_KEY, KeyOf('# the Last.fm API key' + #13#10 + #13#10 + '; another note' + #13#10 +
    SAMPLE_KEY + #13#10));
end;

procedure TTestLastFmKeyFile.OnlyTheFirstLineCounts;
begin
  AssertEquals('the first of two', SAMPLE_KEY, KeyOf(SAMPLE_KEY + #13#10 + 'ffffffffffffffffffffffffffffffff'));
  AssertEquals('a first line that is no key hides a later one', '',
    KeyOf('paste the key below' + #13#10 + SAMPLE_KEY));
end;

procedure TTestLastFmKeyFile.WhatIsNoKeyGivesNone;
begin
  AssertEquals('empty', '', KeyOf(''));
  AssertEquals('only a comment', '', KeyOf('# nothing here'));
  AssertEquals('too short', '', KeyOf('0123456789abcde'));
  AssertEquals('too long', '', KeyOf(StringOfChar('a', 65)));
  AssertEquals('a space inside', '', KeyOf('0123456789abcdef 0123456789abcdef'));
  AssertEquals('other characters', '', KeyOf('0123456789abcdef-0123456789abcdef'));
  AssertEquals('key=value', '', KeyOf('key=' + SAMPLE_KEY));
end;

procedure TTestLastFmKeyFile.AMissingFileGivesNone;
begin
  AssertEquals('', ReadLastFmKeyFile(FDir + 'NoSuchFile.txt'));
end;

{ The backup takes the place of a settings file that is missing or damaged -
  not of one that another program holds open at the start }
procedure TTestLastFmKeyFile.ASettingsFileInUseIsNotReplacedByItsBackup;
var
  Ini, Bak: string;
  Hold: TFileStream;
  SL: TStringList;
begin
  Ini := FDir + 'Settings.ini';
  Bak := Ini + '.bak';
  SL := TStringList.Create;
  try
    SL.Add('[Window]');
    SL.Add('Left=10');
    SL.SaveToFile(Ini);
    SL.SaveToFile(Bak);
  finally
    SL.Free;
  end;
  AssertFalse('A good file needs no backup', IniNeedsItsBackup(Ini, Bak));
  Hold := TFileStream.Create(Ini, fmOpenRead or fmShareExclusive);
  try
    AssertFalse('A file in use is not a damaged file', IniNeedsItsBackup(Ini, Bak));
  finally
    Hold.Free;
  end;
  Hold := TFileStream.Create(Ini, fmCreate);    // emptied, as by a crash
  Hold.Free;
  AssertTrue('An empty file is replaced', IniNeedsItsBackup(Ini, Bak));
  DeleteFile(Ini);
  AssertTrue('A missing file is replaced', IniNeedsItsBackup(Ini, Bak));
  DeleteFile(Bak);
  AssertFalse('Nothing to take without a backup', IniNeedsItsBackup(Ini, Bak));
end;

procedure TTestLastFmKeyFile.AnOversizedFileGivesNone;
begin
  AssertEquals('', KeyOf(SAMPLE_KEY + #13#10 + StringOfChar('x', 5000)));
end;

{ ---- the settings file ---- }

procedure TTestSettingsStore.SetUp;
begin
  FDir := CreateTestDir;
end;

procedure TTestSettingsStore.TearDown;
begin
  RemoveTestTree(FDir);
end;

{ The settings file is read-only (copied back from a backup medium): the save
  answers that it failed, with the reason, and leaves the file as it was. With
  the file writable again the same save puts the value into it }
procedure TTestSettingsStore.ASaveThatFailsSaysSoAndWhy;
var
  Ini, Seen: TMemIniFile;
  F, Err: string;
begin
  F := FDir + 'Settings.ini';
  Ini := TMemIniFile.Create(F);
  try
    Ini.WriteInteger('Window', 'Left', 10);
    AssertTrue('A first save', SaveIniAtomic(Ini, F, Err));
    AssertEquals('Without a reason', '', Err);
    AssertTrue(FileSetAttr(F, faReadOnly) = 0);
    Ini.WriteInteger('Window', 'Left', 20);
    AssertFalse('The save says that it failed', SaveIniAtomic(Ini, F, Err));
    AssertTrue('With a reason', Err <> '');
    AssertFalse('No temporary file is left', FileExists(F + '.tmp'));
    Seen := TMemIniFile.Create(F);
    try
      AssertEquals('The file is as it was', 10, Seen.ReadInteger('Window', 'Left', 0));
    finally
      Seen.Free;
    end;
    FileSetAttr(F, 0);
    AssertTrue('Writable again: saved', SaveIniAtomic(Ini, F, Err));
    Seen := TMemIniFile.Create(F);
    try
      AssertEquals('The value is in the file', 20, Seen.ReadInteger('Window', 'Left', 0));
    finally
      Seen.Free;
    end;
  finally
    Ini.Free;
  end;
end;

{ A start reads the settings file, then waits for a copy that is closing; that
  copy saves its settings while it closes. What the waiting start loads must be
  what the file holds then - or it would write the older settings back at its
  own end }
procedure TTestSettingsStore.TheFileIsReadAgainAfterWaitingForAnotherCopy;
var
  Waiting: TAppSettings;
  Ini: TMemIniFile;
  F, Err: string;
begin
  F := FDir + 'AulumicNS.ini';
  Ini := TMemIniFile.Create(F);
  try
    Ini.WriteInteger('UI', 'ThemeMode', 1);
    AssertTrue(SaveIniAtomic(Ini, F, Err));
    Waiting := TAppSettings.CreateFor(F);
    try
      Waiting.Load;
      AssertEquals('As the file was', 1, Waiting.Data.ThemeMode);
      { the closing copy saves }
      Ini.WriteInteger('UI', 'ThemeMode', 2);
      AssertTrue(SaveIniAtomic(Ini, F, Err));
      Waiting.ReadFileAgain;
      Waiting.Load;
      AssertEquals('As the file is now', 2, Waiting.Data.ThemeMode);
      { a file that is gone meanwhile comes back from its backup, as at a start }
      AssertTrue(SysUtils.DeleteFile(F));
      Waiting.ReadFileAgain;
      Waiting.Load;
      AssertEquals('From the backup', 1, Waiting.Data.ThemeMode);
    finally
      Waiting.Free;
    end;
  finally
    Ini.Free;
  end;
end;

procedure WriteLines(const AFile: string; const ALines: array of string);
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    for I := 0 to High(ALines) do SL.Add(ALines[I]);
    SL.SaveToFile(AFile);
  finally
    SL.Free;
  end;
end;

function FileText(const AFile: string): string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(AFile);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

function SamplePreset(const AName: string): TTonePreset;
begin
  Result := Default(TTonePreset);
  TAssert.AssertTrue(TonePresetFromText('3,0,0,0,-2;100,300,1000,3000,10000;0,0,0,0,0;' + AName, Result));
end;

{ a window for Save to take its place from }
function PlainWindow: TForm;
begin
  Result := TForm.CreateNew(nil);
  Result.SetBounds(100, 80, 1200, 800);
end;

{ The settings file holds only its first lines - a write in place that was
  interrupted - and the backup is complete: the backup is read, and the cut
  file never takes the backup's place }
procedure TTestSettingsStore.ACutOffFileLosesToItsBackup;
var
  S: TAppSettings;
  W: TForm;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  W := PlainWindow;
  try
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      SetLength(S.Data.TonePresets, 1);
      S.Data.TonePresets[0] := SamplePreset('Evening');
      AssertTrue(S.Save(W));
      AssertTrue('Twice: the backup is the complete file too', S.Save(W));
    finally
      S.Free;
    end;
    AssertTrue(FileExists(F + '.bak'));
    WriteLines(F, ['[Main]', 'SettingsOfBuild=28', 'ModificationVersion=2', '[Window]']);
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertEquals('The presets of the backup', 1, Length(S.Data.TonePresets));
      AssertEquals('Evening', S.Data.TonePresets[0].Name);
    finally
      S.Free;
    end;
    { a cut file with no good backup beside it is read as far as it goes, and
      a save does not make it the backup }
    WriteLines(F, ['[Main]', 'SettingsOfBuild=28', 'ModificationVersion=2', '[Window]']);
    WriteLines(F + '.bak', ['kept']);
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    AssertEquals('The backup is not replaced by a cut file', 'kept', Trim(FileText(F + '.bak')));
  finally
    W.Free;
  end;
end;

{ A save whose temporary file cannot be written leaves the settings file as
  it was - also when the settings are freed afterwards (no write in place) }
procedure TTestSettingsStore.AFailedSaveIsNotWrittenInPlaceAtTheEnd;
var
  S: TAppSettings;
  W: TForm;
  F, Before: string;
begin
  F := FDir + 'AulumicNS.ini';
  W := PlainWindow;
  try
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      S.Data.Volume := 500;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    Before := FileText(F);
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      S.Data.Volume := 700;
      { a folder where the temporary file would be }
      AssertTrue(CreateDir(F + '.tmp'));
      AssertFalse('The save fails', S.Save(W));
      AssertTrue(S.SaveFailed);
    finally
      S.Free;
    end;
    RemoveDir(F + '.tmp');
    AssertEquals('The file is as it was', Before, FileText(F));
  finally
    W.Free;
  end;
end;

{ Sections and keys this version does not know - written by a later one -
  are still in the file after a save, and a preset that was deleted is gone }
procedure TTestSettingsStore.ASaveKeepsWhatThisVersionDoesNotKnow;
var
  S: TAppSettings;
  Seen: TMemIniFile;
  W: TForm;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  W := PlainWindow;
  try
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      SetLength(S.Data.TonePresets, 2);
      S.Data.TonePresets[0] := SamplePreset('Evening');
      S.Data.TonePresets[1] := SamplePreset('Night');
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    Seen := TMemIniFile.Create(F);
    try
      Seen.WriteString('Future', 'Key', '1');
      Seen.WriteString('Audio', 'CrossfeedLevel', '3');
      Seen.UpdateFile;
    finally
      Seen.Free;
    end;
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertEquals(2, Length(S.Data.TonePresets));
      SetLength(S.Data.TonePresets, 1);
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    Seen := TMemIniFile.Create(F);
    try
      AssertEquals('The unknown section', '1', Seen.ReadString('Future', 'Key', ''));
      AssertEquals('The unknown key of a known section', '3', Seen.ReadString('Audio', 'CrossfeedLevel', ''));
      AssertTrue('The preset that stayed', Seen.ValueExists('TonePresets', 'Preset1'));
      AssertFalse('The preset that was deleted', Seen.ValueExists('TonePresets', 'Preset2'));
      AssertFalse('A key no longer stored', Seen.ValueExists('UI', 'PrefsPage'));
    finally
      Seen.Free;
    end;
    AssertTrue('The end marker is the last line',
      Copy(TrimRight(FileText(F)), Length(TrimRight(FileText(F))) - 9, 10) = 'Complete=1');
  finally
    W.Free;
  end;
end;

{ Another program holds the settings file while the program starts: no
  error, the file is not written while it is held, and it is read once it
  is free }
procedure TTestSettingsStore.ASettingsFileInUseAtTheStartIsNotAnError;
var
  S: TAppSettings;
  Hold: TFileStream;
  W: TForm;
  F, Before: string;
begin
  F := FDir + 'AulumicNS.ini';
  W := PlainWindow;
  try
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      S.Data.Volume := 500;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    Before := FileText(F);
    Hold := TFileStream.Create(F, fmOpenRead or fmShareExclusive);
    try
      S := TAppSettings.CreateFor(F);
    except
      Hold.Free;
      raise;
    end;
    try
      try
        S.Load;
        AssertTrue('Known as in use', S.FileInUse);
        S.Data.Volume := 900;
        AssertTrue('Held: no failed save', S.Save(W));
        AssertFalse(S.SaveFailed);
        S.ReadFileAgain;
        AssertTrue('Still in use', S.FileInUse);
      finally
        Hold.Free;
      end;
      AssertEquals('Nothing was written', Before, FileText(F));
      S.ReadFileAgain;
      AssertFalse('Free again', S.FileInUse);
      S.Load;
      AssertEquals('As the file holds it', 500, S.Data.Volume);
    finally
      S.Free;
    end;
  finally
    W.Free;
  end;
end;

{ A later build wrote the file, with a choice this build does not have: the
  value is read as a default and goes back into the file as it was - unless
  it is changed here. A file of this build's own gets no such care. }
procedure TTestSettingsStore.TheSilenceAtTheStartIsStoredAndChecked;
var
  S: TAppSettings;
  Ini: TMemIniFile;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  { no file: off }
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Off without a file', 0, S.Data.Audio.StartSilenceMs);
    S.Data.Audio.StartSilenceMs := 500;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertEquals('Written', 500, Ini.ReadInteger('Audio', 'StartSilenceMs', -1));
    { a value that is none of the choices }
    Ini.WriteInteger('Audio', 'StartSilenceMs', 300);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('No such choice: off', 0, S.Data.Audio.StartSilenceMs);
    S.Data.Audio.StartSilenceMs := 1000;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Read back after a restart', 1000, S.Data.Audio.StartSilenceMs);
  finally
    S.Free;
  end;
end;

{ De-emphasis: on without a file, written, read back after a restart }
procedure TTestSettingsStore.TheDeemphasisSwitchIsStored;
var
  S: TAppSettings;
  Ini: TMemIniFile;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertTrue('On without a file', S.Data.Audio.Deemphasis);
    S.Data.Audio.Deemphasis := False;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertFalse('Written', Ini.ReadBool('Audio', 'Deemphasis', True));
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertFalse('Read back after a restart', S.Data.Audio.Deemphasis);
  finally
    S.Free;
  end;
end;

{ The second language of artist texts: automatic without a file, written,
  a value that is no choice becomes automatic again, read back after a restart }
{ a settings file as a first start writes it; AKeys gets "section|key" of all }
procedure TTestSettingsStore.MakeDefaultFile(const AFile: string; AKeys: TStrings);
var
  S: TAppSettings;
  Ini: TMemIniFile;
  Secs, Keys: TStringList;
  I, K: Integer;
  TW: TToolWindow;
begin
  S := TAppSettings.CreateFor(AFile);
  try
    S.Load;
    { a place on the screen and no automatic headroom: both lock other values }
    S.Data.WinLeft := 40;
    S.Data.WinTop := 40;
    S.Data.ToneWinLeft := 60;
    S.Data.ToneWinTop := 60;
    S.Data.MiniLeft := 80;
    S.Data.MiniTop := 80;
    for TW := Low(TToolWindow) to High(TToolWindow) do
    begin
      S.Data.ToolWindows[TW].W := 500;
      S.Data.ToolWindows[TW].H := 500;
      S.Data.ToolWindows[TW].Left := 80;
      S.Data.ToolWindows[TW].Top := 80;
    end;
    S.Data.WinState := wsNormal;
    S.Data.LeftPanelWidth := 300;
    S.Data.WinWidth := 1000;
    S.Data.Audio.AutoHeadroom := False;
    AssertTrue('A first save', S.SaveValues);
  finally
    S.Free;
  end;
  Secs := TStringList.Create;
  Keys := TStringList.Create;
  Ini := TMemIniFile.Create(AFile);
  try
    Ini.ReadSections(Secs);
    for I := 0 to Secs.Count - 1 do
    begin
      Ini.ReadSection(Secs[I], Keys);
      for K := 0 to Keys.Count - 1 do AKeys.Add(Secs[I] + '|' + Keys[K]);
    end;
  finally
    Ini.Free;
    Keys.Free;
    Secs.Free;
  end;
end;

procedure TTestSettingsStore.ReadAndSave(const AFile: string);
var
  S: TAppSettings;
begin
  S := TAppSettings.CreateFor(AFile);
  try
    S.Load;
    if not S.SaveValues then Fail('The save failed: ' + S.SaveError);
  finally
    S.Free;
  end;
end;

{ Every setting is given another value: a start and a save must leave that
  value in the file and change no other setting. A setting that is written
  but not read, or read from another one's key, fails here. First a value
  that each one takes is looked for, with all of them changed at once; then
  each is tried on its own. }
procedure TTestSettingsStore.EverySettingIsWrittenAndReadBack;
const
  TRY_VALUES: array[0..43] of string = ('1', '0', '2', '3', '5', '-1', '-3', '6', '4', '60', '90', '110', '100', '120', '144',
    '150', '200', '220', '250', '300', '350', '400', '500', '600', '700', '900', '1000', '1250', '1500', '2000', '2500', '3000',
    '18', '4000', '9000', '44100', '88200', '96000', '176400', '192000', '1.2.3.4', 'nl', '[%first_albumartist% '#$E2#$80#$A2' ]%album%', '%title%[ '#$E2#$80#$A2' %first_artist%]');
  { the file's own marks, and a value that every start sets }
  NOT_A_SETTING = '|Main|SettingsOfBuild|End|Complete|Main|ModificationVersion|Audio|HeadroomMerged|UI|DarkMode|';
var
  Keys, Bad: TStringList;
  Found: array of string;
  F, G: string;
  I, V, J: Integer;
  Base, Seen: TMemIniFile;

  function ValueOf(AIni: TMemIniFile; AIndex: Integer): string;
  var
    P: Integer;
  begin
    P := Pos('|', Keys[AIndex]);
    Result := AIni.ReadString(Copy(Keys[AIndex], 1, P - 1), Copy(Keys[AIndex], P + 1, MaxInt), '');
  end;

  { a file with the default values, and AValue for the keys AFrom .. ATo that
    are looked for (all) or for AFrom (one) }
  procedure MakeFile(AFrom: Integer; const AValue: string; AAll: Boolean);
  var
    K, P: Integer;
    Ini: TMemIniFile;
    W: string;
  begin
    Ini := TMemIniFile.Create(G);
    try
      Ini.Clear;
      for K := 0 to Keys.Count - 1 do
      begin
        W := ValueOf(Base, K);
        if (K = AFrom) or (AAll and (Found[K] = '')) then W := AValue;
        P := Pos('|', Keys[K]);
        Ini.WriteString(Copy(Keys[K], 1, P - 1), Copy(Keys[K], P + 1, MaxInt), W);
      end;
      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
  end;

begin
  F := FDir + 'Default.ini';
  G := FDir + 'Settings.ini';
  Keys := TStringList.Create;
  Bad := TStringList.Create;
  Base := nil;
  try
    MakeDefaultFile(F, Keys);
    for I := Keys.Count - 1 downto 0 do
      if Pos('|' + Keys[I] + '|', NOT_A_SETTING) > 0 then Keys.Delete(I);
    { (they are in the file made here, or a start would take it for an old one) }
    Base := TMemIniFile.Create(F);
    AssertTrue('All settings are there: ' + IntToStr(Keys.Count), Keys.Count > 120);
    Keys.Add('Main|ModificationVersion');
    Keys.Add('Audio|HeadroomMerged');
    Found := nil;
    SetLength(Found, Keys.Count);
    Found[Keys.Count - 1] := '-';
    Found[Keys.Count - 2] := '-';
    for V := 0 to High(TRY_VALUES) do
    begin
      MakeFile(-1, TRY_VALUES[V], True);
      ReadAndSave(G);
      Seen := TMemIniFile.Create(G);
      try
        for I := 0 to Keys.Count - 1 do
          if (Found[I] = '') and (ValueOf(Seen, I) = TRY_VALUES[V]) and (ValueOf(Base, I) <> TRY_VALUES[V]) then
            Found[I] := TRY_VALUES[V];
      finally
        Seen.Free;
      end;
    end;
    for I := 0 to Keys.Count - 3 do
    begin
      if Found[I] = '' then
      begin
        Bad.Add(Keys[I] + ' (' + ValueOf(Base, I) + ') takes no other value');
        Continue;
      end;
      { (0 for one side of a window's size means "no size" for both) }
      if (Found[I] = '0') and (ValueOf(Base, I) = '500') then Found[I] := '600';
      { (-1 for one side of the main window's place means "no place" for both) }
      if (Found[I] = '-1') and ((Keys[I] = 'Window|Left') or (Keys[I] = 'Window|Top')) then Found[I] := '60';
      MakeFile(I, Found[I], False);
      ReadAndSave(G);
      Seen := TMemIniFile.Create(G);
      try
        for J := 0 to Keys.Count - 1 do
          if (J <> I) and (ValueOf(Seen, J) <> ValueOf(Base, J)) then
            Bad.Add(Keys[I] + '=' + Found[I] + ' changes ' + Keys[J] + ' to ' + ValueOf(Seen, J))
          else if (J = I) and (ValueOf(Seen, J) <> Found[I]) then
            Bad.Add(Keys[I] + '=' + Found[I] + ' comes back as ' + ValueOf(Seen, J));
      finally
        Seen.Free;
      end;
    end;
    AssertEquals('Settings that do not come back', '', Bad.Text);
  finally
    Base.Free;
    Bad.Free;
    Keys.Free;
  end;
end;

{ a size and a place of its own for every window, some of them on screens left
  of and above the first one, and the one value that would mean "none" }
function WindowNo(AWindow: TToolWindow): TAuWindowMemory;
var
  N: Integer;
begin
  N := Ord(AWindow);
  Result.W := 610 + N * 31;
  Result.H := 420 + N * 17;
  if Odd(N) then Result.Left := -1900 + N * 13 else Result.Left := 2100 + N * 7;
  if N mod 3 = 0 then Result.Top := -700 - N else Result.Top := N * 5;
  if N = 4 then
  begin
    Result.Left := PlaceToStore(WINDOW_NO_PLACE);
    Result.Top := PlaceToStore(WINDOW_NO_PLACE);
  end;
  if not TOOL_WINDOWS[AWindow].Size then
  begin
    Result.W := 0;
    Result.H := 0;
  end;
  if not TOOL_WINDOWS[AWindow].Place then
  begin
    Result.Left := WINDOW_NO_PLACE;
    Result.Top := WINDOW_NO_PLACE;
  end;
end;

function WindowText(const M: TAuWindowMemory): string;
begin
  Result := Format('%d x %d at %d, %d', [M.W, M.H, M.Left, M.Top]);
end;

procedure TTestSettingsStore.TheWindowsComeBackFromTheFile;
var
  S: TAppSettings;
  T: TToolWindow;
  F: string;
  Round_: Integer;
begin
  F := FDir + 'Windows.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    for T := Low(TToolWindow) to High(TToolWindow) do
    begin
      AssertEquals(TOOL_WINDOWS[T].Key + ' without a file', '0 x 0 at -1, -1', WindowText(S.Data.ToolWindows[T]));
      S.Data.ToolWindows[T] := WindowNo(T);
    end;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  for Round_ := 1 to 3 do
  begin
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      for T := Low(TToolWindow) to High(TToolWindow) do
        AssertEquals(Format('%s, start %d', [TOOL_WINDOWS[T].Key, Round_]), WindowText(WindowNo(T)), WindowText(S.Data.ToolWindows[T]));
      AssertTrue(S.SaveValues);
    finally
      S.Free;
    end;
  end;
end;

{ one window at a time holds something that cannot be right: it has no size or
  no place then, its other half and every other window keep theirs }
{ the main window's place and size as the file has them, read with one screen of
  1920 x 1040 }
procedure TTestSettingsStore.TheMainWindowWithoutItsScreenOpensAsAtAFirstStart;
var
  Dpi: Integer;

  function Read(const ALeft, ATop, AWidth, AHeight: string; ADpi: Integer): string;
  var
    S: TAppSettings;
    Ini: TMemIniFile;
    F: string;
  begin
    F := FDir + 'Main.ini';
    SysUtils.DeleteFile(F);
    Ini := TMemIniFile.Create(F);
    try
      Ini.WriteString('Window', 'Left', ALeft);
      Ini.WriteString('Window', 'Top', ATop);
      Ini.WriteString('Window', 'Width', AWidth);
      Ini.WriteString('Window', 'Height', AHeight);
      Ini.WriteInteger('Window', 'SizeDpi', ADpi);
      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      if S.Data.WinLeft = VAL_UNINITIALIZED_POS then
      begin
        AssertEquals('No half a place', VAL_UNINITIALIZED_POS, S.Data.WinTop);
        Result := 'standard';
      end
      else Result := Format('%d,%d %dx%d', [S.Data.WinLeft, S.Data.WinTop, S.Data.WinWidth, S.Data.WinHeight]);
    finally
      S.Free;
    end;
  end;

begin
  AssertEquals('One screen is needed at 0, 0', 0, Screen.PrimaryMonitor.WorkareaRect.Left);
  if Screen.MonitorCount > 1 then Exit;
  Dpi := MonitorDpiAt(900, 500);
  ForcedWorkW := 1920;
  ForcedWorkH := 1040;
  try
    AssertEquals('It is used as it is', '100,80 1200x800', Read('100', '80', '1200', '800', Dpi));
    AssertEquals('A file that does not say its scaling', '100,80 1200x800', Read('100', '80', '1200', '800', 0));
    AssertEquals('Partly off the screen', '720,80 1200x800', Read('1300', '80', '1200', '800', Dpi));
    AssertEquals('Its screen is gone', 'standard', Read('2600', '80', '1200', '800', Dpi));
    AssertEquals('Its screen above is gone', 'standard', Read('100', '-900', '1200', '800', Dpi));
    AssertEquals('Too large for this screen', 'standard', Read('10', '10', '3000', '1800', Dpi));
    AssertEquals('The same size at half the scaling fits: taken as it is, scaled by the window', '10,10 3000x1800',
      Read('10', '10', '3000', '1800', Dpi * 2));
    AssertEquals('No number', 'standard', Read('abc', '80', '1200', '800', Dpi));
    AssertEquals('No number', 'standard', Read('100', '', '1200', '800', Dpi));
    AssertEquals('A place no desktop reaches', 'standard', Read('100', '100001', '1200', '800', Dpi));
    AssertEquals('A damaged width', 'standard', Read('100', '80', 'abc', '800', Dpi));
    AssertEquals('A damaged height', 'standard', Read('100', '80', '1200', '-800', Dpi));
    AssertEquals('A size beyond all screens', 'standard', Read('100', '80', '99999999', '800', Dpi));
  finally
    ForcedWorkW := 0;
    ForcedWorkH := 0;
  end;
end;

procedure TTestSettingsStore.ADamagedWindowInTheFileIsForgottenAlone;
const
  { what is done to which key ('#': the key is taken out), and what the key
    belongs to: S the size, P the place }
  DAMAGE: array[0..18, 0..2] of string = (
    ('Width', 'abc', 'S'), ('Width', '', 'S'), ('Width', '#', 'S'), ('Width', '-500', 'S'), ('Width', '199', 'S'),
    ('Width', '20001', 'S'), ('Width', '99999999999999', 'S'), ('Height', '0', 'S'), ('Height', '12,5', 'S'),
    ('Height', '2147483647', 'S'), ('Height', '-2147483648', 'S'),
    ('Left', 'abc', 'P'), ('Left', '', 'P'), ('Left', '#', 'P'), ('Left', '-1', 'P'), ('Top', '100001', 'P'),
    ('Top', '-100001', 'P'), ('Top', '-2147483648', 'P'), ('Top', '99999999999999', 'P'));
var
  S: TAppSettings;
  T, O: TToolWindow;
  Good, F, Nm: string;
  I, Round_: Integer;
  Ini: TMemIniFile;
  Want: TAuWindowMemory;
begin
  Good := FDir + 'Good.ini';
  F := FDir + 'Damaged.ini';
  S := TAppSettings.CreateFor(Good);
  try
    S.Load;
    for T := Low(TToolWindow) to High(TToolWindow) do S.Data.ToolWindows[T] := WindowNo(T);
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  for T := Low(TToolWindow) to High(TToolWindow) do
    for I := 0 to High(DAMAGE) do
    begin
      if (DAMAGE[I, 2] = 'S') and not TOOL_WINDOWS[T].Size then Continue;
      if (DAMAGE[I, 2] = 'P') and not TOOL_WINDOWS[T].Place then Continue;
      Nm := Format('%s%s=%s', [TOOL_WINDOWS[T].Key, DAMAGE[I, 0], DAMAGE[I, 1]]);
      Ini := TMemIniFile.Create(Good);
      try
        AssertTrue(Nm + ': the key is there', Ini.ValueExists('Window', TOOL_WINDOWS[T].Key + DAMAGE[I, 0]));
        if DAMAGE[I, 1] = '#' then Ini.DeleteKey('Window', TOOL_WINDOWS[T].Key + DAMAGE[I, 0])
        else Ini.WriteString('Window', TOOL_WINDOWS[T].Key + DAMAGE[I, 0], DAMAGE[I, 1]);
        Ini.Rename(F, False);
        Ini.UpdateFile;
      finally
        Ini.Free;
      end;
      { nothing of a damaged window is believed }
      Want.W := 0;
      Want.H := 0;
      Want.Left := WINDOW_NO_PLACE;
      Want.Top := WINDOW_NO_PLACE;
      { read, written and read again }
      for Round_ := 1 to 2 do
      begin
        S := TAppSettings.CreateFor(F);
        try
          S.Load;
          AssertEquals(Nm, WindowText(Want), WindowText(S.Data.ToolWindows[T]));
          for O := Low(TToolWindow) to High(TToolWindow) do
            if O <> T then
              AssertEquals(Nm + ' leaves ' + TOOL_WINDOWS[O].Key, WindowText(WindowNo(O)), WindowText(S.Data.ToolWindows[O]));
          if Round_ = 1 then AssertTrue(S.SaveValues);
        finally
          S.Free;
        end;
      end;
    end;
end;

{ the keys earlier versions wrote: four sizes, no places }
procedure TTestSettingsStore.AFileOfTheVersionBeforeKeepsItsWindowSizes;
var
  S: TAppSettings;
  F: string;
begin
  F := FDir + 'Before.ini';
  WriteLines(F, ['[Main]', 'SettingsOfBuild=36', 'ModificationVersion=2', '[Window]', 'CoverWinWidth=801', 'CoverWinHeight=702',
    'SpectrogramWinWidth=1003', 'SpectrogramWinHeight=604', 'ArtistWinWidth=905', 'ArtistWinHeight=706',
    'PropertiesWinWidth=807', 'PropertiesWinHeight=608', '[End]', 'Complete=1']);
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('801 x 702 at -1, -1', WindowText(S.Data.ToolWindows[twCoverViewer]));
    AssertEquals('1003 x 604 at -1, -1', WindowText(S.Data.ToolWindows[twSpectrogram]));
    AssertEquals('905 x 706 at -1, -1', WindowText(S.Data.ToolWindows[twArtistInfo]));
    AssertEquals('807 x 608 at -1, -1', WindowText(S.Data.ToolWindows[twProperties]));
    AssertEquals('New: none', '0 x 0 at -1, -1', WindowText(S.Data.ToolWindows[twLog]));
    AssertEquals(READ_TEXT_SIZE, S.Data.ArtistTextSize);
    AssertEquals(READ_TEXT_SIZE, S.Data.HelpTextSize);
  finally
    S.Free;
  end;
end;

procedure TTestSettingsStore.ACutOffFileGivesTheWindowsOfItsBackup;
var
  S: TAppSettings;
  T: TToolWindow;
  F: string;
  L: TStringList;
  I: Integer;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    for T := Low(TToolWindow) to High(TToolWindow) do S.Data.ToolWindows[T] := WindowNo(T);
    AssertTrue(S.SaveValues);
    AssertTrue('Twice: the backup is the complete file too', S.SaveValues);
  finally
    S.Free;
  end;
  { cut in the middle of the places }
  L := TStringList.Create;
  try
    L.LoadFromFile(F);
    I := L.IndexOf('LogWinHeight=' + IntToStr(WindowNo(twLog).H));
    AssertTrue('The line is there', I > 0);
    while L.Count > I + 1 do L.Delete(L.Count - 1);
    L[I] := 'LogWinHei';
    L.SaveToFile(F);
  finally
    L.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    for T := Low(TToolWindow) to High(TToolWindow) do
      AssertEquals(TOOL_WINDOWS[T].Key, WindowText(WindowNo(T)), WindowText(S.Data.ToolWindows[T]));
  finally
    S.Free;
  end;
end;

{ no window asks for a save: what differs from the file is written once it was
  the same at two looks }
procedure TTestSettingsStore.AMovedWindowIsSavedByItself;
var
  S, S2: TAppSettings;
  F: string;
begin
  F := FDir + 'Settled.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertTrue(S.SaveValues);
    AssertFalse('Nothing changed', S.SaveWhenSettled);
    S.Data.ToolWindows[twSpectrogram].Left := 345;
    S.Data.ToolWindows[twSpectrogram].Top := 67;
    S.SaveWhenSettled;
    S.Data.ToolWindows[twSpectrogram].Left := 350;
    S.SaveWhenSettled;
    S.SaveWhenSettled;
    S2 := TAppSettings.CreateFor(F);
    try
      S2.Load;
      AssertEquals('0 x 0 at 350, 67', WindowText(S2.Data.ToolWindows[twSpectrogram]));
    finally
      S2.Free;
    end;
  finally
    S.Free;
  end;
end;

procedure TTestSettingsStore.TheTextSizesAreCheckedAndStored;
const
  READ_AS: array[0..8, 0..1] of string = (('10', '10'), ('26', '26'), ('9', '10'), ('27', '26'), ('-14', '10'), ('2147483647', '26'),
    ('abc', '14'), ('', '14'), ('14.5', '14'));
var
  S: TAppSettings;
  F: string;
  I, Round_: Integer;
begin
  F := FDir + 'Text.ini';
  for I := 0 to High(READ_AS) do
  begin
    WriteLines(F, ['[Main]', 'ModificationVersion=2', '[UI]', 'ArtistTextSize=' + READ_AS[I, 0], 'HelpTextSize=' + READ_AS[I, 0]]);
    for Round_ := 1 to 2 do
    begin
      S := TAppSettings.CreateFor(F);
      try
        S.Load;
        AssertEquals('Artist Info, ' + READ_AS[I, 0], READ_AS[I, 1], IntToStr(S.Data.ArtistTextSize));
        AssertEquals('The help, ' + READ_AS[I, 0], READ_AS[I, 1], IntToStr(S.Data.HelpTextSize));
        if Round_ = 1 then AssertTrue(S.SaveValues);
      finally
        S.Free;
      end;
    end;
  end;
end;

{ Every setting holds something no program wrote: the start must not fail,
  and a number far outside must not come through }
procedure TTestSettingsStore.NoDamagedValueStopsTheStartOrStays;
const
  JUNK: array[0..6] of string = ('', 'abc', '-2147483648', '2147483647', '99999999999999999999', '-1234567', '1,5');
  { texts: a device, a folder, a node of the library, a playlist, a code or
    key; nothing is known of them that could be checked here }
  TEXTS = '|Window|LibrarySelection|Window|LibraryExpanded|Window|PlaylistSelection|UI|ActivePlaylist|UI|LastAddDir|' +
    'Audio|OutputDeviceID|Audio|AsioDriverID|Advanced|LastFmAPIKey|Remote|Code|';
var
  Keys, Bad: TStringList;
  F, G, Now_, Build: string;
  I, V, P: Integer;
  Ini: TMemIniFile;
begin
  F := FDir + 'Default.ini';
  G := FDir + 'Settings.ini';
  Keys := TStringList.Create;
  Bad := TStringList.Create;
  try
    MakeDefaultFile(F, Keys);
    Ini := TMemIniFile.Create(F);
    try
      Build := Ini.ReadString('Main', 'SettingsOfBuild', '');
    finally
      Ini.Free;
    end;
    for V := 0 to High(JUNK) do
    begin
      Ini := TMemIniFile.Create(G);
      try
        for I := 0 to Keys.Count - 1 do
        begin
          P := Pos('|', Keys[I]);
          if (Copy(Keys[I], 1, P - 1) <> 'End') and (Copy(Keys[I], 1, P - 1) <> 'Main') then Ini.WriteString(Copy(Keys[I], 1, P - 1), Copy(Keys[I], P + 1, MaxInt), JUNK[V]);
        end;
        { (the file's own numbers have a test of their own: with a higher build
          number the values are a later version's, and kept) }
        Ini.WriteString('Main', 'SettingsOfBuild', Build);
        Ini.WriteInteger('Main', 'ModificationVersion', 1 + V mod 2);
        Ini.WriteString('End', 'Complete', '1');
        Ini.UpdateFile;
      finally
        Ini.Free;
      end;
      ReadAndSave(G);
      Ini := TMemIniFile.Create(G);
      try
        for I := 0 to Keys.Count - 1 do
        begin
          if (V < 1) or (Pos('Main|', Keys[I]) = 1) or (Pos('|' + Keys[I] + '|', TEXTS) > 0) then Continue;
          P := Pos('|', Keys[I]);
          Now_ := Ini.ReadString(Copy(Keys[I], 1, P - 1), Copy(Keys[I], P + 1, MaxInt), '');
          if Now_ = JUNK[V] then Bad.Add(Keys[I] + ' keeps ' + JUNK[V]);
        end;
      finally
        Ini.Free;
      end;
    end;
    AssertEquals('Damaged values', '', Bad.Text);
  finally
    Bad.Free;
    Keys.Free;
  end;
end;

{ The numbers the file has about itself: whatever they hold, the settings
  beside them are read as they are }
procedure TTestSettingsStore.DamagedFileNumbersChangeNoSetting;
const
  JUNK: array[0..5] of string = ('', 'abc', '-2147483648', '2147483647', '99999999999999999999', '0');
  NAMES: array[0..1] of string = ('SettingsOfBuild', 'ModificationVersion');
var
  Keys: TStringList;
  F: string;
  I, V: Integer;
  Ini: TMemIniFile;
  S: TAppSettings;
begin
  F := FDir + 'Settings.ini';
  Keys := TStringList.Create;
  try
    for I := 0 to High(NAMES) do
      for V := 0 to High(JUNK) do
      begin
        MakeDefaultFile(F, Keys);
        Ini := TMemIniFile.Create(F);
        try
          Ini.WriteString('Main', NAMES[I], JUNK[V]);
          Ini.WriteInteger('Audio', 'MasterVolume', 730);
          Ini.WriteInteger('UI', 'WindowLayout', 1);
          Ini.UpdateFile;
        finally
          Ini.Free;
        end;
        ReadAndSave(F);
        S := TAppSettings.CreateFor(F);
        try
          S.Load;
          AssertEquals(NAMES[I] + '=' + JUNK[V] + ': the volume', 730, S.Data.Volume);
          AssertEquals(NAMES[I] + '=' + JUNK[V] + ': the layout', 1, S.Data.WindowLayout);
        finally
          S.Free;
        end;
        AssertTrue(DeleteFile(F));
        DeleteFile(F + '.bak');
      end;
  finally
    Keys.Free;
  end;
end;

{ The library's width is the one that was chosen: a program closed in a
  narrow window has it again in a wide one }
procedure TTestSettingsStore.TheLibraryWidthDoesNotDependOnTheWindow;
var
  S: TAppSettings;
  F: string;
begin
  F := FDir + 'Settings.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    S.Data.WinState := wsNormal;
    S.Data.WinLeft := 40;
    S.Data.WinTop := 40;
    S.Data.WinWidth := 700;
    S.Data.WinHeight := 500;
    S.Data.LeftPanelWidth := 480;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('The width chosen', 480, S.Data.LeftPanelWidth);
  finally
    S.Free;
  end;
end;

{ Names and paths with the characters an ini file has a meaning for }
procedure TTestSettingsStore.TextsComeBackAsTheyWere;
const
  TEXTS: array[0..9] of string = ('"Quoted"', '''single''', 'a=b;c', '[Section]', ';comment', '#hash', 'Bj'#$C3#$B6'rk '#$D0#$96,
    'E:\Music\', '%25|x||y', '"half');
var
  S: TAppSettings;
  F: string;
  I: Integer;
  Bad: TStringList;

  procedure Same(const AWhat, AWant, AGot: string);
  begin
    if AWant <> AGot then Bad.Add(AWhat + ' <' + AWant + '> comes back as <' + AGot + '>');
  end;

begin
  F := FDir + 'Settings.ini';
  Bad := TStringList.Create;
  try
    for I := 0 to High(TEXTS) do
    begin
      S := TAppSettings.CreateFor(F);
      try
        S.Load;
        S.Data.ActivePlayList := TEXTS[I];
        S.Data.LastAddDir := TEXTS[I];
        S.Data.LibrarySelection := TEXTS[I];
        S.Data.LibraryExpanded := TEXTS[I];
        S.Data.PlaylistSelection := TEXTS[I];
        S.Data.WasapiDeviceID := TEXTS[I];
        S.Data.AsioDriverID := TEXTS[I];
        AssertTrue(S.SaveValues);
      finally
        S.Free;
      end;
      S := TAppSettings.CreateFor(F);
      try
        S.Load;
        Same('playlist', TEXTS[I], S.Data.ActivePlayList);
        Same('folder', TEXTS[I], S.Data.LastAddDir);
        Same('selection', TEXTS[I], S.Data.LibrarySelection);
        Same('opened', TEXTS[I], S.Data.LibraryExpanded);
        Same('playlist selection', TEXTS[I], S.Data.PlaylistSelection);
        Same('WASAPI', TEXTS[I], S.Data.WasapiDeviceID);
        Same('ASIO', TEXTS[I], S.Data.AsioDriverID);
      finally
        S.Free;
      end;
    end;
    AssertEquals('Texts', '', Bad.Text);
  finally
    Bad.Free;
  end;
end;

procedure TTestSettingsStore.TheAccentAndItsHueAreStoredAndChecked;
var
  S: TAppSettings;
  Ini: TMemIniFile;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Blue without a file', 0, S.Data.Accent);
    AssertEquals('No hue picked without a file', -1, S.Data.AccentHue);
    S.Data.Accent := 7;
    S.Data.AccentHue := 212;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertEquals('Written', 7, Ini.ReadInteger('UI', 'Accent', -9));
    AssertEquals('Written', 212, Ini.ReadInteger('UI', 'AccentHue', -9));
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Read back: Custom', 7, S.Data.Accent);
    AssertEquals('Read back: its hue', 212, S.Data.AccentHue);
    S.Data.Accent := 6;
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Read back: the accent of Windows', 6, S.Data.Accent);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    Ini.WriteInteger('UI', 'Accent', 12);
    Ini.WriteInteger('UI', 'AccentHue', 400);
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertTrue('An accent out of range is brought into it', (S.Data.Accent >= 0) and (S.Data.Accent <= 7));
    AssertEquals('A hue out of range: the highest', 359, S.Data.AccentHue);
    S.Data.AccentHue := -40;
    S.Data.Accent := -3;
    AssertTrue(S.SaveValues);
    AssertEquals('Checked before it is written', -1, S.Data.AccentHue);
    AssertEquals('Checked before it is written', 0, S.Data.Accent);
  finally
    S.Free;
  end;
end;

procedure TTestSettingsStore.TheSecondLanguageIsStoredAndChecked;
var
  S: TAppSettings;
  Ini: TMemIniFile;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Automatic without a file', 'auto', S.Data.ArtistInfoLanguage);
    S.Data.ArtistInfoLanguage := 'nl';
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertEquals('Written', 'nl', Ini.ReadString('Advanced', 'ArtistInfoLanguage', '?'));
    Ini.WriteString('Advanced', 'ArtistInfoLanguage', 'evil.example/x');
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('No such choice: automatic', 'auto', S.Data.ArtistInfoLanguage);
    S.Data.ArtistInfoLanguage := 'none';
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Read back after a restart', 'none', S.Data.ArtistInfoLanguage);
    { a value set to nonsense while the program runs is not written }
    S.Data.ArtistInfoLanguage := 'xx yy';
    AssertTrue(S.SaveValues);
    AssertEquals('auto', S.Data.ArtistInfoLanguage);
  finally
    S.Free;
  end;
end;

{ What plays through each output device: written as a section of its own,
  read back after a restart, a choice taken out is gone from the file, and
  lines that are no choice are passed over }
procedure TTestSettingsStore.TheSoundChoicesAreStoredAndChecked;
var
  S: TAppSettings;
  Ini: TMemIniFile;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('None without a file', 0, Length(S.Data.SoundChoices));
    SetSoundChoice(S.Data.SoundChoices, SoundDeviceKey(0, '{0.0.0.00000000}.{8d5b}'), SOUND_EQ, 'HD 650');
    SetSoundChoice(S.Data.SoundChoices, SoundDeviceKey(1, 'FiiO ASIO Driver'), SOUND_TONE, '');
    SetSoundChoice(S.Data.SoundChoices, SoundDeviceKey(0, 'tv'), SOUND_OFF, '');
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertEquals('2|HD 650|0|{0.0.0.00000000}.{8d5b}', Ini.ReadString('SoundChoices', 'Device1', ''));
    AssertEquals('1||1|FiiO ASIO Driver', Ini.ReadString('SoundChoices', 'Device2', ''));
    AssertEquals('0||0|tv', Ini.ReadString('SoundChoices', 'Device3', ''));
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('Read back after a restart', 3, Length(S.Data.SoundChoices));
    AssertEquals('HD 650', SoundChoiceFor(S.Data.SoundChoices, '0|{0.0.0.00000000}.{8d5b}', False).Profile);
    AssertEquals(SOUND_EQ, SoundChoiceFor(S.Data.SoundChoices, '0|{0.0.0.00000000}.{8d5b}', False).Mode);
    AssertEquals(SOUND_TONE, SoundChoiceFor(S.Data.SoundChoices, '1|FiiO ASIO Driver', False).Mode);
    AssertEquals(SOUND_OFF, SoundChoiceFor(S.Data.SoundChoices, '0|tv', True).Mode);
    { one fewer: its key leaves the file }
    SetLength(S.Data.SoundChoices, 2);
    AssertTrue(S.SaveValues);
  finally
    S.Free;
  end;
  Ini := TMemIniFile.Create(F);
  try
    AssertTrue(Ini.ValueExists('SoundChoices', 'Device2'));
    AssertFalse('The choice that was taken out', Ini.ValueExists('SoundChoices', 'Device3'));
    { a file changed by hand: nonsense, the same device twice, the equalizer without a profile }
    Ini.WriteString('SoundChoices', 'Device1', 'nonsense');
    Ini.WriteString('SoundChoices', 'Device2', '2||0|dac');
    Ini.WriteString('SoundChoices', 'Device3', '1|x/y|0|dac');
    Ini.WriteString('SoundChoices', 'Device4', '7|A|0|amp');
    Ini.WriteString('SoundChoices', 'Device5', '2|Room|0|speakers');
    Ini.UpdateFile;
  finally
    Ini.Free;
  end;
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertEquals('The two that are choices', 2, Length(S.Data.SoundChoices));
    AssertEquals('0|dac', S.Data.SoundChoices[0].Device);
    AssertEquals('Of two for one device the later one', SOUND_TONE, S.Data.SoundChoices[0].Mode);
    AssertEquals('Its name cleaned', 'x y', S.Data.SoundChoices[0].Profile);
    AssertEquals('0|speakers', S.Data.SoundChoices[1].Device);
    AssertEquals('Room', S.Data.SoundChoices[1].Profile);
  finally
    S.Free;
  end;
end;

procedure TTestSettingsStore.AValueOfALaterBuildIsKeptAsItWasRead;

  procedure PutIntoFile(const AFile, ABuild: string);
  var
    Ini: TMemIniFile;
  begin
    Ini := TMemIniFile.Create(AFile);
    try
      Ini.WriteString('Main', 'SettingsOfBuild', ABuild);
      Ini.WriteString('Library', 'CueCodePage', '99999');
      Ini.WriteString('Audio', 'TargetRate44Family', '123456');
      Ini.UpdateFile;
    finally
      Ini.Free;
    end;
  end;

  function InFile(const AFile, ASection, AKey: string): string;
  var
    Ini: TMemIniFile;
  begin
    Ini := TMemIniFile.Create(AFile);
    try
      Result := Ini.ReadString(ASection, AKey, '');
    finally
      Ini.Free;
    end;
  end;

var
  S: TAppSettings;
  W: TForm;
  F: string;
  KeptBuild: Integer;
begin
  F := FDir + 'AulumicNS.ini';
  KeptBuild := SettingsWriterBuild;
  W := PlainWindow;
  try
    SettingsWriterBuild := 28;
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    AssertEquals('The file names its build', '28', InFile(F, 'Main', 'SettingsOfBuild'));

    PutIntoFile(F, '30');
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertEquals('Read as a value this build has', 0, S.Data.CueCodePage);
      S.Data.Volume := 640;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    AssertEquals('Kept as read', '99999', InFile(F, 'Library', 'CueCodePage'));
    AssertEquals('Kept as read', '123456', InFile(F, 'Audio', 'TargetRate44Family'));
    AssertEquals('What was changed is written', '640', InFile(F, 'Audio', 'MasterVolume'));
    AssertEquals('The file stays one of the later build', '30', InFile(F, 'Main', 'SettingsOfBuild'));

    { a second start of the earlier build: still kept; a value set here wins }
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      S.Data.CueCodePage := 1252;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    AssertEquals('Set here', '1252', InFile(F, 'Library', 'CueCodePage'));
    AssertEquals('Still as read', '123456', InFile(F, 'Audio', 'TargetRate44Family'));

    { the same values in a file of this build are mistakes, and are put right }
    PutIntoFile(F, '28');
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    AssertEquals('0', InFile(F, 'Library', 'CueCodePage'));
  finally
    SettingsWriterBuild := KeptBuild;
    W.Free;
  end;
end;

{ A settings file of a version that wrote no build key: the first save puts
  the key at the top, so that a cut anywhere below it shows, and keeps the
  values }
procedure TTestSettingsStore.AFileOfAnEarlierVersionGetsItsBuildKeyFirst;
var
  S: TAppSettings;
  SL: TStringList;
  W: TForm;
  F: string;
begin
  F := FDir + 'AulumicNS.ini';
  WriteLines(F, ['[Main]', 'ModificationVersion=2', '', '[Window]', 'Left=10', '', '[Audio]', 'MasterVolume=400',
    'HeadroomMerged=1']);
  W := PlainWindow;
  try
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertEquals('Read: no backup took its place', 400, S.Data.Volume);
      AssertTrue(S.Save(W));
    finally
      S.Free;
    end;
    SL := TStringList.Create;
    try
      SL.LoadFromFile(F);
      AssertEquals('[Main]', SL[0]);
      AssertEquals('The key is the first one', 'SettingsOfBuild=', Copy(SL[1], 1, 16));
      AssertEquals('The marker is the last line', 'Complete=1', SL[SL.Count - 1]);
      AssertEquals('[End]', SL[SL.Count - 2]);
    finally
      SL.Free;
    end;
    S := TAppSettings.CreateFor(F);
    try
      S.Load;
      AssertEquals(400, S.Data.Volume);
    finally
      S.Free;
    end;
  finally
    W.Free;
  end;
end;

{ A setting changed while the program runs - a tone preset saved in the Tone
  Control - is in the file once it has stayed the same for two looks, without
  the save of the exit; a value that still changes is not written at every
  look, and a save that failed is not tried again at this pace }
procedure TTestSettingsStore.AChangeIsSavedOnceItHasSettled;
var
  S, Seen: TAppSettings;
  F, Before: string;
begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    AssertFalse('As read: nothing to save', S.ChangedSinceSave);
    AssertFalse(S.SaveWhenSettled);
    AssertFalse('No file is written for nothing', FileExists(F));

    SetLength(S.Data.TonePresets, 1);
    S.Data.TonePresets[0] := SamplePreset('Evening');
    AssertTrue(S.ChangedSinceSave);
    AssertFalse('Seen for the first time', S.SaveWhenSettled);
    S.Data.Volume := 610;
    AssertFalse('Changed again since', S.SaveWhenSettled);
    AssertTrue('The same at two looks: saved', S.SaveWhenSettled);
    AssertFalse(S.ChangedSinceSave);
    AssertFalse('Nothing more to save', S.SaveWhenSettled);

    Seen := TAppSettings.CreateFor(F);
    try
      Seen.Load;
      AssertEquals('The preset is in the file', 1, Length(Seen.Data.TonePresets));
      AssertEquals('Evening', Seen.Data.TonePresets[0].Name);
      AssertEquals(610, Seen.Data.Volume);
    finally
      Seen.Free;
    end;

    Before := FileText(F);
    AssertTrue(CreateDir(F + '.tmp'));
    S.Data.Volume := 620;
    AssertFalse(S.SaveWhenSettled);
    AssertFalse('The save fails', S.SaveWhenSettled);
    AssertTrue(S.SaveFailed);
    RemoveDir(F + '.tmp');
    AssertFalse('Not tried again at every look', S.SaveWhenSettled);
    AssertEquals(Before, FileText(F));
    AssertTrue('The save that is asked for writes it', S.SaveValues);
    AssertFalse(S.SaveFailed);
    AssertFalse(S.ChangedSinceSave);
  finally
    S.Free;
  end;
end;

{ Preferences shows the looks while they are chosen, so they are in Data: a
  save that comes meanwhile writes the ones that count }
procedure TTestSettingsStore.APreviewOfTheLooksIsNotSaved;
var
  S, Seen: TAppSettings;
  F: string;

  function Stored: Integer;
  begin
    Seen := TAppSettings.CreateFor(F);
    try
      Seen.Load;
      Result := Seen.Data.LibraryFontSize;
      AssertEquals('Every other setting is saved', S.Data.Volume, Seen.Data.Volume);
      AssertEquals('The looks belong together', Result = 15, Seen.Data.WindowLayout = 2);
      AssertEquals(Result = 15, Seen.Data.UIFontSize = 120);
    finally
      Seen.Free;
    end;
  end;

begin
  F := FDir + 'AulumicNS.ini';
  S := TAppSettings.CreateFor(F);
  try
    S.Load;
    S.Data.LibraryFontSize := 11;
    S.Data.UIFontSize := 100;
    S.Data.WindowLayout := 0;
    AssertTrue(S.SaveValues);
    S.HoldAppearance;
    S.Data.LibraryFontSize := 15;
    S.Data.UIFontSize := 120;
    S.Data.WindowLayout := 2;
    AssertFalse('A preview alone is nothing to save', S.ChangedSinceSave);
    S.Data.Volume := 480;
    AssertTrue(S.ChangedSinceSave);
    AssertTrue(S.SaveValues);
    AssertEquals('The file has the looks that count', 11, Stored);
    AssertEquals('The window keeps the preview', 15, S.Data.LibraryFontSize);
    AssertEquals(2, S.Data.WindowLayout);
    { Apply, then another preview and Cancel }
    S.HoldAppearance;
    AssertTrue(S.SaveValues);
    AssertEquals('Applied', 15, Stored);
    S.Data.LibraryFontSize := 8;
    S.EndAppearance(False);
    AssertEquals('Cancel: as applied', 15, S.Data.LibraryFontSize);
    AssertEquals('and nothing else goes back', 480, S.Data.Volume);
    S.HoldAppearance;
    S.Data.LibraryFontSize := 9;
    S.EndAppearance(True);
    AssertEquals('OK keeps it', 9, S.Data.LibraryFontSize);
    AssertTrue(S.ChangedSinceSave);
  finally
    S.Free;
  end;
end;

{ ---- the library folders of Preferences ---- }

var
  TakeOutAnswer: Boolean;
  TakeOutAsked: string;

function AnswerTakeOut(const AFolders: string): Boolean;
begin
  TakeOutAsked := AFolders;
  Result := TakeOutAnswer;
end;

procedure TTestPrefsFolders.SetUp;
var
  SL: TStringList;
begin
  FDir := CreateTestDir;
  FLib := TLibraryManager.Create(FDir + 'library.adb');
  SL := TStringList.Create;
  try
    SL.Add('M:\Music');
    SL.Add('N:\Classical');
    FLib.SetScanFolders(SL);
  finally
    SL.Free;
  end;
  FScans := 0;
  TakeOutAsked := '';
  PrefsAskTakeOut := @AnswerTakeOut;
end;

procedure TTestPrefsFolders.TearDown;
begin
  PrefsAskTakeOut := nil;
  FLib.Free;
  RemoveTestTree(FDir);
end;

{ what the main window does with the dialog's list at Scan now }
procedure TTestPrefsFolders.TakeFolders(AFolders: TStrings; FullRebuild: Boolean);
begin
  FLib.SetScanFolders(AFolders);
  Inc(FScans);
end;

function TTestPrefsFolders.StoredFolders: string;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    FLib.GetScanFolders(SL);
    SL.Delimiter := '|';
    SL.StrictDelimiter := True;
    Result := SL.DelimitedText;
  finally
    SL.Free;
  end;
end;

procedure TTestPrefsFolders.ClickScanWith(const AFolders: array of string);
var
  SL: TStringList;
  F: TAuForm;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    for I := 0 to High(AFolders) do SL.Add(AFolders[I]);
    F := CreatePrefsForm(nil, SL, 0);
    try
      PrefsClickScan(F, FLib, @TakeFolders);
    finally
      F.Free;
    end;
  finally
    SL.Free;
  end;
end;

{ ---- Preferences open while a setting changes elsewhere ---- }

procedure TTestPrefsOpen.SetUp;
begin
  FKept := AppSettings.Data;
end;

procedure TTestPrefsOpen.TearDown;
begin
  AppSettings.Data := FKept;
end;

{ Preferences is open while a track at a rate the DAC refuses starts: the
  window "Sample rate not supported" comes over it and is answered with a
  rate. The dialog's OK writes every setting from its controls - the answer
  must be among them, for the family it was given for, and the other
  family's rate stays what it was }
procedure TTestPrefsOpen.TheResampleAnswerSurvivesOkOfAnOpenDialog;
var
  Folders: TStringList;
  F: TAuForm;
begin
  AppSettings.Data.Audio.ResamplePCM := False;
  AppSettings.Data.Audio.TargetSampleRate44 := 176400;
  AppSettings.Data.Audio.TargetSampleRate48 := 192000;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, 1);
  try
    ChooseResampleRate(96000, F);
    AssertTrue('The answer is at work', AppSettings.Data.Audio.ResamplePCM);
    AssertEquals(96000, AppSettings.Data.Audio.TargetSampleRate48);
    PrefsStoreValues(F);
    AssertTrue('Resampling is still on after OK', AppSettings.Data.Audio.ResamplePCM);
    AssertEquals('The chosen rate is still the target after OK', 96000, AppSettings.Data.Audio.TargetSampleRate48);
    AssertEquals('The other family keeps its rate', 176400, AppSettings.Data.Audio.TargetSampleRate44);

    // an answer for the other family, in the same open dialog
    ChooseResampleRate(88200, F);
    PrefsStoreValues(F);
    AssertEquals(88200, AppSettings.Data.Audio.TargetSampleRate44);
    AssertEquals(96000, AppSettings.Data.Audio.TargetSampleRate48);
  finally
    F.Free;
    Folders.Free;
  end;
end;

var
  ResetAsked: string;

function AnswerReset(const AQuestion: string): Boolean;
begin
  ResetAsked := AQuestion;
  Result := True;
end;

type
  TOpenAuControl = class(TAuControl);

{ the first control of class AClass in the window that is on the page shown }
function OnThePage(AForm: TAuForm; AClass: TControlClass): TControl;

  function Look(P: TWinControl): TControl;
  var
    I: Integer;
  begin
    Result := nil;
    for I := 0 to P.ControlCount - 1 do
    begin
      if not P.Controls[I].Visible then Continue;
      if P.Controls[I] is AClass then Exit(P.Controls[I]);
      if P.Controls[I] is TWinControl then Result := Look(TWinControl(P.Controls[I]));
      if Result <> nil then Exit;
    end;
  end;

begin
  Result := Look(AForm);
end;

{ The page list's frame can be on another page than the one shown (Ctrl and an
  arrow in a list of several choices; a click below its last row takes the mark
  away): Reset this page is about the page that is seen }
procedure TTestPrefsOpen.ResetMeansThePageShown;
var
  Folders: TStringList;
  F: TAuForm;
  Nav: TAuListView;
  K: Word;
begin
  AppSettings.Data.Audio.Deemphasis := False;
  AppSettings.Data.WatchFolders := not AppSettings.DefaultData.WatchFolders;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_OUTPUT);
  PrefsAskReset := @AnswerReset;
  try
    Nav := OnThePage(F, TAuListView) as TAuListView;
    AssertEquals('The page list', PREFS_PAGE_COUNT, Nav.RowCount);
    { below the last name }
    Nav.ClearSelection;
    Nav.OnSelChange(Nav);
    AssertEquals('The page stays', PREFS_OUTPUT, PrefsPageShown(F));
    AssertTrue('and its mark too', Nav.Selected[PREFS_OUTPUT]);
    { the frame on another row }
    Nav.MultiSelect := True;
    K := VK_HOME;
    TOpenAuControl(TAuControl(Nav)).KeyDown(K, [ssCtrl]);
    AssertEquals(0, Nav.FocusedRow);
    AssertEquals(PREFS_OUTPUT, PrefsPageShown(F));
    PrefsClickReset(F);
    AssertTrue('Asked about Output: ' + ResetAsked, Pos('"Output"', ResetAsked) > 0);
    PrefsStoreValues(F);
    AssertTrue('Output is reset', AppSettings.Data.Audio.Deemphasis);
    AssertTrue('Library is not', AppSettings.Data.WatchFolders <> AppSettings.DefaultData.WatchFolders);
  finally
    PrefsAskReset := nil;
    F.Free;
    Folders.Free;
  end;
end;

{ What CopyPageDefaults leaves alone is named in the question }
procedure TTestPrefsOpen.TheResetQuestionSaysWhatIsKept;
begin
  AssertTrue(Pos('Lock volume to 100%', PageResetKeeps(PREFS_VOLUME)) > 0);
  AssertTrue(Pos('device', PageResetKeeps(PREFS_OUTPUT)) > 0);
  AssertTrue(Pos('folders', PageResetKeeps(PREFS_LIBRARY)) > 0);
  AssertTrue(Pos('Last.fm', PageResetKeeps(PREFS_NETWORK)) > 0);
  AssertTrue(Pos('code', PageResetKeeps(PREFS_REMOTE)) > 0);
  AssertEquals('', PageResetKeeps(PREFS_PLAYLISTS));
  AssertEquals('', PageResetKeeps(PREFS_APPEARANCE));
end;

procedure TTestPrefsOpen.ApplyShowsTheNumberThatIsStored;
var
  Folders: TStringList;
  F: TAuForm;
  E: TAuEdit;
begin
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_REMOTE);
  try
    E := OnThePage(F, TAuEdit) as TAuEdit;
    AssertTrue('A number field', (E <> nil) and E.Spin);
    E.Text := '1';
    PrefsClickApply(F, nil, nil);
    AssertEquals('The field shows the port that is stored', IntToStr(AppSettings.Data.RemotePort), E.Text);
    AssertTrue('not the one typed', E.Text <> '1');
  finally
    F.Free;
    Folders.Free;
  end;
end;

{ where every control below P is, and whether it is there }
function Places(P: TWinControl; const APath: string): string;
var
  I: Integer;
  C: TControl;
begin
  Result := '';
  for I := 0 to P.ControlCount - 1 do
  begin
    C := P.Controls[I];
    Result := Result + Format('%s%d %s %d,%d %dx%d %d', [APath, I, C.ClassName, C.Left, C.Top, C.Width, C.Height,
      Ord(C.Visible)]) + LineEnding;
    if C is TWinControl then Result := Result + Places(TWinControl(C), APath + IntToStr(I) + '.');
  end;
end;

{ the same line of Places, each number within one pixel (rounding) }
function NearlySame(const A, B: string): Boolean;
var
  X, Y: TStringList;
  I, M, N: Integer;
begin
  X := TStringList.Create;
  Y := TStringList.Create;
  try
    ExtractStrings([' ', ',', 'x'], [], PChar(A), X);
    ExtractStrings([' ', ',', 'x'], [], PChar(B), Y);
    Result := X.Count = Y.Count;
    for I := 0 to X.Count - 1 do
    begin
      if not Result then Exit;
      if X[I] = Y[I] then Continue;
      Result := TryStrToInt(X[I], M) and TryStrToInt(Y[I], N) and (Abs(M - N) <= 1);
    end;
  finally
    X.Free;
    Y.Free;
  end;
end;

{ A text size (or a font) changed while the window is open: every row then has
  the place and the height of a window that is opened with it }
procedure TTestPrefsOpen.AnotherTextSizeMakesRoomForTheTexts;
var
  Folders: TStringList;
  Kept: Single;
  KeptFont, KeptDpi, Dpi, KeptAccent: Integer;
  KeptMode: TAuThemeMode;

  procedure Compare(AScale: Single; AFont: Integer; APage: Integer);
  var
    F, Fresh: TAuForm;
    A, B: TStringList;
    I, Had, Wants: Integer;
  begin
    CurDpi := Dpi;
    FontScale := 1.0;
    UIFontKind := 0;
    F := CreatePrefsForm(nil, Folders, APage);
    Fresh := nil;
    A := TStringList.Create;
    B := TStringList.Create;
    try
      FontScale := AScale;
      UIFontKind := AFont;
      RelayoutAllForms;
      A.Text := Places(F, '');
      Fresh := CreatePrefsForm(nil, Folders, APage);
      B.Text := Places(Fresh, '');
      AssertEquals('The same controls', B.Count, A.Count);
      AssertFalse('The row of the custom colour stays hidden', PrefsHueRowShown(F, Had));
      PrefsHueRowShown(Fresh, Wants);
      AssertEquals('The height of the colours tab', Wants, Had);
      for I := 0 to B.Count - 1 do
        if not NearlySame(A[I], B[I]) then AssertEquals(Format('%d dpi, text size %.2f, font %d, page %d', [Dpi, AScale, AFont, APage]), B[I], A[I]);
    finally
      A.Free;
      B.Free;
      Fresh.Free;
      F.Free;
    end;
  end;

begin
  KeptMode := ThemeMode;
  KeptAccent := AccentIndex;
  SetTheme(tmDark, 0);
  Kept := FontScale;
  KeptFont := UIFontKind;
  KeptDpi := CurDpi;
  Folders := TStringList.Create;
  try
    for Dpi in [96, 120, 144] do
    begin
      Compare(1.15, 0, PREFS_LIBRARY);
      Compare(1.3, 0, PREFS_OUTPUT);
      Compare(0.9, 0, PREFS_SYSTEM);
      Compare(1.0, 1, PREFS_NETWORK);
    end;
  finally
    FontScale := Kept;
    UIFontKind := KeptFont;
    CurDpi := KeptDpi;
    SetTheme(KeptMode, KeptAccent);
    RelayoutAllForms;
    Folders.Free;
  end;
end;

{ The Tab key goes through every page and every tab as it is read: from the
  top to the bottom, in one line from the left to the right, and the buttons at
  the bottom last. With everything switched on, so that a control that is
  greyed or hidden today is looked at too. }
procedure TTestPrefsOpen.TheTabKeyReadsEveryPageFromTheTop;
var
  Folders, Ids: TStringList;
  F: TAuForm;
  P, I, N, Seen: Integer;
  L: TFPList;

  procedure Enable(C: TWinControl);
  var
    J: Integer;
  begin
    for J := 0 to C.ControlCount - 1 do
    begin
      C.Controls[J].Enabled := True;
      if C.Controls[J] is TWinControl then Enable(TWinControl(C.Controls[J]));
    end;
  end;

  function PlaceOf(C: TControl): TRect;
  var
    W: TWinControl;
  begin
    Result := C.BoundsRect;
    W := C.Parent;
    while (W <> nil) and (W <> F) do
    begin
      Types.OffsetRect(Result, W.Left, W.Top);
      W := W.Parent;
    end;
  end;

  { on the page, not beside or below it }
  function OnPage(C: TControl): Boolean;
  begin
    while (C <> nil) and not (C is TAuScrollBox) do C := C.Parent;
    Result := C <> nil;
  end;

  { the Tab key stops there: not on a hidden page }
  function Reached(C: TWinControl): Boolean;
  begin
    Result := C.TabStop;
    while Result and (C <> nil) and (C <> F) do
    begin
      Result := C.Visible and C.Enabled;
      C := C.Parent;
    end;
  end;

  procedure Walk(const AWhere: string);
  var
    K: Integer;
    A, B: TRect;
    Bar: string;
  begin
    Bar := '';
    L.Clear;
    F.GetTabOrderList(L);
    for K := L.Count - 1 downto 0 do
      if not Reached(TWinControl(L[K])) then L.Delete(K);
    for K := 0 to Min(3, L.Count - 1) do Bar := Bar + TControl(L[K]).ClassName + ' ';
    AssertTrue(AWhere + ': the page list first: ' + Bar, TObject(L[0]) is TAuListView);
    Bar := '';
    AssertTrue(AWhere + ': something on the page', L.Count > 4);
    for K := 1 to L.Count - 5 do
    begin
      AssertTrue(AWhere + ': the page before the bottom line', OnPage(TControl(L[K])));
      if K = 1 then Continue;
      A := PlaceOf(TControl(L[K - 1]));
      B := PlaceOf(TControl(L[K]));
      AssertTrue(Format('%s: %s at %d,%d after %s at %d,%d', [AWhere, TControl(L[K]).ClassName, B.Left, B.Top,
        TControl(L[K - 1]).ClassName, A.Left, A.Top]), (B.Top >= A.Bottom) or ((B.Left >= A.Right) and (B.Bottom > A.Top)));
    end;
    Bar := '';
    for K := L.Count - 4 to L.Count - 1 do Bar := Bar + TAuButton(L[K]).Caption + ' ';
    AssertEquals(AWhere + ': the end', 'Reset this page Apply Cancel OK ', Bar);
    Inc(Seen, L.Count);
  end;

begin
  Folders := TStringList.Create;
  Ids := TStringList.Create;
  L := TFPList.Create;
  Seen := 0;
  try
    for P := 0 to PREFS_PAGE_COUNT - 1 do
    begin
      F := CreatePrefsForm(nil, Folders, P);
      try
        Ids.CommaText := PrefsTabsOfPage(F, P);
        N := Max(1, Ids.Count);
        for I := 0 to N - 1 do
        begin
          if I < Ids.Count then PrefsShowTab(F, Ids[I]);
          if P = PREFS_APPEARANCE then PrefsPickAccent(F, ACCENT_CUSTOM);
          Enable(F);
          Walk(Format('Page %d, tab %d', [P, I]));
        end;
      finally
        F.Free;
      end;
    end;
    AssertTrue('Controls seen: ' + IntToStr(Seen), Seen > 160);
  finally
    L.Free;
    Ids.Free;
    Folders.Free;
    SetTheme(tmDark, 0);
  end;
end;

procedure TTestPrefsOpen.LooksShown;
begin
  Inc(FLooks);
end;

{ every control of the tabs of page APage, changed by one step. ACount: ALooks^
  after each of them }
function ChangeEverything(AForm: TAuForm; APage: Integer; AClasses: TStrings; ACount: TStrings = nil;
  ALooks: PInteger = nil): Integer;
var
  Ids: TStringList;
  I, N: Integer;

  procedure Change(P: TWinControl);
  var
    J: Integer;
    C: TControl;
    Done: Boolean;
  begin
    for J := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[J];
      if not C.Visible then Continue;
      Done := True;
      if C is TAuSwitch then TAuSwitch(C).Checked := not TAuSwitch(C).Checked
      else if C is TAuCombo then
      begin
        if TAuCombo(C).ItemIndex > 0 then TAuCombo(C).ItemIndex := 0 else TAuCombo(C).ItemIndex := 1;
      end
      else if C is TAuSegmented then
      begin
        if TAuSegmented(C).ItemIndex > 0 then TAuSegmented(C).ItemIndex := 0 else TAuSegmented(C).ItemIndex := 1;
      end
      else if C is TAuEdit then
      begin
        if TAuEdit(C).Spin then
        begin
          TAuEdit(C).Value := TAuEdit(C).Value + 1;
          TAuEdit(C).OnChange(C);
        end
        else Done := False;
      end
      else if C is TLayoutPicker then
      begin
        TLayoutPicker(C).Layout := (TLayoutPicker(C).Layout + 1) mod 3;
      end
      else
      begin
        Done := False;
        if C is TWinControl then Change(TWinControl(C));
      end;
      if Done then AClasses.Add(C.ClassName);
      if Done and (ACount <> nil) then ACount.Add(IntToStr(ALooks^));
    end;
  end;

begin
  Ids := TStringList.Create;
  try
    Ids.CommaText := PrefsTabsOfPage(AForm, APage);
    N := AClasses.Count;
    for I := 0 to Max(1, Ids.Count) - 1 do
    begin
      if I < Ids.Count then
      begin
        if Ids[I] = TAB_COLOURS then Continue;     // these have tests of their own
        PrefsShowTab(AForm, Ids[I]);
      end;
      Change(OnThePage(AForm, TAuScrollBox) as TWinControl);
    end;
    Result := AClasses.Count - N;
  finally
    Ids.Free;
  end;
end;

{ All settings of Appearance are in AppSettings.Data as soon as they are
  chosen, and each choice is handed over once }
procedure TTestPrefsOpen.EveryLookIsShownAtOnce;
var
  Folders, Seen, Counts: TStringList;
  F: TAuForm;
  D: TAppSettingsData;
  N: Integer;
begin
  D := AppSettings.Data;
  Folders := TStringList.Create;
  Seen := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    PrefsSetOnLooks(F, @LooksShown);
    FLooks := 0;
    Counts := TStringList.Create;
    try
      N := ChangeEverything(F, PREFS_APPEARANCE, Seen, Counts, @FLooks);
      AssertEquals('The settings of the two tabs: ' + Seen.CommaText, 11, N);
      AssertEquals('Each one shown once', '1,2,3,4,5,6,7,8,9,10,11', Counts.CommaText);
    finally
      Counts.Free;
    end;
    AssertTrue('Main window', D.WindowLayout <> AppSettings.Data.WindowLayout);
    AssertTrue('Rounded panes', D.FloatingCards <> AppSettings.Data.FloatingCards);
    AssertTrue('Library as a rail', D.LibraryRail <> AppSettings.Data.LibraryRail);
    AssertTrue('Meter', (D.ShowPeakmeter <> AppSettings.Data.ShowPeakmeter) or (D.MeterSpectrum <> AppSettings.Data.MeterSpectrum));
    AssertTrue('Waveform', D.WaveformSeekBar <> AppSettings.Data.WaveformSeekBar);
    AssertTrue('Font', D.UIFont <> AppSettings.Data.UIFont);
    AssertTrue('Text size', D.UIFontSize <> AppSettings.Data.UIFontSize);
    AssertTrue('Compact rows', D.CompactRows <> AppSettings.Data.CompactRows);
    AssertTrue('Library text size', D.LibraryFontSize <> AppSettings.Data.LibraryFontSize);
    AssertTrue('Playlist text size', D.PlayListFontSize <> AppSettings.Data.PlayListFontSize);
    AssertTrue('Album tile size', D.LibraryTileSize <> AppSettings.Data.LibraryTileSize);
  finally
    F.Free;
    Seen.Free;
    Folders.Free;
    SetUIFont(FKept.UIFont);
  end;
end;

procedure TTestPrefsOpen.AResetOfTheLooksIsShownOnce;
var
  Folders, Seen: TStringList;
  F: TAuForm;
  Def, Want: TAppSettingsData;
begin
  Def := AppSettings.DefaultData;
  Folders := TStringList.Create;
  Seen := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  PrefsAskReset := @AnswerReset;
  try
    PrefsSetOnLooks(F, @LooksShown);
    ChangeEverything(F, PREFS_APPEARANCE, Seen);
    FLooks := 0;
    PrefsClickReset(F);
    AssertEquals('Shown once', 1, FLooks);
    AssertTrue('The question says so: ' + ResetAsked, Pos('shown at once', ResetAsked) > 0);
    AssertEquals('and not that it waits', 0, Pos('until OK', ResetAsked));
    Want := AppSettings.Data;
    CopyAppearance(Def, Want);
    AssertEquals('Text size', Want.UIFontSize, AppSettings.Data.UIFontSize);
    AssertEquals('Layout', Want.WindowLayout, AppSettings.Data.WindowLayout);
    AssertEquals('Rounded panes', Want.FloatingCards, AppSettings.Data.FloatingCards);
    AssertEquals('Playlist text size', Want.PlayListFontSize, AppSettings.Data.PlayListFontSize);
  finally
    PrefsAskReset := nil;
    F.Free;
    Seen.Free;
    Folders.Free;
    SetUIFont(FKept.UIFont);
  end;
end;

{ what is changed on another page is not in the settings before Apply, and
  neither is it when a look is chosen after it }
procedure TTestPrefsOpen.TheOtherPagesWaitForApply;
var
  Folders, Seen: TStringList;
  F: TAuForm;
  D: TAppSettingsData;
  P: Integer;
begin
  Folders := TStringList.Create;
  Seen := TStringList.Create;
  D := AppSettings.Data;
  try
    for P in [PREFS_LIBRARY, PREFS_PLAYLISTS, PREFS_OUTPUT, PREFS_DSD, PREFS_RESAMPLER, PREFS_VOLUME, PREFS_SYSTEM] do
    begin
      F := CreatePrefsForm(nil, Folders, P);
      try
        PrefsSetOnLooks(F, @LooksShown);
        FLooks := 0;
        AssertTrue('Settings changed', ChangeEverything(F, P, Seen) > 1);
        AssertEquals(Format('Page %d shows nothing at once', [P]), 0, FLooks);
        PrefsLookChosen(F);
        AssertEquals(1, FLooks);
        AssertEquals('Watching', D.WatchFolders, AppSettings.Data.WatchFolders);
        AssertEquals('Grouping', D.DefaultGroupingMode, AppSettings.Data.DefaultGroupingMode);
        AssertEquals('Output interface', D.OutputApi, AppSettings.Data.OutputApi);
        AssertEquals('PCM buffer', D.Audio.PCMBufferMs, AppSettings.Data.Audio.PCMBufferMs);
        AssertEquals('DSD natively', D.Audio.UseDoP, AppSettings.Data.Audio.UseDoP);
        AssertEquals('Resampling', D.Audio.ResamplePCM, AppSettings.Data.Audio.ResamplePCM);
        AssertEquals('Volume lock', D.Audio.VolumeLocked, AppSettings.Data.Audio.VolumeLocked);
        AssertEquals('Animations', D.Animations, AppSettings.Data.Animations);
      finally
        F.Free;
      end;
    end;
    AssertTrue(Pos('until OK or Apply', PageResetWhen(PREFS_OUTPUT)) > 0);
  finally
    Seen.Free;
    Folders.Free;
  end;
end;

{ "1" on the way to "14" is out of range: it would show the smallest text for
  a moment }
procedure TTestPrefsOpen.ANumberBeingTypedIsNoLook;
var
  Folders: TStringList;
  F: TAuForm;
  E: TAuEdit;
begin
  AppSettings.Data.LibraryFontSize := 12;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    PrefsSetOnLooks(F, @LooksShown);
    PrefsShowTab(F, TAB_SIZES);
    E := OnThePage(F, TAuEdit) as TAuEdit;
    FLooks := 0;
    E.Text := '1';
    E.OnChange(E);
    AssertEquals('1', 0, FLooks);
    E.Text := '';
    E.OnChange(E);
    AssertEquals('nothing', 0, FLooks);
    AssertEquals(12, AppSettings.Data.LibraryFontSize);
    E.Text := '14';
    E.OnChange(E);
    AssertEquals('14', 1, FLooks);
    AssertEquals(14, AppSettings.Data.LibraryFontSize);
  finally
    F.Free;
    Folders.Free;
  end;
end;

{ A preview is saved from Apply on, and what comes after it is a preview again }
procedure TTestPrefsOpen.ApplyKeepsTheLooksThatWereShown;
var
  Folders: TStringList;
  F: TAuForm;
  E: TAuEdit;
begin
  AppSettings.Data.LibraryFontSize := 12;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AppSettings.HoldAppearance;
    PrefsSetOnLooks(F, @LooksShown);
    PrefsShowTab(F, TAB_SIZES);
    E := OnThePage(F, TAuEdit) as TAuEdit;
    E.Value := 14;
    E.OnChange(E);
    PrefsClickApply(F, nil, nil);
    E.Value := 16;
    E.OnChange(E);
    AssertEquals('Shown', 16, AppSettings.Data.LibraryFontSize);
    FLooks := 0;
    PrefsLooksBack(F);
    AssertEquals('Cancel: as applied', 14, AppSettings.Data.LibraryFontSize);
    AssertEquals('and shown', 1, FLooks);
  finally
    AppSettings.EndAppearance(True);
    F.Free;
    Folders.Free;
  end;
end;

{ the roles and borders of the window's parts }
function PartsOf(P: TWinControl; ADepth: Integer): string;
var
  I: Integer;
  C: TControl;
begin
  Result := '';
  for I := 0 to P.ControlCount - 1 do
  begin
    C := P.Controls[I];
    if C is TAuControl then Result := Result + Format('%d %s %d %d'#10, [ADepth, C.ClassName, Ord(TAuControl(C).BackRole),
      C.BorderSpacing.Around]);
    if C is TAuPanel then Result := Result + BoolToStr(TAuPanel(C).Card, 'card', 'plain') + #10;
    if (C is TWinControl) and (ADepth < 3) then Result := Result + PartsOf(TWinControl(C), ADepth + 1);
  end;
end;

{ Rounded panes switched while the window is open: it then is as one that is
  opened with them, and back }
procedure TTestPrefsOpen.TheWindowTakesOverRoundedPanes;
var
  Folders: TStringList;
  F: TAuForm;
  Was: Boolean;
  Plain, Cards, Now_: string;

  function Opened(ACards: Boolean): string;
  var
    G: TAuForm;
  begin
    CardsOn := ACards;
    G := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
    Result := PartsOf(G, 0);
    G.Free;
  end;

begin
  Was := CardsOn;
  Folders := TStringList.Create;
  F := nil;
  try
    Plain := Opened(False);
    Cards := Opened(True);
    AssertTrue('They differ', Plain <> Cards);
    F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
    PrefsSetOnLooks(F, @LooksShown);
    CardsOn := False;                  // the main window has taken it over
    PrefsLookChosen(F);
    Now_ := PartsOf(F, 0);
    AssertEquals('Switched off', Plain, Now_);
    CardsOn := True;
    PrefsLookChosen(F);
    AssertEquals('and on', Cards, PartsOf(F, 0));
  finally
    CardsOn := Was;
    F.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsOpen.ADeviceSwitchedOnLaterIsInTheListThatOpens;
var
  Folders: TStringList;
  F: TAuForm;
  C: TAuCombo;
begin
  AppSettings.Data.OutputApi := 0;
  AppSettings.Data.WasapiDeviceID := '{a device that is not there}';
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_OUTPUT);
  try
    C := OnThePage(F, TAuCombo) as TAuCombo;
    AssertTrue('Not in the list yet', C.Items.IndexOf('USB Audio DAC') < 0);
    C.OnDropDown(C);
    PrefsStoreValues(F);
    AssertEquals('Looking at the list changes nothing', '{a device that is not there}', AppSettings.Data.WasapiDeviceID);
    { from here on the PC has this device }
    PrefsDemoDevices := True;
    C.OnDropDown(C);
    AssertTrue('The list that opens has it', C.Items.IndexOf('USB Audio DAC') >= 0);
    C.SelectText('USB Audio DAC');
    PrefsStoreValues(F);
    AssertEquals('It can be chosen', 'demo', AppSettings.Data.WasapiDeviceID);
  finally
    PrefsDemoDevices := False;
    F.Free;
    Folders.Free;
  end;
end;

{ the switch De-emphasis shows the setting and OK keeps what it shows }
procedure TTestPrefsOpen.TheDeemphasisSwitchIsShownAndStored;
var
  Folders: TStringList;
  F: TAuForm;
  V: Boolean;
  A, B: TManagerConfig;
begin
  A := Default(TManagerConfig);
  B := A;
  B.Deemphasis := True;
  AssertTrue('A change starts the playing track again', PlaybackRestartNeeded(A, B));
  for V in [False, True] do
  begin
    AppSettings.Data.Audio.Deemphasis := V;
    Folders := TStringList.Create;
    F := CreatePrefsForm(nil, Folders, 1);
    try
      AppSettings.Data.Audio.Deemphasis := not V;
      PrefsStoreValues(F);
      AssertEquals('OK writes what the switch shows', V, AppSettings.Data.Audio.Deemphasis);
    finally
      F.Free;
      Folders.Free;
    end;
  end;
end;

{ Preferences writes every setting from its controls: opened and closed with
  OK, it must leave each of them as it was, whichever of its values it has
  (a control that cannot show a value would put another one in its place).
  Also a device that is not there now. The theme, its colours and the font
  are left out: the dialog shows those at work, not the stored ones. }
procedure TTestPrefsOpen.OkKeepsEverySettingThatWasNotTouched;
var
  Dir: string;

  function Written(const D: TAppSettingsData; const AName: string): string;
  var
    S: TAppSettings;
    L: TStringList;
  begin
    S := TAppSettings.CreateFor(Dir + AName);
    L := TStringList.Create;
    try
      S.Load;
      S.Data := D;
      AssertTrue(S.SaveValues);
      L.LoadFromFile(Dir + AName);
      Result := L.Text;
    finally
      L.Free;
      S.Free;
    end;
  end;

  function Differences(const A, B: string): string;
  var
    LA, LB: TStringList;
    I: Integer;
  begin
    Result := '';
    LA := TStringList.Create;
    LB := TStringList.Create;
    try
      LA.Text := A;
      LB.Text := B;
      if LA.Count <> LB.Count then Exit('other lines');
      for I := 0 to LA.Count - 1 do
        if LA[I] <> LB[I] then Result := Result + LA[I] + ' -> ' + LB[I] + '; ';
    finally
      LB.Free;
      LA.Free;
    end;
  end;

  function Opt(const AOpts: array of TFormatDef; ARound: Integer): Integer;
  begin
    Result := StrToIntDef(AOpts[ARound mod Length(AOpts)].DataStr, 0);
  end;

const
  ROUNDS = 24;
var
  R: Integer;
  D: TAppSettingsData;
  Before, After, Bad, Diff: string;
  Folders: TStringList;
  F: TAuForm;
begin
  Dir := CreateTestDir;
  Folders := TStringList.Create;
  Bad := '';
  try
    for R := 0 to ROUNDS - 1 do
    begin
      D := FKept;
      D.ThemeMode := Ord(ThemeMode);
      D.DarkMode := ThemeIsDark;
      D.Accent := AccentIndex;
      D.AccentHue := AccentHue;
      D.ColourProfile := ColourProfile;
      D.UIFont := UIFontKind;
      D.WatchFolders := Odd(R);
      D.AutoRescanLibrary := Odd(R div 2);
      D.ReadCueFiles := Odd(R);
      D.CueCodePage := Opt(CUE_CODE_PAGE_OPTIONS, R);
      D.DoubleClickAction := Opt(DBLCLICK_OPTIONS, R);
      D.AccordionEnabled := Odd(R div 2);
      D.CursorFollowsPlayback := Odd(R);
      D.StickyHeaders := Odd(R div 2);
      D.CompactRows := Odd(R);
      D.WindowLayout := R mod 3;
      D.FloatingCards := Odd(R div 2);
      D.LibraryRail := Odd(R);
      D.OutputApi := R mod 2;
      D.WasapiDeviceID := '{a device that is not there}';
      D.AsioDriverID := '{a driver that is not there}';
      D.Audio.UseDoP := Odd(R);
      D.Audio.DsdLowPassFilter := Odd(R div 2);
      D.Audio.DsdToPcmGain := Opt(DSD_GAIN_OPTIONS, R);
      D.Audio.PCMBufferMs := Opt(BUFFER_SIZE_OPTIONS, R);
      D.Audio.StartSilenceMs := Opt(START_SILENCE_OPTIONS, R);
      D.Audio.Deemphasis := Odd(R);
      D.Audio.DSDBufferMs := Opt(BUFFER_SIZE_OPTIONS, R + 1);
      D.Audio.ResamplePCM := Odd(R div 2);
      D.Audio.TargetSampleRate44 := Opt(TARGET_RATE_44_OPTIONS, R);
      D.Audio.TargetSampleRate48 := Opt(TARGET_RATE_48_OPTIONS, R);
      D.Audio.BypassThreshold := Opt(BYPASS_THRESH_OPTIONS, R);
      D.Audio.DisableResampleForDSD := Odd(R);
      D.Audio.ResampleQuality := Opt(RESAMPLE_QUAL_OPTIONS, R);
      D.Audio.UpsamplePhase := Opt(PHASE_OPTIONS, R);
      D.Audio.DownsamplePhase := Opt(PHASE_OPTIONS, R + 1);
      D.Audio.ResampleBandWidthIndex := R mod Length(BANDWIDTH_OPTIONS);
      D.Audio.ResampleAntiAliasIndex := R mod Length(ANTI_ALIAS_OPTIONS);
      D.Audio.VolumeLocked := Odd(R);
      D.Audio.ReplayGainMode := Opt(REPLAYGAIN_OPTIONS, R);
      D.Audio.AutoHeadroom := R mod 4 = 0;
      D.Audio.PreampDB := 0;
      if not D.Audio.AutoHeadroom then D.Audio.PreampDB := Opt(PREAMP_DB_OPTIONS, R);
      D.Audio.EnableSoftClipping := Odd(R div 2);
      D.UIFontSize := 90 + 10 * (R mod 4);
      D.LibraryFontSize := FONT_MAIN_MINSIZE + R mod (FONT_MAIN_MAXSIZE - FONT_MAIN_MINSIZE + 1);
      D.PlaylistFontSize := FONT_MAIN_MAXSIZE - R mod (FONT_MAIN_MAXSIZE - FONT_MAIN_MINSIZE + 1);
      D.LibraryTileSize := R mod 4;
      D.DefaultGroupingMode := Opt(GROUPING_MODE_OPTIONS, R);
      D.DefaultHeaderFormat := FMT_QUICK_HEADER[R mod 4];
      D.DefaultTrackFormat := FMT_QUICK_TRACK[R mod 4];
      D.ShowLibArtist := Odd(R);
      D.ShowLibComposer := Odd(R div 2);
      D.ShowLibAlbum := Odd(R);
      D.ShowLibGenre := Odd(R div 2);
      D.ShowPeakmeter := R mod 3 > 0;
      D.MeterSpectrum := R mod 3 = 2;
      D.WaveformSeekBar := Odd(R);
      D.Audio.OptimizeAffinity := Odd(R);
      D.Audio.EnableMMCSS := Odd(R div 2);
      D.Audio.UseHighResTimer := Odd(R);
      D.Audio.KeepDrivesAwake := Odd(R div 2);
      D.Animations := Odd(R);
      D.GpuPaint := Odd(R div 2);
      D.RGScanThreads := Opt(RG_THREADS_OPTIONS, R);
      D.BackupData := Odd(R);
      D.CheckUpdatesAtStart := Odd(R div 2);
      D.LastFmApiKey := '0123456789abcdef0123456789abcdef';
      D.ArtistInfoLanguage := ARTIST_LANG_OPTIONS[R mod Length(ARTIST_LANG_OPTIONS)].DataStr;
      D.RemoteEnabled := Odd(R);
      D.RemotePort := 8080 + R;
      Before := Written(D, 'Before.ini');
      AppSettings.Data := D;
      F := CreatePrefsForm(nil, Folders, R mod 11);
      try
        PrefsStoreValues(F);
      finally
        F.Free;
      end;
      After := Written(AppSettings.Data, 'After.ini');
      Diff := Differences(Before, After);
      if Diff <> '' then Bad := Bad + IntToStr(R) + ': ' + Diff + sLineBreak;
    end;
    AssertEquals('OK without a change', '', Bad);
  finally
    Folders.Free;
    RemoveTestTree(Dir);
  end;
end;

procedure TTestPrefsFolders.WhichFoldersAListTakesOut;

  function Gone(const AStored, AEdited: array of string): string;
  var
    A, B: TStringList;
    I: Integer;
  begin
    A := TStringList.Create;
    B := TStringList.Create;
    try
      for I := 0 to High(AStored) do A.Add(AStored[I]);
      for I := 0 to High(AEdited) do B.Add(AEdited[I]);
      Result := StringReplace(FoldersTakenOut(A, B), sLineBreak, '|', [rfReplaceAll]);
    finally
      B.Free;
      A.Free;
    end;
  end;

begin
  AssertEquals('The same list', '', Gone(['M:\Music', 'N:\Classical'], ['M:\Music', 'N:\Classical']));
  AssertEquals('A folder more', '', Gone(['M:\Music'], ['M:\Music', 'N:\Classical']));
  AssertEquals('One removed', 'N:\Classical', Gone(['M:\Music', 'N:\Classical'], ['M:\Music']));
  AssertEquals('All removed', 'M:\Music|N:\Classical', Gone(['M:\Music', 'N:\Classical'], []));
  AssertEquals('Taken over by the folder above it', '', Gone(['M:\Music\Jazz', 'M:\Music\Rock'], ['m:\music']));
  AssertEquals('A name that only begins the same', 'M:\Music', Gone(['M:\Music'], ['M:\Mus']));
  AssertEquals('Replaced by a folder inside it', 'M:\Music', Gone(['M:\Music'], ['M:\Music\Jazz']));
end;

{ A folder is taken off the list in the dialog, then Scan now is clicked:
  answered with no, nothing is applied and nothing scanned - Cancel then
  leaves the library with both folders. A list that only adds is not asked
  about. }
procedure TTestPrefsFolders.ScanAsksBeforeAFolderLeavesTheLibrary;
begin
  TakeOutAnswer := False;
  ClickScanWith(['M:\Music']);
  AssertEquals('Asked about the folder that would leave', 'N:\Classical', TakeOutAsked);
  AssertEquals('Both folders are still stored', 'M:\Music|N:\Classical', StoredFolders);
  AssertEquals('No scan', 0, FScans);

  TakeOutAsked := '';
  ClickScanWith(['M:\Music', 'N:\Classical', 'O:\New']);
  AssertEquals('A list that only adds is not asked about', '', TakeOutAsked);
  AssertEquals('M:\Music|N:\Classical|O:\New', StoredFolders);
  AssertEquals(1, FScans);

  TakeOutAnswer := True;
  ClickScanWith(['M:\Music']);
  AssertEquals('N:\Classical' + sLineBreak + 'O:\New', TakeOutAsked);
  AssertEquals('Answered with yes: applied', 'M:\Music', StoredFolders);
  AssertEquals(2, FScans);
end;

procedure TTestPrefsFolders.ApplyFolders(AFolders: TStrings);
begin
  TakeFolders(AFolders, False);
end;

procedure TTestPrefsFolders.OkAndApplyAskBeforeAFolderLeavesTheLibrary;
var
  SL: TStringList;
  F: TAuForm;
begin
  SL := TStringList.Create;
  F := nil;
  try
    SL.Add('M:\Music');
    F := CreatePrefsForm(nil, SL, 0);
    TakeOutAnswer := False;
    AssertFalse('No: the window stays open', PrefsMayClose(F, FLib));
    AssertEquals('Asked about the folder that would leave', 'N:\Classical', TakeOutAsked);
    PrefsClickApply(F, FLib, @ApplyFolders);
    AssertEquals('No: nothing is applied', 'M:\Music|N:\Classical', StoredFolders);
    TakeOutAsked := '';
    F.ModalResult := mrCancel;
    AssertTrue('Cancel closes the window', F.CloseQuery);
    AssertEquals('and asks nothing', '', TakeOutAsked);
    TakeOutAnswer := True;
    AssertTrue('Yes: OK closes the window', PrefsMayClose(F, FLib));
    PrefsClickApply(F, FLib, @ApplyFolders);
    AssertEquals('M:\Music', StoredFolders);
    TakeOutAsked := '';
    AssertTrue(PrefsMayClose(F, FLib));
    AssertEquals('Applied: not asked again by OK', '', TakeOutAsked);
    FreeAndNil(F);
    SL.Add('O:\New');
    F := CreatePrefsForm(nil, SL, 0);
    AssertTrue(PrefsMayClose(F, FLib));
    AssertEquals('A list that only adds is not asked about', '', TakeOutAsked);
  finally
    F.Free;
    SL.Free;
  end;
end;

{ ---- window positions ---- }

const
  { a 1920 x 1080 screen with a 40 pixel taskbar at the bottom }
  FULL_HD: TRect = (Left: 0; Top: 0; Right: 1920; Bottom: 1040);
  { a higher monitor to the right of it, its top 360 pixels above }
  TALL_RIGHT: TRect = (Left: 1920; Top: -360; Right: 4480; Bottom: 1040);
  { a monitor to the left of the primary one }
  LEFT_OF: TRect = (Left: -1920; Top: 0; Right: 0; Bottom: 1040);

function TTestWindowFit.Fit(const AAreas: array of TRect; L, T, W, H: Integer): string;
begin
  FitWindowToWorkAreas(AAreas, L, T, W, H);
  Result := Format('%d,%d %dx%d', [L, T, W, H]);
end;

procedure TTestWindowFit.AWindowInsideIsLeftAlone;
begin
  AssertEquals('100,80 1200x800', Fit([FULL_HD], 100, 80, 1200, 800));
  AssertEquals('filling the work area', '0,0 1920x1040', Fit([FULL_HD], 0, 0, 1920, 1040));
  AssertEquals('on the second monitor', '2000,-300 1200x800', Fit([FULL_HD, TALL_RIGHT], 2000, -300, 1200, 800));
end;

procedure TTestWindowFit.AWindowOverAnEdgeComesBack;
begin
  AssertEquals('right', '720,80 1200x800', Fit([FULL_HD], 1500, 80, 1200, 800));
  AssertEquals('left and top', '0,0 1200x800', Fit([FULL_HD], -300, -50, 1200, 800));
  AssertEquals('under the taskbar', '100,240 1200x800', Fit([FULL_HD], 100, 600, 1200, 800));
  { across two monitors: onto the one that shows most of it }
  AssertEquals('mostly on the left one', '720,80 1200x800', Fit([FULL_HD, TALL_RIGHT], 1000, 80, 1200, 800));
  AssertEquals('mostly on the right one', '1920,80 1200x800', Fit([FULL_HD, TALL_RIGHT], 1700, 80, 1200, 800));
end;

procedure TTestWindowFit.AWindowOfAMonitorThatIsGoneGoesToTheNearest;
begin
  { it was on a monitor at the right that is no longer connected }
  AssertEquals('720,80 1200x800', Fit([FULL_HD], 2400, 80, 1200, 800));
  AssertEquals('far away', '720,240 1200x800', Fit([FULL_HD], 30000, 30000, 1200, 800));
  AssertEquals('to the nearer of two: its left edge', '-1920,80 1200x800', Fit([FULL_HD, LEFT_OF], -5000, 80, 1200, 800));
end;

procedure TTestWindowFit.ACornerNoMonitorShowsIsNoPlace;
begin
  { above the lower monitor, left of the higher one: inside the rectangle
    around both, on neither }
  AssertEquals('down onto the lower monitor', '100,0 1200x300', Fit([FULL_HD, TALL_RIGHT], 100, -340, 1200, 300));
end;

procedure TTestWindowFit.AWindowLargerThanTheScreenIsMadeToFit;
begin
  AssertEquals('0,0 1920x1040', Fit([FULL_HD], -200, -100, 3000, 2000));
  AssertEquals('only too high', '100,0 1200x1040', Fit([FULL_HD], 100, 50, 1200, 1400));
end;

procedure TTestWindowFit.AMonitorLeftOfThePrimaryHasNegativePositions;
begin
  AssertEquals('-1800,100 1200x800', Fit([FULL_HD, LEFT_OF], -1800, 100, 1200, 800));
  AssertEquals('over its left edge', '-1920,100 1200x800', Fit([FULL_HD, LEFT_OF], -2500, 100, 1200, 800));
end;

procedure TTestWindowFit.WithoutMonitorsNothingChanges;
begin
  AssertEquals('5000,5000 1200x800', Fit([], 5000, 5000, 1200, 800));
end;

procedure TTestWindowFit.APlaceIsUsedOnlyOnAScreenThatShowsIt;

  function There(const AAreas: array of TRect; L, T, W, H: Integer): Boolean;
  begin
    Result := PlaceStillThere(AAreas, Bounds(L, T, W, H));
  end;

begin
  AssertTrue('Inside', There([FULL_HD], 100, 80, 1200, 800));
  AssertTrue('Half over the edge', There([FULL_HD], 1320, 80, 1200, 800));
  AssertTrue('A quarter of it is seen', There([FULL_HD], 1620, 80, 1200, 800));
  AssertFalse('Less than a quarter', There([FULL_HD], 1625, 80, 1200, 800));
  AssertFalse('Only a corner', There([FULL_HD], 1500, 700, 1200, 800));
  AssertFalse('On a screen at the right that is gone', There([FULL_HD], 2400, 80, 1200, 800));
  AssertTrue('... that is there', There([FULL_HD, TALL_RIGHT], 2400, 80, 1200, 800));
  AssertFalse('On a screen above that is gone, a strip of it here', There([FULL_HD], 100, -700, 1200, 800));
  AssertFalse('Between the screens', There([FULL_HD, TALL_RIGHT], 100, -340, 1200, 300));
  AssertTrue('As large as the screen, with its frame', There([FULL_HD], -7, 0, 1934, 1047));
  AssertTrue('Up to a tenth larger', There([FULL_HD], 0, 0, 2112, 1144));
  AssertFalse('Wider than that', There([FULL_HD], 0, 0, 2113, 1000));
  AssertFalse('Higher than that', There([FULL_HD], 0, 0, 1000, 1145));
  AssertTrue('Across two screens and seen whole', There([FULL_HD, LEFT_OF], -1500, 0, 3300, 1000));
  AssertFalse('Across the same place with one screen gone', There([FULL_HD], -1500, 0, 3300, 1000));
  AssertFalse('No size', There([FULL_HD], 0, 0, 0, 0));
  AssertFalse('A size below zero', There([FULL_HD], 500, 500, -300, -300));
  AssertTrue('Nothing known of the screens', There([], 5000, 5000, 1200, 800));
end;

procedure TTestWindowFit.AnEQWindowOrMiniPlayerWithoutItsScreenHasNoPlace;

  function Use(const AAreas: array of TRect; L, T: Integer): string;
  begin
    if UsePlace(AAreas, 632, 500, L, T) then Result := Format('%d,%d', [L, T]) else Result := 'standard';
  end;

begin
  AssertEquals('300,200', Use([FULL_HD], 300, 200));
  AssertEquals('Partly under the taskbar', '300,540', Use([FULL_HD], 300, 700));
  AssertEquals('Never placed', 'standard', Use([FULL_HD], VAL_UNINITIALIZED_POS, VAL_UNINITIALIZED_POS));
  AssertEquals('Half a place', 'standard', Use([FULL_HD], 300, VAL_UNINITIALIZED_POS));
  AssertEquals('Its screen is gone', 'standard', Use([FULL_HD], 2500, 200));
  AssertEquals('Its screen is there', '2500,200', Use([FULL_HD, TALL_RIGHT], 2500, 200));
  AssertEquals('Its screen at the left is gone', 'standard', Use([FULL_HD], -1500, 200));
end;

{ TTestPrefsTabs }

procedure TTestPrefsTabs.SetUp;
begin
  FKept := AppSettings.Data;
  AppSettings.Data.PrefsTabs := '';
  FMode := ThemeMode;
  FAccent := AccentIndex;
  FHue := AccentHue;
end;

procedure TTestPrefsTabs.TearDown;
begin
  AppSettings.Data := FKept;
  AccentHue := FHue;
  SetTheme(FMode, FAccent);
end;

procedure TTestPrefsTabs.TheCustomColourRowIsThereOnlyForCustom;
var
  Folders: TStringList;
  F: TAuForm;
  TopWithout, TopWith, Top: Integer;
begin
  SetTheme(tmDark, 0);
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertFalse('Blue: no row of the custom colour', PrefsHueRowShown(F, TopWithout));
    PrefsPickAccent(F, ACCENT_WINDOWS);
    AssertFalse('The accent of Windows: none either', PrefsHueRowShown(F, Top));
    AssertEquals('The tab stays as high', TopWithout, Top);
    PrefsPickAccent(F, ACCENT_CUSTOM);
    AssertTrue('Custom: the row is there', PrefsHueRowShown(F, TopWith));
    AssertTrue('The tab makes room', TopWith > TopWithout);
    AssertEquals('The custom accent is in use', ACCENT_CUSTOM, AccentIndex);
    PrefsPickAccent(F, 4);
    AssertFalse('Rose: gone again', PrefsHueRowShown(F, Top));
    AssertEquals('The tab is as high as before', TopWithout, Top);
    PrefsPickAccent(F, ACCENT_CUSTOM);
    PrefsPickAccent(F, ACCENT_CUSTOM);
    AssertTrue(PrefsHueRowShown(F, Top));
    AssertEquals('Chosen twice: moved once', TopWith, Top);
  finally
    F.Free;
    Folders.Free;
  end;
  { opened with Custom chosen: the row is there from the start }
  AccentHue := 200;
  SetTheme(tmDark, ACCENT_CUSTOM);
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertTrue('Opened with Custom', PrefsHueRowShown(F, Top));
    AssertEquals('As high as then', TopWith, Top);
  finally
    F.Free;
    Folders.Free;
  end;
end;

var
  FadeCount: Integer = 0;

procedure CountFade;
begin
  Inc(FadeCount);
end;

procedure TTestPrefsTabs.DraggingTheColourPaintsAtAPaceAndWithoutAFade;
var
  Folders: TStringList;
  F: TAuForm;
  KeptFade: TProcedure;
begin
  AccentHue := 40;
  SetTheme(tmDark, ACCENT_CUSTOM);
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  KeptFade := OnThemeChanging;
  OnThemeChanging := @CountFade;
  FadeCount := 0;
  try
    PrefsDragHue(F, 100);
    AssertEquals('The first step is put to work at once', Int64(AccentForHue(100, True)), Int64(clAccent));
    PrefsDragHue(F, 120);
    PrefsDragHue(F, 140);
    AssertEquals('The steps that follow wait for the timer', Int64(AccentForHue(100, True)), Int64(clAccent));
    AssertEquals('The hue itself follows the slider at once', 140, AccentHue);
    PrefsHueTick(F);
    AssertEquals('The timer puts the last one to work', Int64(AccentForHue(140, True)), Int64(clAccent));
    PrefsHueTick(F);
    AssertEquals('Nothing new: nothing changes', Int64(AccentForHue(140, True)), Int64(clAccent));
    PrefsDragHue(F, 200);
    AssertEquals('After a pause the first step is at once again', Int64(AccentForHue(200, True)), Int64(clAccent));
    AssertEquals('No fade while the slider moves', 0, FadeCount);
    PrefsPickAccent(F, 1);
    AssertEquals('A click on a circle fades as before', 1, FadeCount);
  finally
    OnThemeChanging := KeptFade;
    F.Free;
    Folders.Free;
  end;
end;

{ opening Preferences changes nothing; a colour profile is shown when it is
  picked and stored with OK }
procedure TTestPrefsTabs.AColourProfileIsPreviewedAndStored;
var
  Folders: TStringList;
  F: TAuForm;
  Kept: Integer;
  Slate: Int64;
begin
  Kept := ColourProfile;
  ColourProfile := 0;
  SetTheme(tmDark, 3);
  Slate := clCanvas;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertEquals('The accent is as it was', 3, AccentIndex);
    PrefsPickProfile(F, 2);
    AssertEquals('In use at once', 2, ColourProfile);
    AssertTrue('And seen', Int64(clCanvas) <> Slate);
    AssertEquals('The accent stays', 3, AccentIndex);
    PrefsStoreValues(F);
    AssertEquals('Stored with OK', 2, AppSettings.Data.ColourProfile);
  finally
    F.Free;
    Folders.Free;
    ColourProfile := Kept;
    AppSettings.Data.ColourProfile := Kept;
    SetTheme(tmDark, 0);
  end;
end;

{ a font is shown when it is picked and stored with OK }
procedure TTestPrefsTabs.AFontIsPreviewedAndStored;
var
  Folders: TStringList;
  F: TAuForm;
begin
  SetUIFont(UIFONT_STANDARD);
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertEquals('"Standard (Segoe UI)","Technical (Bahnschrift)","Soft (Calibri)","Book (titles in Sitka)"', PrefsFontNames(F));
    PrefsPickFont(F, UIFONT_SOFT);
    AssertEquals('In use at once', UIFONT_SOFT, UIFontKind);
    PrefsStoreValues(F);
    AssertEquals('Stored with OK', UIFONT_SOFT, AppSettings.Data.UIFont);
  finally
    F.Free;
    Folders.Free;
    SetUIFont(UIFONT_STANDARD);
    AppSettings.Data.UIFont := UIFONT_STANDARD;
  end;
end;

{ settings that came from a PC with the font: Standard is shown, the choice
  stays unless another one is made }
procedure TTestPrefsTabs.AFontThatIsMissingIsNotOfferedAndNotForgotten;
var
  Folders: TStringList;
  F: TAuForm;
begin
  GfxTestMissingFont := 'Bahnschrift';
  SetUIFont(UIFONT_TECHNICAL);
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertEquals('"Standard (Segoe UI)","Soft (Calibri)","Book (titles in Sitka)"', PrefsFontNames(F));
    PrefsStoreValues(F);
    AssertEquals('Not touched: kept', UIFONT_TECHNICAL, AppSettings.Data.UIFont);
    PrefsPickFont(F, UIFONT_BOOK);
    PrefsStoreValues(F);
    AssertEquals('Another one', UIFONT_BOOK, AppSettings.Data.UIFont);
  finally
    F.Free;
    Folders.Free;
    GfxTestMissingFont := '';
    SetUIFont(UIFONT_STANDARD);
    AppSettings.Data.UIFont := UIFONT_STANDARD;
  end;
end;

{ filling the boxes in is no choice: every theme, accent and profile in use is
  still in use, and what OK would store }
procedure TTestPrefsTabs.OpeningPreferencesKeepsTheColours;
var
  Folders: TStringList;
  F: TAuForm;
  M: TAuThemeMode;
  Kept: Integer;
begin
  Kept := ColourProfile;
  Folders := TStringList.Create;
  try
    for M := Low(TAuThemeMode) to High(TAuThemeMode) do
    begin
      ColourProfile := 4;
      SetTheme(M, 3);
      F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
      try
        AssertEquals('The theme', Ord(M), Ord(ThemeMode));
        AssertEquals('The accent', 3, AccentIndex);
        AssertEquals('The colour profile', 4, ColourProfile);
        PrefsStoreValues(F);
        AssertEquals('OK stores the theme', Ord(M), AppSettings.Data.ThemeMode);
        AssertEquals('OK stores the accent', 3, AppSettings.Data.Accent);
        AssertEquals('OK stores the profile', 4, AppSettings.Data.ColourProfile);
      finally
        F.Free;
      end;
    end;
  finally
    Folders.Free;
    ColourProfile := Kept;
    AppSettings.Data.ColourProfile := Kept;
    SetTheme(tmDark, 0);
  end;
end;

procedure TTestPrefsTabs.TheCustomColourIsStoredWithOk;
var
  Folders: TStringList;
  F: TAuForm;
begin
  SetTheme(tmDark, 2);
  AccentHue := -1;
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    PrefsPickAccent(F, ACCENT_CUSTOM);
    AssertEquals('Custom starts at the hue of Yellow', AccentHueOf(AccentColourOf(2, True)), AccentHue);
    PrefsSlideHue(F, 140);
    AssertEquals('The slider sets the hue', 140, AccentHue);
    AssertEquals('The accent follows it', Int64(AccentForHue(140, True)), Int64(clAccent));
    PrefsStoreValues(F);
    AssertEquals('OK stores the kind', ACCENT_CUSTOM, AppSettings.Data.Accent);
    AssertEquals('and the hue', 140, AppSettings.Data.AccentHue);
    PrefsPickAccent(F, ACCENT_WINDOWS);
    PrefsStoreValues(F);
    AssertEquals('The accent of Windows is stored', ACCENT_WINDOWS, AppSettings.Data.Accent);
    AssertEquals('The hue stays for the next time', 140, AppSettings.Data.AccentHue);
  finally
    F.Free;
    Folders.Free;
  end;
end;

const
  FIRST_TABS = TAB_FOLDERS + ',' + TAB_LAYOUT + ',' + TAB_RESAMPLER + ',' + TAB_SYSTEM;

procedure TTestPrefsTabs.APageShowsTheRowsOfOneTab;
var
  Folders: TStringList;
  F: TAuForm;
begin
  Folders := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_APPEARANCE);
  try
    AssertEquals('every page shows its first tab', FIRST_TABS, PrefsShownTabs(F));
    PrefsShowTab(F, TAB_SIZES);
    AssertEquals('the tab clicked takes the place of the one shown, on its page alone',
      TAB_FOLDERS + ',' + TAB_SIZES + ',' + TAB_RESAMPLER + ',' + TAB_SYSTEM,
      PrefsShownTabs(F));
    PrefsShowTab(F, TAB_CUE);
    PrefsShowTab(F, TAB_THREAD);
    AssertEquals('each page has its own',
      TAB_CUE + ',' + TAB_SIZES + ',' + TAB_RESAMPLER + ',' + TAB_THREAD,
      PrefsShownTabs(F));
    PrefsShowTab(F, TAB_FOLDERS);
    PrefsShowTab(F, TAB_LAYOUT);
    PrefsShowTab(F, TAB_SYSTEM);
    AssertEquals('and back', FIRST_TABS, PrefsShownTabs(F));
  finally
    F.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsTabs.EveryTabHasAnIdOfItsOwn;
var
  Folders, Ids, One: TStringList;
  F: TAuForm;
  P, I: Integer;
begin
  Folders := TStringList.Create;
  Ids := TStringList.Create;
  One := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, 0);
  try
    for P := 0 to PREFS_PAGE_COUNT - 1 do
    begin
      One.CommaText := PrefsTabsOfPage(F, P);
      AssertTrue(Format('page %d has no tabs or at least two', [P]), One.Count <> 1);
      for I := 0 to One.Count - 1 do
      begin
        AssertTrue(Format('a tab of page %d has no id', [P]), One[I] <> '');
        AssertEquals('the id ' + One[I] + ' is used once', -1, Ids.IndexOf(One[I]));
        Ids.Add(One[I]);
      end;
    end;
    AssertTrue('some pages have tabs', Ids.Count > 0);
  finally
    F.Free;
    One.Free;
    Ids.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsTabs.EveryLinkLeadsToAPageAndATabThatAreThere;
var
  Folders, Links: TStringList;
  F: TAuForm;
  I, P: Integer;
  Tab: string;
begin
  Folders := TStringList.Create;
  Links := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, 0);
  try
    Links.Text := PrefsLinks(F);
    AssertTrue('there are links', Links.Count > 0);
    for I := 0 to Links.Count - 1 do
    begin
      P := StrToIntDef(Copy(Links[I], 1, Pos(':', Links[I]) - 1), -1);
      Tab := Copy(Links[I], Pos(':', Links[I]) + 1, MaxInt);
      AssertTrue('the page of link ' + Links[I], (P >= 0) and (P < PREFS_PAGE_COUNT));
      if Tab <> '' then
        AssertTrue('the tab of link ' + Links[I] + ' is a tab of that page',
          Pos(',' + Tab + ',', ',' + PrefsTabsOfPage(F, P) + ',') > 0);
    end;
  finally
    F.Free;
    Links.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsTabs.ALinkToATabShowsThatTab;
var
  Folders, Links: TStringList;
  F: TAuForm;
  I, Followed: Integer;
begin
  Folders := TStringList.Create;
  Links := TStringList.Create;
  F := CreatePrefsForm(nil, Folders, PREFS_OUTPUT);
  try
    Links.Text := PrefsLinks(F);
    Followed := 0;
    for I := 0 to Links.Count - 1 do
      if Links[I] = IntToStr(PREFS_SYSTEM) + ':' + TAB_THREAD then
      begin
        AssertEquals('the page the link shows', PREFS_SYSTEM, PrefsFollowLink(F, I));
        AssertTrue('the tab the link shows: ' + PrefsShownTabs(F),
          Pos(',' + TAB_THREAD + ',', ',' + PrefsShownTabs(F) + ',') > 0);
        Inc(Followed);
      end;
    AssertEquals('the Output page links to the audio thread''s tab', 1, Followed);
  finally
    F.Free;
    Links.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsTabs.TheTabsShownAreRememberedWhileTheProgramRuns;
var
  Folders: TStringList;
  F: TAuForm;
begin
  Folders := TStringList.Create;
  AppSettings.Data.PrefsTabs := TAB_CUE + ',' + TAB_SIZES + ',' + TAB_FILTER + ',' + TAB_SYSTEM;
  F := TAuForm(nil);
  try
    F := PrefsFormAsOpened(nil, Folders, 0);
    AssertEquals(TAB_CUE + ',' + TAB_SIZES + ',' + TAB_FILTER + ',' + TAB_SYSTEM, PrefsShownTabs(F));
  finally
    F.Free;
    Folders.Free;
  end;
end;

procedure TTestPrefsTabs.TheDialogCanBeMadeWithATabShown;
var
  Folders: TStringList;
  F: TAuForm;
begin
  Folders := TStringList.Create;
  AppSettings.Data.PrefsTabs := TAB_SIZES;
  F := CreatePrefsForm(nil, Folders, PREFS_RESAMPLER, TAB_FILTER);
  try
    AssertEquals('the tab asked for, and nothing of what was shown last',
      TAB_FOLDERS + ',' + TAB_LAYOUT + ',' + TAB_FILTER + ',' + TAB_SYSTEM,
      PrefsShownTabs(F));
  finally
    F.Free;
    Folders.Free;
  end;
end;
initialization
  RegisterTest(TTestSettingsDefaults);
  RegisterTest(TTestWindowFit);
  RegisterTest(TTestLastFmKeyFile);
  RegisterTest(TTestSettingsStore);
  RegisterTest(TTestPrefsFolders);
  RegisterTest(TTestPrefsOpen);
  RegisterTest(TTestPrefsTabs);

end.
