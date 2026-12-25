unit ACTaskbar;

{ ==============================================================================
  Aulumic Converter - ACTaskbar
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The progress of a job on the window's taskbar button, so that it can be seen
  while another window is in front. A Windows that does not take it shows the
  button as it always is; nothing here can fail.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Windows, SysUtils, Math, ActiveX, ShlObj;

type
  { TTaskbarProgress }

  TTaskbarProgress = class
  private
    FBar: ITaskBarList3;
    FAsked: Boolean;
    FShown: Integer;
    function Bar: ITaskBarList3;
  public
    constructor Create;
    { AFraction: 0 .. 1. AWnd = 0: a window without a button }
    procedure Show(AWnd: HWND; AFraction: Double);
    procedure Hide(AWnd: HWND);
    { what the button shows, in thousandths; -1: no progress }
    property Shown: Integer read FShown;
  end;

implementation

constructor TTaskbarProgress.Create;
begin
  inherited Create;
  FShown := -1;
end;

function TTaskbarProgress.Bar: ITaskBarList3;
begin
  if not FAsked then
  begin
    FAsked := True;
    if Failed(CoCreateInstance(CLSID_TaskbarList, nil, CLSCTX_INPROC_SERVER, ITaskBarList3, FBar)) then FBar := nil;
    if (FBar <> nil) and Failed(FBar.HrInit) then FBar := nil;
  end;
  Result := FBar;
end;

procedure TTaskbarProgress.Show(AWnd: HWND; AFraction: Double);
var
  N: Integer;
begin
  N := EnsureRange(Round(AFraction * 1000), 0, 1000);
  if N = FShown then Exit;
  if (AWnd <> 0) and (Bar <> nil) then
  begin
    if FShown < 0 then FBar.SetProgressState(AWnd, TBPF_NORMAL);
    FBar.SetProgressValue(AWnd, N, 1000);
  end;
  FShown := N;
end;

procedure TTaskbarProgress.Hide(AWnd: HWND);
begin
  if FShown < 0 then Exit;
  FShown := -1;
  if (AWnd <> 0) and (Bar <> nil) then FBar.SetProgressState(AWnd, TBPF_NOPROGRESS);
end;

end.
