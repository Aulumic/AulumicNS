unit TestSettingsPane;

{ ==============================================================================
  Aulumic Converter tests - TestSettingsPane
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The settings column without a window: a format saved by an earlier version
  opens as the same format, and the sentence of the status line says what
  Start will make of the list - also when new files will get "(2)" in their
  names. The column also shortens a folder for the list (PathTail).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, IniFiles, fpcunit, testregistry, ACSettingsPane, ACFileList, ACConvert, ACJobs, AuTheme;

type

  { TTestSettingsPane }

  TTestSettingsPane = class(TTestCase)
  private
    FPane: TConvertSettingsPane;
    FIni: TMemIniFile;
    procedure Load(const AFormat, APlace: Integer; const AFolder: string = ''; ARate: Integer = 0;
      ABits: Integer = 0; ADsd: Integer = 0);
    function CharWidth(const S: string): Single;
    procedure PutOne(AIni: TCustomIniFile);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure ASavedFormatOpensAsTheSameFormat;
    procedure TheSentenceSaysWhatStartMakes;
    procedure FilesOfTheSameFormatBesideTheOriginalsAreNamed;
    procedure TheLimitsOfTheRateAreKept;
    procedure APathIsShortenedFromItsStart;
    procedure TheResamplerIsAtItsBestWhenNothingWasChosen;
    procedure AulumicsThemeWinsOverTheStoredOne;
    procedure EverySettingIsSavedAndReadBack;
    procedure DamagedValuesGiveTheUsualOnes;
    procedure AWindowLargerThanTheScreenIsMadeToFit;
    procedure TheFileIsReplacedAsAWhole;
    procedure ThePlacesKeepTheirStoredNumbers;
    procedure EveryTabFitsWithoutScrolling;
    procedure TheSentenceNamesTheFilesThatAreNotConverted;
    procedure WhatTheNewSettingsShow;
  end;

implementation

uses
  LazUTF8, AuAudioTypes, uOSUtils;

const
  SEC = 'Convert';
  DIR = 'C:\Music\Artist\Album\';

procedure TTestSettingsPane.SetUp;
begin
  FPane := TConvertSettingsPane.Create(nil);
  FIni := TMemIniFile.Create('');
end;

procedure TTestSettingsPane.TearDown;
begin
  FIni.Free;
  FPane.Free;
end;

procedure TTestSettingsPane.Load(const AFormat, APlace: Integer; const AFolder: string; ARate: Integer;
  ABits: Integer; ADsd: Integer);
begin
  FIni.WriteInteger(SEC, 'Format', AFormat);
  FIni.WriteInteger(SEC, 'Place', APlace);
  FIni.WriteString(SEC, 'Folder', AFolder);
  FIni.WriteInteger(SEC, 'Rate', ARate);
  FIni.WriteInteger(SEC, 'Bits', ABits);
  FIni.WriteInteger(SEC, 'DsdRate', ADsd);
  FPane.LoadFrom(FIni);
end;

{ every setting with every value it can have: read and saved, it is the same,
  and none of the others changed }
procedure TTestSettingsPane.EverySettingIsSavedAndReadBack;
const
  MOST: array[0..17] of string = ('Format=4', 'Rate=99', 'Bits=3', 'FlacLevel=8', 'ApeLevel=3', 'DsdRate=3', 'Place=2',
    'PreventClipping=1', 'CopyTags=1', 'Stereo=1', 'DsdGain=99', 'IfExists=2', 'Quality=4', 'Threads=99', 'SameFormat=1', 'CopyExtras=1', 'Folder', 'SubFolder');
var
  Base, L: TStringList;
  I, V, J, Last: Integer;
  Key, Bad: string;
begin
  Base := TStringList.Create;
  L := TStringList.Create;
  Bad := '';
  try
    { WAV: it can have every bit depth }
    FIni.WriteInteger(SEC, 'Format', 1);
    FPane.LoadFrom(FIni);
    FPane.SaveTo(FIni);
    FIni.WriteString(SEC, 'Folder', 'E:\Bj'#$C3#$B6'rk = "live"; [1]\');
    FPane.LoadFrom(FIni);
    FPane.SaveTo(FIni);
    FIni.ReadSectionValues(SEC, Base);
    AssertEquals('All settings are in the list above', Length(MOST), Base.Count);
    AssertEquals('The folder', 'E:\Bj'#$C3#$B6'rk = "live"; [1]\', FIni.ReadString(SEC, 'Folder', ''));
    for I := 0 to High(MOST) do
    begin
      if Pos('=', MOST[I]) = 0 then Continue;
      Key := Copy(MOST[I], 1, Pos('=', MOST[I]) - 1);
      Last := StrToInt(Copy(MOST[I], Pos('=', MOST[I]) + 1, 9));
      for V := 0 to Last do
      begin
        for J := 0 to Base.Count - 1 do FIni.WriteString(SEC, Base.Names[J], Base.ValueFromIndex[J]);
        FIni.WriteInteger(SEC, Key, V);
        FPane.LoadFrom(FIni);
        FPane.SaveTo(FIni);
        if FIni.ReadInteger(SEC, Key, -1) <> V then
        begin
          { the end of a list whose length is not known here }
          if (Last = 99) and (V > 2) then Break;
          Bad := Bad + Key + '=' + IntToStr(V) + ' comes back as ' + FIni.ReadString(SEC, Key, '') + '; ';
        end;
        FIni.ReadSectionValues(SEC, L);
        for J := 0 to Base.Count - 1 do
          if (Base.Names[J] <> Key) and (L.Values[Base.Names[J]] <> Base.ValueFromIndex[J]) then
            Bad := Bad + Key + '=' + IntToStr(V) + ' changes ' + Base.Names[J] + '; ';
      end;
    end;
    AssertEquals('Settings that do not come back', '', Bad);
  finally
    L.Free;
    Base.Free;
  end;
end;

procedure TTestSettingsPane.DamagedValuesGiveTheUsualOnes;
const
  JUNK: array[0..5] of string = ('', 'abc', '-2147483648', '2147483647', '99999999999999999999', '-5');
var
  Usual, L: TStringList;
  I, J: Integer;
begin
  Usual := TStringList.Create;
  L := TStringList.Create;
  try
    FPane.LoadFrom(FIni);
    FPane.SaveTo(FIni);
    FIni.ReadSectionValues(SEC, Usual);
    for I := 0 to High(JUNK) do
    begin
      for J := 0 to Usual.Count - 1 do
        if (Usual.Names[J] <> 'Folder') and (Usual.Names[J] <> 'SubFolder') then FIni.WriteString(SEC, Usual.Names[J], JUNK[I]);
      FPane.LoadFrom(FIni);
      FPane.SaveTo(FIni);
      FIni.ReadSectionValues(SEC, L);
      for J := 0 to Usual.Count - 1 do
        { (a switch is on or off, whatever stood there) }
        if (Pos('|' + Usual.Names[J] + '|', '|PreventClipping|CopyTags|Stereo|CopyExtras|') = 0) or (JUNK[I] = '') then
          AssertEquals(Usual.Names[J] + '=' + JUNK[I], Usual.ValueFromIndex[J], L.Values[Usual.Names[J]])
        else
          AssertTrue(Usual.Names[J] + '=' + JUNK[I], Pos(L.Values[Usual.Names[J]], '01') > 0);
    end;
  finally
    L.Free;
    Usual.Free;
  end;
end;

procedure TTestSettingsPane.AWindowLargerThanTheScreenIsMadeToFit;
var
  L, T, W, H: Integer;

  function Fit(AL, AT, AW, AH: Integer): string;
  begin
    L := AL; T := AT; W := AW; H := AH;
    if PlaceOnScreen([Rect(0, 0, 1366, 728), Rect(1366, 0, 3286, 1040)], L, T, W, H) then
      Result := Format('%d %d %d %d', [L, T, W, H])
    else
      Result := 'no';
  end;

begin
  AssertEquals('One that fits stays', '100 50 1000 600', Fit(100, 50, 1000, 600));
  AssertEquals('Hanging over an edge it stays too', '-300 50 1000 600', Fit(-300, 50, 1000, 600));
  AssertEquals('A little too large: as large as the screen', '0 0 1366 728', Fit(-10, -10, 1400, 760));
  AssertEquals('From a larger screen', 'no', Fit(200, 100, 3000, 1800));
  AssertEquals('Too wide only', 'no', Fit(1400, 40, 2200, 600));
  AssertEquals('Across both screens and seen whole: made as wide as one', '1366 40 1920 600', Fit(1200, 40, 2000, 600));
  AssertEquals('On the second screen', '1500 20 1200 900', Fit(1500, 20, 1200, 900));
  AssertEquals('A screen that is gone', 'no', Fit(4000, 50, 1000, 600));
  AssertEquals('Only a strip of it is left', 'no', Fit(-850, 50, 1000, 600));
  AssertEquals('The title bar is never above the screen', '100 0 1000 600', Fit(100, -300, 1000, 600));
  AssertEquals('Damaged numbers', 'no', Fit(MaxInt, MaxInt, MaxInt, MaxInt));
  AssertEquals('Damaged numbers', 'no', Fit(Low(Integer), 0, 1000, 600));
  AssertEquals('No size', 'no', Fit(0, 0, -1, 600));
end;

procedure TTestSettingsPane.PutOne(AIni: TCustomIniFile);
begin
  AIni.WriteString(SEC, 'Folder', 'E:\Bj'#$C3#$B6'rk\');
  AIni.WriteInteger(SEC, 'Rate', 2);
end;

{ what is in the file and not changed stays; a file that cannot be replaced
  stays as it was, and nothing is left beside it }
procedure TTestSettingsPane.TheFileIsReplacedAsAWhole;
var
  Dir_, F: string;
  L: TStringList;
  Ini: TMemIniFile;
begin
  Dir_ := IncludeTrailingPathDelimiter(GetTempDir) + 'acini' + IntToStr(GetProcessID);
  AssertTrue(ForceDirectories(Dir_));
  F := Dir_ + PathDelim + 'Test.ini';
  L := TStringList.Create;
  try
    AssertTrue('A first save', ChangeIniFile(F, @PutOne));
    L.LoadFromFile(F);
    L.Insert(0, '[Later]');
    L.Insert(1, 'Unknown=7');
    L.SaveToFile(F);
    AssertTrue('A second one', ChangeIniFile(F, @PutOne));
    Ini := TMemIniFile.Create(F);
    try
      AssertEquals('What is not known stays', 7, Ini.ReadInteger('Later', 'Unknown', 0));
      AssertEquals(2, Ini.ReadInteger(SEC, 'Rate', 0));
      AssertEquals('E:\Bj'#$C3#$B6'rk\', Ini.ReadString(SEC, 'Folder', ''));
    finally
      Ini.Free;
    end;
    L.Text := '[Convert]' + LineEnding + 'Rate=5';
    L.SaveToFile(F);
    AssertTrue(FileSetAttr(F, faReadOnly) = 0);
    AssertFalse('A file that cannot be replaced', ChangeIniFile(F, @PutOne));
    AssertTrue(FileSetAttr(F, 0) = 0);
    L.LoadFromFile(F);
    AssertEquals('It is as it was', 'Rate=5', L[1]);
    AssertEquals(2, L.Count);
    AssertFalse('Nothing is left beside it', FileExists(F + '.tmp'));
  finally
    L.Free;
    DeleteFile(F);
    RemoveDir(Dir_);
  end;
end;

function TTestSettingsPane.CharWidth(const S: string): Single;
begin
  Result := UTF8Length(S);
end;

{ The settings file holds the format by its place in the list of the
  earlier versions (FLAC, WAV, AIFF, DSF, APE); the box shows APE second }
procedure TTestSettingsPane.ASavedFormatOpensAsTheSameFormat;
const
  NAMES: array[0..5] of string = ('FLAC', 'WAV', 'AIFF', 'DSF', 'APE', 'ALAC');
var
  F: Integer;
begin
  for F := 0 to High(NAMES) do
  begin
    Load(F, 0);
    AssertTrue(Format('format %d: %s', [F, FPane.Summary(['x.mp3', 'y.mp3'])]),
      Pos('become ' + NAMES[F] + ' files', FPane.Summary(['x.mp3', 'y.mp3'])) > 0);
    FPane.SaveTo(FIni);
    AssertEquals(Format('format %d is saved as it was', [F]), F, FIni.ReadInteger(SEC, 'Format', -1));
  end;
end;

procedure TTestSettingsPane.TheSentenceSaysWhatStartMakes;
begin
  AssertEquals('no files, no sentence', '', FPane.Summary([]));
  Load(0, 0);
  AssertEquals('7 files become FLAC files, same sample rate and bit depth, next to the originals.',
    FPane.Summary([DIR + '1.wav', DIR + '2.wav', DIR + '3.wav', DIR + '4.wav', DIR + '5.wav', DIR + '6.wav',
      DIR + '7.wav']));
  Load(4, 0);
  AssertEquals('one file, an APE file', '1 file becomes an APE file, same sample rate and bit depth, next to the original.',
    FPane.Summary([DIR + '1.wav']));
  { 48 kHz and 16 bit chosen, all in one folder }
  Load(1, 1, 'D:\Converted\', 2, 1);
  AssertEquals('2 files become WAV files, 48 kHz, 16 bit, in D:\Converted.',
    FPane.Summary([DIR + '1.flac', DIR + '2.flac']));
  { the two highest rates, stored after the others }
  Load(0, 0, '', 9);
  AssertEquals('1 file becomes a FLAC file, 705.6 kHz, same bit depth, next to the original.',
    PointNotation(FPane.Summary([DIR + '1.wav'])));
  Load(0, 0, '', 10);
  AssertEquals('1 file becomes a FLAC file, 768 kHz, same bit depth, next to the original.',
    FPane.Summary([DIR + '1.wav']));
  { a new folder, the bit depth chosen alone }
  Load(2, 2, '', 0, 2);
  AssertEquals('2 files become AIFF files, same sample rate, 24 bit, in a new folder "Converted" next to the originals.',
    FPane.Summary([DIR + '1.flac', DIR + '2.flac']));
  { DSD: the rate box }
  Load(3, 0);
  AssertEquals('2 files become DSF files, same rate for DSD files, DSD64 for PCM files, next to the originals.',
    FPane.Summary([DIR + '1.flac', DIR + '2.flac']));
  Load(3, 0, '', 0, 0, 3);
  AssertEquals('2 files become DSF files, DSD256, next to the originals.',
    FPane.Summary([DIR + '1.flac', DIR + '2.flac']));
end;

{ A new file never takes the name of an original: one of the target's format
  that lands in its own folder gets "(2)", and the sentence says so }
procedure TTestSettingsPane.FilesOfTheSameFormatBesideTheOriginalsAreNamed;
var
  S: string;
begin
  Load(0, 0);
  S := FPane.Summary([DIR + '1.flac', DIR + '2.FLAC', DIR + '3.wav']);
  AssertTrue(S, Pos(' 2 of them are FLAC files already: their new files get "(2)" in their names.', S) > 0);
  S := FPane.Summary([DIR + '1.flac', DIR + '3.wav']);
  AssertTrue(S, Pos(' One of them is a FLAC file already: its new file gets "(2)" in its name.', S) > 0);
  S := FPane.Summary([DIR + '1.flac']);
  AssertTrue(S, Pos(' It is a FLAC file already, so the new one gets "(2)" in its name.', S) > 0);
  { AIFF files are written as .aiff: an .aif original keeps its own name }
  Load(2, 0);
  S := FPane.Summary([DIR + '1.aif']);
  AssertTrue(S, Pos('(2)', S) = 0);
  { a track of a cue sheet gets a name of its own }
  Load(0, 0);
  S := FPane.Summary([CueTrackPath(DIR + 'Album.flac', 3)]);
  AssertTrue(S, Pos('(2)', S) = 0);
  { a new folder never meets an original }
  Load(0, 2);
  S := FPane.Summary([DIR + '1.flac']);
  AssertTrue(S, Pos('(2)', S) = 0);
  { one folder: only where the album's folder in it is the original's }
  Load(0, 1, 'D:\Converted\');
  S := FPane.Summary([DIR + '1.flac']);
  AssertTrue(S, Pos('(2)', S) = 0);
  Load(0, 1, 'c:\music\Artist');
  S := FPane.Summary([DIR + '1.flac']);
  AssertTrue(S, Pos('(2)', S) > 0);
  Load(0, 1, DIR);
  S := FPane.Summary([DIR + '1.flac']);
  AssertTrue('in a folder of the album itself: ' + S, Pos('(2)', S) = 0);
end;

{ The rows of the box stand in another order than the numbers the settings file
  holds: an ini of an earlier version still means what it meant }
procedure TTestSettingsPane.ThePlacesKeepTheirStoredNumbers;
const
  PLACES: array[0..2] of TOutputPlace = (opBeside, opFolder, opSubFolder);
  TEXTS: array[0..2] of string = ('Next to the originals', 'In another folder', 'In a new folder next to the originals');
var
  S: TJobSettings;
  Why: string;
  I: Integer;
begin
  for I := 0 to High(PLACES) do
  begin
    Load(0, I, 'D:\Converted\');
    AssertTrue(FPane.JobSettings(S, Why));
    AssertTrue(Format('Place=%d', [I]), S.Place = PLACES[I]);
    AssertEquals('and the box says it', TEXTS[I], FPane.PlaceBox.Items[FPane.PlaceBox.ItemIndex]);
    FPane.SaveTo(FIni);
    AssertEquals(I, FIni.ReadInteger(SEC, 'Place', -1));
  end;
  { a folder that was never chosen }
  Load(0, 1);
  AssertTrue(FPane.JobSettings(S, Why));
  AssertTrue('no folder, so next to the originals', S.Place = opBeside);
end;

{ On a screen of 1280 x 688 the column is about 550 high, with its Start button }
procedure TTestSettingsPane.EveryTabFitsWithoutScrolling;
const
  ROOM = 550;
var
  F, P, T, H: Integer;
  L: array[0..0] of TJobItem;
begin
  FPane.SetBounds(0, 0, S(300), S(ROOM));
  L[0] := Default(TJobItem);
  L[0].Source := 'D:\A\B\C\D\E\F\01.wav';
  L[0].Root := 'D:\';
  for F := 0 to 5 do
    for P := 0 to 2 do
    begin
      Load(F, P, 'D:\Converted\');
      FPane.ShowExample(L, 0, nil);
      for T := PANE_TAB_FORMAT to PANE_TAB_OPTIONS do
      begin
        H := FPane.NeededHeight(T);
        AssertTrue(Format('format %d, place %d, tab %d needs %d', [F, P, T, H]), (H > 200) and (H <= ROOM));
      end;
    end;
end;

{ The limits stand between "Same as the original" and the rates in the box; the
  rates keep the places they were stored under }
procedure TTestSettingsPane.TheLimitsOfTheRateAreKept;
const
  LIMITS: array[0..2] of Integer = (48000, 96000, 192000);
var
  I: Integer;
  O: ACConvert.TConvertOptions;
begin
  for I := 0 to High(PANE_RATES) do
  begin
    Load(0, 0, '', I + 1);
    O := FPane.Options;
    AssertEquals(PANE_RATES[I], O.SampleRate);
    AssertFalse('a rate', O.RateAtMost);
    FPane.SaveTo(FIni);
    AssertEquals('stored as before', I + 1, FIni.ReadInteger(SEC, 'Rate', -1));
  end;
  for I := 0 to High(LIMITS) do
  begin
    Load(0, 0, '', 101 + I);
    O := FPane.Options;
    AssertEquals(LIMITS[I], O.SampleRate);
    AssertTrue('a limit', O.RateAtMost);
    FPane.SaveTo(FIni);
    AssertEquals(101 + I, FIni.ReadInteger(SEC, 'Rate', -1));
  end;
  Load(0, 0, '', 102);
  AssertEquals('2 files become FLAC files, at most 96 kHz, same bit depth, next to the originals.',
    FPane.Summary([DIR + '1.wav', DIR + '2.wav']));
  Load(0, 0, '', 104);
  AssertEquals('a limit that is not known', 0, FPane.Options.SampleRate);
  Load(0, 0);
  AssertEquals(0, FPane.Options.SampleRate);
  AssertFalse(FPane.Options.RateAtMost);
end;

procedure TTestSettingsPane.TheResamplerIsAtItsBestWhenNothingWasChosen;
var
  S: TJobSettings;
  Why: string;
begin
  { a new column, and one loaded from a settings file without the key }
  AssertTrue(FPane.JobSettings(S, Why));
  AssertEquals('Ultra high (32-bit precision)', 0, S.Options.Resampler.Quality);
  Load(0, 0);
  AssertTrue(FPane.JobSettings(S, Why));
  AssertEquals('Ultra high after a file without the key', 0, S.Options.Resampler.Quality);
  { a choice that was saved stays }
  FIni.WriteInteger(SEC, 'Quality', 2);
  FPane.LoadFrom(FIni);
  AssertTrue(FPane.JobSettings(S, Why));
  AssertEquals('High as saved', 2, S.Options.Resampler.Quality);
end;

procedure TTestSettingsPane.APathIsShortenedFromItsStart;
const
  DOTS = #$E2#$80#$A6;
begin
  AssertEquals('it fits', 'C:\Music\Album', PathTail('C:\Music\Album', 14, @CharWidth));
  AssertEquals('whole folder names from the end', DOTS + '\Album\CD 1',
    PathTail('C:\Music\Artist\Album\CD 1', 12, @CharWidth));
  AssertEquals('as many as fit', DOTS + '\Artist\Album\CD 1',
    PathTail('C:\Music\Artist\Album\CD 1', 19, @CharWidth));
  AssertEquals('the end of a long last name', DOTS + 'Name',
    PathTail('C:\A very long folder Name', 5, @CharWidth));
  AssertEquals('letters of other alphabets stay whole', DOTS + 'αβγ',
    PathTail('C:\Музыка αβγ', 4, @CharWidth));
  AssertEquals('no room', DOTS, PathTail('C:\Music', 1, @CharWidth));
  AssertEquals('no width given', 'C:\Music', PathTail('C:\Music', 0, @CharWidth));
end;

{ a start from Aulumic brings Aulumic's theme and accent; a start by hand
  keeps what the converter stored; nonsense is passed over }
procedure TTestSettingsPane.AulumicsThemeWinsOverTheStoredOne;
var
  M, A: Integer;
begin
  ChooseStartTheme('1', '3', Ord(tmDark), 0, M, A);
  AssertEquals('Aulumic''s mode', Ord(tmLight), M);
  AssertEquals('Aulumic''s accent', 3, A);
  ChooseStartTheme('2', '5', Ord(tmLight), 1, M, A);
  AssertEquals('Follow Windows', Ord(tmSystem), M);
  AssertEquals(5, A);
  ChooseStartTheme('', '', Ord(tmLight), 4, M, A);
  AssertEquals('Started by hand: the stored mode', Ord(tmLight), M);
  AssertEquals('Started by hand: the stored accent', 4, A);
  ChooseStartTheme('7', 'x', Ord(tmSystem), 2, M, A);
  AssertEquals('A mode out of range: the stored one', Ord(tmSystem), M);
  AssertEquals('An accent that is no number: the stored one', 2, A);
  ChooseStartTheme('', '', 9, AccentKinds, M, A);
  AssertEquals('Nothing valid: dark', Ord(tmDark), M);
  AssertEquals('Nothing valid: the first accent', 0, A);
  ChooseStartTheme('0', '6', Ord(tmDark), 0, M, A);
  AssertEquals('The accent of Windows', ACCENT_WINDOWS, A);
  ChooseStartTheme('0', '7', Ord(tmDark), 0, M, A);
  AssertEquals('The custom accent', ACCENT_CUSTOM, A);
  ChooseStartTheme('0', '8', Ord(tmDark), 7, M, A);
  AssertEquals('A kind that is none: the stored one', ACCENT_CUSTOM, A);
  { the custom accent's hue }
  AssertEquals('Aulumic''s hue', 212, ChooseStartHue('212', 40));
  AssertEquals('Started by hand: the stored hue', 40, ChooseStartHue('', 40));
  AssertEquals('Out of range: the stored one', 40, ChooseStartHue('360', 40));
  AssertEquals('No number: the stored one', 0, ChooseStartHue('x', 0));
  AssertEquals('Neither: none', -1, ChooseStartHue('-5', 999));
  AssertEquals('Aulumic''s font', 3, ChooseStartKind('3', 1, 4));
  AssertEquals('Started by hand: the stored one', 1, ChooseStartKind('', 1, 4));
  AssertEquals('Out of range: the stored one', 1, ChooseStartKind('4', 1, 4));
  AssertEquals('Neither: the first', 0, ChooseStartKind('x', 9, 4));
  ChooseStartTheme('0', '', Ord(tmLight), 2, M, A);
  AssertEquals('A mode without an accent', Ord(tmDark), M);
  AssertEquals('keeps the stored accent', 2, A);
end;

{ files that have the wanted format already: the window knows them from their facts }
procedure TTestSettingsPane.TheSentenceNamesTheFilesThatAreNotConverted;

  { AText: a letter a file, w a WAV file, f a FLAC file that has the format, r one of another rate }
  function Says(const AText: string): string;
  var
    Items: TJobItems;
    I: Integer;
  begin
    Items := nil;
    SetLength(Items, Length(AText));
    for I := 0 to High(Items) do
    begin
      Items[I] := Default(TJobItem);
      Items[I].Root := 'D:\Music\';
      Items[I].Source := Format('D:\Music\A\%d', [I + 1]);
      if AText[I + 1] = 'w' then Items[I].Source := Items[I].Source + '.wav'
      else Items[I].Source := Items[I].Source + '.flac';
      Items[I].Same := AText[I + 1] = 'f';
    end;
    Result := FPane.SummaryOf(Items);
  end;

const
  SAME = ', same sample rate and bit depth, ';
begin
  Load(0, 0);
  AssertEquals('Nothing to convert: the file is a FLAC file already.', Says('f'));
  AssertEquals('Nothing to convert: all 3 files are FLAC files already.', Says('fff'));
  AssertEquals('2 files become FLAC files' + SAME + 'next to the originals. 1 file is a FLAC file already and stays as it is.',
    Says('wfw'));
  AssertEquals('1 file becomes a FLAC file' + SAME + 'next to the original. 2 are FLAC files already and stay as they are.',
    Says('ffw'));
  AssertEquals('2 files become FLAC files' + SAME + 'next to the originals. One of them is a FLAC file already: its new ' +
    'file gets "(2)" in its name. 1 file is a FLAC file already and stays as it is.', Says('wfr'));
  Load(0, 1, 'E:\out\');
  AssertEquals('The file is a FLAC file already: it is copied unchanged, in E:\out.', Says('f'));
  AssertEquals('All 2 files are FLAC files already: they are copied unchanged, in E:\out.', Says('ff'));
  AssertEquals('2 files become FLAC files' + SAME + 'in E:\out. 2 are FLAC files already and are copied unchanged.',
    Says('wffw'));
  AssertEquals('1 file becomes a FLAC file' + SAME + 'in E:\out. 1 file is a FLAC file already and is copied unchanged.',
    Says('wf'));
  { the folder they lie in already }
  Load(0, 1, 'D:\Music\');
  AssertEquals('Nothing to convert: all 2 files are FLAC files already.', Says('ff'));
  { converted again }
  FIni.WriteInteger(SEC, 'SameFormat', 1);
  Load(0, 1, 'E:\out\');
  AssertEquals('2 files become FLAC files' + SAME + 'in E:\out.', Says('ff'));
  Load(4, 0);
  AssertTrue(FPane.Summary(['D:\1.ape']), Pos('It is an APE file already, so the new one gets "(2)"', FPane.Summary(['D:\1.ape'])) > 0);
  { an .m4a file is not always ALAC: the name is what is taken }
  Load(5, 0);
  AssertTrue(FPane.Summary(['D:\1.m4a']), Pos('1 file becomes an ALAC file', FPane.Summary(['D:\1.m4a'])) = 1);
  AssertTrue(FPane.Summary(['D:\1.m4a']), Pos('It is an M4A file already, so the new one gets "(2)"', FPane.Summary(['D:\1.m4a'])) > 0);
end;

procedure TTestSettingsPane.WhatTheNewSettingsShow;
const
  NAMES: array[0..5] of string = ('FLAC', 'WAV', 'AIFF', 'DSF', 'APE', 'ALAC');
var
  F: Integer;
  Set_: TJobSettings;
  Why: string;
begin
  for F := 0 to High(NAMES) do
  begin
    Load(F, 0);
    AssertEquals('Files that are ' + NAMES[F] + ' already', FPane.SameLabel.Caption);
    AssertTrue('on the Format tab', FPane.SameBox.Visible);
  end;
  { covers: there is nothing to copy next to the originals }
  FPane.ShowAs(0, PANE_TAB_SAVE, '');
  AssertFalse(FPane.ExtrasSwitch.Visible);
  FPane.JobSettings(Set_, Why);
  AssertFalse('nor asked for', Set_.CopyExtras);
  AssertTrue('files stay by themselves', Set_.KeepSame);
  Load(0, 2);
  FPane.ShowAs(0, PANE_TAB_SAVE, '');
  AssertTrue(FPane.ExtrasSwitch.Visible);
  FPane.JobSettings(Set_, Why);
  AssertTrue('on by itself', Set_.CopyExtras);
  FPane.ExtrasSwitch.Checked := False;
  FPane.SameBox.ItemIndex := 1;
  FPane.JobSettings(Set_, Why);
  AssertFalse('switched off', Set_.CopyExtras or Set_.KeepSame);
end;

initialization
  RegisterTest(TTestSettingsPane);

end.
