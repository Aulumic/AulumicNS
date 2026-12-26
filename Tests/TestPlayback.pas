unit TestPlayback;

{$mode ObjFPC}{$H+}

{ ==============================================================================
  AulumicNS tests - TestPlayback
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Playback tests. A real TPlayThread plays generated files into the memory
  output of TestMemoryOutput (TPlayThread.OutputFactory) instead of a sound
  device: what reaches the "device" is checked sample by sample. The PCM
  files count their frames (TestHelpers.PatternSample), so a missing, doubled
  or changed frame shows.
    TTestPlayback (WAV):
    - a whole track: bit-perfect, padded to the device's container (32, 24,
      16 bits), silence after the last frame, the thread ends by itself;
      24-bit files on 32 / 24-bit devices
    - gapless at the same rate: no frame missing between the tracks, the
      device is not reopened; at another rate: reopened at the new rate, the
      new track from its first frame
    - seek: playback goes on exactly at the target frame
    - opening the device: a refused rate, no device, no device system (the
      message at once), a device in use (three more tries 1 s apart)
    - a buffer the device loses: reopened after 1 s, nothing lost or doubled
    - stop: the thread ends at once, every output is closed and freed
    - pause hands over no buffers, resume goes on without a gap
    - a DAC with 24 valid bits in a 32-bit container: bit-perfect at full
      volume; turned down, rounded to 24 bits with dither (the lowest 8 bits
      0, within 1.5 steps, no bias); a full 32-bit DAC gets the exact values
    - file names that are not plain ASCII (TestHelpers.NonAsciiName: accents,
      Japanese, an emoji) play, also as the gapless next track; a missing one
      is named intact in the error
    - a new volume and mute glide, without a step
    TTestPlaybackFlac: hand-written FLAC files (16 / 24 bit, uncompressed
    frames), decoded by AuDecFlac: bit-perfect, gapless, seek to the exact
    frame, dithered on a 24-in-32 DAC, a non-ASCII name.
    TTestPlaybackDsd: DSF and DFF files. DoP: every DSD byte arrives
    bit-reversed in its place with the 05 / FA markers alternating over the
    whole stream (also across a gapless change and a seek, and in the DSD
    silence after the end), on 32 / 24-bit devices, never touched on a
    24-in-32 DAC; a 16-bit device refuses DoP; a seek starts at a DSF block.
    DSD to PCM: opened at a 32nd of the DSD rate, fades in over 100 ms and
    out at the end, dithered on a 24-in-32 DAC. A non-ASCII name plays.
    TTestValidBitsRounding: the rounding itself (RoundSamplesToValidBits):
    the grid, full scale, the dither's shape and bias, other valid bits, the
    seed across buffers.
    TTestNativeLayouts: sizes and field offsets of the records WASAPI reads.
    TTestDeviceNames: the real device list and the name lookup by id agree
    (reading only, nothing is played).
  The device itself (WASAPI) and the sound are tested by ear. The "device in
  use" and recovery tests wait the play thread's real retry times (about 4 s
  and 1 s).
  =============================================================================}

interface

uses
  Classes, SysUtils, Windows, fpcunit, testregistry, ALAudioThread,
  ALSourceFactory, ALAudioTypes, ALAudioOutput, TestMemoryOutput, AuParamEq;

type
  TSmallIntArr = array of SmallInt;

  { TPlaybackTestBase: what every playback test needs (not registered) }
  TPlaybackTestBase = class(TTestCase)
  protected
    FDir      : string;
    FRecorder : TMemoryOutputRecorder;
    FThread   : TPlayThread;
    FSettleMs : Integer;   // TPlayThreadConfig.SettleMs of Play (0 = a normal start)
    FResample44To: Integer; // > 0 = Play resamples 44.1 kHz files to this rate
    FHeadroom : Boolean;    // TPlayThreadConfig.AutoHeadroom of Play
    FTrackGain: Boolean;    // Play applies the ReplayGain track gain of the file
    FTrebleDB : Integer;    // the tone control's treble of Play, in 0.1 dB (0 = off)
    FEqOn     : Boolean;    // the parametric equalizer of Play
    FEqProfile: TEqProfile;
    FLeadMs   : Integer;    // TPlayThreadConfig.LeadSilenceMs of Play (0 = none)
    FSeekFade : Boolean;    // TPlayThreadConfig.SeekFadeIn of Play
    FDeemph   : Boolean;    // TPlayThreadConfig.Deemphasis of Play
    procedure SetUp; override;
    procedure TearDown; override;
    // Starts a play thread on AFile that plays into FRecorder's output
    // AVolume 0..1000 (1000 = full: nothing touches the samples)
    procedure Play(const AFile: string; AUseDoP: Boolean = False; AVolume: Integer = 1000);
    // True when the play thread has ended within ATimeoutMs
    function  WaitForEnd(ATimeoutMs: Cardinal): Boolean;
    // Frees the play thread and starts a new recorder (a second play in a test)
    procedure Restart;
    procedure CheckNoError;
    // AData from frame AStartFrame on holds ACount pattern frames numbered
    // AFirstNumber, AFirstNumber + 1, ..., each sample the ASourceBits pattern
    // sample padded with zero bits to ADeviceBits (bit-perfect)
    procedure CheckPattern(const AMsg: string; const AData: TBytes;
      ADeviceBits, ASourceBits: Integer; AStartFrame, AFirstNumber, ACount: Integer);
    // AData[AFrom .. ATo - 1] is digital silence
    procedure CheckSilence(const AMsg: string; const AData: TBytes; AFrom, ATo: Int64);
    // AData (32-bit stereo) from frame 0 on holds ACount pattern
    // frames of ASourceBits, padded to 32 bits and times AFactor. AValidBits =
    // 32: exactly that, rounded; 24: rounded to 24 bits with dither (the lowest
    // 8 bits 0, at most 1.5 steps of 24 bits off, no bias, the dither there)
    procedure CheckScaledPattern(const AMsg: string; const AData: TBytes;
      ASourceBits: Integer; AFactor: Double; ACount, AValidBits: Integer);
  end;

  { TTestPlayback: WAV files }
  TTestPlayback = class(TPlaybackTestBase)
  published
    procedure PlaysTheWholeTrackBitPerfect;
    procedure PadsTo24And16BitDevices;
    procedure Plays24BitFilesBitPerfect;
    procedure GaplessNextTrackHasNoGap;
    procedure NextTrackAtAnotherRateReopens;
    procedure SilenceComesBeforeTheMusicAtANewRate;
    procedure NoSilenceWhereTheDeviceGoesOn;
    procedure SilenceComesAgainAfterALostDevice;
    procedure SeekContinuesAtTheTarget;
    procedure PauseHoldsTheBuffersAndResumes;
    procedure RefusedRateIsReported;
    procedure FormatRefusedForAMomentPlays;
    procedure MissingDeviceIsReportedAtOnce;
    procedure DeviceInUseIsTriedThreeMoreTimes;
    procedure AFailedOpenIsNotASampleRateQuestion;
    procedure OnlyKnownErrorsAreNotAboutTheFormat;
    procedure ARefusedRateIsJudgedByWhatTheDeviceTakes;
    procedure LostBufferRecoversWithoutLoss;
    procedure StopEndsThePlayback;
    procedure FullVolumeOn24In32StaysBitPerfect;
    procedure LowerVolumeOn24In32IsDithered;
    procedure LowerVolumeOn32BitIsExact;
    procedure NonAsciiNamesPlayAndGoOnGapless;
    procedure MissingFileNamesTheFile;
    procedure VolumeChangeGlidesWithoutAStep;
    procedure VolumeChangeGlidesBehindTheResampler;
    procedure MuteGlidesToSilence;
  end;

  { TTestDeviceName: the short name of an output device that Windows gives }
  TTestDeviceName = class(TTestCase)
  published
    procedure TheNameInBracketsIsShown;
    procedure ANameCutOffByWindowsKeepsNoBracket;
  end;

  { TTestPlaybackEdges: a stop, a seek or a driver that does not answer at a
    moment between two steps of the play thread. The recorder calls back on
    the play thread at that moment. }
  TTestPlaybackEdges = class(TPlaybackTestBase)
  private
    FActAt   : Integer;   // act when this many full buffers have gone out
    FActDone : Boolean;
    FSeekTo  : Double;
    FLookAt  : Integer;   // SeekThenLook: the progress is read again here
    FLooked  : Boolean;
    FShownAtSeek, FShownLater: Double;
    procedure StopNow;
    procedure TimeOutTheNextOpen;
    procedure StopAtBuffers(AFullBuffers: Integer);
    procedure SeekAtBuffers(AFullBuffers: Integer);
    procedure SeeTheSwapThenSeek(AFullBuffers: Integer);
    procedure SeekThenLook(AFullBuffers: Integer);
    function SteadyAfterASeek(AFade: Boolean): TSmallIntArr;
    procedure SeekNow;
  published
    procedure AWaitingSeekShowsItsTarget;
    procedure ADroppedSeekIsNotShown;
    procedure TheMusicComesInQuietlyAfterASeek;
    procedure ATrackStartedAtAPlaceComesInQuietly;
    procedure WithoutTheFadeASeekStartsAtFullLevel;
    procedure AnOpenThatTimedOutIsNotTriedAgain;
    procedure AReopenThatTimedOutIsNotTriedAgain;
    procedure AStopDuringTheOpenStartsNothing;
    procedure AStopBeforeTheStartStartsNothing;
    procedure ASeekBeforeAGaplessSwapIsDropped;
    procedure ASeekRightAfterASwapIsDropped;
    procedure ASeekOnceTheSwapWasSeenIsCarriedOut;
    procedure ASeekAtTheEndIsNotCarriedIntoTheNextRate;
  end;

  { TTestPlaybackFlac: FLAC files through AuDecFlac }
  TTestPlaybackFlac = class(TPlaybackTestBase)
  published
    procedure Flac16BitPlaysBitPerfect;
    procedure Flac24BitPlaysBitPerfect;
    procedure FlacGaplessHasNoGap;
    procedure FlacSeekContinuesAtTheTarget;
    procedure FlacLowerVolumeOn24In32IsDithered;
    procedure FlacWithNonAsciiNamePlays;
    procedure TheLpcSumIsTheSameForEveryOrderAndBlockSize;
    procedure TheFrameChecksumIsTheSameForEveryLength;
    procedure RiceCodedFramesGiveTheirSamples;
  end;

  { TTestPlaybackDsd: DSF files as DoP and as PCM }
  TTestPlaybackDsd = class(TPlaybackTestBase)
  private
    // AData from frame AStartFrame on holds ACount DoP frames of a dpCount
    // DSF file whose first frame carries the DSD bytes AFirstByte and
    // AFirstByte + 1; the marker of recorded frame I is $05 for an even I,
    // $FA for an odd one (one alternating sequence over the whole recording)
    procedure CheckDop(const AMsg: string; const AData: TBytes; ADeviceBits: Integer;
      AStartFrame, AFirstByte, ACount: Integer);
    // From frame AStartFrame to the end: DoP silence ($69 $69 and the marker)
    procedure CheckDopSilence(const AMsg: string; const AData: TBytes;
      ADeviceBits: Integer; AStartFrame: Integer);
    // The highest absolute 32-bit sample (both channels) in frames [AFrom, ATo)
    function  PeakOf(const AData: TBytes; AFrom, ATo: Integer): Double;
    // The last 32-bit stereo frame that is not silent (-1 = none)
    function  LastSoundFrame(const AData: TBytes): Integer;
  published
    procedure DopIsBitPerfectWithTheMarkers;
    procedure DsdSilenceComesBeforeDsdMusic;
    procedure DopIsRefusedBelow24Bits;
    procedure DopGaplessKeepsTheMarkerSequence;
    procedure DopSeekStartsAtABlock;
    procedure DsdToPcmFadesInAndOut;
    procedure DsdToPcmFadesOutAtABufferBoundary;
    procedure DsdToPcmGaplessDoesNotDip;
    procedure DopOn24In32IsUntouched;
    procedure DsdToPcmOn24In32IsDithered;
    procedure DsfWithNonAsciiNamePlays;
    procedure DffDopIsBitPerfectWithTheMarkers;
    procedure DffAsPcmEqualsTheDsf;
  end;

  { TTestValidBitsRounding: RoundSamplesToValidBits (24 valid bits in 32) }
  TTestValidBitsRounding = class(TTestCase)
  published
    procedure RoundsToTheGridWithinOneAndAHalfSteps;
    procedure FullScaleStaysInsideTheContainer;
    procedure DitherIsUnbiasedAndTriangular;
    procedure OtherValidBitsUseTheirOwnGrid;
    procedure FullOrUnknownValidBitsChangeNothing;
    procedure TheDitherGoesOnAcrossBuffers;
  end;

  { TTestNativeLayouts: the records that Windows (WASAPI) reads keep the
    sizes and field offsets the C side expects. A change of a unit's compiler
    mode must not move them, and the compiler cannot see it. }
  TTestNativeLayouts = class(TTestCase)
  private
    procedure CheckOffset(const AName: string; ABase, AField: Pointer; AExpected: PtrUInt);
  published
    procedure WasapiRecordsMatchWindows;
    procedure TheAlignedDurationIsRoundedOnce;
  end;

  { TTestDeviceNames: the real Windows
    device list (TAudioEngine.EnumerateDevices; reading only, nothing is
    played) and the name looked up by a device's id (GetDeviceFriendlyName)
    agree, so names and ids pass both ways intact. Skipped without devices. }
  TTestDeviceNames = class(TTestCase)
  published
    procedure ListedNamesMatchTheNameLookup;
  end;

implementation

uses
  Math, uAppConsts, TestHelpers, uAudioUtils,
  ALWasapiApi,                   // TTestNativeLayouts
  ALOutputWasapi,                // WasapiOpenFailure
  ALAudioEngine,                 // TTestDeviceNames
  AuDecFlac;                     // LpcRestore

const
  BUFFER_MS     = 50;     // the smallest buffer the play thread allows
  FRAMES_44     = 2205;   // frames of one buffer at 44.1 kHz
  END_WAIT_MS   = 10000;  // a play that does not end within this has hung
  DOP64_RATE    = 176400; // the DoP rate of DSD64 (2822400 / 16)
  PCM_BUFFER    = 4410;   // frames of one buffer of DSD64 as PCM (50 ms at 88.2 kHz)
  // 24 valid bits in a 32-bit container
  STEP_24       = 256;    // one step of 24 bits
  MAX_ERROR_24  = 383;    // the most TPDF dither of +-1 step and the rounding add up to
  VOLUME_12DB   = 500;    // the volume position of a factor of 0.25 (-12 dB)

{ TPlaybackTestBase }

procedure TPlaybackTestBase.SetUp;
begin
  FDir      := CreateTestDir;
  FRecorder := TMemoryOutputRecorder.Create;
  FThread   := nil;
  FResample44To := 0;
  FHeadroom  := False;
  FTrackGain := False;
  FTrebleDB  := 0;
  FEqOn      := False;
  FEqProfile := EqFlatProfile;
  FLeadMs    := 0;
  FSeekFade  := False;
  FDeemph    := False;
end;

procedure TPlaybackTestBase.TearDown;
begin
  if Assigned(FThread) then
  begin
    FThread.StopAndWait(5000);
    FreeAndNil(FThread);
  end;
  FreeAndNil(FRecorder);
  RemoveTestTree(FDir);
end;

procedure TPlaybackTestBase.Play(const AFile: string; AUseDoP: Boolean; AVolume: Integer);
var
  C: TPlayThreadConfig;
begin
  C              := Default(TPlayThreadConfig);
  C.FileName     := AFile;
  C.UseDoP       := AUseDoP;
  C.BufferMs     := BUFFER_MS;
  C.StartVolume  := AVolume;
  C.ToneBassHz   := 100;    // the usual tone frequencies, all gains 0 (off)
  C.ToneMidHz    := 1000;
  C.ToneTrebleHz := 10000;
  C.SettleMs     := FSettleMs;
  C.LeadSilenceMs := FLeadMs;
  C.SeekFadeIn   := FSeekFade;
  C.Deemphasis   := FDeemph;
  C.AutoHeadroom := FHeadroom;
  C.ToneTrebleDB := FTrebleDB;
  C.EqOn         := FEqOn;
  C.EqProfile    := FEqProfile;
  if FTrackGain then
  begin
    C.ReplayGainMode  := 1;
    C.RGTrackTags     := 'REPLAYGAIN_TRACK_GAIN';
    C.RGTrackPeakTags := 'REPLAYGAIN_TRACK_PEAK';
  end;
  if FResample44To > 0 then
  begin
    C.ResamplePCM       := True;
    C.TargetSampleRate  := FResample44To;
    C.ResampleQuality   := 2;
    C.ResampleBandWidth := VAL_DEF_BANDWIDTH_FLOAT;
    C.ResampleAntiAlias := VAL_DEF_ANTI_ALIAS_FLOAT;
    SetLength(C.RateMaps, 1);
    C.RateMaps[0].InRate  := 44100;
    C.RateMaps[0].OutRate := FResample44To;
  end;

  FThread := TPlayThread.Create(C);
  FThread.OutputFactory := @FRecorder.CreateOutput;
  FThread.Start;
end;

function TPlaybackTestBase.WaitForEnd(ATimeoutMs: Cardinal): Boolean;
begin
  Result := WaitForSingleObject(FThread.Handle, ATimeoutMs) = WAIT_OBJECT_0;
end;

procedure TPlaybackTestBase.Restart;
begin
  if Assigned(FThread) then
  begin
    FThread.StopAndWait(5000);
    FreeAndNil(FThread);
  end;
  FreeAndNil(FRecorder);
  FRecorder := TMemoryOutputRecorder.Create;
end;

procedure TPlaybackTestBase.CheckNoError;
begin
  AssertFalse('No error: ' + FThread.ErrorMessage, FThread.HasError);
end;

// The sample at byte AOffset of a container of ABits, sign-extended
function SampleAt(const AData: TBytes; AOffset: Int64; ABits: Integer): Integer;
begin
  case ABits of
    16: Result := SmallInt(AData[AOffset] or (AData[AOffset + 1] shl 8));
    24: begin
          Result := AData[AOffset] or (AData[AOffset + 1] shl 8) or (AData[AOffset + 2] shl 16);
          if (Result and $800000) <> 0 then
            Result := Result or Integer($FF000000);
        end;
  else
    Result := Integer(LongWord(AData[AOffset]) or (LongWord(AData[AOffset + 1]) shl 8) or
              (LongWord(AData[AOffset + 2]) shl 16) or (LongWord(AData[AOffset + 3]) shl 24));
  end;
end;

procedure TPlaybackTestBase.CheckPattern(const AMsg: string; const AData: TBytes;
  ADeviceBits, ASourceBits: Integer; AStartFrame, AFirstNumber, ACount: Integer);
var
  SampleBytes, Shift, K, Available, ExpL, ExpR: Integer;
  Offset: Int64;
  L, R: Integer;
begin
  SampleBytes := ADeviceBits div 8;
  Shift       := ADeviceBits - ASourceBits;

  // The frames that are there first (a gap or jump is named where it is),
  // then whether all of them are there
  Available := (Length(AData) div (2 * SampleBytes)) - AStartFrame;
  if Available > ACount then
    Available := ACount;

  for K := 0 to Available - 1 do
  begin
    Offset := Int64(AStartFrame + K) * 2 * SampleBytes;
    L := SampleAt(AData, Offset, ADeviceBits);
    R := SampleAt(AData, Offset + SampleBytes, ADeviceBits);
    ExpL := PatternSample(AFirstNumber + K, 0, ASourceBits) shl Shift;
    ExpR := PatternSample(AFirstNumber + K, 1, ASourceBits) shl Shift;

    if (L <> ExpL) or (R <> ExpR) then
      Fail(Format('%s: frame %d is L=%d R=%d (number %d), expected L=%d R=%d (number %d)',
        [AMsg, K, L, R, PatternFrameOf(SarLongint(L, Shift), SarLongint(R, Shift), ASourceBits),
         ExpL, ExpR, AFirstNumber + K]));
  end;

  if Available < ACount then
    Fail(Format('%s: only %d of %d frames recorded', [AMsg, Max(Available, 0), ACount]));
end;

procedure TPlaybackTestBase.CheckSilence(const AMsg: string; const AData: TBytes; AFrom, ATo: Int64);
var
  I: Int64;
begin
  for I := AFrom to ATo - 1 do
    if AData[I] <> 0 then
      Fail(Format('%s: byte %d of %d..%d is %d', [AMsg, I, AFrom, ATo - 1, AData[I]]));
end;

procedure TPlaybackTestBase.CheckScaledPattern(const AMsg: string; const AData: TBytes;
  ASourceBits: Integer; AFactor: Double; ACount, AValidBits: Integer);
var
  K, Ch, S, OffHalf, Samples: Integer;
  Exp, Err, SumErr: Double;
begin
  if Length(AData) div 8 < ACount then
    Fail(Format('%s: only %d of %d frames recorded', [AMsg, Length(AData) div 8, ACount]));

  SumErr  := 0.0;
  OffHalf := 0;
  for K := 0 to ACount - 1 do
    for Ch := 0 to 1 do
    begin
      S   := SampleAt(AData, Int64(K) * 8 + Ch * 4, 32);
      Exp := Double(PatternSample(K, Ch, ASourceBits) shl (32 - ASourceBits)) * AFactor;
      Err := S - Exp;

      if AValidBits = 32 then
      begin
        if S <> Round(Exp) then
          Fail(Format('%s: frame %d channel %d is %d, expected %d', [AMsg, K, Ch, S, Round(Exp)]));
        Continue;
      end;

      if (S and (STEP_24 - 1)) <> 0 then
        Fail(Format('%s: frame %d channel %d is $%.8x: the lowest 8 bits are not 0',
          [AMsg, K, Ch, S]));
      if Abs(Err) > MAX_ERROR_24 then
        Fail(Format('%s: frame %d channel %d is %d, expected %.0f within 1.5 steps of 24 bits',
          [AMsg, K, Ch, S, Exp]));
      SumErr := SumErr + Err;
      if Abs(Err) > STEP_24 div 2 then
        Inc(OffHalf);
    end;

  if AValidBits = 32 then
    Exit;

  // TPDF dither: the error averages out; without it no sample would be more
  // than half a step off
  Samples := 2 * ACount;
  AssertTrue(Format('%s: no bias (mean error %.2f)', [AMsg, SumErr / Samples]),
    Abs(SumErr / Samples) < 16.0);
  AssertTrue(Format('%s: the dither is there (%d of %d samples more than half a step off)',
    [AMsg, OffHalf, Samples]), OffHalf > Samples div 10);
end;

{ TTestPlayback }

procedure TTestPlayback.PlaysTheWholeTrackBitPerfect;
const
  FRAMES = 50000;   // 22 whole buffers and part of a 23rd
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  Play(FDir + 'a.wav');
  AssertTrue('The thread ends by itself', WaitForEnd(END_WAIT_MS));
  CheckNoError;

  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('At the track''s rate', 44100, Integer(FRecorder.Opens(0).Rate));
  AssertEquals('Started once', 1, FRecorder.Starts);

  D := FRecorder.Data;
  AssertEquals('Whole buffers only', 0, Length(D) mod (FRAMES_44 * 8));
  AssertEquals('23 buffers', 23, FRecorder.BuffersFull);
  CheckPattern('32-bit device', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));

  AssertTrue('Reported as bit-perfect', FThread.IsBitPerfect);
  AssertEquals('Progress at the end', 1.0, FThread.Progress, 0.0001);
  AssertEquals('Closed once', 1, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

procedure TTestPlayback.PadsTo24And16BitDevices;
const
  FRAMES = 10000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);

  FRecorder.SetDeviceBits(24, 24);
  Play(FDir + 'a.wav');
  AssertTrue('24 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('24 bit: the format', 24, Integer(FRecorder.Opens(0).Format.Bits));
  D := FRecorder.Data;
  CheckPattern('24-bit device', D, 24, 16, 0, 0, FRAMES);
  CheckSilence('24 bit: after the last frame', D, FRAMES * 6, Length(D));
  AssertTrue('24 bit: bit-perfect', FThread.IsBitPerfect);

  Restart;
  FRecorder.SetDeviceBits(16, 16);
  Play(FDir + 'a.wav');
  AssertTrue('16 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('16-bit device', D, 16, 16, 0, 0, FRAMES);
  CheckSilence('16 bit: after the last frame', D, FRAMES * 4, Length(D));
  AssertTrue('16 bit: bit-perfect', FThread.IsBitPerfect);
end;

procedure TTestPlayback.Plays24BitFilesBitPerfect;
const
  FRAMES = 10000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0, 24);

  Play(FDir + 'a.wav');
  AssertTrue('32 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('24-bit file, 32-bit device', D, 32, 24, 0, 0, FRAMES);
  CheckSilence('32 bit: after the last frame', D, FRAMES * 8, Length(D));
  AssertTrue('32 bit: bit-perfect', FThread.IsBitPerfect);

  Restart;
  FRecorder.SetDeviceBits(24, 24);
  Play(FDir + 'a.wav');
  AssertTrue('24 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('24-bit file, 24-bit device', D, 24, 24, 0, 0, FRAMES);
  CheckSilence('24 bit: after the last frame', D, FRAMES * 6, Length(D));
  AssertTrue('24 bit: bit-perfect', FThread.IsBitPerfect);
end;

procedure TTestPlayback.GaplessNextTrackHasNoGap;
const
  FRAMES = 30000;
var
  D: TBytes;
begin
  // The second file counts on where the first one stops
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, FRAMES);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);

  D := FRecorder.Data;
  CheckPattern('Both tracks without a gap', D, 32, 16, 0, 0, 2 * FRAMES);
  CheckSilence('After the second track', D, 2 * FRAMES * 8, Length(D));
  AssertTrue('The swap is reported', FThread.ReadAndClearSwapFlag);
end;

procedure TTestPlayback.NextTrackAtAnotherRateReopens;
const
  FRAMES_A = 20000;
  FRAMES_B = 24000;
  FIRST_B  = 100000;
var
  D: TBytes;
  StartB: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES_A, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES_B, 48000, FIRST_B);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Reopened once', 2, FRecorder.OpenCount);
  AssertEquals('First at 44.1 kHz', 44100, Integer(FRecorder.Opens(0).Rate));
  AssertEquals('Then at 48 kHz', 48000, Integer(FRecorder.Opens(1).Rate));

  D      := FRecorder.Data;
  StartB := FRecorder.Opens(1).DataStart;
  CheckPattern('The first track', D, 32, 16, 0, 0, FRAMES_A);
  CheckSilence('Rest of the first track''s last buffer', D, FRAMES_A * 8, StartB);
  CheckPattern('The second track from its first frame', D, 32, 16, StartB div 8, FIRST_B, FRAMES_B);
  CheckSilence('After the second track', D, StartB + FRAMES_B * 8, Length(D));
  AssertEquals('Both outputs closed', 2, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

procedure TTestPlayback.SilenceComesBeforeTheMusicAtANewRate;
const
  FRAMES_A = 20000;
  FRAMES_B = 24000;
  FIRST_B  = 100000;
  LEAD_A   = 2 * FRAMES_44;   // 100 ms in buffers of 50 ms
  LEAD_B   = 2 * 2400;        // the same at 48 kHz
var
  D: TBytes;
  StartB: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES_A, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES_B, 48000, FIRST_B);

  FLeadMs := 100;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;
  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Reopened once', 2, FRecorder.OpenCount);

  D      := FRecorder.Data;
  StartB := FRecorder.Opens(1).DataStart;
  { the device opens for the first time: silence, then the track from its
    first frame, every sample as it is }
  CheckSilence('Silence before the first track', D, 0, LEAD_A * 8);
  CheckPattern('The first track behind it', D, 32, 16, LEAD_A, 0, FRAMES_A);
  CheckSilence('Rest of the first track''s last buffer', D, Int64(LEAD_A + FRAMES_A) * 8, StartB);
  { the device opens at another rate: silence again }
  CheckSilence('Silence before the second track', D, StartB, StartB + LEAD_B * 8);
  CheckPattern('The second track behind it', D, 32, 16, StartB div 8 + LEAD_B, FIRST_B, FRAMES_B);
  CheckSilence('After the second track', D, StartB + Int64(LEAD_B + FRAMES_B) * 8, Length(D));
  AssertTrue('Still bit-perfect', FThread.IsBitPerfect);
  AssertEquals('Progress at the end', 1.0, FThread.Progress, 0.0001);
end;

procedure TTestPlayback.NoSilenceWhereTheDeviceGoesOn;
const
  FRAMES_A = 20000;
  FRAMES_B = 24000;
  FIRST_B  = 100000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES_A, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES_B, 44100, FIRST_B);

  { a track that follows at the same rate: one stream, nothing between them }
  FLeadMs := 100;
  FRecorder.HoldAfterBuffers(3);
  Play(FDir + 'a.wav');
  AssertTrue('Held', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  D := FRecorder.Data;
  CheckSilence('Silence at the very start', D, 0, 2 * FRAMES_44 * 8);
  CheckPattern('The first track', D, 32, 16, 2 * FRAMES_44, 0, FRAMES_A);
  CheckPattern('The second right behind it', D, 32, 16, 2 * FRAMES_44 + FRAMES_A, FIRST_B, FRAMES_B);

  { and without the setting nothing is added anywhere }
  Restart;
  FLeadMs := 0;
  Play(FDir + 'a.wav');
  AssertTrue('Second play ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('Switched off: the track from the first frame', D, 32, 16, 0, 0, FRAMES_A);
end;

{ a device that was gone for a moment is opened again in the middle of the
  track, at the same rate: silence, then the music from where it was }
procedure TTestPlayback.SilenceComesAgainAfterALostDevice;
const
  FRAMES = 50000;
  LEAD   = 2 * FRAMES_44;     // 100 ms in buffers of 50 ms
  LOST   = 6;                 // two buffers of silence, three of music, then this one
var
  D: TBytes;
  Again, Played: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  FLeadMs := 100;
  FRecorder.LoseBuffer(LOST);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Opened again', 2, FRecorder.OpenCount);
  D := FRecorder.Data;
  Again := FRecorder.Opens(1).DataStart div 8;
  Played := Again - LEAD;
  AssertTrue('Some music before the loss', Played > 0);
  CheckSilence('Silence at the start', D, 0, LEAD * 8);
  CheckPattern('The music until the loss', D, 32, 16, LEAD, 0, Played);
  CheckSilence('Silence again', D, Again * 8, (Again + LEAD) * 8);
  CheckPattern('The rest of the music', D, 32, 16, Again + LEAD, Played, FRAMES - Played);
end;

procedure TTestPlayback.SeekContinuesAtTheTarget;const
  FRAMES = 88200;          // 2 s
  TARGET = FRAMES div 2;   // Seek(0.5)
var
  D: TBytes;
  ResetAt: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.Seek(0.5);
  FRecorder.GoOn;

  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was reset once', 1, FRecorder.Resets);

  // Everything up to the reset plays from the start; after it, from the target
  D       := FRecorder.Data;
  ResetAt := FRecorder.ResetDataPos;
  AssertTrue('Some buffers before the seek', ResetAt >= 2 * FRAMES_44 * 8);
  CheckPattern('Before the seek', D, 32, 16, 0, 0, ResetAt div 8);
  CheckPattern('From the target on', D, 32, 16, ResetAt div 8, TARGET, FRAMES - TARGET);
  CheckSilence('After the last frame', D, ResetAt + (FRAMES - TARGET) * 8, Length(D));
  AssertEquals('Progress at the end', 1.0, FThread.Progress, 0.0001);
end;

procedure TTestPlayback.PauseHoldsTheBuffersAndResumes;
const
  FRAMES = 30000;
var
  Before: Integer;
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.Pause;
  FRecorder.GoOn;

  // The buffer in hand is finished, then nothing more while paused
  Sleep(150);
  Before := FRecorder.BuffersFull;
  Sleep(300);
  AssertEquals('No buffers while paused', Before, FRecorder.BuffersFull);
  AssertTrue('The device was stopped', FRecorder.Stops >= 1);
  AssertTrue('Paused', FThread.IsPaused);

  FThread.Resume;
  AssertTrue('Ends after the resume', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('Started again', FRecorder.Starts >= 2);
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);

  D := FRecorder.Data;
  CheckPattern('Nothing lost or doubled around the pause', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
end;

procedure TTestPlayback.RefusedRateIsReported;
begin
  WritePatternWav(FDir + 'a.wav', 10000);
  FRecorder.RefuseRate(44100);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));

  AssertTrue('An error', FThread.HasError);
  AssertEquals('Rate unsupported', Ord(aeSampleRateUnsupported), Ord(FThread.ErrorType));
  AssertEquals('The refused rate', 44100, FThread.FailedSampleRate);
  AssertEquals('The device''s message', MEMORY_OUTPUT_REFUSED_TEXT, FThread.ErrorMessage);
  // a normal start: at once (no settle time)
  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('Nothing played', 0, Length(FRecorder.Data));
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);

  // Right after another stream (SettleMs): asked again four
  // times, 500 ms apart, then reported
  Restart;
  FSettleMs := 3000;
  FRecorder.RefuseRate(44100);
  Play(FDir + 'a.wav');
  AssertTrue('Settling: ends', WaitForEnd(END_WAIT_MS));
  AssertEquals('Settling: rate unsupported', Ord(aeSampleRateUnsupported), Ord(FThread.ErrorType));
  AssertEquals('Settling: opened five times', 5, FRecorder.OpenCount);
end;

// Right after another stream (a switch of the output during
// a track) the device may be gone for a moment (some DACs' WASAPI endpoint
// after native DSD over ASIO: 0.5 - 0.7 s) or refuse a format: it plays once
// it is there
procedure TTestPlayback.FormatRefusedForAMomentPlays;
const
  FRAMES = 10000;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  FSettleMs := 3000;
  FRecorder.FailNextOpens([oorNoDevice, oorNoDevice, oorFormatUnsupported, oorFailed]);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Opened five times', 5, FRecorder.OpenCount);
  CheckPattern('The whole track', FRecorder.Data, 32, 16, 0, 0, FRAMES);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

procedure TTestPlayback.MissingDeviceIsReportedAtOnce;
var
  T0: QWord;
begin
  WritePatternWav(FDir + 'a.wav', 10000);

  // No device on the first open of a play: the message at once, no waiting
  FRecorder.FailNextOpens([oorNoDevice]);
  T0 := GetTickCount64;
  Play(FDir + 'a.wav');
  AssertTrue('No device: ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('No device: at once', GetTickCount64 - T0 < 900);
  AssertTrue('No device: an error', FThread.HasError);
  AssertEquals('No device: device unavailable', Ord(aeDeviceDisabled), Ord(FThread.ErrorType));
  AssertEquals('No device: opened once', 1, FRecorder.OpenCount);

  Restart;
  FRecorder.FailNextOpens([oorEndpointFail]);
  Play(FDir + 'a.wav');
  AssertTrue('No device system: ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('No device system: an error', FThread.HasError);
  AssertEquals('No device system: endpoint error', Ord(aeEndpointFail), Ord(FThread.ErrorType));
  AssertEquals('No device system: every output freed', 0, FRecorder.OutputsAlive);
end;

{ An open that fails for another reason than the format (exclusive mode not
  allowed, access denied, a driver error) is reported with the output's own
  text - not as a sample rate the device does not take, whose question would
  change the resampler setting and fail the same way }
procedure TTestPlayback.AFailedOpenIsNotASampleRateQuestion;
begin
  WritePatternWav(FDir + 'a.wav', 10000);
  FRecorder.FailNextOpens([oorFailed]);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('An error', FThread.HasError);
  AssertTrue('Not the sample rate question', FThread.ErrorType <> aeSampleRateUnsupported);
  AssertEquals('The output''s own error', Ord(aeAudioFail), Ord(FThread.ErrorType));
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);

  { a refused format still is the sample rate question }
  Restart;
  FRecorder.FailNextOpens([oorFormatUnsupported]);
  Play(FDir + 'a.wav');
  AssertTrue('Refused: ends', WaitForEnd(END_WAIT_MS));
  AssertEquals('Refused: the sample rate', Ord(aeSampleRateUnsupported), Ord(FThread.ErrorType));
end;

{ which answers of Windows to the start of a stream are not about the format }
procedure TTestPlayback.OnlyKnownErrorsAreNotAboutTheFormat;
begin
  AssertTrue('exclusive mode not allowed: a message', WasapiOpenFailure(HRESULT($8889000E)) = oorFailed);
  AssertTrue('access denied: a message', WasapiOpenFailure(HRESULT($80070005)) = oorFailed);
  AssertTrue('unsupported format', WasapiOpenFailure(HRESULT($88890008)) = oorFormatUnsupported);
  AssertTrue('an invalid argument: taken for the format', WasapiOpenFailure(HRESULT($80070057)) = oorFormatUnsupported);
  AssertTrue('an error of the driver''s own: taken for the format', WasapiOpenFailure(HRESULT($80004005)) = oorFormatUnsupported);
  AssertTrue('in use', WasapiOpenFailure(HRESULT($8889000A)) = oorInUse);
  AssertTrue('device gone', WasapiOpenFailure(HRESULT($88890004)) = oorLostWhileStarting);
end;

{ what follows a rate the device refused, from the rates it says it takes }
procedure TTestPlayback.ARefusedRateIsJudgedByWhatTheDeviceTakes;
var
  Offer, All: TRateArray;
  Known: Boolean;

  function Rates(const A: array of Integer): TRateArray;
  var
    I: Integer;
  begin
    Result := nil;
    SetLength(Result, Length(A));
    for I := 0 to High(A) do Result[I] := A[I];
  end;

begin
  { every PCM rate of both families is asked for, ascending }
  All := DeviceRateCandidates;
  AssertEquals('ten rates', 10, Length(All));
  AssertEquals('the first', 44100, All[0]);
  AssertEquals('the second', 48000, All[1]);
  AssertEquals('the last', 768000, All[9]);

  { a device that takes nothing: no resample question }
  AssertTrue('nothing taken', JudgeRefusedRate(48000, nil, True, Offer) = rrNothingTaken);

  { a device that could not be asked: the family's other rates, as before }
  AssertTrue('not asked: the question', JudgeRefusedRate(48000, nil, False, Offer) = rrAskResample);
  AssertEquals('not asked: four rates', 4, Length(Offer));
  AssertEquals('not asked: the first', 96000, Offer[0]);

  { only the rates of the family that the device takes are offered }
  AssertTrue('some taken: the question',
    JudgeRefusedRate(192000, Rates([44100, 48000, 96000]), True, Offer) = rrAskResample);
  AssertEquals('some taken: two rates', 2, Length(Offer));
  AssertEquals('some taken: 48 kHz', 48000, Offer[0]);
  AssertEquals('some taken: 96 kHz', 96000, Offer[1]);

  { rates of the other family only: nothing to resample to }
  AssertTrue('other family', JudgeRefusedRate(48000, Rates([44100]), True, Offer) = rrOtherRatesOnly);
  AssertEquals('other family: no offer', 0, Length(Offer));

  { the refused rate is never offered, also when the device names it }
  AssertTrue('names the refused rate', JudgeRefusedRate(48000, Rates([48000]), True, Offer) = rrOtherRatesOnly);
  AssertEquals('names the refused rate: no offer', 0, Length(Offer));

  AssertEquals('44.1 kHz, 48 kHz', RateListText(Rates([44100, 48000])));
  AssertEquals('44.1 kHz', RateListText(Rates([44100, 48000]), 48000));
  AssertEquals('', RateListText(Rates([48000]), 48000));

  { a device that is not there cannot be asked }
  Offer := WasapiExclusiveRates('{no-such-device}', All, Known);
  AssertFalse('no device: not known', Known);
  AssertEquals('no device: no rates', 0, Length(Offer));
end;

procedure TTestPlayback.DeviceInUseIsTriedThreeMoreTimes;
const
  FRAMES = 10000;
var
  T0: QWord;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);

  // In use every time: three more tries 1 s apart, then the message
  FRecorder.FailNextOpens([oorInUse, oorInUse, oorInUse, oorInUse]);
  T0 := GetTickCount64;
  Play(FDir + 'a.wav');
  AssertTrue('Always in use: ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('Always in use: waited between the tries', GetTickCount64 - T0 >= 2500);
  AssertTrue('Always in use: an error', FThread.HasError);
  AssertEquals('Always in use: device in use', Ord(aeDeviceInUse), Ord(FThread.ErrorType));
  AssertEquals('Always in use: four opens', 4, FRecorder.OpenCount);
  AssertEquals('Always in use: every output freed', 0, FRecorder.OutputsAlive);

  // In use once: the next try plays the whole track
  Restart;
  FRecorder.FailNextOpens([oorInUse]);
  Play(FDir + 'a.wav');
  AssertTrue('In use once: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('In use once: two opens', 2, FRecorder.OpenCount);
  CheckPattern('In use once: the whole track', FRecorder.Data, 32, 16, 0, 0, FRAMES);
end;

procedure TTestPlayback.LostBufferRecoversWithoutLoss;
const
  FRAMES = 50000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  FRecorder.LoseBuffer(4);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;

  AssertEquals('Reopened after the lost buffer', 2, FRecorder.OpenCount);
  AssertEquals('At the same rate', 44100, Integer(FRecorder.Opens(1).Rate));
  D := FRecorder.Data;
  CheckPattern('Nothing lost or doubled', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
  AssertEquals('Both outputs closed', 2, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

procedure TTestPlayback.StopEndsThePlayback;
begin
  WritePatternWav(FDir + 'a.wav', 88200);
  FRecorder.HoldAfterBuffers(1);
  Play(FDir + 'a.wav');
  AssertTrue('Held after one buffer', FRecorder.WaitUntilHeld(5000));

  AssertTrue('Stops within 2 s', FThread.StopAndWait(2000));
  CheckNoError;
  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('Closed', 1, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

{ TTestDeviceName }

{ Windows names an endpoint "Speakers (adapter)": the adapter is shown;
  brackets inside it stay; without brackets the name stays as it is }
procedure TTestDeviceName.TheNameInBracketsIsShown;
begin
  AssertEquals('FiiO K11', uAudioUtils.CleanDeviceName('Speakers (FiiO K11)'));
  AssertEquals('2- USB DAC', uAudioUtils.CleanDeviceName('  Speakers (2- USB DAC)  '));
  AssertEquals('Realtek(R) Audio', uAudioUtils.CleanDeviceName('Speakers (Realtek(R) Audio)'));
  AssertEquals('A', uAudioUtils.CleanDeviceName('Speakers (A) extra)'));
  AssertEquals('Only inner', uAudioUtils.CleanDeviceName('(Only inner)'));
  AssertEquals('FiiO ASIO Driver', uAudioUtils.CleanDeviceName('FiiO ASIO Driver'));
  AssertEquals('Name) odd', uAudioUtils.CleanDeviceName('Name) odd'));
  AssertEquals('Speakers', uAudioUtils.CleanDeviceName('Speakers ()'));
  AssertEquals('', uAudioUtils.CleanDeviceName('   '));
end;

{ Windows cuts long names (after 40 characters here): the closing bracket
  is missing - the adapter's part is shown all the same, with no dangling
  bracket }
procedure TTestDeviceName.ANameCutOffByWindowsKeepsNoBracket;
begin
  AssertEquals('Steam Streaming Microphone',
    uAudioUtils.CleanDeviceName('Luidsprekers (Steam Streaming Microphone'));
  AssertEquals('Realtek(R) High Defin', uAudioUtils.CleanDeviceName('Speakers (Realtek(R) High Defin'));
  AssertEquals('Speakers', uAudioUtils.CleanDeviceName('Speakers ('));
  AssertEquals('Speakers', uAudioUtils.CleanDeviceName('Speakers (   '));
end;

{ TTestPlaybackEdges }

procedure TTestPlaybackEdges.StopNow;
begin
  FThread.StopPlayback;
end;

procedure TTestPlaybackEdges.TimeOutTheNextOpen;
begin
  if FActDone then Exit;
  FActDone := True;
  FRecorder.FailNextOpens([oorTimedOut]);
end;

procedure TTestPlaybackEdges.StopAtBuffers(AFullBuffers: Integer);
begin
  if AFullBuffers = FActAt then
    FThread.StopPlayback;
end;

procedure TTestPlaybackEdges.SeekAtBuffers(AFullBuffers: Integer);
begin
  if FActDone or (AFullBuffers <> FActAt) then Exit;
  FActDone := True;
  FThread.Seek(FSeekTo);
end;

procedure TTestPlaybackEdges.SeeTheSwapThenSeek(AFullBuffers: Integer);
begin
  if FActDone or (AFullBuffers <> FActAt) then Exit;
  FActDone := True;
  FThread.ReadAndClearSwapFlag;   // as the manager's next look does
  FThread.Seek(FSeekTo);
end;

{ seeks at FActAt and reads the progress right away (the play thread has not
  carried the seek out yet), and once more at FLookAt }
procedure TTestPlaybackEdges.SeekThenLook(AFullBuffers: Integer);
begin
  if (not FActDone) and (AFullBuffers = FActAt) then
  begin
    FActDone := True;
    FThread.Seek(FSeekTo);
    FShownAtSeek := FThread.Progress;
  end
  else if FActDone and (not FLooked) and (AFullBuffers >= FLookAt) then
  begin
    FLooked := True;
    FShownLater := FThread.Progress;
  end;
end;

{ A seek that waits for the play thread is shown at its target at once: the
  seek bar must not go back to the old position until it is carried out }
procedure TTestPlaybackEdges.AWaitingSeekShowsItsTarget;
begin
  WritePatternWav(FDir + 'a.wav', 88200);
  FActAt  := 3;
  FLookAt := 6;
  FSeekTo := 0.6;
  FRecorder.OnWait := @SeekThenLook;
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('The seek was asked for', FActDone);
  AssertEquals('The target at once', 0.6, FShownAtSeek, 1e-9);
  AssertTrue('Looked again', FLooked);
  { counted on from the target again (not held at it) }
  AssertTrue('Later on from the target', (FShownLater > 0.6 + 1e-6) and (FShownLater < 0.8));
  AssertEquals('The device was reset once', 1, FRecorder.Resets);
end;

{ A file of one steady value: any place in it is 'the middle of a wave'.
  Plays it with a seek and returns the left samples (16 bit) from the
  device's reset on }
function TTestPlaybackEdges.SteadyAfterASeek(AFade: Boolean): TSmallIntArr;
const
  FRAMES = 88200;
  LEVEL  = 12000;
var
  W, D: TBytes;
  I, N: Integer;
  At: Int64;
begin
  SetLength(W, FRAMES * 4);
  for I := 0 to FRAMES * 2 - 1 do
    PSmallInt(@W[I * 2])^ := LEVEL;
  WriteWavData(FDir + 's.wav', 44100, 16, 2, W);
  FSeekFade := AFade;
  FRecorder.SetDeviceBits(16, 16);
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 's.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.Seek(0.5);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was reset once', 1, FRecorder.Resets);
  D  := FRecorder.Data;
  At := FRecorder.ResetDataPos;
  N  := Integer((Length(D) - At) div 4);
  AssertTrue('Music after the seek', N > 4410);
  Result := nil;
  SetLength(Result, N);
  for I := 0 to N - 1 do
    Result[I] := PSmallInt(@D[At + I * 4])^;
end;

{ After a seek the music rises from silence within a few milliseconds, in
  small steps, and is then the file's samples again }
procedure TTestPlaybackEdges.TheMusicComesInQuietlyAfterASeek;
var
  S: TSmallIntArr;
  I, Biggest: Integer;
begin
  S := SteadyAfterASeek(True);
  AssertTrue('It begins near silence: ' + IntToStr(S[0]), Abs(S[0]) < 200);
  Biggest := 0;
  for I := 1 to 4409 do
  begin
    AssertTrue('It never falls', S[I] >= S[I - 1]);
    if S[I] - S[I - 1] > Biggest then Biggest := S[I] - S[I - 1];
  end;
  AssertTrue('No step: ' + IntToStr(Biggest), Biggest < 100);
  AssertTrue('Half way up after 5 ms', (S[220] > 4000) and (S[220] < 8000));
  for I := 882 to 4409 do
    AssertEquals('The file''s samples again after 20 ms', 12000, S[I]);
end;

procedure TTestPlaybackEdges.SeekNow;
begin
  FThread.Seek(FSeekTo);
end;

{ Play followed at once by a seek (a track taken up where it was left, a
  restart after a setting changed): the seek is carried out before the first
  buffer, and that buffer comes in quietly too }
procedure TTestPlaybackEdges.ATrackStartedAtAPlaceComesInQuietly;
const
  FRAMES = 88200;
var
  W, D: TBytes;
  I: Integer;
begin
  SetLength(W, FRAMES * 4);
  for I := 0 to FRAMES * 2 - 1 do
    PSmallInt(@W[I * 2])^ := 12000;
  WriteWavData(FDir + 's.wav', 44100, 16, 2, W);
  FSeekFade := True;
  FSeekTo   := 0.5;
  FRecorder.SetDeviceBits(16, 16);
  FRecorder.OnOpened := @SeekNow;
  Play(FDir + 's.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('No reset: the seek came before the first buffer', 0, FRecorder.Resets);
  D := FRecorder.Data;
  AssertTrue('Music', Length(D) > 4 * 4410);
  AssertTrue('It begins near silence: ' + IntToStr(PSmallInt(@D[0])^), Abs(PSmallInt(@D[0])^) < 200);
  AssertEquals('The file''s samples after 20 ms', 12000, PSmallInt(@D[882 * 4])^);
  AssertTrue('Half the file was played', Abs(Length(D) div 4 - FRAMES div 2) < 2 * 44100 div 10 * 4);
end;

{ the play thread on its own (no fade asked for) starts at the sample: the
  bit-exact seek tests of every format rest on that }
procedure TTestPlaybackEdges.WithoutTheFadeASeekStartsAtFullLevel;
var
  S: TSmallIntArr;
begin
  S := SteadyAfterASeek(False);
  AssertEquals(12000, S[0]);
end;

{ A seek dropped at the change to the next track is not shown: the progress
  is the new track's }
procedure TTestPlaybackEdges.ADroppedSeekIsNotShown;
const
  FRAMES = 30000;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, FRAMES);
  FActAt  := FRAMES div FRAMES_44;     // the seek comes too late for the first track
  FLookAt := FActAt + 3;
  FSeekTo := 0.9;
  FRecorder.OnWait := @SeekThenLook;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;
  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('The seek was asked for', FActDone);
  AssertEquals('The device was not reset', 0, FRecorder.Resets);
  AssertTrue('Looked again', FLooked);
  AssertTrue('The second track''s own progress', FShownLater < 0.5);
end;

{ A driver that did not answer the open within its time limit may still be at
  work on it: the open is reported at once, also where any other failure
  would be asked again (right after another stream) }
procedure TTestPlaybackEdges.AnOpenThatTimedOutIsNotTriedAgain;
begin
  WritePatternWav(FDir + 'a.wav', 10000);
  FSettleMs := 3000;
  FRecorder.FailNextOpens([oorTimedOut]);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('An error', FThread.HasError);
  AssertEquals('The output''s own error', Ord(aeAudioFail), Ord(FThread.ErrorType));
  AssertEquals('The output''s message', MEMORY_OUTPUT_REFUSED_TEXT, FThread.ErrorMessage);
  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('Nothing played', 0, Length(FRecorder.Data));
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

{ The same for the open after a lost buffer, which asks any other failure
  again four times }
procedure TTestPlaybackEdges.AReopenThatTimedOutIsNotTriedAgain;
begin
  WritePatternWav(FDir + 'a.wav', 50000);
  FRecorder.OnOpened := @TimeOutTheNextOpen;
  FRecorder.LoseBuffer(4);
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  AssertTrue('An error', FThread.HasError);
  AssertEquals('The output''s own error', Ord(aeAudioFail), Ord(FThread.ErrorType));
  AssertEquals('Opened twice: the start and the one reopen', 2, FRecorder.OpenCount);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

{ Stop arrives while the device is being opened: the stream is closed again
  without a buffer and without a start }
procedure TTestPlaybackEdges.AStopDuringTheOpenStartsNothing;
begin
  WritePatternWav(FDir + 'a.wav', 88200);
  FRecorder.OnOpened := @StopNow;
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('The device was not started', 0, FRecorder.Starts);
  AssertEquals('Nothing was handed to the device', 0, Length(FRecorder.Data));
  AssertEquals('Closed', 1, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

{ Stop arrives while the first buffer is being filled: no start }
procedure TTestPlaybackEdges.AStopBeforeTheStartStartsNothing;
begin
  WritePatternWav(FDir + 'a.wav', 88200);
  FActAt := 1;
  FRecorder.OnBuffer := @StopAtBuffers;
  Play(FDir + 'a.wav');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was not started', 0, FRecorder.Starts);
  AssertEquals('Closed', 1, FRecorder.Closes);
  AssertEquals('Every output freed', 0, FRecorder.OutputsAlive);
end;

{ A seek asked for while the last whole buffer of a track plays, too late to
  be carried out in it: the buffer that follows holds the end of the track and
  the start of the next one. The seek is dropped; the next track plays from
  its first frame. }
procedure TTestPlaybackEdges.ASeekBeforeAGaplessSwapIsDropped;
const
  FRAMES = 30000;                      // 13 whole buffers, the 14th holds the change
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, FRAMES);

  FActAt  := FRAMES div FRAMES_44;
  FSeekTo := 0.2;
  FRecorder.OnWait := @SeekAtBuffers;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('The seek was asked for', FActDone);
  AssertEquals('The device was not reset', 0, FRecorder.Resets);
  D := FRecorder.Data;
  CheckPattern('Both tracks, the second from its first frame', D, 32, 16, 0, 0, 2 * FRAMES);
end;

{ A seek asked for when the next track has begun but its caller has not seen
  the change yet: its position was one of the track before. Dropped. }
procedure TTestPlaybackEdges.ASeekRightAfterASwapIsDropped;
const
  FRAMES = 30000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, FRAMES);

  FActAt  := FRAMES div FRAMES_44 + 1;   // the buffer with the change has gone out
  FSeekTo := 0.2;
  FRecorder.OnWait := @SeekAtBuffers;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('The seek was asked for', FActDone);
  AssertEquals('The device was not reset', 0, FRecorder.Resets);
  D := FRecorder.Data;
  CheckPattern('Both tracks, the second from its first frame', D, 32, 16, 0, 0, 2 * FRAMES);
end;

{ Once the change of track was seen, a seek is one in the new track }
procedure TTestPlaybackEdges.ASeekOnceTheSwapWasSeenIsCarriedOut;
const
  FRAMES = 30000;
var
  D: TBytes;
  ResetAt: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, FRAMES);

  FActAt  := FRAMES div FRAMES_44 + 3;
  FSeekTo := 0.5;
  FRecorder.OnWait := @SeeTheSwapThenSeek;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was reset once', 1, FRecorder.Resets);
  D       := FRecorder.Data;
  ResetAt := FRecorder.ResetDataPos;
  CheckPattern('Up to the seek', D, 32, 16, 0, 0, ResetAt div 8);
  CheckPattern('The second track from its middle', D, 32, 16, ResetAt div 8,
    FRAMES + FRAMES div 2, FRAMES div 2);
end;

{ A seek asked for while the last buffer of a track plays and the next track
  needs another rate: the device opens anew for the next track, which starts
  at its first frame, not at the position asked for in the track before }
procedure TTestPlaybackEdges.ASeekAtTheEndIsNotCarriedIntoTheNextRate;
const
  FRAMES_A = 20000;                    // 9 whole buffers and a part
  FRAMES_B = 24000;
  FIRST_B  = 100000;
var
  D: TBytes;
  StartB: Int64;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES_A, 44100, 0);
  WritePatternWav(FDir + 'b.wav', FRAMES_B, 48000, FIRST_B);

  FActAt  := FRAMES_A div FRAMES_44 + 1;   // the last, partly filled buffer has gone out
  FSeekTo := 0.2;
  FRecorder.OnWait := @SeekAtBuffers;
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.wav'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('The seek was asked for', FActDone);
  AssertEquals('Reopened once', 2, FRecorder.OpenCount);
  D      := FRecorder.Data;
  StartB := FRecorder.Opens(1).DataStart;
  CheckPattern('The first track', D, 32, 16, 0, 0, FRAMES_A);
  CheckPattern('The second track from its first frame', D, 32, 16, StartB div 8, FIRST_B, FRAMES_B);
end;

// A DAC with 24 valid bits in a 32-bit container, full volume:
// the padded samples are already on the 24-bit grid, nothing is rounded
procedure TTestPlayback.FullVolumeOn24In32StaysBitPerfect;
const
  FRAMES = 10000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  WritePatternWav(FDir + 'b.wav', FRAMES, 44100, 0, 24);

  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.wav');
  AssertTrue('16 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('16 bit: 32-bit container', 32, Integer(FRecorder.Opens(0).Format.Bits));
  AssertEquals('16 bit: 24 valid bits', 24, Integer(FRecorder.Opens(0).Format.ValidBits));
  D := FRecorder.Data;
  CheckPattern('16-bit file, 24 in 32', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('16 bit: after the last frame', D, FRAMES * 8, Length(D));
  AssertTrue('16 bit: bit-perfect', FThread.IsBitPerfect);

  Restart;
  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'b.wav');
  AssertTrue('24 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('24-bit file, 24 in 32', D, 32, 24, 0, 0, FRAMES);
  CheckSilence('24 bit: after the last frame', D, FRAMES * 8, Length(D));
  AssertTrue('24 bit: bit-perfect', FThread.IsBitPerfect);
end;

// Turned down on a DAC with 24 valid bits in a 32-bit container:
// every sample is rounded to 24 bits with dither
procedure TTestPlayback.LowerVolumeOn24In32IsDithered;
const
  FRAMES = 20000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0, 24);

  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.wav', False, VOLUME_12DB);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckScaledPattern('24-bit file at -12 dB, 24 in 32', D, 24, 0.25, FRAMES, 24);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
  AssertFalse('Not bit-perfect (turned down)', FThread.IsBitPerfect);
end;

// The same volume on a DAC that takes all 32 bits: exactly the
// scaled samples, nothing rounded to 24 bits
procedure TTestPlayback.LowerVolumeOn32BitIsExact;
const
  FRAMES = 20000;
var
  D: TBytes;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES, 44100, 0, 24);

  Play(FDir + 'a.wav', False, VOLUME_12DB);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('32 valid bits', 32, Integer(FRecorder.Opens(0).Format.ValidBits));
  D := FRecorder.Data;
  CheckScaledPattern('24-bit file at -12 dB, 32 bit', D, 24, 0.25, FRAMES, 32);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
end;

// Files whose names are not plain ASCII: played bit-perfect, and
// the next one follows gapless
procedure TTestPlayback.NonAsciiNamesPlayAndGoOnGapless;
const
  FRAMES = 30000;
var
  A, B: string;
  D: TBytes;
begin
  A := FDir + NonAsciiName + '.wav';
  B := FDir + NonAsciiName + ' 2.wav';
  WritePatternWav(A, FRAMES, 44100, 0);
  WritePatternWav(B, FRAMES, 44100, FRAMES);
  AssertTrue('The files are there', FileExists(A) and FileExists(B));

  FRecorder.HoldAfterBuffers(2);
  Play(A);
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(B));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  D := FRecorder.Data;
  CheckPattern('Both tracks without a gap', D, 32, 16, 0, 0, 2 * FRAMES);
  CheckSilence('After the second track', D, 2 * FRAMES * 8, Length(D));
end;

// A missing file whose name is not plain ASCII: the error names it
// intact (the WAV, FLAC and DSF readers each build that message)
procedure TTestPlayback.MissingFileNamesTheFile;
const
  EXTS: array[0..2] of string = ('.wav', '.flac', '.dsf');
var
  I: Integer;
  Name, Msg: string;
begin
  for I := Low(EXTS) to High(EXTS) do
  begin
    if I > 0 then
      Restart;
    Name := NonAsciiName + ' (gone)' + EXTS[I];
    Play(FDir + Name, EXTS[I] = '.dsf');
    AssertTrue(EXTS[I] + ': ends', WaitForEnd(END_WAIT_MS));
    AssertTrue(EXTS[I] + ': an error', FThread.HasError);
    Msg := FThread.ErrorMessage;
    AssertTrue(Format('%s: the message names the file (%s)', [EXTS[I], Msg]),
      Pos(Name, Msg) > 0);
  end;
end;

// A new volume is not applied in one step. Two buffers at
// full volume (untouched), then -12 dB: the gain glides there over 10 ms (441
// frames at 44.1 kHz) from the first frame of the next buffer, then stays.
procedure TTestPlayback.VolumeChangeGlidesWithoutAStep;
const
  FRAMES = 6 * FRAMES_44;
  RAMP   = 441;
var
  D: TBytes;
  K, Ch, F, S: Integer;
  G, Exp: Double;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.SetVolume(VOLUME_12DB);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  AssertTrue('All frames recorded', Length(D) div 8 >= FRAMES);

  CheckPattern('Before the change: untouched', D, 32, 16, 0, 0, 2 * FRAMES_44);
  for K := 0 to RAMP - 1 do
  begin
    F := 2 * FRAMES_44 + K;
    G := 1.0 + (0.25 - 1.0) * ((K + 1) / RAMP);
    for Ch := 0 to 1 do
    begin
      S   := SampleAt(D, Int64(F) * 8 + Ch * 4, 32);
      Exp := Double(PatternSample(F, Ch, 16) shl 16) * G;
      if Abs(S - Exp) > 2.0 then
        Fail(Format('Glide frame %d channel %d is %d, expected %.0f (gain %.4f)', [K, Ch, S, Exp, G]));
    end;
  end;
  for F := 2 * FRAMES_44 + RAMP to FRAMES - 1 do
    for Ch := 0 to 1 do
    begin
      S   := SampleAt(D, Int64(F) * 8 + Ch * 4, 32);
      Exp := Double(PatternSample(F, Ch, 16) shl 16) * 0.25;
      if S <> Round(Exp) then
        Fail(Format('After the glide: frame %d channel %d is %d, expected %d', [F, Ch, S, Round(Exp)]));
    end;
end;

// A constant level through the resampler (44.1 -> 88.2 kHz; the gain is
// applied behind it, in the float path): after the change the level falls
// evenly to a quarter within 10 ms (882 frames), never in a jump
procedure TTestPlayback.VolumeChangeGlidesBehindTheResampler;
const
  FRAMES_IN = 44100;          // one second
  LEVEL     = 16000;          // of 32768
  RAMP      = 882;
var
  Raw, D: TBytes;
  I, Total, First, Last, S, Prev: Integer;
  Full, Quarter, MaxStep, Step: Double;
begin
  Raw := nil;
  SetLength(Raw, FRAMES_IN * 4);
  for I := 0 to FRAMES_IN * 2 - 1 do
  begin
    Raw[I * 2]     := Byte(LEVEL and $FF);
    Raw[I * 2 + 1] := Byte(LEVEL shr 8);
  end;
  WriteWavData(FDir + 'dc.wav', 44100, 16, 2, Raw);

  FResample44To := 88200;
  FRecorder.HoldAfterBuffers(4);    // 200 ms: the resampler's filter has settled
  Play(FDir + 'dc.wav');
  AssertTrue('Held', FRecorder.WaitUntilHeld(5000));
  FThread.SetVolume(VOLUME_12DB);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Resampled to 88.2 kHz', 88200, Integer(FRecorder.Opens(0).Rate));
  D := FRecorder.Data;
  Total := Length(D) div 8;
  AssertTrue('Audio recorded', Total > 6 * 4410);

  Full    := LEVEL * 65536.0;
  Quarter := Full * 0.25;
  // the glide: from the first frame clearly below the full level to the
  // first one at a quarter
  First := -1;
  for I := 3 * 4410 to Total - 1 do
    if SampleAt(D, Int64(I) * 8, 32) < Full * 0.999 then
    begin
      First := I;
      Break;
    end;
  AssertTrue('The level comes down', First > 0);
  Last := -1;
  for I := First to Total - 1 do
    if SampleAt(D, Int64(I) * 8, 32) <= Quarter * 1.001 then
    begin
      Last := I;
      Break;
    end;
  AssertTrue('It reaches a quarter', Last > 0);
  AssertTrue(Format('The glide takes about 10 ms (%d frames)', [Last - First]),
    (Last - First > RAMP - 30) and (Last - First <= RAMP));

  MaxStep := (Full - Quarter) / RAMP * 1.5;
  Prev := SampleAt(D, Int64(First - 1) * 8, 32);
  for I := First to Last do
  begin
    S    := SampleAt(D, Int64(I) * 8, 32);
    Step := Prev - S;
    if (Step < -Full * 0.0005) or (Step > MaxStep) then
      Fail(Format('Frame %d steps by %.0f (at most %.0f, never up)', [I - First, Step, MaxStep]));
    Prev := S;
  end;
  // and it stays there (the end of the file fades out: 50 ms left alone)
  for I := Last to Min(Total - 1, Last + 4410) do
    AssertEquals('After the glide', Quarter, SampleAt(D, Int64(I) * 8, 32), Quarter * 0.001);
end;

// Mute (volume 0): the level glides to digital silence within 10 ms
procedure TTestPlayback.MuteGlidesToSilence;
const
  FRAMES = 6 * FRAMES_44;
  RAMP   = 441;
var
  D: TBytes;
  F, Ch, S: Integer;
  G, Exp: Double;
begin
  WritePatternWav(FDir + 'a.wav', FRAMES);
  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.wav');
  AssertTrue('Held', FRecorder.WaitUntilHeld(5000));
  FThread.SetVolume(0);
  FRecorder.GoOn;
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('Before Mute: untouched', D, 32, 16, 0, 0, 2 * FRAMES_44);
  // half way down after 5 ms
  F := 2 * FRAMES_44 + RAMP div 2;
  G := 1.0 - (RAMP div 2 + 1) / RAMP;
  for Ch := 0 to 1 do
  begin
    S   := SampleAt(D, Int64(F) * 8 + Ch * 4, 32);
    Exp := Double(PatternSample(F, Ch, 16) shl 16) * G;
    AssertTrue(Format('Half way: %d, expected %.0f', [S, Exp]), Abs(S - Exp) <= 2.0);
  end;
  CheckSilence('Silent after the glide', D, Int64(2 * FRAMES_44 + RAMP) * 8, Int64(FRAMES) * 8);
end;

{ TTestPlaybackFlac }

procedure TTestPlaybackFlac.Flac16BitPlaysBitPerfect;
const
  FRAMES = 50000;   // 12 FLAC frames of 4096 and a shorter 13th
var
  D: TBytes;
begin
  WritePatternFlac(FDir + 'a.flac', FRAMES);
  Play(FDir + 'a.flac');
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('At the track''s rate', 44100, Integer(FRecorder.Opens(0).Rate));

  D := FRecorder.Data;
  CheckPattern('16-bit FLAC, 32-bit device', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
  AssertTrue('Bit-perfect', FThread.IsBitPerfect);
  AssertEquals('Progress at the end', 1.0, FThread.Progress, 0.0001);
end;

procedure TTestPlaybackFlac.Flac24BitPlaysBitPerfect;
const
  FRAMES = 30000;
var
  D: TBytes;
begin
  // 96 kHz: a rate of the 48 kHz family
  WritePatternFlac(FDir + 'a.flac', FRAMES, 96000, 0, 24);

  Play(FDir + 'a.flac');
  AssertTrue('32 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('32 bit: at 96 kHz', 96000, Integer(FRecorder.Opens(0).Rate));
  D := FRecorder.Data;
  CheckPattern('24-bit FLAC, 32-bit device', D, 32, 24, 0, 0, FRAMES);
  CheckSilence('32 bit: after the last frame', D, FRAMES * 8, Length(D));
  AssertTrue('32 bit: bit-perfect', FThread.IsBitPerfect);

  Restart;
  FRecorder.SetDeviceBits(24, 24);
  Play(FDir + 'a.flac');
  AssertTrue('24 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('24-bit FLAC, 24-bit device', D, 24, 24, 0, 0, FRAMES);
  CheckSilence('24 bit: after the last frame', D, FRAMES * 6, Length(D));
  AssertTrue('24 bit: bit-perfect', FThread.IsBitPerfect);
end;

procedure TTestPlaybackFlac.FlacGaplessHasNoGap;
const
  FRAMES = 30000;
var
  D: TBytes;
begin
  // Another FLAC block size (1152) than the default, the count goes on
  WritePatternFlac(FDir + 'a.flac', FRAMES, 44100, 0, 16, 1152);
  WritePatternFlac(FDir + 'b.flac', FRAMES, 44100, FRAMES, 16, 1152);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.flac');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.flac'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  D := FRecorder.Data;
  CheckPattern('Both FLAC tracks without a gap', D, 32, 16, 0, 0, 2 * FRAMES);
  CheckSilence('After the second track', D, 2 * FRAMES * 8, Length(D));
end;

procedure TTestPlaybackFlac.FlacSeekContinuesAtTheTarget;
const
  FRAMES = 88200;
  TARGET = FRAMES div 2;   // Round(0.5 * total samples)
var
  D: TBytes;
  ResetAt: Int64;
begin
  WritePatternFlac(FDir + 'a.flac', FRAMES);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.flac');
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  FThread.Seek(0.5);
  FRecorder.GoOn;

  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was reset once', 1, FRecorder.Resets);
  D       := FRecorder.Data;
  ResetAt := FRecorder.ResetDataPos;
  CheckPattern('Before the seek', D, 32, 16, 0, 0, ResetAt div 8);
  // The seek lands on the exact sample (inside a FLAC frame)
  CheckPattern('From the target on', D, 32, 16, ResetAt div 8, TARGET, FRAMES - TARGET);
  CheckSilence('After the last frame', D, ResetAt + (FRAMES - TARGET) * 8, Length(D));
end;

// A 16-bit FLAC turned down on a DAC with 24 valid bits in a
// 32-bit container: rounded to 24 bits with dither, as a WAV
procedure TTestPlaybackFlac.FlacLowerVolumeOn24In32IsDithered;
const
  FRAMES = 30000;
var
  D: TBytes;
begin
  WritePatternFlac(FDir + 'a.flac', FRAMES);

  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.flac', False, VOLUME_12DB);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckScaledPattern('16-bit FLAC at -12 dB, 24 in 32', D, 16, 0.25, FRAMES, 24);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
  AssertFalse('Not bit-perfect (turned down)', FThread.IsBitPerfect);
end;

// A FLAC file whose name is not plain ASCII (opened by
// its UTF-8 name)
procedure TTestPlaybackFlac.FlacWithNonAsciiNamePlays;
const
  FRAMES = 20000;
var
  F: string;
  D: TBytes;
begin
  F := FDir + NonAsciiName + '.flac';
  WritePatternFlac(F, FRAMES);
  AssertTrue('The file is there', FileExists(F));

  Play(F);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckPattern('FLAC with a non-ASCII name', D, 32, 16, 0, 0, FRAMES);
  CheckSilence('After the last frame', D, FRAMES * 8, Length(D));
end;

{ LpcRestore against the sum written as the format describes it: every order
  from 1 to 32, blocks shorter than, as long as and longer than the 4, 8 and
  12 coefficients its fast loops take at once, coefficients and samples of
  both signs and of a size that makes the 64-bit sum wrap }
procedure TTestPlaybackFlac.TheLpcSumIsTheSameForEveryOrderAndBlockSize;
const
  SIZES: array[0..11] of Integer = (1, 2, 4, 5, 8, 9, 12, 13, 16, 33, 100, 4096);
var
  Order, SizeIdx, BlockSize, Shift, I, J, Round_: Integer;
  Coefs: TLpcCoefs;
  Start, Got, Want: array of Int64;
  Sum: Int64;
  Seed: QWord;

  function Next: Int64;
  begin
    {$push}{$Q-}{$R-}
    Seed := Seed * QWord(6364136223846793005) + QWord(1442695040888963407);
    {$pop}
    Result := Int64(Seed shr 11);
  end;

begin
  Seed := 12345;
  for Round_ := 0 to 1 do
    for Order := 1 to 32 do
      for SizeIdx := 0 to High(SIZES) do
      begin
        BlockSize := SIZES[SizeIdx];
        if Order > BlockSize then Continue;
        Shift := (Order + SizeIdx) mod 15;
        FillChar(Coefs, SizeOf(Coefs), 0);
        for J := 0 to Order - 1 do
          if Round_ = 0 then Coefs[J] := (Next mod 32768) - 16384        // what a file holds
          else Coefs[J] := Next - (Int64(1) shl 51);                    // the sum wraps
        SetLength(Start, BlockSize);
        for I := 0 to BlockSize - 1 do
          if Round_ = 0 then Start[I] := (Next mod (1 shl 24)) - (1 shl 23)
          else Start[I] := Next - (Int64(1) shl 51);
        Want := Copy(Start);
        {$push}{$Q-}{$R-}
        for I := Order to BlockSize - 1 do
        begin
          Sum := 0;
          for J := 0 to Order - 1 do Sum := Sum + Coefs[J] * Want[I - 1 - J];
          Want[I] := Want[I] + SarInt64(Sum, Shift);
        end;
        {$pop}
        Got := Copy(Start);
        LpcRestore(@Got[0], Coefs, Order, Shift, BlockSize);
        for I := 0 to BlockSize - 1 do
          if Got[I] <> Want[I] then
            Fail(Format('Order %d, block of %d, round %d: sample %d is %d, not %d',
              [Order, BlockSize, Round_, I, Got[I], Want[I]]));
      end;
end;

{ FlacCrc16 against the checksum worked out bit by bit: the value every
  description of this checksum gives for "123456789", then every length from
  0 to 100 bytes at every start within eight bytes, and one changed bit }
procedure TTestPlaybackFlac.TheFrameChecksumIsTheSameForEveryLength;
const
  KNOWN: AnsiString = '123456789';
var
  Data: array[0..127] of Byte;
  I, Len, Start: Integer;

  function BitByBit(AStart, ALen: Integer): Word;
  var
    N, B: Integer;
    C: Cardinal;
  begin
    C := 0;
    for N := AStart to AStart + ALen - 1 do
    begin
      C := C xor (Cardinal(Data[N]) shl 8);
      for B := 0 to 7 do
        if C and $8000 <> 0 then C := ((C shl 1) xor $8005) and $FFFF
        else C := (C shl 1) and $FFFF;
    end;
    Result := Word(C);
  end;

begin
  AssertEquals('The known value', $FEE8, FlacCrc16(@KNOWN[1], Length(KNOWN)));
  for I := 0 to High(Data) do Data[I] := Byte((I * 151 + 43) xor (I shr 2));
  for Start := 0 to 8 do
    for Len := 0 to 100 do
      if FlacCrc16(@Data[Start], Len) <> BitByBit(Start, Len) then
        Fail(Format('%d bytes from byte %d: %d, not %d',
          [Len, Start, FlacCrc16(@Data[Start], Len), BitByBit(Start, Len)]));
  I := FlacCrc16(@Data[0], 64);
  Data[37] := Data[37] xor 4;
  AssertTrue('A changed bit changes the checksum', FlacCrc16(@Data[0], 64) <> I);
end;

{ small numbers, now and then one that needs more than 32 zero bits in a row
  with the Rice parameter 0, rarely the largest and the smallest of 16 bits
  (65,535 zero bits in a row) }
function SpikySample(AFrame, AChannel, ABits: Integer): Integer;
begin
  Result := ((AFrame * 7 + AChannel * 3) mod 5) - 2;
  if AFrame mod 97 = 13 then
    if AChannel = 0 then Result := 20 else Result := -21;
  if AFrame mod 1000 = 501 then
    if AChannel = 0 then Result := -32768 else Result := 32767;
end;

{ numbers over the whole range of 16 bits }
function NoisySample(AFrame, AChannel, ABits: Integer): Integer;
var
  H: Cardinal;
begin
  {$push}{$Q-}{$R-}
  H := Cardinal(AFrame) * 2654435761 + Cardinal(AChannel) * 40503 + 12345;
  H := H xor (H shr 15);
  H := H * 2246822519;
  H := H xor (H shr 13);
  {$pop}
  Result := Integer(H and $FFFF) - 32768;
end;

{ writes a Rice-coded file, reads it whole and again from a place in the
  middle, and compares every sample }
procedure CheckRice(ATest: TTestPlaybackFlac; const AName: string; AFrames: Integer;
  ASample: TChannelSampleFunc; ABlockSize, APartOrder, AParam: Integer;
  AFiveBit: Boolean = False; AEscapeEvery: Integer = 0);
var
  D: TAuFlacDecoder;
  Buf: array of Int32;
  Got, N, I, Ch, From: Integer;
begin
  WriteRiceFlac(ATest.FDir + 'rice.flac', AFrames, ASample, ABlockSize, APartOrder, AParam,
    AFiveBit, AEscapeEvery);
  SetLength(Buf, 2 * 1000);
  D := TAuFlacDecoder.Create;
  try
    D.Open(ATest.FDir + 'rice.flac');
    Got := 0;
    repeat
      N := D.ReadPcm(@Buf[0], 1000);
      for I := 0 to N - 1 do
        for Ch := 0 to 1 do
          if Buf[2 * I + Ch] <> ASample(Got + I, Ch, 16) then
            ATest.Fail(Format('%s: frame %d channel %d is %d, not %d',
              [AName, Got + I, Ch, Buf[2 * I + Ch], ASample(Got + I, Ch, 16)]));
      Inc(Got, N);
    until N <= 0;
    ATest.AssertEquals(AName + ': frames', AFrames, Got);
    ATest.AssertEquals(AName + ': no frame counted as damaged', 0, D.DamagedFrames);

    From := AFrames div 2 + 3;
    if From >= AFrames then From := 0;
    D.Seek(From);
    Got := From;
    repeat
      N := D.ReadPcm(@Buf[0], 1000);
      for I := 0 to N - 1 do
        for Ch := 0 to 1 do
          if Buf[2 * I + Ch] <> ASample(Got + I, Ch, 16) then
            ATest.Fail(Format('%s, after a seek: frame %d channel %d is %d, not %d',
              [AName, Got + I, Ch, Buf[2 * I + Ch], ASample(Got + I, Ch, 16)]));
      Inc(Got, N);
    until N <= 0;
    ATest.AssertEquals(AName + ': frames after the seek', AFrames, Got);
    ATest.AssertEquals(AName + ': no frame counted as damaged after the seek', 0, D.DamagedFrames);
  finally
    D.Free;
  end;
end;

procedure TTestPlaybackFlac.RiceCodedFramesGiveTheirSamples;
begin
  CheckRice(Self, 'Parameter 0, long runs of zero bits', 20000, @SpikySample, 4096, 0, 0);
  CheckRice(Self, 'Parameter 14, 16 partitions', 20000, @NoisySample, 4096, 4, 14);
  CheckRice(Self, 'Five-bit parameter 20', 9000, @NoisySample, 4096, 2, 20, True);
  CheckRice(Self, 'Five-bit parameter 30', 9000, @NoisySample, 1024, 0, 30, True);
  CheckRice(Self, 'Every third partition as plain numbers', 20000, @SpikySample, 4096, 3, 3, False, 3);
  CheckRice(Self, 'Plain numbers with five-bit parameters', 6000, @NoisySample, 1024, 2, 12, True, 2);
  CheckRice(Self, 'Frames of 16 samples, one a partition', 1005, @SpikySample, 16, 4, 1);
  CheckRice(Self, 'Frames of 192 samples', 5001, @NoisySample, 192, 1, 9);
  CheckRice(Self, 'One sample', 1, @NoisySample, 4096, 0, 5);
end;

{ TTestPlaybackDsd }

procedure TTestPlaybackDsd.CheckDop(const AMsg: string; const AData: TBytes;
  ADeviceBits: Integer; AStartFrame, AFirstByte, ACount: Integer);
var
  FrameBytes, SampleBytes, K, Ch, Available: Integer;
  Offset: Int64;
  Exp: array[0..3] of Byte;
  B1, B2, Marker: Byte;
  I, Pad: Integer;
begin
  SampleBytes := ADeviceBits div 8;   // 3 or 4
  FrameBytes  := 2 * SampleBytes;
  Pad         := SampleBytes - 3;     // zero bytes below the DoP sample (32 bit)

  Available := (Length(AData) div FrameBytes) - AStartFrame;
  if Available > ACount then
    Available := ACount;

  for K := 0 to Available - 1 do
  begin
    if ((AStartFrame + K) and 1) = 0 then
      Marker := $05
    else
      Marker := $FA;

    for Ch := 0 to 1 do
    begin
      // The DoP sample (little-endian): the 2nd DSD byte, the 1st, the marker;
      // DSF stores LSB first, DoP sends MSB first
      B1 := DsfPatternByte(AFirstByte + 2 * K, Ch, dpCount);
      B2 := DsfPatternByte(AFirstByte + 2 * K + 1, Ch, dpCount);
      FillChar(Exp, SizeOf(Exp), 0);
      Exp[Pad]     := ReverseBits(B2);
      Exp[Pad + 1] := ReverseBits(B1);
      Exp[Pad + 2] := Marker;

      Offset := Int64(AStartFrame + K) * FrameBytes + Ch * SampleBytes;
      for I := 0 to SampleBytes - 1 do
        if AData[Offset + I] <> Exp[I] then
          Fail(Format('%s: frame %d channel %d byte %d is $%.2x, expected $%.2x',
            [AMsg, K, Ch, I, AData[Offset + I], Exp[I]]));
    end;
  end;

  if Available < ACount then
    Fail(Format('%s: only %d of %d DoP frames recorded', [AMsg, Max(Available, 0), ACount]));
end;

procedure TTestPlaybackDsd.CheckDopSilence(const AMsg: string; const AData: TBytes;
  ADeviceBits: Integer; AStartFrame: Integer);
var
  FrameBytes, SampleBytes, Frames, K, Ch, I, Pad: Integer;
  Offset: Int64;
  Exp: array[0..3] of Byte;
  Marker: Byte;
begin
  SampleBytes := ADeviceBits div 8;
  FrameBytes  := 2 * SampleBytes;
  Pad         := SampleBytes - 3;
  Frames      := Length(AData) div FrameBytes;
  AssertEquals(AMsg + ': whole frames', 0, Length(AData) mod FrameBytes);

  for K := AStartFrame to Frames - 1 do
  begin
    if (K and 1) = 0 then
      Marker := $05
    else
      Marker := $FA;
    FillChar(Exp, SizeOf(Exp), 0);
    Exp[Pad]     := $69;
    Exp[Pad + 1] := $69;
    Exp[Pad + 2] := Marker;

    for Ch := 0 to 1 do
    begin
      Offset := Int64(K) * FrameBytes + Ch * SampleBytes;
      for I := 0 to SampleBytes - 1 do
        if AData[Offset + I] <> Exp[I] then
          Fail(Format('%s: frame %d channel %d byte %d is $%.2x, expected $%.2x',
            [AMsg, K, Ch, I, AData[Offset + I], Exp[I]]));
    end;
  end;
end;

function TTestPlaybackDsd.PeakOf(const AData: TBytes; AFrom, ATo: Integer): Double;
var
  K: Integer;
begin
  Result := 0.0;
  for K := AFrom to ATo - 1 do
  begin
    Result := Max(Result, Abs(Double(SampleAt(AData, Int64(K) * 8, 32))));
    Result := Max(Result, Abs(Double(SampleAt(AData, Int64(K) * 8 + 4, 32))));
  end;
end;

function TTestPlaybackDsd.LastSoundFrame(const AData: TBytes): Integer;
var
  K: Integer;
begin
  Result := -1;
  for K := (Length(AData) div 8) - 1 downto 0 do
    if (SampleAt(AData, Int64(K) * 8, 32) <> 0) or (SampleAt(AData, Int64(K) * 8 + 4, 32) <> 0) then
      Exit(K);
end;

procedure TTestPlaybackDsd.DsdSilenceComesBeforeDsdMusic;
const
  BYTES  = 40000;
  FRAMES = BYTES div 2;
  LEAD   = 2 * 8820;      // 100 ms in buffers of 50 ms at the DoP rate of DSD64
var
  D, Head: TBytes;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES);
  FLeadMs := 100;
  Play(FDir + 'a.dsf', True);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('Opened as DoP', FRecorder.Opens(0).IsDoP);
  D := FRecorder.Data;
  AssertTrue('Silence and the track were played', Length(D) >= (LEAD + FRAMES) * 8);
  { what comes first is the silence of DSD with its markers, not zeros: the
    DAC stays in its DSD mode }
  Head := Copy(D, 0, LEAD * 8);
  CheckDopSilence('DSD silence before the music', Head, 32, 0);
  { the music behind it, the markers going on in their turn }
  CheckDop('The track behind the silence', D, 32, LEAD, 0, FRAMES);
  AssertTrue('Bit-perfect', FThread.IsBitPerfect);
end;

procedure TTestPlaybackDsd.DopIsBitPerfectWithTheMarkers;const
  BYTES  = 40000;          // 9 DSF blocks and part of a 10th, per channel
  FRAMES = BYTES div 2;    // two DSD bytes per channel and DoP frame
var
  D: TBytes;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES);

  Play(FDir + 'a.dsf', True);
  AssertTrue('32 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('32 bit: opened once', 1, FRecorder.OpenCount);
  AssertEquals('32 bit: at the DoP rate', DOP64_RATE, Integer(FRecorder.Opens(0).Rate));
  AssertTrue('32 bit: opened as DoP', FRecorder.Opens(0).IsDoP);
  D := FRecorder.Data;
  CheckDop('32-bit device', D, 32, 0, 0, FRAMES);
  CheckDopSilence('32 bit: DoP silence after the end', D, 32, FRAMES);
  AssertTrue('32 bit: bit-perfect', FThread.IsBitPerfect);

  Restart;
  FRecorder.SetDeviceBits(24, 24);
  Play(FDir + 'a.dsf', True);
  AssertTrue('24 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckDop('24-bit device', D, 24, 0, 0, FRAMES);
  CheckDopSilence('24 bit: DoP silence after the end', D, 24, FRAMES);
  AssertTrue('24 bit: bit-perfect', FThread.IsBitPerfect);
end;

{ A DFF file (MSB first, no blocks) gives the same DoP stream
  as the DSF file with the same DSD }
procedure TTestPlaybackDsd.DffDopIsBitPerfectWithTheMarkers;
const
  BYTES  = 40001;          // an odd number of bytes per channel
  FRAMES = BYTES div 2;
var
  D: TBytes;
begin
  WriteTestDff(FDir + 'a.dff', BYTES);
  Play(FDir + 'a.dff', True);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Opened once', 1, FRecorder.OpenCount);
  AssertEquals('At the DoP rate', DOP64_RATE, Integer(FRecorder.Opens(0).Rate));
  AssertTrue('Opened as DoP', FRecorder.Opens(0).IsDoP);
  D := FRecorder.Data;
  CheckDop('DFF on a 32-bit device', D, 32, 0, 0, FRAMES);
  AssertTrue('Bit-perfect', FThread.IsBitPerfect);
end;

{ DSD to PCM: the DFF and the DSF file with the same DSD give the same PCM }
procedure TTestPlaybackDsd.DffAsPcmEqualsTheDsf;
const
  BYTES = 3 * DSF_BLOCK_SIZE * 8;   // whole DSF blocks: no padding in the DSF
var
  Dsf, Dff: TBytes;
  I: Integer;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES, dpSquare);
  WriteTestDff(FDir + 'a.dff', BYTES, dpSquare);
  Play(FDir + 'a.dsf', False);
  AssertTrue('DSF: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  Dsf := FRecorder.Data;
  Restart;
  Play(FDir + 'a.dff', False);
  AssertTrue('DFF: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  Dff := FRecorder.Data;
  AssertTrue('Some PCM', Length(Dsf) > 0);
  AssertEquals('The same length', Length(Dsf), Length(Dff));
  for I := 0 to High(Dsf) do
    if Dsf[I] <> Dff[I] then
      Fail(Format('The PCM differs at byte %d', [I]));
end;

procedure TTestPlaybackDsd.DopIsRefusedBelow24Bits;
begin
  WriteTestDsf(FDir + 'a.dsf', 20000);
  FRecorder.SetDeviceBits(16, 16);
  Play(FDir + 'a.dsf', True);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));

  AssertTrue('An error', FThread.HasError);
  AssertEquals('Rate unsupported', Ord(aeSampleRateUnsupported), Ord(FThread.ErrorType));
  AssertEquals('The DoP rate', DOP64_RATE, FThread.FailedSampleRate);
  AssertEquals('Nothing played', 0, Length(FRecorder.Data));
end;

procedure TTestPlaybackDsd.DopGaplessKeepsTheMarkerSequence;
const
  BYTES_A = 40000;
  BYTES_B = 30000;
var
  D: TBytes;
  Frames: Integer;
begin
  // The second file's DSD bytes go on counting where the first one stops
  WriteTestDsf(FDir + 'a.dsf', BYTES_A);
  WriteTestDsf(FDir + 'b.dsf', BYTES_B, dpCount, BYTES_A);
  Frames := (BYTES_A + BYTES_B) div 2;

  FRecorder.HoldAfterBuffers(1);
  Play(FDir + 'a.dsf', True);
  AssertTrue('Held after one buffer', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.dsf'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);
  D := FRecorder.Data;
  CheckDop('Both tracks, one marker sequence', D, 32, 0, 0, Frames);
  CheckDopSilence('DoP silence after the second track', D, 32, Frames);
end;

procedure TTestPlaybackDsd.DopSeekStartsAtABlock;
const
  BLOCKS     = 20;
  BYTES      = BLOCKS * DSF_BLOCK_SIZE + 1000;       // 20 whole blocks and a bit
  TARGET     = (BLOCKS div 2) * DSF_BLOCK_SIZE;       // Seek(0.5): block 10
var
  D: TBytes;
  ResetAt: Int64;
  ResetFrame: Integer;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES);

  FRecorder.HoldAfterBuffers(1);
  Play(FDir + 'a.dsf', True);
  AssertTrue('Held after one buffer', FRecorder.WaitUntilHeld(5000));
  FThread.Seek(0.5);
  FRecorder.GoOn;

  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('The device was reset once', 1, FRecorder.Resets);
  D          := FRecorder.Data;
  ResetAt    := FRecorder.ResetDataPos;
  ResetFrame := ResetAt div 8;
  CheckDop('Before the seek', D, 32, 0, 0, ResetFrame);
  // From the start of block 10 on; the markers go on alternating
  CheckDop('From the target block on', D, 32, ResetFrame, TARGET, (BYTES - TARGET) div 2);
  CheckDopSilence('DoP silence after the end', D, 32, ResetFrame + (BYTES - TARGET) div 2);
end;

procedure TTestPlaybackDsd.DsdToPcmFadesInAndOut;
const
  BYTES      = 180000;          // 1,440,000 DSD64 bits per channel
  PCM_RATE   = 88200;           // DSD64 / 32
  PCM_FRAMES = BYTES * 8 div 32;  // 45000: not a whole number of buffers
  FADE_IN    = PCM_RATE div 10;   // DSD_FADE_IN_MS = 100 ms
  LAST_BUF   = (PCM_FRAMES div PCM_BUFFER) * PCM_BUFFER;  // the last (partial) buffer
var
  D: TBytes;
  LastAudio: Integer;
  Mid, Half, StartPeak, LastStart, EndPeak: Double;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES, dpSquare);
  Play(FDir + 'a.dsf', False);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Opened at a 32nd of the DSD rate', PCM_RATE, Integer(FRecorder.Opens(0).Rate));
  AssertFalse('Not opened as DoP', FRecorder.Opens(0).IsDoP);
  AssertFalse('Not bit-perfect (converted)', FThread.IsBitPerfect);

  D         := FRecorder.Data;
  LastAudio := LastSoundFrame(D);
  AssertTrue(Format('The audio ends near frame %d (last sound at %d)', [PCM_FRAMES, LastAudio]),
    Abs(LastAudio - PCM_FRAMES) < 200);

  Mid       := PeakOf(D, 20000, 30000);
  Half      := PeakOf(D, FADE_IN div 2 - 100, FADE_IN div 2);
  StartPeak := PeakOf(D, 0, 10);
  LastStart := PeakOf(D, LAST_BUF, LAST_BUF + 100);
  EndPeak   := PeakOf(D, LastAudio - 20, LastAudio + 1);

  AssertTrue(Format('Loud in the middle (%.0f)', [Mid]), Mid > 0.2 * 2147483648.0);
  AssertTrue(Format('Starts silent (%.0f)', [StartPeak]), StartPeak < 0.01 * Mid);
  AssertTrue(Format('Half way up after 50 ms (%.2f)', [Half / Mid]),
    (Half > 0.35 * Mid) and (Half < 0.65 * Mid));
  // Only the last buffer fades (from its start at full level to 0)
  AssertTrue(Format('The last buffer starts at full level (%.2f)', [LastStart / Mid]),
    LastStart > 0.7 * Mid);
  AssertTrue(Format('Fades out at the end (%.3f)', [EndPeak / Mid]), EndPeak < 0.05 * Mid);
end;

procedure TTestPlaybackDsd.DsdToPcmFadesOutAtABufferBoundary;
const
  PCM_FRAMES = 10 * PCM_BUFFER;         // 44100: exactly 10 buffers
  BYTES      = PCM_FRAMES * 32 div 8;   // 176400 DSD64 bytes per channel
  LAST_BUF   = PCM_FRAMES - PCM_BUFFER;
var
  D: TBytes;
  LastAudio: Integer;
  Mid, LastStart, EndPeak: Double;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES, dpSquare);
  Play(FDir + 'a.dsf', False);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  // The track fills its last buffer completely; the next read finds nothing
  AssertEquals('10 full buffers', 10, FRecorder.BuffersFull);

  D         := FRecorder.Data;
  LastAudio := LastSoundFrame(D);
  AssertTrue(Format('The audio ends at frame %d (last sound at %d)', [PCM_FRAMES, LastAudio]),
    Abs(LastAudio - (PCM_FRAMES - 1)) < 50);

  Mid       := PeakOf(D, 20000, 30000);
  LastStart := PeakOf(D, LAST_BUF, LAST_BUF + 100);
  EndPeak   := PeakOf(D, LastAudio - 20, LastAudio + 1);
  AssertTrue(Format('The last buffer starts at full level (%.2f)', [LastStart / Mid]),
    LastStart > 0.7 * Mid);
  AssertTrue(Format('Fades out at the end of the last full buffer (%.3f)', [EndPeak / Mid]),
    EndPeak < 0.05 * Mid);
end;

procedure TTestPlaybackDsd.DsdToPcmGaplessDoesNotDip;
const
  PCM_A   = 10 * PCM_BUFFER;   // the first track ends exactly on a buffer boundary
  BYTES_A = PCM_A * 32 div 8;
  BYTES_B = 90000;             // 22500 frames: ends inside a buffer
var
  D: TBytes;
  LastAudio: Integer;
  Mid, BeforeChange, AfterChange, EndPeak: Double;
begin
  // The second file's square wave goes on where the first one stops
  WriteTestDsf(FDir + 'a.dsf', BYTES_A, dpSquare);
  WriteTestDsf(FDir + 'b.dsf', BYTES_B, dpSquare, BYTES_A);

  FRecorder.HoldAfterBuffers(2);
  Play(FDir + 'a.dsf', False);
  AssertTrue('Held after two buffers', FRecorder.WaitUntilHeld(5000));
  AssertTrue('Next track queued', FThread.SetNextFile(FDir + 'b.dsf'));
  FRecorder.GoOn;

  AssertTrue('Ends after the second track', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertEquals('Not reopened', 1, FRecorder.OpenCount);

  D            := FRecorder.Data;
  Mid          := PeakOf(D, 20000, 30000);
  BeforeChange := PeakOf(D, PCM_A - 100, PCM_A);
  AfterChange  := PeakOf(D, PCM_A, PCM_A + 100);
  AssertTrue(Format('No fade-out before the change (%.2f)', [BeforeChange / Mid]),
    BeforeChange > 0.7 * Mid);
  AssertTrue(Format('No fade-in after the change (%.2f)', [AfterChange / Mid]),
    AfterChange > 0.7 * Mid);

  LastAudio := LastSoundFrame(D);
  EndPeak   := PeakOf(D, LastAudio - 20, LastAudio + 1);
  AssertTrue(Format('The second track ends near frame %d (last sound at %d)',
    [PCM_A + BYTES_B * 8 div 32, LastAudio]), Abs(LastAudio - (PCM_A + BYTES_B * 8 div 32)) < 200);
  AssertTrue(Format('The second track fades out (%.3f)', [EndPeak / Mid]), EndPeak < 0.05 * Mid);
end;

// DoP on a DAC with 24 valid bits in a 32-bit container: the DSD
// bytes and the markers are never rounded, also with the volume turned down
procedure TTestPlaybackDsd.DopOn24In32IsUntouched;
const
  BYTES  = 40000;
  FRAMES = BYTES div 2;
var
  D: TBytes;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES);

  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.dsf', True, VOLUME_12DB);
  AssertTrue('Ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('Opened as DoP', FRecorder.Opens(0).IsDoP);
  D := FRecorder.Data;
  CheckDop('DoP, 24 in 32', D, 32, 0, 0, FRAMES);
  CheckDopSilence('DoP silence after the end', D, 32, FRAMES);
  AssertTrue('Bit-perfect', FThread.IsBitPerfect);
end;

// DSD to PCM on a DAC with 24 valid bits in a 32-bit container:
// the samples of a full 32-bit DAC, rounded to 24 bits with dither
procedure TTestPlaybackDsd.DsdToPcmOn24In32IsDithered;
const
  BYTES = 90000;   // 22500 PCM frames
var
  D32, D24: TBytes;
  K, S32, S24, OffHalf, Samples: Integer;
  Err, SumErr: Double;
begin
  WriteTestDsf(FDir + 'a.dsf', BYTES, dpSquare);

  Play(FDir + 'a.dsf', False);
  AssertTrue('32 bit: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D32 := FRecorder.Data;

  Restart;
  FRecorder.SetDeviceBits(32, 24);
  Play(FDir + 'a.dsf', False);
  AssertTrue('24 in 32: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertFalse('Not bit-perfect (converted)', FThread.IsBitPerfect);
  D24 := FRecorder.Data;
  AssertEquals('As long as on the 32-bit DAC', Length(D32), Length(D24));

  // Every sample of the recording (the silence after the end stays 0)
  Samples := Length(D24) div 4;
  SumErr  := 0.0;
  OffHalf := 0;
  for K := 0 to Samples - 1 do
  begin
    S32 := SampleAt(D32, Int64(K) * 4, 32);
    S24 := SampleAt(D24, Int64(K) * 4, 32);
    if (S24 and (STEP_24 - 1)) <> 0 then
      Fail(Format('Sample %d is $%.8x: the lowest 8 bits are not 0', [K, S24]));
    Err := Double(S24) - S32;
    if Abs(Err) > MAX_ERROR_24 then
      Fail(Format('Sample %d is %d, on the 32-bit DAC %d: more than 1.5 steps of 24 bits off',
        [K, S24, S32]));
    SumErr := SumErr + Err;
    if Abs(Err) > STEP_24 div 2 then
      Inc(OffHalf);
  end;

  AssertTrue(Format('No bias (mean error %.2f)', [SumErr / Samples]), Abs(SumErr / Samples) < 16.0);
  AssertTrue(Format('The dither is there (%d of %d samples more than half a step off)',
    [OffHalf, Samples]), OffHalf > Samples div 10);
end;

// A DSF file whose name is not plain ASCII: as DoP (exact) and as
// PCM (it plays)
procedure TTestPlaybackDsd.DsfWithNonAsciiNamePlays;
const
  BYTES  = 40000;
  FRAMES = BYTES div 2;
var
  F: string;
  D: TBytes;
begin
  F := FDir + NonAsciiName + '.dsf';
  WriteTestDsf(F, BYTES);
  AssertTrue('The file is there', FileExists(F));

  Play(F, True);
  AssertTrue('DoP: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  D := FRecorder.Data;
  CheckDop('DoP with a non-ASCII name', D, 32, 0, 0, FRAMES);

  Restart;
  Play(F, False);
  AssertTrue('PCM: ends', WaitForEnd(END_WAIT_MS));
  CheckNoError;
  AssertTrue('PCM: sound', LastSoundFrame(FRecorder.Data) > 0);
end;

{ TTestValidBitsRounding }

// A repeatable spread of 32-bit values over the whole range
function SpreadValue(AIndex: Integer): LongInt;
begin
  Result := LongInt(LongWord((Int64(AIndex) * 2654435761) and $FFFFFFFF));
end;

procedure TTestValidBitsRounding.RoundsToTheGridWithinOneAndAHalfSteps;
const
  COUNT = 100000;
var
  A, B: array of LongInt;
  I: Integer;
  Seed: Cardinal;
begin
  SetLength(A, COUNT);
  SetLength(B, COUNT);
  for I := 0 to COUNT - 1 do
  begin
    A[I] := SpreadValue(I);
    B[I] := A[I];
  end;

  Seed := 1;
  RoundSamplesToValidBits(@B[0], COUNT, 24, Seed);

  for I := 0 to COUNT - 1 do
  begin
    if (B[I] and (STEP_24 - 1)) <> 0 then
      Fail(Format('%d became $%.8x: the lowest 8 bits are not 0', [A[I], B[I]]));
    if Abs(Int64(B[I]) - A[I]) > MAX_ERROR_24 then
      Fail(Format('%d became %d: more than 1.5 steps off', [A[I], B[I]]));
  end;
end;

procedure TTestValidBitsRounding.FullScaleStaysInsideTheContainer;
const
  COUNT    = 10000;
  TOP_24   = High(LongInt) - (STEP_24 - 1);   // $7FFFFF00: the highest 24-bit value
var
  A: array of LongInt;
  I: Integer;
  Seed: Cardinal;
begin
  SetLength(A, COUNT);
  for I := 0 to COUNT - 1 do
    if Odd(I) then
      A[I] := Low(LongInt)
    else
      A[I] := High(LongInt);

  Seed := 1;
  RoundSamplesToValidBits(@A[0], COUNT, 24, Seed);

  for I := 0 to COUNT - 1 do
    if Odd(I) then
    begin
      // Never wraps round to the other end
      if (A[I] <> Low(LongInt)) and (A[I] <> Low(LongInt) + STEP_24) then
        Fail(Format('The negative full scale became %d', [A[I]]));
    end
    else if A[I] <> TOP_24 then
      Fail(Format('The positive full scale became $%.8x, expected $%.8x', [A[I], TOP_24]));
end;

procedure TTestValidBitsRounding.DitherIsUnbiasedAndTriangular;
const
  COUNT   = 100000;
  ON_GRID = 40 * STEP_24;
  BETWEEN = 40 * STEP_24 + 85;   // a third of the way to the next step
var
  A: array of LongInt;
  I, Up, Down: Integer;
  Seed: Cardinal;
  Sum: Double;
begin
  SetLength(A, COUNT);
  Seed := 1;

  // A value on the grid: TPDF dither of +-1 step moves about an eighth of the
  // samples one step up and an eighth one step down, never further; plain
  // rounding would move none
  for I := 0 to COUNT - 1 do
    A[I] := ON_GRID;
  RoundSamplesToValidBits(@A[0], COUNT, 24, Seed);
  Up   := 0;
  Down := 0;
  for I := 0 to COUNT - 1 do
    if A[I] = ON_GRID + STEP_24 then
      Inc(Up)
    else if A[I] = ON_GRID - STEP_24 then
      Inc(Down)
    else if A[I] <> ON_GRID then
      Fail(Format('%d became %d: more than one step', [ON_GRID, A[I]]));
  AssertTrue(Format('About an eighth one step up (%d of %d)', [Up, COUNT]),
    (Up > COUNT div 10) and (Up < COUNT div 7));
  AssertTrue(Format('About an eighth one step down (%d of %d)', [Down, COUNT]),
    (Down > COUNT div 10) and (Down < COUNT div 7));

  // A value between two steps: on average it stays where it is (plain
  // rounding would always give the lower step, 85 below)
  for I := 0 to COUNT - 1 do
    A[I] := BETWEEN;
  RoundSamplesToValidBits(@A[0], COUNT, 24, Seed);
  Sum := 0.0;
  for I := 0 to COUNT - 1 do
    Sum := Sum + A[I];
  AssertEquals('The mean of a value between two steps', BETWEEN, Sum / COUNT, 4.0);
end;

procedure TTestValidBitsRounding.OtherValidBitsUseTheirOwnGrid;
const
  COUNT = 20000;
  VALID: array[0..1] of Integer = (20, 16);
var
  A, B: array of LongInt;
  I, V, Step: Integer;
  Seed: Cardinal;
begin
  SetLength(A, COUNT);
  SetLength(B, COUNT);
  for V := Low(VALID) to High(VALID) do
  begin
    Step := 1 shl (32 - VALID[V]);
    for I := 0 to COUNT - 1 do
    begin
      A[I] := SpreadValue(I + 7);
      B[I] := A[I];
    end;

    Seed := 1;
    RoundSamplesToValidBits(@B[0], COUNT, VALID[V], Seed);

    for I := 0 to COUNT - 1 do
    begin
      if (B[I] and (Step - 1)) <> 0 then
        Fail(Format('%d valid bits: %d became $%.8x, not on the grid', [VALID[V], A[I], B[I]]));
      if Abs(Int64(B[I]) - A[I]) > (3 * Step) div 2 - 1 then
        Fail(Format('%d valid bits: %d became %d: more than 1.5 steps off', [VALID[V], A[I], B[I]]));
    end;
  end;
end;

procedure TTestValidBitsRounding.FullOrUnknownValidBitsChangeNothing;
const
  COUNT = 1000;
  VALID: array[0..4] of Integer = (0, 8, 15, 32, 33);
var
  A, B: array of LongInt;
  I, V: Integer;
  Seed: Cardinal;
begin
  SetLength(A, COUNT);
  SetLength(B, COUNT);
  for V := Low(VALID) to High(VALID) do
  begin
    for I := 0 to COUNT - 1 do
    begin
      A[I] := SpreadValue(I);
      B[I] := A[I];
    end;
    Seed := 12345;
    RoundSamplesToValidBits(@B[0], COUNT, VALID[V], Seed);
    for I := 0 to COUNT - 1 do
      AssertEquals(Format('%d valid bits: sample %d unchanged', [VALID[V], I]), A[I], B[I]);
    AssertEquals(Format('%d valid bits: the seed unchanged', [VALID[V]]), 12345, Integer(Seed));
  end;

  // No samples: nothing happens
  Seed := 12345;
  RoundSamplesToValidBits(nil, COUNT, 24, Seed);
  RoundSamplesToValidBits(@B[0], 0, 24, Seed);
  AssertEquals('No samples: the seed unchanged', 12345, Integer(Seed));
end;

procedure TTestValidBitsRounding.TheDitherGoesOnAcrossBuffers;
const
  COUNT = 1000;
  SPLIT = 400;
var
  A, B: array of LongInt;
  I: Integer;
  S1, S2: Cardinal;
begin
  SetLength(A, COUNT);
  SetLength(B, COUNT);

  // Two calls that hand the seed on give the same as one call over both
  for I := 0 to COUNT - 1 do
  begin
    A[I] := SpreadValue(I);
    B[I] := A[I];
  end;
  S1 := 777;
  RoundSamplesToValidBits(@A[0], COUNT, 24, S1);
  S2 := 777;
  RoundSamplesToValidBits(@B[0], SPLIT, 24, S2);
  RoundSamplesToValidBits(@B[SPLIT], COUNT - SPLIT, 24, S2);
  AssertTrue('The seed moves on', S1 <> 777);
  AssertEquals('The same seed after both', Integer(S1), Integer(S2));
  for I := 0 to COUNT - 1 do
    AssertEquals(Format('Sample %d the same', [I]), A[I], B[I]);

  // Seed 0 starts like the default seed
  for I := 0 to COUNT - 1 do
  begin
    A[I] := SpreadValue(I);
    B[I] := A[I];
  end;
  S1 := 0;
  RoundSamplesToValidBits(@A[0], COUNT, 24, S1);
  S2 := $A341316C;
  RoundSamplesToValidBits(@B[0], COUNT, 24, S2);
  for I := 0 to COUNT - 1 do
    AssertEquals(Format('Seed 0: sample %d as with the default seed', [I]), A[I], B[I]);
end;

{ TTestNativeLayouts }

procedure TTestNativeLayouts.CheckOffset(const AName: string; ABase, AField: Pointer;
  AExpected: PtrUInt);
begin
  AssertEquals(AName + ': offset', Int64(AExpected), Int64(PtrUInt(AField) - PtrUInt(ABase)));
end;

procedure TTestNativeLayouts.WasapiRecordsMatchWindows;
var
  Wfx: WAVEFORMATEXTENSIBLE;
  Key: TPropertyKey;
  PV : TPropVariant;
begin
  Wfx := Default(WAVEFORMATEXTENSIBLE);
  Key := Default(TPropertyKey);
  PV  := Default(TPropVariant);

  // mmreg.h: WAVEFORMATEX is packed, 18 bytes
  AssertEquals('WAVEFORMATEX: size', 18, SizeOf(WAVEFORMATEX));
  CheckOffset('nChannels', @Wfx.Format, @Wfx.Format.nChannels, 2);
  CheckOffset('nSamplesPerSec', @Wfx.Format, @Wfx.Format.nSamplesPerSec, 4);
  CheckOffset('nAvgBytesPerSec', @Wfx.Format, @Wfx.Format.nAvgBytesPerSec, 8);
  CheckOffset('nBlockAlign', @Wfx.Format, @Wfx.Format.nBlockAlign, 12);
  CheckOffset('wBitsPerSample', @Wfx.Format, @Wfx.Format.wBitsPerSample, 14);
  CheckOffset('cbSize', @Wfx.Format, @Wfx.Format.cbSize, 16);

  // mmreg.h: WAVEFORMATEXTENSIBLE, 40 bytes
  AssertEquals('WAVEFORMATEXTENSIBLE: size', 40, SizeOf(WAVEFORMATEXTENSIBLE));
  CheckOffset('wValidBitsPerSample', @Wfx, @Wfx.wValidBitsPerSample, 18);
  CheckOffset('dwChannelMask', @Wfx, @Wfx.dwChannelMask, 20);
  CheckOffset('SubFormat', @Wfx, @Wfx.SubFormat, 24);

  // PROPERTYKEY: a GUID and a DWORD
  AssertEquals('PROPERTYKEY: size', 20, SizeOf(TPropertyKey));
  CheckOffset('pid', @Key, @Key.pid, 16);

  // PROPVARIANT (64 bit): the type, three reserved words, a 16-byte value
  AssertEquals('PROPVARIANT: size', 24, SizeOf(TPropVariant));
  CheckOffset('pwszVal', @PV, @PV.pwszVal, 8);
end;

{ The duration asked for after a device named the buffer size it wants: the
  exact value rounded to the nearest 100 ns unit. One unit more is, for a
  device that rounds a duration up to whole frames, one frame more than the
  size it named. }
procedure TTestNativeLayouts.TheAlignedDurationIsRoundedOnce;
begin
  // exact 101587.30
  AssertEquals('448 frames at 44.1 kHz', Int64(101587), AlignedBufferDuration(448, 44100));
  // exact 2503401.36
  AssertEquals('11040 frames at 44.1 kHz', Int64(2503401), AlignedBufferDuration(11040, 44100));
  // exact 106666.67
  AssertEquals('512 frames at 48 kHz', Int64(106667), AlignedBufferDuration(512, 48000));
  // exact 100000
  AssertEquals('480 frames at 48 kHz', Int64(100000), AlignedBufferDuration(480, 48000));
  AssertEquals('no rate', Int64(0), AlignedBufferDuration(480, 0));
end;

{ TTestDeviceNames }

procedure TTestDeviceNames.ListedNamesMatchTheNameLookup;
var
  List: TStringList;
  DefaultIdx, I, P: Integer;
  DevName, DevId: string;
begin
  List := TStringList.Create;
  try
    TAudioEngine.EnumerateDevices(List, DefaultIdx);
    if List.Count = 0 then
      Ignore('No active audio output device: nothing to compare');
    AssertTrue('The default is in the list (or none)',
      (DefaultIdx >= -1) and (DefaultIdx < List.Count));

    for I := 0 to List.Count - 1 do
    begin
      // 'Name|Id' (the id holds no '|')
      P := LastDelimiter('|', List[I]);
      AssertTrue('Name|Id: ' + List[I], P > 1);
      DevName := Copy(List[I], 1, P - 1);
      DevId   := Copy(List[I], P + 1, MaxInt);
      AssertTrue('A render endpoint id: ' + DevId, Pos('{0.0.0.', DevId) = 1);
      // A device without a name is listed as Id|Id; the lookup gives '' then
      if DevName <> DevId then
        AssertEquals('The name looked up by its id', DevName,
          string(TAudioEngine.GetDeviceFriendlyName(DevId)));
    end;

    AssertEquals('An unknown id has no name', '',
      string(TAudioEngine.GetDeviceFriendlyName('{0.0.0.00000000}.{00000000-0000-0000-0000-000000000000}')));
  finally
    List.Free;
  end;
end;

initialization
  RegisterTest(TTestPlayback);
  RegisterTest(TTestPlaybackEdges);
  RegisterTest(TTestDeviceName);
  RegisterTest(TTestPlaybackFlac);
  RegisterTest(TTestPlaybackDsd);
  RegisterTest(TTestValidBitsRounding);
  RegisterTest(TTestNativeLayouts);
  RegisterTest(TTestDeviceNames);

end.
