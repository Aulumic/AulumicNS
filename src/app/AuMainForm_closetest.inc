{%MainUnit AuMainForm.pas}
{ ==============================================================================
  AulumicNS - AuMainForm_closetest.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  --test-close=<report> (debug build; Tools\ProbeClose.ps1 runs it many times):
  puts the threads of the program to work and closes the main window in the
  middle of it, by the same message a click on the cross sends.
    --test-close-what=<letters>   s  a rebuild of the library
                                  p  music, with seeks and other tracks, and the
                                     media controls of Windows (no key is sent)
                                  g  spectrograms, one after the other
                                  c  Check files on the whole library
                                  r  a ReplayGain scan (it writes tags)
                                  t  tags being saved
                                  b  the daily backup
                                  h  the help: opened at a topic, minimized,
                                     maximized, brought back, closed; and the
                                     main window minimized and maximized, its
                                     playlist flat or with the search line, its
                                     middle squeezed into a strip and back
                                  k  the booklet viewer, one PDF after the other
                                  m  the remote's server, for this PC alone at
                                     CLOSE_TEST_PORT (the script connects to it)
                                  n  Artist Info and the check for a newer
                                     version (real requests: one copy at a time)
                                  e  no wait: the window closes as it comes
    --test-close-after=<ms>       from the start of the work to the close
    --test-close-stuck=<ms>       a drive that answers late: shortly before the
                                  close every thread but the window's hangs
                                  that long at the next file it opens
  The music goes into an output without a device. A handler that Windows asks
  first writes every access violation and other fault of the processor into the
  report, on whatever thread and also when a try block would have hidden it,
  up to the last moment of the process. The rest is judged from outside: the
  exit code, heaptrc.log, ShutdownTraceLog.txt, the time the end took.
  Freed memory is kept and overwritten in this mode (heaptrc, see the .lpr), so
  a thread that uses an object after its end meets a fault every time.
  =============================================================================}

{$IFDEF DEBUG}
type
  { takes the sound at GSilentSpeed times its speed and drops it }
  TSilentOutput = class(TAudioOutput)
  private
    FFormat: TAudioOutputFormat;
    FBuffer: TBytes;
    FWait: Cardinal;
  public
    function Open(const ADeviceId: string; ARate: Cardinal; AChannels: Word;
      AIsDoP: Boolean; ABufferMs: Integer; out AError: HRESULT;
      out AErrorText: string): TOutputOpenResult; override;
    function Format: TAudioOutputFormat; override;
    function BufferBytes: Integer; override;
    procedure Start; override;
    procedure Stop; override;
    procedure Reset; override;
    function WaitForBuffer(AStopEvent: THandle; ATimeoutMs: Cardinal): TOutputWait; override;
    function GetBuffer(out AData: PByte; out AError: HRESULT): Boolean; override;
    procedure ReleaseBuffer(AFull: Boolean); override;
    procedure Close; override;
  end;

var
  GSilentSpeed: Integer = 10;

function TSilentOutput.Open(const ADeviceId: string; ARate: Cardinal; AChannels: Word;
  AIsDoP: Boolean; ABufferMs: Integer; out AError: HRESULT; out AErrorText: string): TOutputOpenResult;
begin
  AError := 0;
  AErrorText := '';
  FFormat := Default(TAudioOutputFormat);
  FFormat.SampleRate := ARate;
  FFormat.Channels := AChannels;
  FFormat.Bits := 32;
  FFormat.ValidBits := 32;
  FFormat.BlockAlign := AChannels * 4;
  SetLength(FBuffer, Integer(Int64(ARate) * ABufferMs div 1000) * FFormat.BlockAlign);
  FWait := ABufferMs div GSilentSpeed;
  Result := oorOK;
end;

function TSilentOutput.Format: TAudioOutputFormat;
begin
  Result := FFormat;
end;

function TSilentOutput.BufferBytes: Integer;
begin
  Result := Length(FBuffer);
end;

procedure TSilentOutput.Start;
begin
end;

procedure TSilentOutput.Stop;
begin
end;

procedure TSilentOutput.Reset;
begin
end;

function TSilentOutput.WaitForBuffer(AStopEvent: THandle; ATimeoutMs: Cardinal): TOutputWait;
begin
  if WaitForSingleObject(AStopEvent, FWait) = WAIT_OBJECT_0 then Result := owStop else Result := owBufferReady;
end;

function TSilentOutput.GetBuffer(out AData: PByte; out AError: HRESULT): Boolean;
begin
  AError := 0;
  AData := @FBuffer[0];
  Result := True;
end;

procedure TSilentOutput.ReleaseBuffer(AFull: Boolean);
begin
end;

procedure TSilentOutput.Close;
begin
end;

{ ---- the faults of the processor ---- }

type
  TVectoredHandler = function(Info: PExceptionPointers): LongInt; stdcall;

function AddVectoredExceptionHandler(First: ULONG; Handler: TVectoredHandler): Pointer; stdcall; external 'kernel32.dll';
function RtlCaptureStackBackTrace(Skip, Count: DWORD; Trace: PPointer; Hash: PDWORD): Word; stdcall; external 'kernel32.dll';
function CtModuleOf(Flags: DWORD; Addr: Pointer; out Module: HMODULE): BOOL; stdcall; external 'kernel32.dll' name 'GetModuleHandleExW';

var
  GFaultFile: THandle = INVALID_HANDLE_VALUE;
  GCloseSent: LongInt = 0;       // the close has begun

{ one line into the report; nothing of the runtime library's heap or files }
procedure FaultWrite(const S: ShortString);
var
  Done: DWORD;
begin
  Done := 0;
  if GFaultFile <> INVALID_HANDLE_VALUE then WriteFile(GFaultFile, S[1], Length(S), Done, nil);
end;

function FaultHex(V: PtrUInt): ShortString;
const
  D: array[0..15] of Char = '0123456789ABCDEF';
begin
  Result := '';
  repeat
    Result := D[V and 15] + Result;
    V := V shr 4;
  until V = 0;
end;

{ AulumicNS.exe+$offset, or the bare name of the other module }
function FaultPlace(A: Pointer): ShortString;
var
  M: HMODULE;
  Name: array[0..260] of AnsiChar;
  N, I: DWORD;
begin
  M := 0;
  Result := '$' + FaultHex(PtrUInt(A));
  if not CtModuleOf(6, A, M) or (M = 0) then Exit;
  N := GetModuleFileNameA(M, @Name[0], 260);
  Result := '';
  if N > 0 then
    for I := 0 to N - 1 do
      if Name[I] = '\' then Result := '' else Result := Result + Name[I];
  Result := Result + '+$' + FaultHex(PtrUInt(A) - PtrUInt(M));
end;

function FaultHandler(Info: PExceptionPointers): LongInt; stdcall;
const
  PASCAL_RAISE = DWORD($E0465043);
var
  Code: DWORD;
  Trace: array[0..23] of Pointer;
  N, I: Integer;
  Tail: ShortString;
begin
  Result := 0;                   // the search goes on as if nobody had looked
  Code := DWORD(Info^.ExceptionRecord^.ExceptionCode);
  if GCloseSent <> 0 then Tail := ' closing' else Tail := ' working';
  Tail := Tail + ' thread ' + FaultHex(GetCurrentThreadId);
  if Code = PASCAL_RAISE then
    { an exception the program raised itself: named, no fault }
    FaultWrite('raised ' + TObject(Info^.ExceptionRecord^.ExceptionInformation[1]).ClassName + Tail + ' at ' +
      FaultPlace(Pointer(Info^.ExceptionRecord^.ExceptionInformation[0])) + #13#10)
  else if (Code shr 28 = $C) and (Code <> DWORD($C0000008)) then
  begin
    FaultWrite('FAULT ' + FaultHex(Code) + Tail + ' at ' + FaultPlace(Info^.ExceptionRecord^.ExceptionAddress) + #13#10);
    if Code = DWORD($C00000FD) then Exit;      // the stack is full: no room to walk it
    N := RtlCaptureStackBackTrace(1, 24, @Trace[0], nil);
    for I := 0 to N - 1 do FaultWrite('      <- ' + FaultPlace(Trace[I]) + #13#10);
  end;
end;

{ ---- the work ---- }

const
  CLOSE_TEST_PORT = 18790;       // of the remote's server (Tools\ProbeClose.ps1 has it too)

var
  GStuckMs: Integer = 0;
  GStuckAt: QWord = 0;           // from this moment on the readers hang
  GStuckNow: LongInt = 0;

procedure HangHere;
begin
  if (GStuckAt = 0) or (GetTickCount64 < GStuckAt) or (GetCurrentThreadId = MainThreadID) then Exit;
  InterlockedIncrement(GStuckNow);
  Windows.Sleep(GStuckMs);
  InterlockedDecrement(GStuckNow);
end;

{ between two blocks of a file }
function StuckFileBusy(const AFile: string): Boolean;
begin
  HangHere;
  Result := WaveFileBusy(AFile);
end;

{ at the open of one (AuOpenFile); False: opened as always }
function StuckOpen(const AFileName: string; AMode: Word; out AStream: TStream): Boolean;
begin
  AStream := nil;
  HangHere;
  Result := False;
end;

function TMainForm.MakeSilentOutput: TAudioOutput;
begin
  Result := TSilentOutput.Create;
end;

procedure TMainForm.BeginCloseTest;
begin
  FCloseTest := True;
  FCloseWhat := Application.GetOptionValue('test-close-what');
  FCloseAfter := StrToIntDef(Application.GetOptionValue('test-close-after'), 1000);
  GStuckMs := StrToIntDef(Application.GetOptionValue('test-close-stuck'), 0);
  GFaultFile := CreateFileW(PWideChar(UTF8Decode(Application.GetOptionValue('test-close'))), GENERIC_WRITE,
    FILE_SHARE_READ, nil, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, 0);
  AddVectoredExceptionHandler(1, @FaultHandler);
  FPlayback.Engine.OutputFactory := @MakeSilentOutput;
  AppSettings.Data.WaveformSeekBar := True;
  FCloseT0 := GetTickCount64;
  FCloseTimer := TAuTimer.Create(Self);
  FCloseTimer.Interval := 30;
  FCloseTimer.OnTimer := @CloseTestTick;
  FCloseTimer.Enabled := True;
end;

procedure TMainForm.CloseTestTick(Sender: TObject);

  function Does(C: Char): Boolean;
  begin
    Result := Pos(C, FCloseWhat) > 0;
  end;

  procedure StartWork;
  var
    L: TTrackList;
    SL, One: TStringList;
    Jobs: TList;
    Job: PMetadataJob;
    I: Integer;
  begin
    L := TTrackList.Create;
    SL := TStringList.Create;
    Jobs := TList.Create;
    try
      FLibrary.GetAllTracks(L);
      for I := 0 to L.Count - 1 do SL.Add(L[I]^.FilePath);
      if Does('p') then LibPlayTracks(L);
      if Does('t') then
      begin
        for I := 0 to SL.Count - 1 do
        begin
          New(Job);
          Job^ := Default(TMetadataJob);
          Job^.FilePath := SL[I];
          Job^.ActionType := matTagEditor;
          Job^.TagEditor.Original.Title := L[I]^.Title;
          Job^.TagEditor.Current.Title := SysUtils.Format('Close test %d', [Random(100000)]);
          Job^.TagEditor.IsModified := True;
          Jobs.Add(Job);
        end;
        AppStateManager.EnqueueMetadataBatch(Jobs);
      end;
      if Does('r') then ReplayGainScanUnasked(FLibrary);
      if Does('c') then
        CheckFiles(SL);
      if Does('b') then FBackup := TAppBackupThread.Create(AppDataDir, Date + 1 + Random(3000));
      if Does('k') then
      begin
        FCloseBooklets := TStringList.Create;
        One := TStringList.Create;
        try
          for I := 0 to SL.Count - 1 do
          begin
            if (I > 0) and (ExtractFileDir(SL[I]) = ExtractFileDir(SL[I - 1])) then Continue;
            FindBooklets(ExtractFileDir(SL[I]), One);
            FCloseBooklets.AddStrings(One);
          end;
        finally
          One.Free;
        end;
      end;
      if Does('m') then
      begin
        RemoteLoopbackOnly := True;
        RemoteApply(True, CLOSE_TEST_PORT);
      end;
      if Does('n') then
      begin
        if L.Count > 0 then ShowArtistInfo(Self, FLibrary, L[Random(L.Count)]^.Artist);
        FUpdateCheck := TUpdateCheck.Create(UpdateOwnVersion);
      end;
      if Does('s') then RequestLibraryScan(True, True);
      FClosePaths := SL.Text;
      if GStuckMs > 0 then
      begin
        AuOpenFileHook := @StuckOpen;
        GStuckAt := GetTickCount64 + QWord(FCloseAfter) * 3 div 4;
      end;
    finally
      Jobs.Free;
      SL.Free;
      L.Free;
    end;
  end;

  { more to do for the threads while the clock runs }
  { What Windows makes of the window for a moment on its way back from being
    minimized: a strip, whose size depends on the scaling of the screen. The
    middle gets one of any size and its own room again. }
  procedure SqueezeMiddle(W, H: Integer);
  var
    InOrder: Boolean;
  begin
    InOrder := FMainSplit.Left > FLib.Left;
    FMid.Align := alNone;
    try
      FMid.SetBounds(FMid.Left, FMid.Top, W, H);
    finally
      FMid.Align := alClient;
    end;
    if InOrder and (FMainSplit.Left <= FLib.Left) then
      raise ELayoutException.CreateFmt('The divider is in front of the library after %d x %d', [W, H]);
  end;

  procedure Stir;
  const
    HELP_TOPICS: array[0..3] of string = ('Spectrogram', 'Features', 'Resampler', 'EQ');
    HELP_COMMANDS: array[0..4] of WPARAM = (SC_MINIMIZE, SC_MINIMIZE, SC_MAXIMIZE, SC_RESTORE, SC_CLOSE);
  var
    SL: TStringList;
  begin
    if Does('p') then
      case Random(12) of
        0: FPlayback.Seek(Random);
        1: if FPl.EntryCount > 0 then PlayEntry(Random(FPl.EntryCount));
      end;
    if Does('g') and ((SpectrogramWindow = nil) or (Random(12) = 0)) then
    begin
      SL := TStringList.Create;
      try
        SL.Text := FClosePaths;
        if SL.Count > 0 then OpenSpectrogram(SL[Random(SL.Count)], '');
      finally
        SL.Free;
      end;
    end;
    if Does('h') then
      case Random(24) of
        0: ShowHelpWindow(HELP_TOPICS[Random(Length(HELP_TOPICS))]);
        1..4:
          if (HelpWindow = nil) or not HelpWindow.Visible then ShowHelpWindow('')
          else PostMessage(HelpWindow.Handle, WM_SYSCOMMAND, HELP_COMMANDS[Random(Length(HELP_COMMANDS))], 0);
        5: if Odd(FCloseAfter) then FPl.SetView(gmFlat, '', '', '', False) else FPl.OpenFind;
        6..8:
          if IsIconic(Self.Handle) then PostMessage(Self.Handle, WM_SYSCOMMAND, SC_RESTORE, 0)
          else if IsZoomed(Self.Handle) then PostMessage(Self.Handle, WM_SYSCOMMAND, SC_MINIMIZE, 0)
          else PostMessage(Self.Handle, WM_SYSCOMMAND, SC_MAXIMIZE, 0);
        9..14: if not IsIconic(Self.Handle) then SqueezeMiddle(Random(1200), Random(4) * Random(40));
      end;
    if Does('k') and (FCloseBooklets.Count > 0) and ((BookletWindow = nil) or (Random(12) = 0)) then
      ShowBooklet(FCloseBooklets, Random(FCloseBooklets.Count));
    if GStuckMs > 0 then
    begin
      SpectrogramFileBusy := @StuckFileBusy;
      WaveformFileBusy := @StuckFileBusy;
    end;
  end;

  function AtWork: string;
  begin
    Result := '';
    if FLibrary.IsScanning then Result := Result + ' scan';
    if FPlayback.State = psPlaying then Result := Result + ' play';
    if FWaveSvc <> nil then
      if FWaveSvc.Reading > 0 then Result := Result + ' waveform';
    if (SpectrogramWindow <> nil) and (Pos('kHz', SpectrogramInfo(SpectrogramWindow)) = 0) then Result := Result + ' spectrogram';
    if FileCheckRunning then Result := Result + ' check';
    if AppStateManager.HasState(esReplayGainBusy) then Result := Result + ' replaygain';
    if AppStateManager.HasState(esBackgroundIOBusy) then Result := Result + ' tags';
    if (FBackup <> nil) and not FBackup.Done then Result := Result + ' backup';
    if BookletWindow <> nil then Result := Result + ' booklet';
    if HelpWindow <> nil then
      if not HelpWindow.Visible then Result := Result + ' help-hidden'
      else if IsIconic(HelpWindow.Handle) then Result := Result + ' help-minimized'
      else Result := Result + ' help';
    if RemoteState = rsRunning then Result := Result + SysUtils.Format(' remote:%d', [RemoteServerPort]);
    if (FUpdateCheck <> nil) and not FUpdateCheck.Finished then Result := Result + ' update';
    if ArtistLookupsRunning > 0 then Result := Result + ' artist';
    if GStuckNow > 0 then Result := Result + SysUtils.Format(' stuck:%d', [GStuckNow]);
  end;

begin
  if not FCloseStarted then
  begin
    if not Does('e') then
    begin
      { a first run fills the library (--add-folder) }
      if (FLibrary.IsScanning or (FLibrary.GetTrackCount = 0)) and (GetTickCount64 - FCloseT0 < 60000) then Exit;
      StartWork;
    end;
    FCloseStarted := True;
    FCloseT0 := GetTickCount64;
  end;
  if FCloseWhat <> 'e' then Stir;
  if GetTickCount64 - FCloseT0 < QWord(FCloseAfter) then Exit;
  FCloseTimer.Enabled := False;
  FaultWrite(SysUtils.Format('at work:%s', [AtWork]) + #13#10);
  FreeAndNil(FCloseBooklets);
  InterlockedExchange(GCloseSent, 1);
  PostMessage(Handle, WM_CLOSE, 0, 0);
end;
{$ENDIF}
