unit AuFileCheck;

{ ==============================================================================
  AulumicNS - AuFileCheck
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Checks music files for damage, without changing them: a file is opened as
  the player opens it and decoded to its end.

  What is found:
    - frames or packets the decoder had to give as silence (their checksums
      in FLAC, Monkey's Audio, Ogg Vorbis and Opus; content that does not
      decode in the others), with the place of the first one;
    - a file that ends before the length its header names (the readers note
      what a header promised beyond the end of the file in AuCutShortBytes;
      a lossless file that decodes to fewer samples than it names);
    - FLAC: the MD5 of the whole sound, which the file carries, against the
      samples decoded;
    - a file that cannot be opened or read.

  TFileCheckJob runs a list of files on worker threads that keep out of the
  way of everything else: each runs in the background mode of Windows (the
  lowest processor priority and low priority for its disk reads, so playback,
  a scan and the tag writer go first), holds no lock while it reads, and
  never waits for the main thread. A file that is about to be replaced (a
  tag save) must not be held open: FileCheckBusy, when set, is asked before
  a file is opened and again between blocks; a check that meets it lets the
  file go and is done again at the end of the list.
  ============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs;

type
  TFileCheckKind = (
    fcFine,
    fcDamaged,        // frames given as silence, or content that stopped the decoder
    fcCutShort,       // ends before the length it names
    fcMd5Differs,     // FLAC: every frame is right, the sound as a whole is not what was stored
    fcCannotOpen,     // not a file the player can open
    fcCannotRead,     // the drive gave an error
    fcNotChecked);    // stopped, or in use until the end

  TFileCheckResult = record
    Kind: TFileCheckKind;
    DamagedFrames: Integer;
    DamageAt: Double;         // seconds into the file of the first damage; < 0: not known
    EndsAt, Length: Double;   // fcCutShort: where the sound ends and how long the file says it is, seconds
    Detail: string;           // the reader's own words (cannot open / read)
  end;

  TFileCheckFinding = record
    Path: string;
    Res: TFileCheckResult;
  end;

  // True: stop now
  TFileCheckStop = function: Boolean of object;
  // Is AFile wanted by something that must replace it?
  TFileCheckBusy = function(const AFile: string): Boolean;

var
  // nil: never busy
  FileCheckBusy: TFileCheckBusy = nil;
  // False: the workers only take the lowest processor priority and read the
  // disk at the usual priority (to measure what the background mode costs)
  FileCheckBackgroundMode: Boolean = True;

const
  // how long a file that is in use is waited for at the end of the list
  FILE_CHECK_BUSY_WAIT_MS = 30000;
  FILE_CHECK_MAX_THREADS = 8;

{ Checks one file (a real file, not a cue track's path). False: not checked
  to its end - stopped, or the file was wanted by something else (R.Kind is
  fcNotChecked). AProgress, when given, is set to 0 .. 1 as the file is read. }
function CheckMusicFile(const AFile: string; AStop: TFileCheckStop; out R: TFileCheckResult;
  AProgress: PSingle = nil): Boolean;
{ what was found, as a list shows it: "Damaged: 2 frames at 12:41" }
function FileCheckText(const R: TFileCheckResult): string;
{ m:ss or h:mm:ss }
function FileCheckTime(ASeconds: Double): string;

type
  TFileCheckJob = class;

  TFileCheckWorker = class(TThread)
  private
    FJob: TFileCheckJob;
    FSlot: Integer;
    function StopAsked: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(AJob: TFileCheckJob; ASlot: Integer);
  end;

  { A list of files checked on worker threads. Made, started, asked and freed
    by one thread (the main thread); the numbers and findings may be asked at
    any time. Freeing it stops the check and waits for the workers, which let
    go within one block of a file. }
  TFileCheckJob = class
  private
    FLock: TCriticalSection;
    FPaths: TStringList;            // each real file once
    FLater: TStringList;            // in use when their turn came
    FNext: Integer;
    FDone, FFine: Integer;
    FFindings: array of TFileCheckFinding;
    FFindingCount: Integer;
    FWorkers: array of TFileCheckWorker;
    FCurrent: array of string;      // the file each worker is on
    FProgress: array of Single;
    FStop: Boolean;
    FRunning: Integer;
    FThreads: Integer;
    FStarted: Boolean;
    function TakeNext(ASlot: Integer; out APath: string): Boolean;
    function TakeLater(out APath: string): Boolean;
    procedure PutLater(const APath: string);
    procedure Report(ASlot: Integer; const APath: string; const R: TFileCheckResult);
    procedure WorkerEnded;
  public
    { APaths: files and cue track paths; a file named more than once (the
      tracks of one cue sheet) is checked once }
    constructor Create(APaths: TStrings; AThreads: Integer);
    destructor Destroy; override;
    procedure Start;
    { asks the workers to end; what was found stays }
    procedure Stop;
    function Finished: Boolean;
    function Stopped: Boolean;
    function Total: Integer;
    function Done: Integer;
    function Fine: Integer;
    function FindingCount: Integer;
    function Finding(AIndex: Integer): TFileCheckFinding;
    { the file the first busy worker is on ('' = none) and how far it is, 0 .. 1 }
    function CurrentFile(out AProgress: Single): string;
  end;

implementation

uses
  Windows, Math, md5, AuAudioTypes, uAudioUtils, ALReaders, ALSourceFactory;

const
  BLOCK_FRAMES = 16384;
  // a lossless file may end this much before the length it names (seconds)
  SHORT_TOLERANCE_S = 0.05;
  BUSY_POLL_MS = 250;
  THREAD_MODE_BACKGROUND_BEGIN = $00010000;

  DETAIL_STOPPED = 'Stopped';
  DETAIL_IN_USE = 'In use';
  DETAIL_NO_READER = 'Not a kind of file that is played';

function Busy(const AFile: string): Boolean;
var
  F: TFileCheckBusy;
begin
  // read once: the main thread may take the function away in between
  F := FileCheckBusy;
  Result := Assigned(F) and F(AFile);
end;

function FileCheckTime(ASeconds: Double): string;
var
  S: Int64;
begin
  if IsNan(ASeconds) or (ASeconds < 0) then ASeconds := 0;
  S := Trunc(ASeconds);
  if S >= 3600 then Result := Format('%d:%.2d:%.2d', [S div 3600, (S div 60) mod 60, S mod 60])
  else Result := Format('%d:%.2d', [S div 60, S mod 60]);
end;

function FileCheckText(const R: TFileCheckResult): string;
begin
  case R.Kind of
    fcFine: Result := 'Fine';
    fcDamaged:
      begin
        if R.DamagedFrames = 1 then Result := 'Damaged: 1 frame'
        else if R.DamagedFrames > 1 then Result := Format('Damaged: %d frames', [R.DamagedFrames])
        else Result := 'Damaged';
        if R.DamageAt >= 0 then Result := Result + ' at ' + FileCheckTime(R.DamageAt);
      end;
    fcCutShort:
      Result := Format('Shorter than it says: ends at %s of %s', [FileCheckTime(R.EndsAt), FileCheckTime(R.Length)]);
    fcMd5Differs: Result := 'The sound differs from what was stored (MD5)';
    fcCannotOpen:
      if R.Detail <> '' then Result := 'Cannot be played: ' + R.Detail else Result := 'Cannot be played';
    fcCannotRead:
      begin
        Result := 'Cannot be read';
        if R.DamageAt >= 0 then Result := Result + ' at ' + FileCheckTime(R.DamageAt);
      end;
  else
    if R.Detail <> '' then Result := 'Not checked: ' + R.Detail else Result := 'Not checked';
  end;
end;

{ Adds ACount bytes of samples as the source hands them out (ABytes bytes a
  sample, little-endian, each shifted up by AShift bits) to the MD5 the way
  FLAC counts it: the sample as stored, in AFileBytes bytes. }
procedure AddToMd5(var ACtx: TMD5Context; ABuf: PByte; ACount, ABytes, AFileBytes, AShift: Integer;
  var ATemp: TBytes);
var
  I, N, K: Integer;
  V: Int32;
  D: PByte;
begin
  if (AShift = 0) and (ABytes = AFileBytes) then
  begin
    MD5Update(ACtx, ABuf^, ACount);
    Exit;
  end;
  N := ACount div ABytes;
  if Length(ATemp) < N * AFileBytes then SetLength(ATemp, N * AFileBytes);
  D := @ATemp[0];
  for I := 0 to N - 1 do
  begin
    case ABytes of
      2: V := PSmallInt(ABuf)^;
      3: begin
           V := ABuf[0] or (ABuf[1] shl 8) or (ABuf[2] shl 16);
           if (V and $800000) <> 0 then V := V or Int32($FF000000);
         end;
    else
      V := PInt32(ABuf)^;
    end;
    V := SarLongint(V, AShift);
    for K := 0 to AFileBytes - 1 do
    begin
      D^ := Byte(V and $FF);
      V := SarLongint(V, 8);
      Inc(D);
    end;
    Inc(ABuf, ABytes);
  end;
  MD5Update(ACtx, ATemp[0], N * AFileBytes);
end;

function CheckMusicFile(const AFile: string; AStop: TFileCheckStop; out R: TFileCheckResult;
  AProgress: PSingle): Boolean;
var
  Src: TAudioSource;
  Buf, Temp: TBytes;
  Rate, Ch, Bits, FrameBytes, N, D, FileBits, Shift: Integer;
  Frames, Expected, Missing: Int64;
  ByteRate: Double;
  Flac: TFlacSource;
  WithMd5, Ended: Boolean;
  Ctx: TMD5Context;
  Want: TFlacMd5;
  Got: TMD5Digest;

  procedure NotChecked(const AWhy: string);
  begin
    R.Kind := fcNotChecked;
    R.Detail := AWhy;
  end;

begin
  Result := False;
  R := Default(TFileCheckResult);
  R.DamageAt := -1;
  if AProgress <> nil then AProgress^ := 0;
  if Busy(AFile) then
  begin
    NotChecked(DETAIL_IN_USE);
    Exit;
  end;
  AuCutShortBytes := 0;
  Src := nil;
  Temp := nil;
  try
    try
      if IsDSDFile(AFile) then Src := TDsfSource.Create(AFile)
      else Src := CreatePcmFileSource(AFile);
    except
      on E: EFOpenError do
      begin
        R.Kind := fcCannotRead;
        R.Detail := E.Message;
        Exit(True);
      end;
      on E: Exception do
      begin
        R.Kind := fcCannotOpen;
        R.Detail := E.Message;
        Exit(True);
      end;
    end;
    if Src = nil then
    begin
      R.Kind := fcCannotOpen;
      R.Detail := DETAIL_NO_READER;
      Exit(True);
    end;
    Rate := Src.GetSampleRate;
    Ch := Src.GetChannels;
    Bits := Src.GetBitsPerSample;
    FrameBytes := Ch * (Bits div 8);
    if (Rate <= 0) or (FrameBytes <= 0) then
    begin
      R.Kind := fcCannotOpen;
      Exit(True);
    end;
    Expected := Round(Src.GetDuration * Rate);

    WithMd5 := False;
    FileBits := Bits;
    Shift := 0;
    Flac := nil;
    if Src is TFlacSource then
    begin
      Flac := TFlacSource(Src);
      WithMd5 := Flac.StreamMd5(Want, FileBits, Shift);
      if WithMd5 then MD5Init(Ctx);
    end;

    Buf := nil;
    SetLength(Buf, BLOCK_FRAMES * FrameBytes);
    Frames := 0;
    Ended := False;
    while not Ended do
    begin
      if Assigned(AStop) and AStop() then
      begin
        NotChecked(DETAIL_STOPPED);
        Exit;
      end;
      if Busy(AFile) then
      begin
        NotChecked(DETAIL_IN_USE);
        Exit;
      end;
      try
        N := Src.ReadData(@Buf[0], Length(Buf));
      except
        on E: EStreamError do
        begin
          R.Kind := fcCannotRead;
          R.DamageAt := Frames / Rate;
          R.Detail := E.Message;
          Exit(True);
        end;
        on E: Exception do
        begin
          { content the decoder gave up on }
          R.Kind := fcDamaged;
          R.DamagedFrames := DamagedFramesOf(Src);
          if R.DamageAt < 0 then R.DamageAt := Frames / Rate;
          R.Detail := E.Message;
          Exit(True);
        end;
      end;
      if N <= 0 then Ended := True
      else
      begin
        if WithMd5 then AddToMd5(Ctx, @Buf[0], N, Bits div 8, (FileBits + 7) div 8, Shift, Temp);
        if (R.DamageAt < 0) and (DamagedFramesOf(Src) > 0) then R.DamageAt := Frames / Rate;
        Inc(Frames, N div FrameBytes);
        if AProgress <> nil then AProgress^ := EnsureRange(Src.GetProgress, 0, 1);
      end;
    end;

    D := DamagedFramesOf(Src);
    Missing := AuCutShortBytes;
    if D > 0 then
    begin
      R.Kind := fcDamaged;
      R.DamagedFrames := D;
    end
    else if Missing > 0 then
    begin
      { a header that names more sound than the file holds }
      if IsDSDFile(AFile) then ByteRate := Rate * 2.0 * Math.Max(1, DsdFileChannels(AFile))   // DoP rate x 16 / 8 a channel
      else ByteRate := Rate * FrameBytes;
      R.Kind := fcCutShort;
      R.EndsAt := Frames / Rate;
      R.Length := R.EndsAt + Missing / ByteRate;
    end
    else if (not IsLossyFile(AFile)) and (not IsDSDFile(AFile)) and (Expected > 0) and
      (Expected - Frames > SHORT_TOLERANCE_S * Rate) then
    begin
      R.Kind := fcCutShort;
      R.EndsAt := Frames / Rate;
      R.Length := Expected / Rate;
    end
    else if WithMd5 then
    begin
      MD5Final(Ctx, Got);
      if CompareMem(@Got[0], @Want[0], 16) then R.Kind := fcFine else R.Kind := fcMd5Differs;
    end
    else
      R.Kind := fcFine;
    if AProgress <> nil then AProgress^ := 1;
    Result := True;
  finally
    Src.Free;
  end;
end;

{ ---- TFileCheckWorker ---- }

constructor TFileCheckWorker.Create(AJob: TFileCheckJob; ASlot: Integer);
begin
  FJob := AJob;
  FSlot := ASlot;
  FreeOnTerminate := False;
  inherited Create(False);
end;

function TFileCheckWorker.StopAsked: Boolean;
begin
  Result := Terminated or FJob.FStop;
end;

procedure TFileCheckWorker.Execute;
var
  Path: string;
  R: TFileCheckResult;
  Waited: Integer;
begin
  NameThisThread('File check');
  { out of the way of everything else: the lowest processor priority and
    low priority for the disk reads }
  if (not FileCheckBackgroundMode) or
     (not SetThreadPriority(GetCurrentThread, THREAD_MODE_BACKGROUND_BEGIN)) then
    SetThreadPriority(GetCurrentThread, THREAD_PRIORITY_IDLE);
  try
    while (not StopAsked) and FJob.TakeNext(FSlot, Path) do
    begin
      try
        if CheckMusicFile(Path, @StopAsked, R, @FJob.FProgress[FSlot]) then FJob.Report(FSlot, Path, R)
        else if not StopAsked then FJob.PutLater(Path);
      except
        on E: Exception do
        begin
          R := Default(TFileCheckResult);
          R.Kind := fcCannotOpen;
          R.DamageAt := -1;
          R.Detail := E.Message;
          FJob.Report(FSlot, Path, R);
        end;
      end;
    end;
    { the files that were in use when their turn came }
    while (not StopAsked) and FJob.TakeLater(Path) do
    begin
      Waited := 0;
      while (not StopAsked) and Busy(Path) and (Waited < FILE_CHECK_BUSY_WAIT_MS) do
      begin
        Sleep(BUSY_POLL_MS);
        Inc(Waited, BUSY_POLL_MS);
      end;
      if StopAsked then Break;
      try
        if not CheckMusicFile(Path, @StopAsked, R, @FJob.FProgress[FSlot]) then
        begin
          if StopAsked then Break;
          R := Default(TFileCheckResult);
          R.Kind := fcNotChecked;
          R.DamageAt := -1;
          R.Detail := DETAIL_IN_USE;
        end;
      except
        on E: Exception do
        begin
          R := Default(TFileCheckResult);
          R.Kind := fcCannotOpen;
          R.DamageAt := -1;
          R.Detail := E.Message;
        end;
      end;
      FJob.Report(FSlot, Path, R);
    end;
  finally
    FJob.WorkerEnded;
  end;
end;

{ ---- TFileCheckJob ---- }

constructor TFileCheckJob.Create(APaths: TStrings; AThreads: Integer);
var
  I: Integer;
  Seen: TStringList;
  P: string;
begin
  inherited Create;
  FLock := SyncObjs.TCriticalSection.Create;
  FPaths := TStringList.Create;
  FLater := TStringList.Create;
  FThreads := EnsureRange(AThreads, 1, FILE_CHECK_MAX_THREADS);
  Seen := TStringList.Create;
  try
    Seen.Sorted := True;
    Seen.Duplicates := dupIgnore;
    Seen.CaseSensitive := False;
    if APaths <> nil then
      for I := 0 to APaths.Count - 1 do
      begin
        P := CueRealFile(APaths[I]);
        if (P <> '') and (Seen.IndexOf(P) < 0) then
        begin
          Seen.Add(P);
          FPaths.Add(P);
        end;
      end;
  finally
    Seen.Free;
  end;
  SetLength(FCurrent, FThreads);
  SetLength(FProgress, FThreads);
end;

destructor TFileCheckJob.Destroy;
var
  I: Integer;
begin
  Stop;
  for I := 0 to High(FWorkers) do
  begin
    FWorkers[I].WaitFor;
    FWorkers[I].Free;
  end;
  FWorkers := nil;
  FLater.Free;
  FPaths.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TFileCheckJob.Start;
var
  I: Integer;
begin
  if FStarted then Exit;
  FStarted := True;
  FRunning := FThreads;
  SetLength(FWorkers, FThreads);
  for I := 0 to FThreads - 1 do FWorkers[I] := TFileCheckWorker.Create(Self, I);
end;

procedure TFileCheckJob.Stop;
begin
  FStop := True;
end;

function TFileCheckJob.TakeNext(ASlot: Integer; out APath: string): Boolean;
begin
  FLock.Acquire;
  try
    Result := FNext < FPaths.Count;
    if Result then
    begin
      APath := FPaths[FNext];
      Inc(FNext);
      FCurrent[ASlot] := APath;
      FProgress[ASlot] := 0;
    end
    else
    begin
      APath := '';
      FCurrent[ASlot] := '';
    end;
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.TakeLater(out APath: string): Boolean;
begin
  FLock.Acquire;
  try
    Result := FLater.Count > 0;
    if Result then
    begin
      APath := FLater[0];
      FLater.Delete(0);
    end
    else
      APath := '';
  finally
    FLock.Release;
  end;
end;

procedure TFileCheckJob.PutLater(const APath: string);
begin
  FLock.Acquire;
  try
    FLater.Add(APath);
  finally
    FLock.Release;
  end;
end;

procedure TFileCheckJob.Report(ASlot: Integer; const APath: string; const R: TFileCheckResult);
begin
  FLock.Acquire;
  try
    Inc(FDone);
    if R.Kind = fcFine then Inc(FFine)
    else
    begin
      if FFindingCount >= Length(FFindings) then SetLength(FFindings, FFindingCount * 2 + 16);
      FFindings[FFindingCount].Path := APath;
      FFindings[FFindingCount].Res := R;
      Inc(FFindingCount);
    end;
    FCurrent[ASlot] := '';
  finally
    FLock.Release;
  end;
end;

procedure TFileCheckJob.WorkerEnded;
begin
  FLock.Acquire;
  try
    Dec(FRunning);
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.Finished: Boolean;
begin
  FLock.Acquire;
  try
    Result := FStarted and (FRunning <= 0);
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.Stopped: Boolean;
begin
  Result := FStop;
end;

function TFileCheckJob.Total: Integer;
begin
  Result := FPaths.Count;
end;

function TFileCheckJob.Done: Integer;
begin
  FLock.Acquire;
  try
    Result := FDone;
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.Fine: Integer;
begin
  FLock.Acquire;
  try
    Result := FFine;
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.FindingCount: Integer;
begin
  FLock.Acquire;
  try
    Result := FFindingCount;
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.Finding(AIndex: Integer): TFileCheckFinding;
begin
  FLock.Acquire;
  try
    if (AIndex >= 0) and (AIndex < FFindingCount) then Result := FFindings[AIndex]
    else Result := Default(TFileCheckFinding);
  finally
    FLock.Release;
  end;
end;

function TFileCheckJob.CurrentFile(out AProgress: Single): string;
var
  I: Integer;
begin
  Result := '';
  AProgress := 0;
  FLock.Acquire;
  try
    for I := 0 to High(FCurrent) do
      if FCurrent[I] <> '' then
      begin
        Result := FCurrent[I];
        AProgress := FProgress[I];
        Exit;
      end;
  finally
    FLock.Release;
  end;
end;

end.
