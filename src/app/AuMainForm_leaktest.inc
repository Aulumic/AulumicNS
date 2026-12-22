{%MainUnit AuMainForm.pas}
{ ==============================================================================
  AulumicNS - AuMainForm_leaktest.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  --test-windows=<report> (with --shots=<folder>, debug build): opens and
  closes every window of the screenshot run many times, and the windows that
  are kept or changed while they are open by the program's own routines, and
  writes what each opening leaves behind: Pascal heap, memory of the process,
  graphics memory (in brackets: what is held at the end of the row), GDI objects, windows and other USER objects, handles, components. heaptrc
  cannot show this: what is only freed with the main window is no leak at
  the end of the program, and yet grows with every opening.
  A row is judged by both halves of its openings: a cache that fills once is
  no leak. The exit code is the number of windows that grow.
  =============================================================================}

{$IFDEF DEBUG}
const
  LEAK_WARM = 4;            // openings before the first measurement
  LEAK_HALF = 6;            // openings in each half (--test-windows-half=<n>)
  LEAK_HEAP = 64;           // bytes an opening may leave (the lists of the LCL grow in steps)
  LEAK_ROUTINES = 9;        // the rows behind the windows of ShotDialog
  LEAK_GRAPHICS = 1;        // MB of graphics memory an opening may leave

type
  TVideoMemoryInfo = record
    Budget, CurrentUsage, AvailableForReservation, CurrentReservation: UInt64;
  end;

  { (the slots stand for the methods that are not called) }
  IDXGIAdapter3 = interface(IUnknown)
    ['{645967A4-1392-4310-A798-8053CE3E93FD}']
    procedure Slot_SetPrivateData; stdcall;
    procedure Slot_SetPrivateDataInterface; stdcall;
    procedure Slot_GetPrivateData; stdcall;
    procedure Slot_GetParent; stdcall;
    procedure Slot_EnumOutputs; stdcall;
    procedure Slot_GetDesc; stdcall;
    procedure Slot_CheckInterfaceSupport; stdcall;
    procedure Slot_GetDesc1; stdcall;
    procedure Slot_GetDesc2; stdcall;
    procedure Slot_RegisterHardwareContentProtectionTeardownStatusEvent; stdcall;
    procedure Slot_UnregisterHardwareContentProtectionTeardownStatus; stdcall;
    function QueryVideoMemoryInfo(ANode, ASegmentGroup: UINT; out AInfo: TVideoMemoryInfo): HRESULT; stdcall;
  end;

  IDXGIFactory1 = interface(IUnknown)
    ['{770AAE78-F26F-4DBA-A829-253C83D1B387}']
    procedure Slot_SetPrivateData; stdcall;
    procedure Slot_SetPrivateDataInterface; stdcall;
    procedure Slot_GetPrivateData; stdcall;
    procedure Slot_GetParent; stdcall;
    function EnumAdapters(AIndex: UINT; out AAdapter: IUnknown): HRESULT; stdcall;
  end;
  TLeakState = record
    Heap, Priv: Int64;
    Gdi, User, Handles, Comps, Graphics: Integer;
  end;

function GetProcessHandleCount(AProcess: THandle; out ACount: DWORD): BOOL; stdcall; external 'kernel32.dll';

function CreateDXGIFactory1(constref AIID: TGUID; out AFactory): HRESULT; stdcall; external 'dxgi.dll';

{ the graphics memory of this process on the first card, in MB (-1: unknown).
  Not the counter "GPU Process Memory" of Windows (the one of the Task
  Manager): that one does not take off what was freed }
function GraphicsMemoryMB: Integer;
var
  F: IDXGIFactory1;
  A: IUnknown;
  A3: IDXGIAdapter3;
  V: TVideoMemoryInfo;
begin
  Result := -1;
  if CreateDXGIFactory1(IDXGIFactory1, F) <> S_OK then Exit;
  if F.EnumAdapters(0, A) <> S_OK then Exit;
  if A.QueryInterface(IDXGIAdapter3, A3) <> S_OK then Exit;
  V := Default(TVideoMemoryInfo);
  if A3.QueryVideoMemoryInfo(0, 0, V) = S_OK then Result := V.CurrentUsage shr 20;
end;

procedure TMainForm.WindowLeakTest(const AReport: string);
var
  Lines: TStringList;
  Fails, Half: Integer;

  procedure Pump(AMs: Integer);
  var
    T: QWord;
  begin
    T := GetTickCount64;
    repeat
      Application.ProcessMessages;
      Sleep(2);
    until GetTickCount64 - T >= QWord(AMs);
  end;

  function State: TLeakState;
  var
    C: TMemCounters;
    N: DWORD;
  begin
    Pump(30);
    { frees the helper threads that have ended and wait for that }
    SetAsideThreadsRunning;
    Result := Default(TLeakState);
    C := Default(TMemCounters);
    C.cb := SizeOf(C);
    K32GetProcessMemoryInfo(GetCurrentProcess, C, SizeOf(C));
    Result.Priv := C.PrivateUsage;
    Result.Heap := GetFPCHeapStatus.CurrHeapUsed;
    Result.Gdi := GetGuiResources(GetCurrentProcess, 0);
    Result.User := GetGuiResources(GetCurrentProcess, 1);
    if GetProcessHandleCount(GetCurrentProcess, N) then Result.Handles := N;
    Result.Comps := ComponentCount + Application.ComponentCount;
    Result.Graphics := GraphicsMemoryMB;
  end;

  { one of the program's own ways to open, change or close; False: no such row }
  function Routine(AIndex: Integer; out AName: string): Boolean;
  begin
    Result := True;
    case AIndex of
      0: begin
           AName := 'help: shown and closed (it is kept)';
           ShowHelpWindow('Layouts');
           Pump(50);
           HelpWindow.Close;
         end;
      1: begin
           AName := 'help: made, shown and freed';
           ShowHelpWindow('Signal Path');
           Pump(50);
           CloseHelpWindow;
         end;
      2: begin
           AName := 'help open: Floating cards off and on';
           ShowHelpWindow('Layouts');
           AppSettings.Data.FloatingCards := False;
           ApplyCards;
           Pump(30);
           AppSettings.Data.FloatingCards := True;
           ApplyCards;
           Pump(30);
         end;
      3: begin
           AName := 'help closed: Floating cards off and on';
           if HelpWindow <> nil then HelpWindow.Hide;
           AppSettings.Data.FloatingCards := False;
           ApplyCards;
           AppSettings.Data.FloatingCards := True;
           ApplyCards;
         end;
      4: begin
           AName := 'theme: light and dark';
           SetTheme(tmLight, 0);
           Pump(20);
           SetTheme(tmDark, 0);
           Pump(20);
         end;
      5: begin
           AName := 'the three layouts';
           AppSettings.Data.WindowLayout := LAYOUT_COVER_COLUMN;
           ApplyLayout;
           ApplyCards;
           Pump(20);
           AppSettings.Data.WindowLayout := LAYOUT_TOP_BAR;
           ApplyLayout;
           ApplyCards;
           Pump(20);
           AppSettings.Data.WindowLayout := LAYOUT_CLASSIC;
           ApplyLayout;
           ApplyCards;
         end;
      6: begin
           AName := 'mini player: entered and left';
           EnterMini;
           Pump(50);
           LeaveMini;
         end;
      7: begin
           AName := 'full screen: entered and left';
           EnterFullScreen;
           Pump(50);
           LeaveFullScreen;
         end;
      8: begin
           AName := 'main menu: made';
           MainMenuPopup(nil);
         end;
    else
      Result := False;
    end;
    Pump(20);
  end;

  { False: there is no such window }
  function OpenClose(AIndex: Integer; out AName: string): Boolean;
  var
    F: TAuForm;
  begin
    F := ShotDialog(AIndex, AName);
    Result := F <> nil;
    if not Result then Exit;
    F.Show;
    Pump(40);
    FreeAndNil(F);
    Pump(5);
  end;

  procedure Measure(AIndex: Integer; ARoutine: Boolean);
  var
    A, B, C: TLeakState;
    Name: string;
    I: Integer;
    Bad: Boolean;

    function Step: Boolean;
    begin
      if ARoutine then Result := Routine(AIndex, Name) else Result := OpenClose(AIndex, Name);
    end;

    function Grows(X, Y, Z: Int64; ALimit: Integer): Boolean;
    begin
      Result := (Y - X > ALimit) and (Z - Y > ALimit);
    end;

  begin
    for I := 1 to LEAK_WARM do
      if not Step then Exit;
    A := State;
    for I := 1 to Half do Step;
    B := State;
    for I := 1 to Half do Step;
    C := State;
    Bad := Grows(A.Heap, B.Heap, C.Heap, LEAK_HEAP * Half) or Grows(A.Gdi, B.Gdi, C.Gdi, Half - 1) or
      Grows(A.User, B.User, C.User, Half - 1) or Grows(A.Handles, B.Handles, C.Handles, Half - 1) or
      Grows(A.Comps, B.Comps, C.Comps, Half - 1) or Grows(A.Graphics, B.Graphics, C.Graphics, LEAK_GRAPHICS * Half);
    if Bad then Inc(Fails);
    Lines.Add(Format('%-5s %-42s heap %7d %7d  gdi %3d %3d  user %3d %3d  handles %3d %3d  components %2d %2d  graphics MB %3d %3d (%d)  private KB %6d %6d',
      [BoolToStr(Bad, 'GROWS', 'ok'), Name, B.Heap - A.Heap, C.Heap - B.Heap, B.Gdi - A.Gdi, C.Gdi - B.Gdi,
       B.User - A.User, C.User - B.User, B.Handles - A.Handles, C.Handles - B.Handles, B.Comps - A.Comps, C.Comps - B.Comps,
       B.Graphics - A.Graphics, C.Graphics - B.Graphics, C.Graphics,
       (B.Priv - A.Priv) div 1024, (C.Priv - B.Priv) div 1024]));
  end;

  { the help made with the one look and switched to the other must be the
    help made with that look; the place in the text stays }
  procedure CompareLooks;
  var
    F: array[0..3] of string;
    A, B: TMemoryStream;
    I: Integer;

    procedure Take(AIndex: Integer; ACards, ASwitched: Boolean);
    begin
      CloseHelpWindow;
      AppSettings.Data.FloatingCards := ACards xor ASwitched;
      ApplyCards;
      ShowHelpWindow('Library as a rail');
      Pump(400);
      if ASwitched then
      begin
        AppSettings.Data.FloatingCards := ACards;
        ApplyCards;
        { (the place is kept to a pixel, see the help probe: here the same one) }
        ShowHelpWindow('Library as a rail');
        Pump(400);
      end;
      F[AIndex] := FShotDir + Format('help-cards%d-switched%d.png', [Ord(ACards), Ord(ASwitched)]);
      HelpWindow.SaveImage(F[AIndex]);
    end;

  begin
    Take(0, False, False);
    Take(1, False, True);
    Take(2, True, False);
    Take(3, True, True);
    CloseHelpWindow;
    for I := 0 to 1 do
    begin
      A := TMemoryStream.Create;
      B := TMemoryStream.Create;
      try
        A.LoadFromFile(F[2 * I]);
        B.LoadFromFile(F[2 * I + 1]);
        if (A.Size > 0) and (A.Size = B.Size) and CompareMem(A.Memory, B.Memory, A.Size) then
          Lines.Add('ok    the help switched to cards=' + IntToStr(I) + ' is the help made with it')
        else
        begin
          Lines.Add('FAIL  the help switched to cards=' + IntToStr(I) + ' differs from the help made with it');
          Inc(Fails);
        end;
      finally
        A.Free;
        B.Free;
      end;
    end;
  end;

var
  I, First, Last: Integer;
  T: QWord;
begin
  Lines := TStringList.Create;
  try
    Fails := 0;
    T := GetTickCount64;
    Half := EnsureRange(StrToIntDef(Application.GetOptionValue('test-windows-half'), LEAK_HALF), 2, 1000);
    { the log keeps its last 1000 errors also when it is cleared, and the row
      of the Log window writes one at every opening: the list is full first }
    for I := 1 to 1001 do
      AddLog('[Playback] 07 - Lamplighter.flac could not be opened: the file is in use by another program', False, True);
    { --test-windows-from / -to: a part of the windows (several runs side by side) }
    First := StrToIntDef(Application.GetOptionValue('test-windows-from'), 0);
    Last := StrToIntDef(Application.GetOptionValue('test-windows-to'), 99);
    Lines.Add(Format('growth over openings %d - %d and %d - %d', [LEAK_WARM + 1, LEAK_WARM + Half,
      LEAK_WARM + Half + 1, LEAK_WARM + 2 * Half]));
    try
      for I := First to Math.Min(Last, 99) do Measure(I, False);
      if Last >= 100 then
      begin
        if First = 100 then CompareLooks;
        for I := Max(0, First - 100) to Min(LEAK_ROUTINES - 1, Last - 100 + LEAK_ROUTINES * Ord(Last = 100)) do Measure(I, True);
        CloseHelpWindow;
      end;
    except
      on E: Exception do
      begin
        Lines.Add('FAIL  exception: ' + E.ClassName + ': ' + E.Message);
        Inc(Fails);
      end;
    end;
    Lines.Add(Format('grows or fails: %d   (%d s)', [Fails, (GetTickCount64 - T) div 1000]));
    Lines.SaveToFile(AReport);
  finally
    Lines.Free;
  end;
  ExitCode := Fails;
end;
{$ENDIF}
