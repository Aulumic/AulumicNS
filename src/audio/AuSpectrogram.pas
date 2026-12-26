unit AuSpectrogram;

{$mode ObjFPC}{$H+}

{ ==============================================================================
  AulumicNS - AuSpectrogram
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The spectrogram of a whole track: how loud every frequency is at every
  moment. Nothing is stored: it is worked out when it is asked for and lives
  in memory.

  ReadSpectrogram fills a TSpectrogram from the file, through the file's own
  decoder (and the window of a cue track): SPECTROGRAM_N samples under a Hann
  window, one FFT, half a window further on the next one - over the whole
  track, so nothing in it is passed over. The powers of all windows whose
  middle lies in a column are averaged, and so are the channels. A short
  track takes smaller steps, so that every column has a window of its own.
  The result is SPECTROGRAM_COLS columns in time by SPECTROGRAM_ROWS rows in
  frequency (0 .. half the sample rate), each a byte: 0 is
  SPECTROGRAM_FLOOR_DB or less, 255 is a sine at full scale.

  Two channels go through one FFT, as its real and its imaginary part: at a
  frequency and its mirror the powers of the result add up to twice the sum of
  the powers of the two channels, which is all that is wanted here.

  The columns are filled from the first to the last; Filled says how many are
  ready, so a reader on another thread may draw what is there.

  Clipping is looked for in the samples themselves: SPECTROGRAM_CLIP_RUN or more
  equal samples in a row at full scale in one channel (a single one is a peak
  that just fits). A place is a hundredth of a second with such samples, in
  whichever channel; every column knows whether it holds one. A DSD file has no
  full scale of this kind and gets none.

  A DSD file is read as its bits: a filter of its own, flat up to half the
  rate that is shown, makes samples of 176.4 or 192 kHz from them (at every DSD
  rate) without folding the noise above into the picture. The windows are twice
  as long, and only their lower half is shown: up to 44.1 or 48 kHz, where the
  music is. Full scale is that of the bits, as in the converter to PCM.

  TSpectrogramThread does that on a thread that runs in the background mode
  of Windows (lowest processor, disk and memory priority), so playback is
  never kept waiting. RetireSpectrogram lets such a thread go without waiting
  for it.

  A file that is about to be replaced (a tag save) must not be held open:
  SpectrogramFileBusy, when set, is asked before a file is opened and again
  between blocks; a read that meets it ends with sgStopped.
  ============================================================================}

interface

uses
  Classes, SysUtils;

const
  SPECTROGRAM_N        = 2048;    // samples of one window
  SPECTROGRAM_ROWS     = SPECTROGRAM_N div 2;
  SPECTROGRAM_COLS     = 2048;
  SPECTROGRAM_FLOOR_DB = -120;
  SPECTROGRAM_CLIP_RUN = 3;
  SPECTROGRAM_MAX_CHANNELS = 32;  // more is a damaged header: no picture

type
  TSpectrogramState = (
    sgWorking,   // being read; the columns up to Filled are ready
    sgDone,      // every column is ready
    sgFailed,    // the file could not be read
    sgStopped);  // ended before the last column: asked to stop, or the file is wanted elsewhere

  TSpectrogramStopFunc = function: Boolean of object;
  TSpectrogramBusyFunc = function(const AFile: string): Boolean;

  { TSpectrogram }

  TSpectrogram = class
  private
    FFileName: string;
    FCols: Integer;
    FLevels: array of Byte;       // column after column, each from the lowest frequency up
    FClips: array of Integer;     // per column: the places in it where the sound clips
    FClipPlaces: Integer;
    FFilled: Integer;
    FState: TSpectrogramState;
    FKnown: Boolean;
    FRate, FBits, FChannels, FDsdRate, FKbps: Integer;
    FSeconds: Double;
  public
    constructor Create(const AFileName: string; ACols: Integer = SPECTROGRAM_COLS);
    // A made-up picture (screenshots, tests): what the file is, the columns
    // in order, then Finish
    procedure SetFormat(ARate, ABits, AChannels: Integer; ASeconds: Double;
      ADsdRate: Integer = 0; AKbps: Integer = 0);
    procedure PutColumn(ACol: Integer; const ALevels: array of Byte);
    // clipping in a column: APlaces more places of the track
    procedure PutClip(ACol, APlaces: Integer);
    procedure Finish;
    // does the sound clip in one of these columns?
    function ClipsIn(ACol1, ACol2: Integer): Boolean;
    { how many places }
    function PlacesIn(ACol1, ACol2: Integer): Integer;
    // 0 .. 255; 0 for a column that is not ready
    function Level(ACol, ARow: Integer): Byte;
    // the ROWS levels of a column that is ready (nil: it is not)
    function Column(ACol: Integer): PByte;
    property FileName: string read FFileName;   // as asked for (a cue track's path stays one)
    property Cols: Integer read FCols;
    property Filled: Integer read FFilled;
    property State: TSpectrogramState read FState;
    // What the file is, once it was opened (FormatKnown)
    property FormatKnown: Boolean read FKnown;
    property SampleRate: Integer read FRate;    // of a DSD file: twice what is shown
    property Bits: Integer read FBits;          // 0: a lossy file or DSD, which have none
    property DsdRate: Integer read FDsdRate;    // bits per second and channel (0: no DSD)
    property Kbps: Integer read FKbps;          // of a lossy file (0: not known)
    property Channels: Integer read FChannels;
    property Seconds: Double read FSeconds;
    property ClipPlaces: Integer read FClipPlaces;   // so far; of the whole track once State is sgDone
  end;

  { TSpectrogramThread }

  TSpectrogramThread = class(TThread)
  private
    FPicture: TSpectrogram;
    function Stopped: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const AFileName: string; ACols: Integer = SPECTROGRAM_COLS);
    // only once the thread has finished: the picture goes with it
    destructor Destroy; override;
    property Picture: TSpectrogram read FPicture;
  end;

var
  // Is AFile (a real file, never a cue track's path) wanted by something
  // that must replace it? nil: never
  SpectrogramFileBusy: TSpectrogramBusyFunc = nil;

// Fills P from its file. Never raises: a file that cannot be read gives
// sgFailed. AStop (may be nil) is asked between blocks.
procedure ReadSpectrogram(P: TSpectrogram; AStop: TSpectrogramStopFunc);
// The same, but an exception of the readers comes through (for tests that
// look for faults); the state is still set
procedure ReadSpectrogramRaising(P: TSpectrogram; AStop: TSpectrogramStopFunc);

// Main thread: the thread is told to stop and freed once it has ended (now,
// at the next call, or by WaitForSpectrograms); T is nil afterwards
procedure RetireSpectrogram(var T: TSpectrogramThread);
// Main thread, at exit: waits up to AMs for the threads that were let go. One
// that is still inside a read of a drive that does not answer is left behind
// (uAudioUtils.LeaveThreadBehind)
procedure WaitForSpectrograms(AMs: Integer);

// A level as dB relative to a sine at full scale, and back
function SpectrogramLevelDb(ALevel: Byte): Double;
function SpectrogramDbLevel(ADb: Double): Byte;

implementation

uses
  Windows, Math, ALReaders, ALReaderAAC, ALReaderDSF, ALMetadata, AuResample, AuAudioTypes, AuWaveform, uAudioUtils;

const
  CHUNK_FRAMES = 16384;
  { full scale is the highest value of 16 bit, also in a file with more bits
    that was made from one }
  CLIP_LEVEL = 32767 / 32768;
  CLIP_PLACES_PER_SECOND = 100;
  THREAD_MODE_BACKGROUND_BEGIN = $00010000;

var
  GRetired: TList = nil;      // threads that were let go and have not ended yet

function SpectrogramLevelDb(ALevel: Byte): Double;
begin
  Result := SPECTROGRAM_FLOOR_DB - SPECTROGRAM_FLOOR_DB * ALevel / 255;
end;

function SpectrogramDbLevel(ADb: Double): Byte;
begin
  if ADb <= SPECTROGRAM_FLOOR_DB then Result := 0
  else if ADb >= 0 then Result := 255
  else Result := Round((ADb - SPECTROGRAM_FLOOR_DB) * 255 / -SPECTROGRAM_FLOOR_DB);
end;

{ ---- the analysis ---- }

type
  TChannelSamples = array of Double;

  { TSpectrogramMaker: takes the samples of every channel in order and fills
    the columns }

  TSpectrogramMaker = class
  private
    FPic: TSpectrogram;
    FN: Integer;                         // samples of one window
    FPlan: TAuFftPlan;
    FWin, FRe, FIm: TChannelSamples;
    FAcc: array of Double;               // the powers of the column in work
    FAccN: Integer;                      // the windows in it
    FCol: Integer;
    FBuf: array of TChannelSamples;      // per channel: samples from FStart on
    FStart: Int64;                       // the place of FBuf[..][0] in the track
    FLen: Integer;
    FTotal, FHop, FNext: Int64;          // FNext: the middle of the next window
    FRunValue: TChannelSamples;          // per channel: the full-scale sample it is at, and how often in a row
    FRunLength: array of Integer;
    FPlaceLen: Integer;                  // frames of one place
    FLastPlace: Int64;                   // the last one counted
    FPlaces: array of Integer;           // those of the samples being added: the first sample that clips, + 1
    procedure FindClips(ACount: Integer);
    procedure CloseColumn(ANext: Integer);
    procedure AnalyseAt(AOffset: Integer);
    procedure AnalyseReady(AEnd: Int64);
  public
    // AOver: the samples come at that many times the rate that is shown
    constructor Create(APic: TSpectrogram; AChannels: Integer; ATotal: Int64; AOver: Integer = 1);
    destructor Destroy; override;
    // ACount frames of ABits (16 / 24 / 32, little-endian, signed)
    procedure Add(P: PByte; ACount, ABits: Integer);
    // where the next samples of a channel go (up to CHUNK_FRAMES), and that
    // ACount of every channel are there
    function Room(AChannel: Integer): PDouble;
    procedure Added(ACount: Integer);
    // the track is over after APos frames
    procedure Finish(APos: Int64);
  end;

constructor TSpectrogramMaker.Create(APic: TSpectrogram; AChannels: Integer; ATotal: Int64; AOver: Integer);
var
  I: Integer;
begin
  inherited Create;
  FPic := APic;
  FTotal := ATotal;
  FN := SPECTROGRAM_N * AOver;
  FHop := ATotal div APic.FCols;
  if FHop > FN div 2 then FHop := FN div 2;
  if FHop < 1 then FHop := 1;
  FPlan := TAuFftPlan.Create(FN);
  SetLength(FWin, FN);
  for I := 0 to FN - 1 do
    FWin[I] := 0.5 - 0.5 * Cos(2 * Pi * I / FN);
  SetLength(FRe, FN);
  SetLength(FIm, FN);
  SetLength(FAcc, SPECTROGRAM_ROWS);
  { the first window has its middle at the first sample: silence in front }
  SetLength(FBuf, AChannels);
  for I := 0 to AChannels - 1 do
    SetLength(FBuf[I], 2 * FN + CHUNK_FRAMES);
  FLen := FN div 2;
  FStart := -FLen;
  SetLength(FRunValue, AChannels);
  SetLength(FRunLength, AChannels);
  FPlaceLen := Math.Max(1, APic.SampleRate div CLIP_PLACES_PER_SECOND);
  FLastPlace := -1;
  SetLength(FPlaces, CHUNK_FRAMES div FPlaceLen + 2);
end;

destructor TSpectrogramMaker.Destroy;
begin
  FPlan.Free;
  inherited Destroy;
end;

{ the column in work is written, and ANext is the one in work; the columns
  in between (a track shorter than its columns) take the same levels }
procedure TSpectrogramMaker.CloseColumn(ANext: Integer);
var
  L: PByte;
  I, C: Integer;
  K, P: Double;
begin
  if (FCol < FPic.FCols) and (ANext > FCol) then
  begin
    L := @FPic.FLevels[PtrInt(FCol) * SPECTROGRAM_ROWS];
    if FAccN > 0 then
    begin
      { a sine at full scale under a Hann window: its bin holds (N / 4)
        squared. The accumulated powers are twice the sum of the channels'. }
      K := 1 / (2.0 * FAccN * Length(FBuf) * Sqr(FN / 4.0));
      for I := 0 to SPECTROGRAM_ROWS - 1 do
      begin
        P := FAcc[I] * K;
        if P > 1e-12 then L[I] := SpectrogramDbLevel(10 * Log10(P)) else L[I] := 0;
      end;
    end;
    for C := FCol + 1 to Math.Min(ANext, FPic.FCols) - 1 do
      Move(L^, FPic.FLevels[PtrInt(C) * SPECTROGRAM_ROWS], SPECTROGRAM_ROWS);
    { the levels first, the count after them: a reader on another thread
      never sees a column that is not written }
    InterlockedExchange(FPic.FFilled, Math.Min(ANext, FPic.FCols));
  end;
  FCol := ANext;
  FAccN := 0;
  for I := 0 to SPECTROGRAM_ROWS - 1 do FAcc[I] := 0;
end;

{ one window, from AOffset of the samples kept: its powers into the column }
procedure TSpectrogramMaker.AnalyseAt(AOffset: Integer);
var
  Ch, I: Integer;
  A, B, W, Re, Im: PDouble;
begin
  W := @FWin[0];
  Re := @FRe[0];
  Im := @FIm[0];
  Ch := 0;
  while Ch < Length(FBuf) do
  begin
    A := @FBuf[Ch][AOffset];
    for I := 0 to FN - 1 do Re[I] := A[I] * W[I];
    if Ch + 1 < Length(FBuf) then
    begin
      B := @FBuf[Ch + 1][AOffset];
      for I := 0 to FN - 1 do Im[I] := B[I] * W[I];
    end
    else
      for I := 0 to FN - 1 do Im[I] := 0;
    FPlan.Forward(Re, Im);
    { row I is the bin above it: the lowest one, bin 0, is the constant part }
    for I := 1 to SPECTROGRAM_ROWS do
      FAcc[I - 1] := FAcc[I - 1] + Re[I] * Re[I] + Im[I] * Im[I]
        + Re[FN - I] * Re[FN - I] + Im[FN - I] * Im[FN - I];
    Inc(Ch, 2);
  end;
  Inc(FAccN);
end;

{ every window with its middle in front of AEnd whose samples are all there }
procedure TSpectrogramMaker.AnalyseReady(AEnd: Int64);
var
  Col, Ch, Drop: Integer;
  Off: Int64;
begin
  while (FNext < AEnd) and (FNext + FN div 2 <= FStart + FLen) do
  begin
    { a file that runs longer than it said: the rest goes to the last column }
    Col := FPic.FCols - 1;
    if FNext < FTotal then Col := Integer(FNext * FPic.FCols div FTotal);
    if Col > FCol then CloseColumn(Col);
    AnalyseAt(Integer(FNext - FN div 2 - FStart));
    Inc(FNext, FHop);
  end;
  { what no window needs any more goes }
  Off := FNext - FN div 2 - FStart;
  if Off > FLen then Off := FLen;
  Drop := Integer(Off);
  if Drop > 0 then
  begin
    for Ch := 0 to High(FBuf) do
      if FLen > Drop then
        Move(FBuf[Ch][Drop], FBuf[Ch][0], (FLen - Drop) * SizeOf(Double));
    Dec(FLen, Drop);
    Inc(FStart, Drop);
  end;
end;

{ the ACount samples of every channel that were just put behind the ones kept:
  a run goes on from one block to the next, and a place that lies in two blocks
  counts once }
procedure TSpectrogramMaker.FindClips(ACount: Integer);
var
  Ch, I, N, Place: Integer;
  Pos, First, K: Int64;
  D: PDouble;
  V: Double;
begin
  if ACount <= 0 then Exit;
  Pos := FStart + FLen;
  First := Pos div FPlaceLen;
  for I := 0 to High(FPlaces) do FPlaces[I] := 0;
  for Ch := 0 to High(FBuf) do
  begin
    D := @FBuf[Ch][FLen];
    V := FRunValue[Ch];
    N := FRunLength[Ch];
    for I := 0 to ACount - 1 do
      if (D[I] < CLIP_LEVEL) and (D[I] > -CLIP_LEVEL) then N := 0
      else
      begin
        if (N > 0) and (D[I] = V) then
        begin
          if N < SPECTROGRAM_CLIP_RUN then Inc(N);
        end
        else
        begin
          N := 1;
          V := D[I];
        end;
        if N = SPECTROGRAM_CLIP_RUN then
        begin
          Place := Integer((Pos + I) div FPlaceLen - First);
          if (FPlaces[Place] = 0) or (FPlaces[Place] > I + 1) then FPlaces[Place] := I + 1;
        end;
      end;
    FRunValue[Ch] := V;
    FRunLength[Ch] := N;
  end;
  for I := 0 to High(FPlaces) do
    if (FPlaces[I] > 0) and (First + I > FLastPlace) then
    begin
      FLastPlace := First + I;
      K := Pos + FPlaces[I] - 1;
      if K < FTotal then K := K * FPic.FCols div FTotal else K := FPic.FCols - 1;
      FPic.PutClip(Integer(K), 1);
    end;
end;

procedure TSpectrogramMaker.Add(P: PByte; ACount, ABits: Integer);
var
  Ch, NCh, I, Step: Integer;
  S: PByte;
  D: PDouble;
begin
  NCh := Length(FBuf);
  Step := NCh * (ABits div 8);
  for Ch := 0 to NCh - 1 do
  begin
    S := P + Ch * (ABits div 8);
    D := @FBuf[Ch][FLen];
    case ABits of
      16:
        for I := 0 to ACount - 1 do
        begin
          D[I] := PSmallInt(S)^ * (1.0 / 32768.0);
          Inc(S, Step);
        end;
      24:
        for I := 0 to ACount - 1 do
        begin
          D[I] := (Integer(S[0]) + Integer(S[1]) * 256 + Integer(ShortInt(S[2])) * 65536) * (1.0 / 8388608.0);
          Inc(S, Step);
        end;
    else
      for I := 0 to ACount - 1 do
      begin
        D[I] := PLongInt(S)^ * (1.0 / 2147483648.0);
        Inc(S, Step);
      end;
    end;
  end;
  { before the columns: one that is ready has its clipping }
  FindClips(ACount);
  Added(ACount);
end;

function TSpectrogramMaker.Room(AChannel: Integer): PDouble;
begin
  Result := @FBuf[AChannel][FLen];
end;

procedure TSpectrogramMaker.Added(ACount: Integer);
begin
  Inc(FLen, ACount);
  AnalyseReady(High(Int64));
end;

procedure TSpectrogramMaker.Finish(APos: Int64);
var
  Ch, I: Integer;
begin
  { silence behind the last sample, for the windows that reach over it }
  for Ch := 0 to High(FBuf) do
    for I := FLen to FLen + FN div 2 - 1 do FBuf[Ch][I] := 0;
  Inc(FLen, FN div 2);
  AnalyseReady(APos);
  { read to its end, the column in work reaches to the last one (a track
    shorter than its columns); a file that ends before it said leaves the
    columns behind it empty }
  if APos >= FTotal then CloseColumn(FPic.FCols)
  else
  begin
    CloseColumn(FCol + 1);
    InterlockedExchange(FPic.FFilled, FPic.FCols);
  end;
end;

{ ---- the bits of a DSD file as samples ---- }

const
  { at DSD64, and as many times more at the higher rates: the bytes from one
    sample to the next, and those under the filter }
  DSD_STEP_BYTES = 2;
  DSD_FILTER_BYTES = 24;       // (a multiple of 4)
  DSD_FILTER_BETA = 9.4;       // Kaiser: what would fold in is 94 dB down
  DSD_OVER = 2;                // the samples come at twice the rate that is shown
  DSD_MAX_MULT = 16;           // DSD1024; more is a damaged header
  DSD_SILENCE = $69;           // a byte with as many ones as zeros
  DSD_CHUNK_SAMPLES = 8192;    // in one read of the file

type
  { TDsdSamples: takes the bits of every channel in order and hands the
    samples to the maker. A sample is the sum of the filter over the bits, one
    look into a table for each byte }

  TDsdSamples = class
  private
    FStep, FBytes: Integer;
    FTable: array of Single;             // for every byte under the filter: the sum of each of its 256 values
    FBits: array of TBytes;              // per channel: the bytes not used up
    FHave: Integer;
  public
    constructor Create(AChannels, AMult: Integer);
    // ACount bytes of every channel, side by side, the first bit the highest
    procedure Put(P: PByte; ACount: Integer);
    // silence behind the last bit, for the samples that reach over it
    procedure PutEnd;
    // the samples that are ready, to M; how many. Four sums run side by
    // side: one alone would wait for every addition
    function Take(M: TSpectrogramMaker): Integer;
    property Step: Integer read FStep;   // bytes per sample
  end;

function BesselI0(X: Double): Double;
var
  T: Double;
  K: Integer;
begin
  Result := 1;
  T := 1;
  K := 1;
  repeat
    T := T * Sqr(X / (2 * K));
    Result := Result + T;
    Inc(K);
  until T < Result * 1e-16;
end;

constructor TDsdSamples.Create(AChannels, AMult: Integer);
var
  H: array of Double = nil;
  I, B, V, N: Integer;
  X, Sum, S: Double;
begin
  inherited Create;
  FStep := DSD_STEP_BYTES * AMult;
  FBytes := DSD_FILTER_BYTES * AMult;
  { a low-pass at half the rate of the samples: flat up to the highest
    frequency shown, shut from where it would fold back onto it }
  N := FBytes * 8;
  SetLength(H, N);
  Sum := 0;
  for I := 0 to N - 1 do
  begin
    X := I - (N - 1) * 0.5;
    H[I] := Sin(Pi * X / (FStep * 8)) / (Pi * X) * BesselI0(DSD_FILTER_BETA * Sqrt(1 - Sqr(2 * X / N)));
    Sum := Sum + H[I];
  end;
  SetLength(FTable, FBytes * 256);
  for I := 0 to FBytes - 1 do
    for V := 0 to 255 do
    begin
      S := 0;
      for B := 0 to 7 do
        if (V shr (7 - B)) and 1 = 1 then S := S + H[I * 8 + B] else S := S - H[I * 8 + B];
      FTable[I * 256 + V] := S / Sum;
    end;
  { the first sample has its middle at the first bit: silence in front }
  SetLength(FBits, AChannels);
  FHave := FBytes div 2;
  for I := 0 to AChannels - 1 do
  begin
    SetLength(FBits[I], 2 * FBytes + DSD_CHUNK_SAMPLES * FStep);
    FillChar(FBits[I][0], FHave, DSD_SILENCE);
  end;
end;

procedure TDsdSamples.Put(P: PByte; ACount: Integer);
var
  Ch, I: Integer;
  S, D: PByte;
begin
  for Ch := 0 to High(FBits) do
  begin
    S := P + Ch;
    D := @FBits[Ch][FHave];
    for I := 0 to ACount - 1 do
    begin
      D[I] := S^;
      Inc(S, Length(FBits));
    end;
  end;
  Inc(FHave, ACount);
end;

procedure TDsdSamples.PutEnd;
var
  Ch, N: Integer;
begin
  { as many as give one sample for every step of the file }
  N := FBytes div 2 - FStep;
  for Ch := 0 to High(FBits) do FillChar(FBits[Ch][FHave], N, DSD_SILENCE);
  Inc(FHave, N);
end;

function TDsdSamples.Take(M: TSpectrogramMaker): Integer;
var
  Ch, K, I, Used: Integer;
  S: PByte;
  D: PDouble;
  T: PSingle;
  V, V1, V2, V3: Double;
begin
  if FHave < FBytes then Exit(0);
  Result := (FHave - FBytes) div FStep + 1;
  Used := Result * FStep;
  for Ch := 0 to High(FBits) do
  begin
    S := @FBits[Ch][0];
    D := M.Room(Ch);
    for K := 0 to Result - 1 do
    begin
      T := @FTable[0];
      V := 0;
      V1 := 0;
      V2 := 0;
      V3 := 0;
      for I := 0 to FBytes div 4 - 1 do
      begin
        V := V + T[S[I * 4]];
        V1 := V1 + T[256 + S[I * 4 + 1]];
        V2 := V2 + T[512 + S[I * 4 + 2]];
        V3 := V3 + T[768 + S[I * 4 + 3]];
        Inc(T, 1024);
      end;
      D[K] := V + V1 + V2 + V3;
      Inc(S, FStep);
    end;
    Move(FBits[Ch][Used], FBits[Ch][0], FHave - Used);
  end;
  Dec(FHave, Used);
  M.Added(Result);
end;

function Busy(const ARealFile: string): Boolean;
var
  F: TSpectrogramBusyFunc;
begin
  // read once: the main thread may take the function away in between
  F := SpectrogramFileBusy;
  Result := Assigned(F) and F(ARealFile);
end;

function StopAsked(AStop: TSpectrogramStopFunc): Boolean;
begin
  Result := Assigned(AStop) and AStop();
end;

{ a lossy file has no bit depth; an .m4a file is asked which kind it holds }
function BitsOf(const ARealFile: string; ABits: Integer): Integer;
begin
  Result := ABits;
  if IsLossyFile(ARealFile) then Result := 0
  else if SameText(ExtractFileExt(ARealFile), '.m4a') and M4aHoldsAac(ARealFile) then Result := 0;
end;

{ the bit rate of a lossy file, as the banner shows it }
function KbpsOf(const ARealFile: string; ABits: Integer): Integer;
begin
  if ABits > 0 then Exit(0);
  Result := ReadTrackTextTags(ARealFile).BitrateKbps;
end;

function ReadPcm(P: TSpectrogram; AStop: TSpectrogramStopFunc; const AReal: string): TSpectrogramState;
var
  Src: TAudioSource;
  M: TSpectrogramMaker;
  Buf: TBytes = nil;
  Total, Pos: Int64;
  Ch, Bits, Shown, FrameBytes, N: Integer;
begin
  Src := OpenTrackPcm(P.FFileName);
  if Src = nil then Exit(sgFailed);
  M := nil;
  try
    Ch := Src.GetChannels;
    Bits := Src.GetBitsPerSample;
    FrameBytes := Ch * (Bits div 8);
    Total := Round(Src.GetDuration * Src.GetSampleRate);
    if (Total <= 0) or (Ch > SPECTROGRAM_MAX_CHANNELS) then Exit(sgFailed);
    Shown := BitsOf(AReal, Bits);
    P.SetFormat(Src.GetSampleRate, Shown, Ch, Total / Src.GetSampleRate, 0, KbpsOf(AReal, Shown));
    M := TSpectrogramMaker.Create(P, Ch, Total);
    SetLength(Buf, CHUNK_FRAMES * FrameBytes);
    Pos := 0;
    repeat
      if StopAsked(AStop) or Busy(AReal) then Exit(sgStopped);
      N := Src.ReadData(@Buf[0], Length(Buf));
      if N <= 0 then Break;
      N := N div FrameBytes;
      M.Add(@Buf[0], N, Bits);
      Inc(Pos, N);
    until False;
    // a file that opened but gives no sample is no picture
    if Pos = 0 then Exit(sgFailed);
    M.Finish(Pos);
    Result := sgDone;
  finally
    M.Free;
    Src.Free;
  end;
end;

function ReadDsd(P: TSpectrogram; AStop: TSpectrogramStopFunc; const AReal: string): TSpectrogramState;
var
  R: TDsfReader;
  D: TDsdSamples;
  M: TSpectrogramMaker;
  Buf: TBytes = nil;
  Rate, Total, Pos: Int64;
  Ch, Mult, N: Integer;
begin
  D := nil;
  M := nil;
  R := TDsfReader.Create(AReal);
  try
    Ch := R.FileChannels;
    // the reader's rate is that of its DoP frames: a sixteenth of the DSD rate
    Rate := Int64(R.GetSampleRate) * 16;
    Mult := Integer(Rate div 2822400);
    if (Mult < 1) or (Mult > DSD_MAX_MULT) or (Ch < 1) or (Ch > SPECTROGRAM_MAX_CHANNELS) then Exit(sgFailed);
    D := TDsdSamples.Create(Ch, Mult);
    Total := R.DataSize div 2;        // bytes of one channel
    if Total < D.Step then Exit(sgFailed);
    P.SetFormat(Integer(Rate div (D.Step * 8 * DSD_OVER)), 0, Ch, Total * 8 / Rate, Integer(Rate));
    M := TSpectrogramMaker.Create(P, Ch, Total div D.Step, DSD_OVER);
    SetLength(Buf, DSD_CHUNK_SAMPLES * D.Step * Ch);
    Pos := 0;
    repeat
      if StopAsked(AStop) or Busy(AReal) then Exit(sgStopped);
      N := R.ReadRaw(@Buf[0], DSD_CHUNK_SAMPLES * D.Step);
      if N <= 0 then Break;
      D.Put(@Buf[0], N);
      Inc(Pos, D.Take(M));
    until False;      // a short read is not the end: only a read of nothing is
    D.PutEnd;
    Inc(Pos, D.Take(M));
    if Pos = 0 then Exit(sgFailed);
    M.Finish(Pos);
    Result := sgDone;
  finally
    M.Free;
    D.Free;
    R.Free;
  end;
end;

procedure ReadSpectrogramRaising(P: TSpectrogram; AStop: TSpectrogramStopFunc);
var
  Real: string;
  St: TSpectrogramState;
begin
  P.FState := sgWorking;
  St := sgFailed;
  try
    Real := CueRealFile(P.FFileName);
    if StopAsked(AStop) or Busy(Real) then
      St := sgStopped
    else if IsDSDFile(Real) then
      St := ReadDsd(P, AStop, Real)
    else
      St := ReadPcm(P, AStop, Real);
  finally
    P.FState := St;
  end;
end;

procedure ReadSpectrogram(P: TSpectrogram; AStop: TSpectrogramStopFunc);
begin
  try
    ReadSpectrogramRaising(P, AStop);
  except
    // the state says it: sgFailed
  end;
end;

{ TSpectrogram }

constructor TSpectrogram.Create(const AFileName: string; ACols: Integer);
begin
  inherited Create;
  if ACols < 1 then ACols := 1;
  FFileName := AFileName;
  FCols := ACols;
  SetLength(FLevels, PtrInt(ACols) * SPECTROGRAM_ROWS);
  SetLength(FClips, ACols);
  FState := sgWorking;
end;

procedure TSpectrogram.SetFormat(ARate, ABits, AChannels: Integer; ASeconds: Double; ADsdRate, AKbps: Integer);
begin
  FRate := ARate;
  FBits := ABits;
  FChannels := AChannels;
  FDsdRate := ADsdRate;
  FKbps := AKbps;
  FSeconds := ASeconds;
  WriteBarrier;
  FKnown := True;
end;

procedure TSpectrogram.PutColumn(ACol: Integer; const ALevels: array of Byte);
var
  I: Integer;
begin
  if (ACol < 0) or (ACol >= FCols) then Exit;
  for I := 0 to Math.Min(High(ALevels), SPECTROGRAM_ROWS - 1) do
    FLevels[PtrInt(ACol) * SPECTROGRAM_ROWS + I] := ALevels[I];
  if ACol >= FFilled then InterlockedExchange(FFilled, ACol + 1);
end;

procedure TSpectrogram.PutClip(ACol, APlaces: Integer);
begin
  if (ACol < 0) or (ACol >= FCols) then Exit;
  Inc(FClips[ACol], APlaces);
  InterlockedExchangeAdd(FClipPlaces, APlaces);
end;

function TSpectrogram.ClipsIn(ACol1, ACol2: Integer): Boolean;
begin
  Result := PlacesIn(ACol1, ACol2) > 0;
end;

function TSpectrogram.PlacesIn(ACol1, ACol2: Integer): Integer;
var
  C: Integer;
begin
  Result := 0;
  for C := Math.Max(0, ACol1) to Math.Min(FCols - 1, ACol2) do Inc(Result, FClips[C]);
end;

procedure TSpectrogram.Finish;
begin
  FState := sgDone;
end;

function TSpectrogram.Column(ACol: Integer): PByte;
begin
  if (ACol >= 0) and (ACol < FFilled) then Result := @FLevels[PtrInt(ACol) * SPECTROGRAM_ROWS]
  else Result := nil;
end;

function TSpectrogram.Level(ACol, ARow: Integer): Byte;
begin
  if (ACol >= 0) and (ACol < FFilled) and (ARow >= 0) and (ARow < SPECTROGRAM_ROWS) then
    Result := FLevels[PtrInt(ACol) * SPECTROGRAM_ROWS + ARow]
  else
    Result := 0;
end;

{ TSpectrogramThread }

constructor TSpectrogramThread.Create(const AFileName: string; ACols: Integer);
begin
  FPicture := TSpectrogram.Create(AFileName, ACols);
  FreeOnTerminate := False;
  inherited Create(False);
end;

destructor TSpectrogramThread.Destroy;
begin
  inherited Destroy;
  FPicture.Free;
end;

function TSpectrogramThread.Stopped: Boolean;
begin
  Result := Terminated;
end;

procedure TSpectrogramThread.Execute;
begin
  NameThisThread('Spectrogram');
  // processor, disk and memory at their lowest: playback goes first
  if not SetThreadPriority(GetCurrentThread, THREAD_MODE_BACKGROUND_BEGIN) then
    SetThreadPriority(GetCurrentThread, THREAD_PRIORITY_IDLE);
  ReadSpectrogram(FPicture, @Stopped);
end;

{ ---- threads that were let go ---- }

procedure Reap;
var
  I: Integer;
  T: TSpectrogramThread;
begin
  if GRetired = nil then Exit;
  for I := GRetired.Count - 1 downto 0 do
  begin
    T := TSpectrogramThread(GRetired[I]);
    if T.Finished then
    begin
      GRetired.Delete(I);
      T.Free;
    end;
  end;
  if GRetired.Count = 0 then FreeAndNil(GRetired);
end;

procedure RetireSpectrogram(var T: TSpectrogramThread);
begin
  if T <> nil then
  begin
    T.Terminate;
    if GRetired = nil then GRetired := TList.Create;
    GRetired.Add(T);
    T := nil;
  end;
  Reap;
end;

procedure WaitForSpectrograms(AMs: Integer);
var
  Until_: QWord;
  I: Integer;
begin
  Until_ := GetTickCount64 + QWord(Math.Max(0, AMs));
  Reap;
  while (GRetired <> nil) and (GetTickCount64 < Until_) do
  begin
    Sleep(5);
    Reap;
  end;
  if GRetired = nil then Exit;
  for I := 0 to GRetired.Count - 1 do LeaveThreadBehind(TThread(GRetired[I]));
  FreeAndNil(GRetired);
end;

finalization
  Reap;

end.
