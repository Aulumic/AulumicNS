unit TestSpectrogram;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS tests - TestSpectrogram
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The spectrogram of a whole track (AuSpectrogram): a tone stands at its
  frequency with its level, in 16, 24 and 32 bit; two tones after each other
  stand in their own halves; every channel counts, whichever it is; a cue
  track gives its own part of the file; a short track fills every column; a file
  that is not there gives no picture; a DSD file shows its tones with their
  level at every DSD rate, and nothing of what lies above; a stop and a file
  wanted elsewhere end the read; a thread that is let go is freed; three equal
  samples in a row at full scale are clipping, in any channel and bit depth, at
  their time and counted once. The window
  (AuSpectrogramForm): the colours get lighter step by step, the marks of the
  axes keep their distance, the line below the picture reads the point under
  the pointer, a real file fills it, another track takes its place, and
  closing it while it reads waits for nothing.
  =============================================================================}

interface

uses
  Classes, SysUtils, Controls, Forms, fpcunit, testregistry, AuSpectrogram, AuSpectrogramForm;

type
  TTestSpectrogram = class(TTestCase)
  private
    FDir: string;
    FStopAfter, FStopCalls: Integer;
    function StopLater: Boolean;
    function ClipsOf(const AWhat: string; ARate, ABits, AChannels, AFrames: Integer;
      const APlaces: array of Integer; const AValues: array of Integer; ACols: Integer = 100): TSpectrogram;
    procedure CheckClips(const AWhat: string; AWant, ABits: Integer; const AValues: array of Integer);
    procedure WriteTones(const AFile: string; ARate, ABits, AChannels, ASoundIn, AFrames: Integer;
      const AHz: array of Double; ALevel: Double);
    procedure WriteDsdTones(const AFile: string; ADsdRate, AChannels, ASoundIn: Integer; ASeconds: Double;
      const AHz: array of Double; ALevel: Double);
    function Made(const AFile: string; ACols: Integer): TSpectrogram;
    procedure CheckTone(const AWhat: string; P: TSpectrogram; ACol: Integer; AHz, ADb: Double);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure AToneStandsAtItsFrequencyWithItsLevel;
    procedure WhatComesAfterEachOtherStandsBesideEachOther;
    procedure AClickStandsAtItsTime;
    procedure EveryChannelCounts;
    procedure ACueTrackGivesItsOwnPart;
    procedure AShortTrackFillsEveryColumn;
    procedure SilenceIsTheLowestLevel;
    procedure NoPictureOfNothing;
    procedure ADsdToneStandsAtItsFrequencyWithItsLevel;
    procedure WhatLiesAboveDoesNotFoldIntoADsdPicture;
    procedure EveryChannelOfADsdFileCounts;
    procedure TonesOfADsdFileStandAtTheirTime;
    procedure AShortDsdFileFillsEveryColumn;
    procedure ADffFileShowsWhatTheDsfFileShows;
    procedure ADsdHeaderThatCannotBeGivesNoPicture;
    procedure AStopEndsTheReadOfADsdFile;
    procedure ALossyFileSaysItsBitRate;
    procedure AStopEndsTheRead;
    procedure AFileWantedElsewhereIsLetGo;
    procedure AThreadThatIsLetGoIsFreed;
    procedure AThreadThatIsLetGoStops;
    procedure AThreadThatHangsAtTheExitIsLeftBehind;
    procedure LevelsAndDbFitEachOther;
    procedure ThreeInARowAtFullScaleAreClipping;
    procedure ClippingAtTheBorderOfABlockCountsOnce;
    procedure ClippingIsCountedByTheTimeItTakes;
    procedure ClippingStandsInItsColumn;
    procedure ADsdFileHasNoClipping;
  end;

  TTestSpectrogramForm = class(TTestCase)
  private
    FDir: string;
    function WaitForInfo(const AText: string; AMs: Integer): Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure EveryStepOfTheColoursIsLighter;
    procedure TheMarksKeepTheirDistance;
    procedure ThePointerReadsThePicture;
    procedure ARealFileFillsTheWindow;
    procedure ADsdFileSaysWhatItIs;
    procedure ThePictureIsSavedAsItIsShown;
    procedure TheNameOfASavedPicture;
    procedure TheCdLineIsAtTheTopOfACd;
    procedure ARightClickAndTheMenuKeyOpenTheMenu;
    procedure AnotherTrackTakesItsPlace;
    procedure ManyTracksInARowLeaveNothing;
    procedure AFileThatCannotBeReadIsSaid;
    procedure ItWaitsForATagSave;
    procedure EscapeClosesIt;
    procedure TheNameOfATrack;
    procedure ClippingIsMarkedBelowThePicture;
    procedure ATrackWithoutClippingSaysSo;
    procedure TheNumberOfPlacesIsSaid;
    procedure PointingAtAMarkTellsItsTime;
    procedure TheClippingRowNeverMovesThePicture;
    procedure APictureOfARealTrack;
  end;

implementation

uses
  Windows, Math, TestHelpers, AuAudioTypes, ALCueSheet, AuGfx, AuTheme, AuForms, uOSUtils, uAudioUtils;

var
  BusyName: string = '';     // the file the made-up tag writer wants
  BusyAsked: Integer = 0;
  BusyFrom: Integer = 0;     // wanted from this question on
  BusySleep: Integer = 0;    // every question takes this long

function GetProcessHandleCount(AProcess: THandle; out ACount: DWORD): BOOL; stdcall; external 'kernel32.dll';

function MadeUpBusy(const AFile: string): Boolean;
begin
  Inc(BusyAsked);
  if BusySleep > 0 then Sleep(BusySleep);
  Result := (BusyName <> '') and SameText(AFile, BusyName) and (BusyAsked > BusyFrom);
end;

{ TTestSpectrogram }

procedure TTestSpectrogram.SetUp;
begin
  FDir := CreateTestDir;
  BusyName := '';
  BusyAsked := 0;
  BusyFrom := 0;
  BusySleep := 0;
  FStopCalls := 0;
  FStopAfter := 0;
  SpectrogramFileBusy := nil;
  ForgetCueSheets;
  CueFilesEnabled := True;
end;

procedure TTestSpectrogram.TearDown;
begin
  WaitForSpectrograms(3000);
  SpectrogramFileBusy := nil;
  ForgetCueSheets;
  RemoveTestDir(FDir);
end;

function TTestSpectrogram.StopLater: Boolean;
begin
  Inc(FStopCalls);
  Result := FStopCalls > FStopAfter;
end;

// A WAV file of AFrames frames: the tones of AHz after each other, each its
// part of the file, with the peak ALevel. Only channel ASoundIn carries them
// (-1: every channel)
procedure TTestSpectrogram.WriteTones(const AFile: string; ARate, ABits, AChannels, ASoundIn, AFrames: Integer;
  const AHz: array of Double; ALevel: Double);
var
  D: TBytes = nil;
  Fr, Ch, B, P, BytesPer: Integer;
  V: Int64;
  S: Double;
begin
  BytesPer := ABits div 8;
  SetLength(D, Int64(AFrames) * AChannels * BytesPer);
  P := 0;
  for Fr := 0 to AFrames - 1 do
  begin
    S := ALevel * Sin(2 * Pi * AHz[Int64(Fr) * Length(AHz) div AFrames] * Fr / ARate);
    for Ch := 0 to AChannels - 1 do
    begin
      V := 0;
      if (ASoundIn < 0) or (Ch = ASoundIn) then V := Round(S * ((Int64(1) shl (ABits - 1)) - 1));
      for B := 0 to BytesPer - 1 do D[P + B] := Byte((V shr (8 * B)) and $FF);
      Inc(P, BytesPer);
    end;
  end;
  WriteWavData(AFile, ARate, ABits, AChannels, D);
end;

function TTestSpectrogram.Made(const AFile: string; ACols: Integer): TSpectrogram;
begin
  Result := TSpectrogram.Create(AFile, ACols);
  try
    ReadSpectrogramRaising(Result, nil);
    AssertTrue(ExtractFileName(AFile) + ': done', Result.State = sgDone);
    AssertEquals(ExtractFileName(AFile) + ': every column ready', ACols, Result.Filled);
  except
    Result.Free;
    raise;
  end;
end;

// The loudest row of column ACol is the one of AHz, at ADb; far away from it
// there is nothing
procedure TTestSpectrogram.CheckTone(const AWhat: string; P: TSpectrogram; ACol: Integer; AHz, ADb: Double);
var
  R, Best, Want: Integer;
begin
  Best := 0;
  for R := 1 to SPECTROGRAM_ROWS - 1 do
    if P.Level(ACol, R) > P.Level(ACol, Best) then Best := R;
  { row R is the bin above it }
  Want := Round(AHz * SPECTROGRAM_N / P.SampleRate) - 1;
  AssertEquals(Format('%s, column %d: the row of the tone', [AWhat, ACol]), Want, Best);
  { a level is a step of 0.47 dB }
  AssertEquals(Format('%s, column %d: its level', [AWhat, ACol]), ADb, SpectrogramLevelDb(P.Level(ACol, Best)), 0.3);
  for R := 0 to SPECTROGRAM_ROWS - 1 do
    if Abs(R - Want) > 60 then
      AssertTrue(Format('%s, column %d: row %d is %.0f dB', [AWhat, ACol, R, SpectrogramLevelDb(P.Level(ACol, R))]),
        SpectrogramLevelDb(P.Level(ACol, R)) < ADb - 70);
end;

// a frequency in the middle of a bin
function BinHz(ABin, ARate: Integer): Double;
begin
  Result := ABin * ARate / SPECTROGRAM_N;
end;

procedure TTestSpectrogram.AToneStandsAtItsFrequencyWithItsLevel;
const
  RATES: array[0..2] of Integer = (44100, 96000, 192000);
var
  I, K, C: Integer;
  P: TSpectrogram;
  F, What: string;
  Hz: Double;
begin
  for I := 0 to High(RATES) do
    for K := 0 to 2 do
    begin
      What := Format('%d bit at %d Hz', [16 + 8 * K, RATES[I]]);
      Hz := BinHz(100 + 300 * K, RATES[I]);
      F := FDir + Format('tone%d-%d.wav', [I, K]);
      WriteTones(F, RATES[I], 16 + 8 * K, 2, -1, 60000, [Hz], 0.1);
      P := Made(F, 20);
      try
        AssertEquals(What + ': the rate', RATES[I], P.SampleRate);
        AssertEquals(What + ': the bits', 16 + 8 * K, P.Bits);
        AssertEquals(What + ': the channels', 2, P.Channels);
        AssertEquals(What + ': the length', 60000 / RATES[I], P.Seconds, 0.001);
        { the first and the last column reach over the ends of the track }
        for C := 1 to 18 do CheckTone(What, P, C, Hz, -20);
      finally
        P.Free;
      end;
    end;
end;

procedure TTestSpectrogram.WhatComesAfterEachOtherStandsBesideEachOther;
var
  P: TSpectrogram;
  C: Integer;
begin
  WriteTones(FDir + 'two.wav', 48000, 24, 2, -1, 400000, [BinHz(50, 48000), BinHz(700, 48000)], 0.5);
  P := Made(FDir + 'two.wav', 40);
  try
    for C := 1 to 18 do CheckTone('First half', P, C, BinHz(50, 48000), -6);
    for C := 21 to 38 do CheckTone('Second half', P, C, BinHz(700, 48000), -6);
  finally
    P.Free;
  end;
end;

// One sample in a silent track: the loudest column is the one it lies in, in a
// short track, at its very end, and far into a long one
procedure TTestSpectrogram.AClickStandsAtItsTime;
const
  CASES: array[0..3, 0..3] of Integer =    { frames, the click, columns, how near }
    ((6000, 3000, 300, 1), (6000, 5990, 300, 3), (400000, 333333, 200, 0), (400000, 399900, 200, 0));
var
  I, C, Best, Last: Integer;
  D: TBytes = nil;
  P: TSpectrogram;
  F: string;
begin
  for I := 0 to High(CASES) do
  begin
    F := FDir + Format('click%d.wav', [I]);
    SetLength(D, 0);
    SetLength(D, CASES[I, 0] * 2);
    D[CASES[I, 1] * 2] := $FF;
    D[CASES[I, 1] * 2 + 1] := $7F;
    WriteWavData(F, 44100, 16, 1, D);
    P := Made(F, CASES[I, 2]);
    try
      Best := 0;
      for C := 1 to P.Cols - 1 do
        if P.Level(C, 500) > P.Level(Best, 500) then Best := C;
      { a window is flat at its top: the middle of the columns that are equally loud }
      Last := Best;
      while P.Level(Last + 1, 500) = P.Level(Best, 500) do Inc(Last);
      AssertTrue(Format('Click %d is heard', [I]), P.Level(Best, 500) > 0);
      AssertEquals(Format('Click %d', [I]), Int64(CASES[I, 1]) * CASES[I, 2] div CASES[I, 0], (Best + Last) / 2, CASES[I, 3]);
    finally
      P.Free;
    end;
  end;
end;

// The sound in one channel alone, each channel in turn: the mean of the
// channels' powers, the same for every one of them
procedure TTestSpectrogram.EveryChannelCounts;
const
  COUNTS: array[0..3] of Integer = (1, 2, 3, 6);
var
  I, Ch: Integer;
  P: TSpectrogram;
  F: string;
begin
  for I := 0 to High(COUNTS) do
    for Ch := 0 to COUNTS[I] - 1 do
    begin
      F := FDir + Format('ch%d-%d.wav', [COUNTS[I], Ch]);
      WriteTones(F, 48000, 16, COUNTS[I], Ch, 40000, [BinHz(300, 48000)], 0.5);
      P := Made(F, 10);
      try
        AssertEquals(COUNTS[I], P.Channels);
        CheckTone(Format('Channel %d of %d', [Ch + 1, COUNTS[I]]), P, 5, BinHz(300, 48000),
          20 * Log10(0.5) - 10 * Log10(COUNTS[I]));
      finally
        P.Free;
      end;
    end;
end;

procedure TTestSpectrogram.ACueTrackGivesItsOwnPart;
var
  P: TSpectrogram;
  C: Integer;
begin
  { ten seconds in two halves; the second track from 0:05 on }
  WriteTones(FDir + 'Album.wav', 44100, 16, 2, -1, 441000, [BinHz(80, 44100), BinHz(400, 44100)], 0.5);
  WriteFileBytes(FDir + 'Album.cue', BytesOf(
    'FILE "Album.wav" WAVE'#13#10 +
    '  TRACK 01 AUDIO'#13#10'    TITLE "One"'#13#10'    INDEX 01 00:00:00'#13#10 +
    '  TRACK 02 AUDIO'#13#10'    TITLE "Two"'#13#10'    INDEX 01 00:05:00'#13#10));
  P := Made(CueTrackPath(FDir + 'Album.wav', 2), 12);
  try
    AssertEquals('Its own length', 5.0, P.Seconds, 0.001);
    for C := 1 to 10 do CheckTone('Track 2', P, C, BinHz(400, 44100), -6);
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.AShortTrackFillsEveryColumn;
var
  P: TSpectrogram;
  C: Integer;
begin
  { fewer frames than columns, and hardly more }
  WriteTones(FDir + 'tiny.wav', 44100, 16, 1, -1, 5, [1000], 0.5);
  P := Made(FDir + 'tiny.wav', 40);
  try
    AssertEquals('A column repeats the one before it', P.Level(8, 40), P.Level(9, 40));
  finally
    P.Free;
  end;
  WriteTones(FDir + 'short.wav', 44100, 16, 2, -1, 6000, [BinHz(200, 44100)], 0.5);
  P := Made(FDir + 'short.wav', 300);
  try
    for C := 60 to 240 do CheckTone('Short', P, C, BinHz(200, 44100), -6);
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.SilenceIsTheLowestLevel;
var
  P: TSpectrogram;
  C, R: Integer;
begin
  WriteTestWav(FDir + 'silent.wav', 44100);
  P := Made(FDir + 'silent.wav', 16);
  try
    for C := 0 to 15 do
      for R := 0 to SPECTROGRAM_ROWS - 1 do
        if P.Level(C, R) <> 0 then Fail(Format('Column %d, row %d is not silent', [C, R]));
    AssertEquals('A column that is not there', 0, P.Level(16, 0));
    AssertTrue('Nor its levels', P.Column(16) = nil);
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.NoPictureOfNothing;
const
  NAMES: array[0..3] of string = ('nothing.dsf', 'nothing.dff', 'nothing.flac', 'nothing.xyz');
var
  P: TSpectrogram;
  F: string;
begin
  for F in NAMES do
  begin
    P := TSpectrogram.Create(FDir + F);
    try
      ReadSpectrogram(P, nil);
      AssertTrue(F + ' failed, and nothing raised', P.State = sgFailed);
      AssertEquals(0, P.Filled);
    finally
      P.Free;
    end;
  end;
end;

// A DSF file: the tones of AHz after each other as the bits of a second-order
// modulator. Only channel ASoundIn carries them (-1: every channel); the
// others are DSD silence
procedure TTestSpectrogram.WriteDsdTones(const AFile: string; ADsdRate, AChannels, ASoundIn: Integer;
  ASeconds: Double; const AHz: array of Double; ALevel: Double);
var
  FS: TFileStream;
  Sound, Block: TBytes;
  Bytes, Blocks, B, I, Bit, Ch, N: Integer;
  I1, I2, X, Y: Double;
  V: Byte;

  procedure Put(const AId: AnsiString; const AInts: array of Int64; const ASizes: array of Integer);
  var
    K: Integer;
  begin
    FS.WriteBuffer(AId[1], 4);
    for K := 0 to High(AInts) do FS.WriteBuffer(AInts[K], ASizes[K]);
  end;

begin
  Bytes := Round(ASeconds * ADsdRate / 8);
  Blocks := (Bytes + DSF_BLOCK_SIZE - 1) div DSF_BLOCK_SIZE;
  Sound := nil;
  SetLength(Sound, Blocks * DSF_BLOCK_SIZE);
  FillChar(Sound[0], Length(Sound), $69);
  I1 := 0;
  I2 := 0;
  for I := 0 to Bytes - 1 do
  begin
    V := 0;
    for Bit := 0 to 7 do
    begin
      X := ALevel * Sin(2 * Pi * AHz[Int64(I) * Length(AHz) div Bytes] * (Int64(I) * 8 + Bit) / ADsdRate);
      if I2 >= 0 then Y := 1 else Y := -1;
      // a DSF file holds the first bit as the lowest
      if Y > 0 then V := V or (1 shl Bit);
      I1 := I1 + 0.5 * (X - Y);
      I2 := I2 + 0.5 * (I1 - Y);
    end;
    Sound[I] := V;
  end;
  Block := nil;
  SetLength(Block, DSF_BLOCK_SIZE);
  FillChar(Block[0], Length(Block), $69);
  FS := TFileStream.Create(AFile, fmCreate);
  try
    N := Blocks * DSF_BLOCK_SIZE * AChannels;
    Put('DSD ', [28, 92 + N, 0], [8, 8, 8]);
    Put('fmt ', [52, 1, 0, AChannels, AChannels, ADsdRate, 1, Int64(Bytes) * 8, DSF_BLOCK_SIZE, 0], [8, 4, 4, 4, 4, 4, 4, 8, 4, 4]);
    Put('data', [12 + N], [8]);
    for B := 0 to Blocks - 1 do
      for Ch := 0 to AChannels - 1 do
        if (ASoundIn < 0) or (Ch = ASoundIn) then FS.WriteBuffer(Sound[B * DSF_BLOCK_SIZE], DSF_BLOCK_SIZE)
        else FS.WriteBuffer(Block[0], DSF_BLOCK_SIZE);
  finally
    FS.Free;
  end;
end;

procedure TTestSpectrogram.ADsdToneStandsAtItsFrequencyWithItsLevel;
const
  RATES: array[0..5] of Integer = (2822400, 3072000, 5644800, 11289600, 22579200, 24576000);
  { near the bottom, in the middle and near the top of the picture }
  BINS: array[0..2] of Integer = (30, 465, 985);
var
  Rate, Bin, Shown, C, R, Best: Integer;
  P: TSpectrogram;
  What: string;
begin
  for Rate in RATES do
  begin
    if Rate mod 48000 = 0 then Shown := 96000 else Shown := 88200;
    for Bin in BINS do
    begin
      What := Format('DSD at %d, bin %d', [Rate, Bin]);
      WriteDsdTones(FDir + 'tone.dsf', Rate, 2, -1, 0.3, [BinHz(Bin, Shown)], 0.25);
      P := Made(FDir + 'tone.dsf', 6);
      try
        AssertEquals(What + ': shown up to half of', Shown, P.SampleRate);
        AssertEquals(What + ': DSD rate', Rate, P.DsdRate);
        AssertEquals(What + ': no bit depth', 0, P.Bits);
        AssertEquals(What + ': channels', 2, P.Channels);
        AssertEquals(What + ': length', 0.3, P.Seconds, 0.001);
        { (the modulator needs the first moment to settle) }
        for C := 1 to 4 do
        begin
          Best := 0;
          for R := 1 to SPECTROGRAM_ROWS - 1 do
            if P.Level(C, R) > P.Level(C, Best) then Best := R;
          AssertEquals(What + ': the row of the tone', Bin - 1, Best);
          AssertEquals(What + ': its level', 20 * Log10(0.25), SpectrogramLevelDb(P.Level(C, Best)), 0.4);
          { up to 20 kHz the noise of the modulator is far below it }
          for R := 0 to 460 do
            if Abs(R - Best) > 60 then
              AssertTrue(Format('%s: row %d is %.0f dB', [What, R, SpectrogramLevelDb(P.Level(C, R))]),
                SpectrogramLevelDb(P.Level(C, R)) < -72);
        end;
      finally
        P.Free;
      end;
    end;
  end;
end;

// The samples are made at 176.4 kHz: a tone of 140 kHz would stand at 36.4
procedure TTestSpectrogram.WhatLiesAboveDoesNotFoldIntoADsdPicture;
const
  HZ: array[0..3] of Double = (134000, 140000, 160000, 176400 + 20000);
  RATES: array[0..1] of Integer = (11289600, 22579200);
var
  F: Double;
  Rate, C, R: Integer;
  P: TSpectrogram;
begin
  for Rate in RATES do
    for F in HZ do
    begin
      WriteDsdTones(FDir + 'above.dsf', Rate, 2, -1, 0.2, [F], 0.5);
      P := Made(FDir + 'above.dsf', 4);
      try
        for C := 1 to 2 do
          for R := 0 to SPECTROGRAM_ROWS - 1 do
            AssertTrue(Format('%.0f Hz at %d: row %d is %.0f dB', [F, Rate, R, SpectrogramLevelDb(P.Level(C, R))]),
              SpectrogramLevelDb(P.Level(C, R)) < -92);
      finally
        P.Free;
      end;
    end;
end;

procedure TTestSpectrogram.EveryChannelOfADsdFileCounts;
const
  COUNTS: array[0..2] of Integer = (1, 2, 5);
var
  N, Ch: Integer;
  P: TSpectrogram;
  What: string;
begin
  for N in COUNTS do
    for Ch := 0 to N - 1 do
    begin
      What := Format('channel %d of %d', [Ch + 1, N]);
      WriteDsdTones(FDir + 'ch.dsf', 2822400, N, Ch, 0.3, [BinHz(100, 88200)], 0.5);
      P := Made(FDir + 'ch.dsf', 6);
      try
        AssertEquals(What, N, P.Channels);
        AssertEquals(What + ': its level', 20 * Log10(0.5) - 10 * Log10(N), SpectrogramLevelDb(P.Level(3, 99)), 0.4);
      finally
        P.Free;
      end;
    end;
end;

// Two tones, each half of the file, in 40 columns: the change is in the
// middle, to the column; and the length of the file fills the picture
procedure TTestSpectrogram.TonesOfADsdFileStandAtTheirTime;
const
  RATES: array[0..1] of Integer = (2822400, 11289600);
var
  Rate, C: Integer;
  P: TSpectrogram;
  A, B: Double;
begin
  for Rate in RATES do
  begin
    WriteDsdTones(FDir + 'two.dsf', Rate, 1, -1, 2, [BinHz(50, 88200), BinHz(200, 88200)], 0.5);
    P := Made(FDir + 'two.dsf', 40);
    try
      for C := 1 to 38 do
      begin
        A := SpectrogramLevelDb(P.Level(C, 49));
        B := SpectrogramLevelDb(P.Level(C, 199));
        if C < 19 then AssertTrue(Format('Column %d: the first tone (%.0f, %.0f)', [C, A, B]), (A > -7) and (B < -60))
        else if C > 20 then AssertTrue(Format('Column %d: the second (%.0f, %.0f)', [C, A, B]), (B > -7) and (A < -60));
      end;
      { the two columns at the change: each is nearly all its own tone }
      AssertTrue('Just before', SpectrogramLevelDb(P.Level(19, 49)) > SpectrogramLevelDb(P.Level(19, 199)) + 10);
      AssertTrue('Just after', SpectrogramLevelDb(P.Level(20, 199)) > SpectrogramLevelDb(P.Level(20, 49)) + 10);
      AssertEquals('Full to its end', 20 * Log10(0.5), SpectrogramLevelDb(P.Level(39, 199)), 1.5);
    finally
      P.Free;
    end;
  end;
end;

// As many samples as columns: the last ones are there too
procedure TTestSpectrogram.AShortDsdFileFillsEveryColumn;
var
  P: TSpectrogram;
  C, R, Loud: Integer;
begin
  WriteTestDsf(FDir + 'short.dsf', 4096);
  P := Made(FDir + 'short.dsf', 2048);
  try
    for C := 0 to 2047 do
    begin
      Loud := 0;
      for R := 0 to SPECTROGRAM_ROWS - 1 do
        if P.Level(C, R) > 0 then Inc(Loud);
      AssertTrue(Format('Column %d is empty', [C]), Loud > 0);
    end;
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.ADffFileShowsWhatTheDsfFileShows;
var
  A, B: TSpectrogram;
  C, R, Loud: Integer;
begin
  WriteTestDsf(FDir + 'same.dsf', 10 * 4096);
  WriteTestDff(FDir + 'same.dff', 10 * 4096);
  A := Made(FDir + 'same.dsf', 12);
  try
    B := Made(FDir + 'same.dff', 12);
    try
      Loud := 0;
      AssertEquals(A.Seconds, B.Seconds, 1e-9);
      AssertEquals(A.DsdRate, B.DsdRate);
      for C := 0 to 11 do
        for R := 0 to SPECTROGRAM_ROWS - 1 do
        begin
          AssertEquals(Format('Column %d, row %d', [C, R]), A.Level(C, R), B.Level(C, R));
          if A.Level(C, R) > 100 then Inc(Loud);
        end;
      AssertTrue('Something is there', Loud > 0);
    finally
      B.Free;
    end;
  finally
    A.Free;
  end;
end;

// A rate no DSD file has: no picture, and no table made for it
procedure TTestSpectrogram.ADsdHeaderThatCannotBeGivesNoPicture;
const
  RATES: array[0..3] of Integer = (0, 44100, 2147483647, -5);
var
  Rate: Integer;
  P: TSpectrogram;
  FS: TFileStream;
begin
  for Rate in RATES do
  begin
    WriteTestDsf(FDir + 'odd.dsf', 40960);
    FS := TFileStream.Create(FDir + 'odd.dsf', fmOpenReadWrite);
    try
      FS.Position := 28 + 28;
      FS.WriteBuffer(Rate, 4);
    finally
      FS.Free;
    end;
    P := TSpectrogram.Create(FDir + 'odd.dsf', 10);
    try
      ReadSpectrogram(P, nil);
      AssertTrue(Format('A rate of %d', [Rate]), P.State = sgFailed);
    finally
      P.Free;
    end;
  end;
end;

procedure TTestSpectrogram.AStopEndsTheReadOfADsdFile;
var
  P: TSpectrogram;
begin
  WriteTestDsf(FDir + 'long.dsf', 100 * 4096);
  FStopAfter := 6;
  P := TSpectrogram.Create(FDir + 'long.dsf', 100);
  try
    ReadSpectrogramRaising(P, @StopLater);
    AssertTrue('Stopped', P.State = sgStopped);
    AssertTrue('Some columns are there', P.Filled > 0);
    AssertTrue('Not all of them', P.Filled < 100);
    AssertEquals('Asked no more', 7, FStopCalls);
  finally
    P.Free;
  end;
end;

// (the frames of an MP3 file: 128 kbps at 44.1 kHz, each 417 or 418 bytes)
procedure TTestSpectrogram.ALossyFileSaysItsBitRate;
var
  P: TSpectrogram;
  FS: TFileStream;
  Frame: array[0..416] of Byte;
  I: Integer;
begin
  FillChar(Frame, SizeOf(Frame), 0);
  Frame[0] := $FF;
  Frame[1] := $FB;
  Frame[2] := $90;
  Frame[3] := $C4;
  FS := TFileStream.Create(FDir + 'one.mp3', fmCreate);
  try
    for I := 1 to 60 do FS.WriteBuffer(Frame, SizeOf(Frame));
  finally
    FS.Free;
  end;
  P := Made(FDir + 'one.mp3', 8);
  try
    AssertEquals('Its bit rate', 128, P.Kbps);
    AssertEquals('No bit depth', 0, P.Bits);
    AssertEquals(44100, P.SampleRate);
  finally
    P.Free;
  end;
  WriteTones(FDir + 'pcm.wav', 44100, 16, 2, -1, 20000, [1000], 0.5);
  P := Made(FDir + 'pcm.wav', 8);
  try
    AssertEquals('A lossless file has none', 0, P.Kbps);
    AssertEquals(16, P.Bits);
    AssertEquals('Nor a DSD rate', 0, P.DsdRate);
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.AStopEndsTheRead;
var
  P: TSpectrogram;
begin
  WriteTones(FDir + 'long.wav', 44100, 16, 2, -1, 200000, [1000], 0.5);
  FStopAfter := 5;
  P := TSpectrogram.Create(FDir + 'long.wav', 100);
  try
    ReadSpectrogramRaising(P, @StopLater);
    AssertTrue('Stopped', P.State = sgStopped);
    AssertTrue('Some columns are there', P.Filled > 0);
    AssertTrue('Not all of them', P.Filled < 100);
    AssertEquals('Asked no more', 6, FStopCalls);
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.AFileWantedElsewhereIsLetGo;
var
  P: TSpectrogram;
  F: string;
begin
  F := FDir + 'wanted.wav';
  WriteTones(F, 44100, 16, 2, -1, 200000, [1000], 0.5);
  SpectrogramFileBusy := @MadeUpBusy;
  BusyName := F;
  { before it is opened }
  P := TSpectrogram.Create(F, 100);
  try
    ReadSpectrogramRaising(P, nil);
    AssertTrue('Not opened', P.State = sgStopped);
    AssertFalse('Nothing known of it', P.FormatKnown);
  finally
    P.Free;
  end;
  { between two blocks }
  BusyAsked := 0;
  BusyFrom := 4;
  P := TSpectrogram.Create(F, 100);
  try
    ReadSpectrogramRaising(P, nil);
    AssertTrue('Let go', P.State = sgStopped);
    AssertTrue('Begun', P.FormatKnown and (P.Filled > 0) and (P.Filled < 100));
    AssertTrue('The file is free', SysUtils.DeleteFile(F));
  finally
    P.Free;
  end;
end;

procedure TTestSpectrogram.AThreadThatIsLetGoIsFreed;
var
  T: TSpectrogramThread;
  I: Integer;
begin
  WriteTones(FDir + 'long.wav', 44100, 16, 2, -1, 400000, [1000], 0.5);
  { (what is not freed shows in the heap report of the run) }
  for I := 1 to 3 do
  begin
    T := TSpectrogramThread.Create(FDir + 'long.wav');
    if I = 2 then T.WaitFor;
    RetireSpectrogram(T);
    AssertTrue('The caller has it no more', T = nil);
  end;
  WaitForSpectrograms(5000);
  AssertTrue('The file is free', SysUtils.DeleteFile(FDir + 'long.wav'));
end;

// A read that would take three seconds ends within a block
procedure TTestSpectrogram.AThreadThatIsLetGoStops;
var
  T: TSpectrogramThread;
  T0: QWord;
begin
  WriteTones(FDir + 'slow.wav', 44100, 16, 1, -1, 500000, [1000], 0.5);
  SpectrogramFileBusy := @MadeUpBusy;
  BusySleep := 100;
  T := TSpectrogramThread.Create(FDir + 'slow.wav');
  Sleep(150);
  T0 := GetTickCount64;
  RetireSpectrogram(T);
  AssertTrue('Nobody waits for it', GetTickCount64 - T0 < 80);
  WaitForSpectrograms(5000);
  AssertTrue(Format('Ended after %d ms', [GetTickCount64 - T0]), GetTickCount64 - T0 < 1000);
end;

// A drive that does not answer: nobody waits longer than asked, the program is
// told of the thread, and the thread is freed once it has ended
procedure TTestSpectrogram.AThreadThatHangsAtTheExitIsLeftBehind;
var
  T: TSpectrogramThread;
  T0: QWord;
begin
  WriteTones(FDir + 'hang.wav', 44100, 16, 1, -1, 100000, [1000], 0.5);
  SpectrogramFileBusy := @MadeUpBusy;
  AssertFalse('Nothing hangs yet', ThreadsLeftBehind);
  BusySleep := 700;
  T := TSpectrogramThread.Create(FDir + 'hang.wav');
  Sleep(150);
  RetireSpectrogram(T);
  T0 := GetTickCount64;
  WaitForSpectrograms(100);
  AssertTrue('Not waited for', GetTickCount64 - T0 < 400);
  AssertTrue('The program knows of it', ThreadsLeftBehind);
  BusySleep := 0;
  while ThreadsLeftBehind and (GetTickCount64 - T0 < 5000) do Sleep(10);
  AssertFalse('Freed when it had ended', ThreadsLeftBehind);
end;

// A silent file with AValues from each of the frames of APlaces on. A place
// may be given as Frame + Channel * 10000000
function TTestSpectrogram.ClipsOf(const AWhat: string; ARate, ABits, AChannels, AFrames: Integer;
  const APlaces, AValues: array of Integer; ACols: Integer): TSpectrogram;
var
  D: TBytes = nil;
  I, K, B, P, BytesPer: Integer;
  F: string;
begin
  BytesPer := ABits div 8;
  SetLength(D, AFrames * AChannels * BytesPer);
  for I := 0 to High(APlaces) do
    for K := 0 to High(AValues) do
    begin
      P := ((APlaces[I] mod 10000000 + K) * AChannels + APlaces[I] div 10000000) * BytesPer;
      for B := 0 to BytesPer - 1 do D[P + B] := Byte((Int64(AValues[K]) shr (8 * B)) and $FF);
    end;
  F := FDir + AWhat + '.wav';
  WriteWavData(F, ARate, ABits, AChannels, D);
  Result := Made(F, ACols);
end;

procedure TTestSpectrogram.CheckClips(const AWhat: string; AWant, ABits: Integer; const AValues: array of Integer);
begin
  with ClipsOf(AWhat, 44100, ABits, 2, 60000, [30000], AValues) do
  try
    AssertEquals(AWhat, AWant, ClipPlaces);
  finally
    Free;
  end;
end;

procedure TTestSpectrogram.ThreeInARowAtFullScaleAreClipping;
begin
  CheckClips('16 bit, two', 0, 16, [32767, 32767]);
  CheckClips('16 bit, three', 1, 16, [32767, 32767, 32767]);
  CheckClips('16 bit, three at the bottom', 1, 16, [-32768, -32768, -32768]);
  CheckClips('16 bit, the bottom as far as the top', 1, 16, [-32767, -32767, -32767]);
  CheckClips('16 bit, up and down', 0, 16, [32767, -32768, 32767, -32768, 32767, -32768]);
  CheckClips('16 bit, with a gap', 0, 16, [32767, 32767, 0, 32767, 32767]);
  CheckClips('16 bit, one step lower', 0, 16, [32766, 32766, 32766, 32766]);
  CheckClips('24 bit, three', 1, 24, [8388607, 8388607, 8388607]);
  CheckClips('24 bit, made from 16', 1, 24, [32767 * 256, 32767 * 256, 32767 * 256]);
  CheckClips('24 bit, a round peak', 0, 24, [8388605, 8388607, 8388606]);
  CheckClips('24 bit, just below', 0, 24, [8388000, 8388000, 8388000]);
  CheckClips('32 bit, three', 1, 32, [2147483647, 2147483647, 2147483647]);
end;

// The blocks have 16384 frames: a run that lies across the border, wherever
// it begins, and the end of the file right behind one
procedure TTestSpectrogram.ClippingAtTheBorderOfABlockCountsOnce;
var
  I: Integer;
begin
  for I := 16380 to 16386 do
    with ClipsOf('border', 48000, 16, 2, 60000, [I], [32767, 32767, 32767, 32767, 32767]) do
    try
      { (a place has 480 frames; no border of one lies here) }
      AssertEquals('From ' + IntToStr(I), 1, ClipPlaces);
    finally
      Free;
    end;
  { just as long as it takes: a block that forgot the one before sees none }
  for I := 16380 to 16386 do
    with ClipsOf('short', 48000, 24, 2, 60000, [10000000 + I], [8388607, 8388607, 8388607]) do
    try
      AssertEquals('Three from ' + IntToStr(I), 1, ClipPlaces);
    finally
      Free;
    end;
  with ClipsOf('end', 48000, 16, 1, 60000, [59997], [32767, 32767, 32767]) do
  try
    AssertEquals('The last three', 1, ClipPlaces);
    AssertTrue('In the last column', ClipsIn(99, 99));
  finally
    Free;
  end;
end;

procedure TTestSpectrogram.ClippingIsCountedByTheTimeItTakes;
var
  Long_: array of Integer = nil;
  I: Integer;
begin
  with ClipsOf('both', 48000, 16, 2, 60000, [30000, 10030100], [32767, 32767, 32767]) do
  try
    AssertEquals('Both channels at the same moment', 1, ClipPlaces);
  finally
    Free;
  end;
  with ClipsOf('second', 48000, 24, 2, 60000, [10010000, 20000, 10040000], [8388607, 8388607, 8388607]) do
  try
    AssertEquals('Each channel at moments of its own', 3, ClipPlaces);
  finally
    Free;
  end;
  { a tenth of a second }
  SetLength(Long_, 4800);
  for I := 0 to High(Long_) do Long_[I] := 32767;
  with ClipsOf('long', 48000, 16, 1, 60000, [24000], Long_) do
  try
    AssertEquals('A tenth of a second', 10, ClipPlaces);
  finally
    Free;
  end;
end;

procedure TTestSpectrogram.ClippingStandsInItsColumn;
var
  C: Integer;
begin
  with ClipsOf('columns', 44100, 16, 2, 100000, [500, 33500, 99500], [32767, 32767, 32767]) do
  try
    for C := 0 to 99 do
      AssertEquals('Column ' + IntToStr(C), (C = 0) or (C = 33) or (C = 99), ClipsIn(C, C));
    AssertTrue('Several columns', ClipsIn(30, 40));
    AssertFalse('Several without', ClipsIn(34, 98));
    AssertTrue('More than there are', ClipsIn(-5, 500));
  finally
    Free;
  end;
  { a track shorter than its columns }
  with ClipsOf('short', 44100, 16, 1, 1000, [700], [32767, 32767, 32767], 2000) do
  try
    AssertTrue('At its sample', ClipsIn(1404, 1405));
    AssertFalse('Not in front', ClipsIn(0, 1399));
    AssertFalse('Not behind', ClipsIn(1410, 1999));
  finally
    Free;
  end;
end;

procedure TTestSpectrogram.ADsdFileHasNoClipping;
begin
  WriteTestDsf(FDir + 'full.dsf', 60 * 4096);
  with Made(FDir + 'full.dsf', 50) do
  try
    AssertEquals(0, ClipPlaces);
  finally
    Free;
  end;
end;

procedure TTestSpectrogram.LevelsAndDbFitEachOther;
var
  I: Integer;
begin
  AssertEquals(0, SpectrogramDbLevel(-500));
  AssertEquals(255, SpectrogramDbLevel(3));
  AssertEquals(-120.0, SpectrogramLevelDb(0), 0);
  AssertEquals(0.0, SpectrogramLevelDb(255), 0);
  for I := 0 to 255 do AssertEquals(I, SpectrogramDbLevel(SpectrogramLevelDb(I)));
end;

{ TTestSpectrogramForm }

procedure TTestSpectrogramForm.SetUp;
begin
  FDir := CreateTestDir;
  BusyName := '';
  BusyAsked := 0;
  BusyFrom := 0;
  BusySleep := 0;
  SpectrogramFileBusy := nil;
end;

procedure TTestSpectrogramForm.TearDown;
begin
  CloseSpectrogramWindow;
  SpectrogramFileBusy := nil;
  RemoveTestDir(FDir);
end;

function TTestSpectrogramForm.WaitForInfo(const AText: string; AMs: Integer): Boolean;
var
  Until_: QWord;
begin
  Until_ := GetTickCount64 + QWord(AMs);
  repeat
    Application.ProcessMessages;
    Sleep(10);
    Result := SpectrogramInfo(SpectrogramWindow) = AText;
  until Result or (GetTickCount64 > Until_);
end;

function Luminance(C: TARGB): Double;

  function Lin(V: Integer): Double;
  begin
    Result := V / 255;
    if Result <= 0.04045 then Result := Result / 12.92 else Result := Power((Result + 0.055) / 1.055, 2.4);
  end;

begin
  Result := 0.2126 * Lin((C shr 16) and $FF) + 0.7152 * Lin((C shr 8) and $FF) + 0.0722 * Lin(C and $FF);
end;

procedure TTestSpectrogramForm.EveryStepOfTheColoursIsLighter;
var
  I: Integer;
begin
  { over 4 levels (about 2 dB): neighbours may round to the same colour }
  for I := 4 to 255 do
    AssertTrue('Level ' + IntToStr(I), Luminance(SpectrogramColour(I)) > Luminance(SpectrogramColour(I - 4)));
end;

procedure TTestSpectrogramForm.TheMarksKeepTheirDistance;
const
  SECS: array[0..6] of Integer = (1, 7, 60, 200, 3000, 20000, 200000);
  WIDTHS: array[0..2] of Integer = (200, 700, 3000);
var
  Sec, Px, S: Integer;
begin
  AssertEquals('Four minutes', 30, SpectrogramTimeStep(242, 700, 70));
  AssertEquals('An hour', 600, SpectrogramTimeStep(3600, 700, 70));
  AssertEquals('48 kHz', 5, SpectrogramKHzStep(48000, 400, 30));
  AssertEquals('A CD', 2, SpectrogramKHzStep(22050, 400, 30));
  for Sec in SECS do
    for Px in WIDTHS do
    begin
      S := SpectrogramTimeStep(Sec, Px, 70);
      AssertTrue(Format('%d s on %d px: %d', [Sec, Px, S]), S / Sec * Px >= 70);
    end;
end;

procedure TTestSpectrogramForm.ThePointerReadsThePicture;
var
  F: TAuForm;
begin
  F := CreateSpectrogramDemo(nil, False);
  try
    AssertEquals('FLAC  ·  24 bit / 96 kHz  ·  stereo', SpectrogramInfo(F));
    { the middle of the track and of the axis, and the ends }
    AssertEquals('2:01  ·  24.', Copy(SpectrogramPointAt(F, 0.5, 0.5), 1, Length('2:01  ·  24.')));
    AssertEquals('0:00  ·  0.', Copy(SpectrogramPointAt(F, 0, 0), 1, Length('0:00  ·  0.')));
    AssertEquals('4:01  ·  ', Copy(SpectrogramPointAt(F, 0.9999, 0.9999), 1, Length('4:01  ·  ')));
    { beside it: what the line is for }
    AssertEquals('Point at', Copy(SpectrogramPointAt(F, -0.02, 0.5), 1, 8));
  finally
    F.Free;
  end;
  { what is not there yet has no level }
  F := CreateSpectrogramDemo(nil, True);
  try
    AssertEquals('45 %', SpectrogramInfo(F));
    AssertEquals('0:24', Copy(SpectrogramPointAt(F, 0.1, 0.5), 1, 4));
    AssertEquals('Point at', Copy(SpectrogramPointAt(F, 0.9, 0.5), 1, 8));
  finally
    F.Free;
  end;
end;

procedure TTestSpectrogramForm.ARealFileFillsTheWindow;
var
  P: string;
begin
  WriteToneWav(FDir + '01 - Tone.wav', 6000, -20, 3, 48000);
  ShowSpectrogram(nil, FDir + '01 - Tone.wav', '01 - Tone');
  AssertTrue('Done', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
  AssertEquals('No note', '', SpectrogramNote(SpectrogramWindow));
  SpectrogramWindow.Repaint;
  AssertEquals('The whole picture is drawn', 1.0, SpectrogramShown(SpectrogramWindow), 0);
  P := SpectrogramPointAt(SpectrogramWindow, 0.5, 0.25);
  AssertEquals('The tone under the pointer: ' + P, '1  ·  6.0 kHz  ·  -2', Copy(P, 4, Length('1  ·  6.0 kHz  ·  -2')));
  { (the rounding of a tone of 8 samples lies at multiples of 6 kHz) }
  P := SpectrogramPointAt(SpectrogramWindow, 0.5, 0.6);
  AssertTrue('Nothing beside it: ' + P, Pos('below -120 dB', P) > 0);
end;

procedure TTestSpectrogramForm.ADsdFileSaysWhatItIs;
var
  P: string;
begin
  WriteTestDsf(FDir + 'one.dsf', 60 * 4096);
  ShowSpectrogram(nil, FDir + 'one.dsf', 'one');
  AssertTrue('Done: ' + SpectrogramInfo(SpectrogramWindow), WaitForInfo('DSF  ·  DSD64  ·  stereo', 8000));
  AssertEquals('No note', '', SpectrogramNote(SpectrogramWindow));
  P := SpectrogramPointAt(SpectrogramWindow, 0.5, 0.9999);
  AssertTrue('The top is 44.1 kHz: ' + P, Pos('  ·  44.', P) > 0);
end;

// What is copied and saved: the name, what the file is and the picture with
// its axes, nothing while it is not complete
procedure TTestSpectrogramForm.ThePictureIsSavedAsItIsShown;
var
  F: TAuForm;
  B, C: TGfxBitmap;
  X, Y, Lit: Integer;
  Name: string;
begin
  F := CreateSpectrogramDemo(nil, True);
  try
    B := SpectrogramPicture(F);
    try
      AssertTrue('Half a picture is not handed out', B = nil);
    finally
      B.Free;
    end;
  finally
    F.Free;
  end;
  F := CreateSpectrogramDemo(nil, False);
  try
    B := SpectrogramPicture(F);
    try
      AssertTrue('A picture', B <> nil);
      AssertEquals('As wide as the window', F.ClientWidth, B.Width);
      AssertTrue('Without the line below it', B.Height < F.ClientHeight);
      { no pixel is see-through, and the bright part of the music is in it }
      Lit := 0;
      for Y := 0 to B.Height - 1 do
        for X := 0 to B.Width - 1 do
        begin
          AssertTrue(Format('Pixel %d, %d', [X, Y]), B.Row(Y)[X] shr 24 = 255);
          if Luminance(B.Row(Y)[X]) > 0.35 then Inc(Lit);
        end;
      AssertTrue('Bright pixels: ' + IntToStr(Lit), Lit > B.Width * B.Height div 100);
      Name := FDir + SpectrogramFileName('04 - Low Tide');
      AssertTrue('Saved', SaveBitmapPng(B, Name));
      C := ImageFromFile(Name, 0);
      try
        AssertTrue('Read back', C <> nil);
        AssertEquals(B.Width, C.Width);
        AssertEquals(B.Height, C.Height);
        for Y := 0 to B.Height - 1 do
          AssertTrue('Line ' + IntToStr(Y), CompareByte(B.Row(Y)^, C.Row(Y)^, B.Width * 4) = 0);
      finally
        C.Free;
      end;
    finally
      B.Free;
    end;
  finally
    F.Free;
  end;
end;

procedure TTestSpectrogramForm.TheNameOfASavedPicture;
begin
  AssertEquals('04 - Low Tide (spectrogram).png', SpectrogramFileName('04 - Low Tide'));
  AssertEquals('What a file name cannot hold', '02 - Why_ _ Part 1_2_ (spectrogram).png',
    SpectrogramFileName('02 - Why? : Part 1/2"'));
  AssertEquals('', 120 + Length(' (spectrogram).png'), Length(SpectrogramFileName(StringOfChar('a', 400))));
end;

// A row of the picture that is lighter than the ones around it, over the whole
// width: 22.05 kHz in a file of 96 kHz
procedure TTestSpectrogramForm.TheCdLineIsAtTheTopOfACd;
var
  F: TAuForm;
  B: TGfxBitmap;
  View: TControl;
  I, X, Y, Top, H, W, Best, Want: Integer;
  D, BestD: Double;

  function Mean(AY: Integer): Double;
  var
    X: Integer;
  begin
    Result := 0;
    for X := View.Left + S(70) to View.Left + S(66) + W * 9 div 10 do Result := Result + Luminance(B.Row(AY)[X]);
  end;

begin
  AssertEquals('A CD needs no line', 0.0, SpectrogramCdLine(44100), 0);
  AssertEquals('Nor what holds less', 0.0, SpectrogramCdLine(32000), 0);
  AssertEquals('48 kHz', 22050 / 24000, SpectrogramCdLine(48000), 1e-9);
  AssertEquals('DSD: half of the picture', 0.5, SpectrogramCdLine(88200), 1e-9);
  AssertEquals('192 kHz', 22050 / 96000, SpectrogramCdLine(192000), 1e-9);
  F := CreateSpectrogramDemo(nil, False);
  try
    View := nil;
    for I := 0 to F.Body.ControlCount - 1 do
      if F.Body.Controls[I].ClassNameIs('TSpectrogramView') then View := F.Body.Controls[I];
    AssertTrue('The picture', View <> nil);
    B := SpectrogramPicture(F);
    try
      { the picture begins S(16) below the top of its control and ends S(30) above the clipping strip }
      Top := View.Top + S(16);
      H := SpectrogramClipStrip(F).Top - S(30) - Top;
      W := View.Width - S(66) - S(82);
      Best := 0;
      BestD := 0;
      for Y := Top + S(10) to Top + H - S(10) do
      begin
        D := Mean(Y) - (Mean(Y - 3) + Mean(Y + 3)) / 2;
        if D > BestD then
        begin
          BestD := D;
          Best := Y;
        end;
      end;
      Want := Round(Top + H - 22.05 / 48 * H);
      AssertTrue(Format('The line is in row %d, expected %d', [Best, Want]), Abs(Best - Want) <= 1);
      { dashes: light and not light by turns }
      I := 0;
      for X := View.Left + S(66) + 1 to View.Left + S(66) + W * 9 div 10 do
        if (Luminance(B.Row(Best)[X]) > 0.15) <> (Luminance(B.Row(Best)[X - 1]) > 0.15) then Inc(I);
      AssertTrue('Its dashes: ' + IntToStr(I), I > W div S(8));
    finally
      B.Free;
    end;
  finally
    F.Free;
  end;
end;

// The messages a right-click and the menu key send
procedure TTestSpectrogramForm.ARightClickAndTheMenuKeyOpenTheMenu;
var
  View: TWinControl;
  I, Round_: Integer;

  function WaitForMenu(AOpen: Boolean): Boolean;
  var
    Until_: QWord;
  begin
    Until_ := GetTickCount64 + 3000;
    repeat
      Application.ProcessMessages;
      Sleep(10);
      Result := ((SpectrogramMenu(SpectrogramWindow) <> nil) and SpectrogramMenu(SpectrogramWindow).IsOpen) = AOpen;
    until Result or (GetTickCount64 > Until_);
  end;

begin
  WriteToneWav(FDir + 'menu.wav', 1000, -20, 1, 48000);
  ShowSpectrogram(nil, FDir + 'menu.wav', 'menu');
  AssertTrue('Read', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
  View := nil;
  for I := 0 to SpectrogramWindow.Body.ControlCount - 1 do
    if SpectrogramWindow.Body.Controls[I].ClassNameIs('TSpectrogramView') then
      View := TWinControl(SpectrogramWindow.Body.Controls[I]);
  AssertTrue('The picture', View <> nil);
  for Round_ := 1 to 2 do
  begin
    if Round_ = 1 then
    begin
      PostMessage(View.Handle, WM_RBUTTONDOWN, MK_RBUTTON, MakeLParam(200, 100));
      PostMessage(View.Handle, WM_RBUTTONUP, 0, MakeLParam(200, 100));
    end
    else
      PostMessage(SpectrogramWindow.Handle, WM_KEYDOWN, VK_APPS, 0);
    AssertTrue(Format('Way %d: the menu is open', [Round_]), WaitForMenu(True));
    AssertEquals(2, SpectrogramMenu(SpectrogramWindow).Count);
    AssertEquals('Copy picture', SpectrogramMenu(SpectrogramWindow).Item(0).Caption);
    AssertTrue(SpectrogramMenu(SpectrogramWindow).Item(0).Enabled);
    AssertEquals('Save picture...', SpectrogramMenu(SpectrogramWindow).Item(1).Caption);
    AssertTrue(SpectrogramMenu(SpectrogramWindow).Item(1).Enabled);
    { the same way again closes it; the second time the window goes with it open }
    if Round_ = 1 then
    begin
      SpectrogramMenu(SpectrogramWindow).Popup(0, 0);
      AssertTrue('Closed', WaitForMenu(False));
      Sleep(300);
    end;
  end;
  CloseSpectrogramWindow;
  Application.ProcessMessages;
  AssertTrue('The window went, with its menu open', SpectrogramWindow = nil);
end;

procedure TTestSpectrogramForm.AnotherTrackTakesItsPlace;
var
  F: TAuForm;
begin
  WriteToneWav(FDir + 'a.wav', 1000, -20, 60, 48000);
  WriteToneWav(FDir + 'b.wav', 1000, -20, 1, 44100);
  ShowSpectrogram(nil, FDir + 'a.wav', 'a');
  F := SpectrogramWindow;
  ShowSpectrogram(nil, FDir + 'b.wav', 'b');
  AssertTrue('The same window', F = SpectrogramWindow);
  AssertTrue('The other track', WaitForInfo('WAV  ·  16 bit / 44.1 kHz  ·  stereo', 8000));
  { closed while it reads }
  ShowSpectrogram(nil, FDir + 'a.wav', 'a');
  CloseSpectrogramWindow;
  AssertTrue('Gone', SpectrogramWindow = nil);
  AssertTrue('The file is free', SysUtils.DeleteFile(FDir + 'a.wav'));
end;

// One track after the other in the same window, most of them while the one
// before is still being read. AULUMIC_SPECTROGRAM_MANY = files with | between
// them: real ones in place of the made-up ones, and the numbers in the output
procedure TTestSpectrogramForm.ManyTracksInARowLeaveNothing;
var
  Files: TStringList;
  Round_, I, Half: Integer;
  Real_: string;
  Heap: array[0..2] of PtrUInt;
  Hnd, Gdi, Usr: array[0..2] of DWORD;
  F: TAuForm;

  procedure Pump(AMs: Integer);
  var
    Until_: QWord;
  begin
    Until_ := GetTickCount64 + QWord(AMs);
    repeat
      Application.ProcessMessages;
      Sleep(1);
    until GetTickCount64 >= Until_;
  end;

  { the last track read to its end, every thread of the ones before gone }
  procedure Settle(AAt: Integer);
  var
    Until_: QWord;
  begin
    ShowSpectrogram(nil, Files[0], 'the same');
    Until_ := GetTickCount64 + 60000;
    while (SpectrogramShown(SpectrogramWindow) < 1) and (GetTickCount64 < Until_) do Pump(5);
    AssertEquals('The picture is whole', 1.0, SpectrogramShown(SpectrogramWindow), 0);
    WaitForSpectrograms(5000);
    Pump(300);
    Heap[AAt] := GetFPCHeapStatus.CurrHeapUsed;
    Hnd[AAt] := 0;
    GetProcessHandleCount(GetCurrentProcess, Hnd[AAt]);
    Gdi[AAt] := GetGuiResources(GetCurrentProcess, 0);
    Usr[AAt] := GetGuiResources(GetCurrentProcess, 1);
  end;

begin
  Files := TStringList.Create;
  try
    Real_ := SysUtils.GetEnvironmentVariable('AULUMIC_SPECTROGRAM_MANY');
    if Real_ <> '' then ExtractStrings(['|'], [], PChar(Real_), Files)
    else
    begin
      WriteToneWav(FDir + 'm1.wav', 1000, -20, 20, 48000);
      WriteToneWav(FDir + 'm2.wav', 1000, -20, 1, 44100);
      WriteToneWav(FDir + 'm3.wav', 3000, -20, 60, 96000);
      Files.Add(FDir + 'm1.wav');
      Files.Add(FDir + 'm2.wav');
      Files.Add(FDir + 'm3.wav');
      Files.Add(FDir + 'nothing.wav');
    end;
    ShowSpectrogram(nil, Files[0], 'first');
    F := SpectrogramWindow;
    Half := 40;
    for Round_ := 0 to 2 do
    begin
      { the first round fills caches }
      for I := 1 to Half do
      begin
        ShowSpectrogram(nil, Files[I mod Files.Count], IntToStr(I));
        Pump((I * 37) mod 60);
      end;
      Settle(Round_);
    end;
    AssertTrue('One window all the time', F = SpectrogramWindow);
    if Real_ <> '' then
      for I := 0 to 2 do
        WriteLn(Format('MANY after %d tracks: heap %d KB, handles %d, GDI %d, windows %d',
          [(I + 1) * (Half + 1), Heap[I] div 1024, Hnd[I], Gdi[I], Usr[I]]));
    AssertTrue(Format('The heap: %d, %d', [Heap[1], Heap[2]]), Int64(Heap[2]) - Int64(Heap[1]) < 64 * 1024);
    AssertTrue(Format('Handles: %d, %d', [Hnd[1], Hnd[2]]), Integer(Hnd[2]) - Integer(Hnd[1]) < 10);
    AssertTrue(Format('GDI: %d, %d', [Gdi[1], Gdi[2]]), Integer(Gdi[2]) - Integer(Gdi[1]) < 5);
    AssertTrue(Format('Windows: %d, %d', [Usr[1], Usr[2]]), Integer(Usr[2]) - Integer(Usr[1]) < 5);
  finally
    Files.Free;
  end;
end;

procedure TTestSpectrogramForm.AFileThatCannotBeReadIsSaid;
var
  Until_: QWord;
begin
  ShowSpectrogram(nil, FDir + 'nothing.flac', 'nothing');
  Until_ := GetTickCount64 + 5000;
  while (SpectrogramNote(SpectrogramWindow) <> 'This file could not be read.') and (GetTickCount64 < Until_) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
  AssertEquals('This file could not be read.', SpectrogramNote(SpectrogramWindow));
  AssertEquals('', SpectrogramInfo(SpectrogramWindow));
end;

procedure TTestSpectrogramForm.ItWaitsForATagSave;
var
  Until_: QWord;
begin
  WriteToneWav(FDir + 'tags.wav', 1000, -20, 2, 48000);
  SpectrogramFileBusy := @MadeUpBusy;
  BusyName := FDir + 'tags.wav';
  ShowSpectrogram(nil, BusyName, 'tags');
  AssertEquals('Waiting until the tags are saved...', SpectrogramNote(SpectrogramWindow));
  AssertFalse('Still waiting', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 400));
  BusyName := '';
  AssertTrue('Read once the file is free', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
  { wanted while it is being read: let go, and read anew afterwards }
  WriteToneWav(FDir + 'later.wav', 1000, -20, 20, 48000);
  BusyAsked := 0;
  BusyFrom := 12;
  BusySleep := 5;
  BusyName := FDir + 'later.wav';
  ShowSpectrogram(nil, BusyName, 'later');
  Until_ := GetTickCount64 + 5000;
  while (SpectrogramNote(SpectrogramWindow) <> 'Waiting until the tags are saved...') and (GetTickCount64 < Until_) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
  AssertEquals('Let go', 'Waiting until the tags are saved...', SpectrogramNote(SpectrogramWindow));
  BusyName := '';
  BusySleep := 0;
  AssertTrue('Read anew', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
end;

// (the window holds nothing that takes the keyboard)
procedure TTestSpectrogramForm.EscapeClosesIt;
var
  Until_: QWord;
begin
  WriteToneWav(FDir + 'esc.wav', 1000, -20, 1, 48000);
  ShowSpectrogram(nil, FDir + 'esc.wav', 'esc');
  AssertTrue('Read', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
  PostMessage(SpectrogramWindow.Handle, WM_KEYDOWN, VK_ESCAPE, 0);
  Until_ := GetTickCount64 + 3000;
  while (SpectrogramWindow <> nil) and (GetTickCount64 < Until_) do
  begin
    Application.ProcessMessages;
    Sleep(10);
  end;
  AssertTrue('Closed', SpectrogramWindow = nil);
end;

procedure TTestSpectrogramForm.TheNameOfATrack;
begin
  AssertEquals('04 - Low Tide', SpectrogramTitle('C:\Music\04 - Low Tide.flac', 'Low Tide'));
  AssertEquals('03 - Salt in the Air', SpectrogramTitle(CueTrackPath('C:\Music\Album.flac', 3), 'Salt in the Air'));
  AssertEquals('Album (track 3)', SpectrogramTitle(CueTrackPath('C:\Music\Album.flac', 3), ''));
end;

// With the environment variable AULUMIC_SPECTROGRAM = <music file>|<picture.png>:
// the window with that file as a picture (AULUMIC_SPECTROGRAM_LIGHT=1: in the light
// theme), and the time the read took. Else nothing.
// The strip has a light mark where a column clips and none elsewhere, in both
// themes and as far as the picture is made; the number comes with its end
procedure TTestSpectrogramForm.ClippingIsMarkedBelowThePicture;
var
  F: TAuForm;
  B: TGfxBitmap;
  R: TRect;
  Theme, X, Y, C, Marks, Left_: Integer;
  Mark, Before: Boolean;
begin
  F := CreateSpectrogramDemo(nil, True);
  try
    R := SpectrogramClipStrip(F);
    AssertTrue('Marks while it is being read', R.Right > R.Left);
    AssertEquals('No number yet', 'Looking for clipping...', SpectrogramClipText(F));
  finally
    F.Free;
  end;
  for Theme := 0 to 1 do
  begin
    if Theme = 1 then SetTheme(tmLight, 0, False);
    F := CreateSpectrogramDemo(nil, False);
    try
      AssertEquals('Clipping in 19 places', SpectrogramClipText(F));
      R := SpectrogramClipStrip(F);
      B := SpectrogramPicture(F);
      try
        AssertTrue('The row is in the picture', B.Height > R.Bottom + S(26));
        C := 0;
        for Y := R.Bottom + S(4) to R.Bottom + S(22) do
          for X := R.Left to R.Left + S(150) do
            if Abs(Luminance(B.Row(Y)[X]) - Luminance(B.Row(R.Bottom + S(2))[X])) > 0.15 then Inc(C);
        AssertTrue(Format('The sentence is right below it (%d pixels)', [C]), C > 60);
        Y := (R.Top + R.Bottom) div 2;
        Marks := 0;
        Left_ := 0;
        Before := False;
        for X := R.Left to R.Right - 1 do
        begin
          Mark := Abs(Luminance(B.Row(Y)[X]) - Luminance(B.Row(Y)[R.Left + 1])) > 0.4;
          if Mark and not Before then
          begin
            Inc(Marks);
            { the marks of the made-up track }
            C := Integer(Int64(X - R.Left) * 2048 div (R.Right - R.Left));
            if Marks = 1 then Left_ := C;
            AssertTrue(Format('A mark at column %d', [C]), (C > 400) and (C < 1880));
          end;
          Before := Mark;
        end;
        AssertTrue(Format('%d marks', [Marks]), (Marks >= 14) and (Marks <= 19));
        AssertEquals('The first one', 411, Left_, 3);
      finally
        B.Free;
      end;
    finally
      F.Free;
    end;
  end;
  SetTheme(tmDark, 0, False);
end;

procedure TTestSpectrogramForm.ATrackWithoutClippingSaysSo;
var
  R: TRect;
begin
  WriteToneWav(FDir + '01 - Tone.wav', 6000, -20, 3, 48000);
  ShowSpectrogram(nil, FDir + '01 - Tone.wav', '01 - Tone');
  AssertTrue('Done', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  stereo', 8000));
  AssertEquals('No clipping found', SpectrogramClipText(SpectrogramWindow));
  R := SpectrogramClipStrip(SpectrogramWindow);
  AssertTrue('An empty strip', R.Right > R.Left);
  AssertEquals('Nothing to point at', SpectrogramPointAt(SpectrogramWindow, -1, 0.5),
    SpectrogramPointAtClip(SpectrogramWindow, 0.5));
  { DSD is not looked through, so nothing is said }
  WriteTestDsf(FDir + 'one.dsf', 60 * 4096);
  ShowSpectrogram(nil, FDir + 'one.dsf', 'one');
  AssertTrue('Done', WaitForInfo('DSF  ·  DSD64  ·  stereo', 8000));
  AssertEquals('DSD', '', SpectrogramClipText(SpectrogramWindow));
  R := SpectrogramClipStrip(SpectrogramWindow);
  AssertEquals('DSD: no strip', 0, R.Right - R.Left);
end;

procedure TTestSpectrogramForm.TheNumberOfPlacesIsSaid;

  procedure Check(const AName, AWant: string; APlaces: Integer);
  var
    D: TBytes = nil;
    I, K: Integer;
  begin
    SetLength(D, 48000 * 12 * 2);
    for I := 0 to APlaces - 1 do
      for K := 0 to 2 do
      begin
        D[(I * 480 + 100 + K) * 2] := $FF;
        D[(I * 480 + 100 + K) * 2 + 1] := $7F;
      end;
    WriteWavData(FDir + AName + '.wav', 48000, 16, 1, D);
    ShowSpectrogram(nil, FDir + AName + '.wav', AName);
    AssertTrue('Done', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  mono', 8000));
    AssertEquals(AName, AWant, SpectrogramClipText(SpectrogramWindow));
  end;

begin
  Check('One', 'Clipping in 1 place', 1);
  Check('Many', 'Clipping in ' + FormatFloat('#,##0', 1100) + ' places', 1100);
  { another track: nothing is left of the one before }
  Check('None', 'No clipping found', 0);
end;

procedure TTestSpectrogramForm.PointingAtAMarkTellsItsTime;
const
  HINT_ = 'Point at the picture to read a time, a frequency and its level.';
var
  D: TBytes = nil;
  W: Integer;
  B1, B2: TGfxBitmap;

  { clipping of ALen samples from ASecond on, at 48 kHz mono }
  procedure Clip(ASecond: Double; ALen: Integer);
  var
    K, P: Integer;
  begin
    P := Round(ASecond * 48000);
    for K := P to P + ALen - 1 do
    begin
      D[K * 2] := $FF;
      D[K * 2 + 1] := $7F;
    end;
  end;

  { AOff pixels beside the place }
  function At(ASecond: Double; AOff: Integer = 0): string;
  begin
    Result := SpectrogramPointAtClip(SpectrogramWindow, ASecond / 40 + (AOff + 0.5) / W);
  end;

begin
  { 40 s: a column is 19.5 ms }
  SetLength(D, 48000 * 40 * 2);
  Clip(4.505, 3);
  Clip(11.9, 3);
  Clip(12.2, 3);
  Clip(20.302, 3);
  Clip(20.312, 3);
  Clip(20.322, 3);
  Clip(30.0, 48000 * 6);
  WriteWavData(FDir + 'marks.wav', 48000, 16, 1, D);
  ShowSpectrogram(nil, FDir + 'marks.wav', 'marks');
  AssertTrue('Done', WaitForInfo('WAV  ·  16 bit / 48 kHz  ·  mono', 8000));
  W := SpectrogramClipStrip(SpectrogramWindow).Right - SpectrogramClipStrip(SpectrogramWindow).Left;
  AssertEquals('Clipping at 0:04', At(4.505));
  AssertEquals('A little beside it', 'Clipping at 0:04', At(4.505, S(4)));
  AssertEquals('On the other side', 'Clipping at 0:04', At(4.505, -S(4)));
  AssertEquals('Too far away', HINT_, At(4.505, S(12)));
  AssertEquals('The nearer of two', 'Clipping at 0:11', At(11.9));
  AssertEquals('And the other one', 'Clipping at 0:12', At(12.2));
  AssertEquals('Several places', 'Clipping at 0:20  ·  3 places', At(20.31));
  { a passage that clips for six seconds is one mark: its time is the pointer's }
  AssertEquals('The beginning', 'Clipping at 0:30', Copy(At(30.3), 1, 16));
  AssertEquals('Further on', 'Clipping at 0:34', Copy(At(34.5), 1, 16));
  AssertEquals('Back on the picture', '0:20', Copy(SpectrogramPointAt(SpectrogramWindow, 0.505, 0.5), 1, 4));
  { the mark under the pointer is taller, not in the picture that is saved }
  B1 := SpectrogramPicture(SpectrogramWindow);
  try
    At(4.505);
    B2 := SpectrogramPicture(SpectrogramWindow);
    try
      AssertEquals('The same picture', 0, CompareByte(B1.Row(0)^, B2.Row(0)^, B1.Stride * B1.Height));
    finally
      B2.Free;
    end;
  finally
    B1.Free;
  end;
end;

procedure TTestSpectrogramForm.TheClippingRowNeverMovesThePicture;
var
  F: TAuForm;
  R1, R2: TRect;
begin
  F := CreateSpectrogramDemo(nil, True);
  try
    R1 := SpectrogramClipStrip(F);
  finally
    F.Free;
  end;
  F := CreateSpectrogramDemo(nil, False);
  try
    R2 := SpectrogramClipStrip(F);
    AssertTrue('While it is read and after', EqualRect(R1, R2));
    { in the smallest window the picture still has most of the room }
    F.HandleNeeded;
    F.Width := F.Constraints.MinWidth;
    F.Height := F.Constraints.MinHeight;
    R2 := SpectrogramClipStrip(F);
    AssertTrue(Format('The strip is in the window: %d of %d', [R2.Bottom, F.ClientHeight]),
      (R2.Bottom + S(22) < F.ClientHeight) and (R2.Top > S(210)));
  finally
    F.Free;
  end;
end;

procedure TTestSpectrogramForm.APictureOfARealTrack;
var
  Env, F, Png: string;
  T: QWord;
  I: Integer;
  P: TSpectrogram;
begin
  Env := SysUtils.GetEnvironmentVariable('AULUMIC_SPECTROGRAM');
  if Pos('|', Env) = 0 then Exit;
  F := Copy(Env, 1, Pos('|', Env) - 1);
  Png := Copy(Env, Pos('|', Env) + 1, MaxInt);
  P := TSpectrogram.Create(F);
  try
    T := GetTickCount64;
    ReadSpectrogramRaising(P, nil);
    T := GetTickCount64 - T;
    WriteLn(Format('SPECTROGRAM %.1f s of sound at %d Hz read in %d ms, clipping in %d places',
      [P.Seconds, P.SampleRate, T, P.ClipPlaces], PointSettings));
  finally
    P.Free;
  end;
  if SysUtils.GetEnvironmentVariable('AULUMIC_SPECTROGRAM_LIGHT') = '1' then SetTheme(tmLight, 0, False);
  ShowSpectrogram(nil, F, SpectrogramTitle(F, ''));
  T := GetTickCount64;
  while (Pos(' · ', SpectrogramInfo(SpectrogramWindow)) = 0) and (GetTickCount64 - T < 60000) do
  begin
    Application.ProcessMessages;
    Sleep(20);
  end;
  SpectrogramWindow.SaveImage(Png);
  SetTheme(tmDark, 0, False);
  { drawing the whole picture at the size of a 4K screen and at its own }
  for I := 0 to 1 do
  begin
    if I = 0 then SpectrogramWindow.SetBounds(0, 0, 3800, 2000)
    else SpectrogramWindow.SetBounds(0, 0, 1350, 980);
    T := GetTickCount64;
    SpectrogramWindow.Repaint;
    Application.ProcessMessages;
    WriteLn(Format('SPECTROGRAM drawn at %d x %d in %d ms', [SpectrogramWindow.Width, SpectrogramWindow.Height, GetTickCount64 - T]));
  end;
end;

initialization
  RegisterTests([TTestSpectrogram, TTestSpectrogramForm]);

end.
