unit TestMediaControls;

{ ==============================================================================
  AulumicNS tests - TestMediaControls
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The media controls of Windows (uMediaControls): what Windows is told is read
  back from Windows. No key is sent: a real key would reach every player of the
  PC (the keys themselves: --test-media of the debug build).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, fpcunit, testregistry, uMediaControls;

type
  TTestMediaControls = class(TTestCase)
  private
    FMedia: TMediaControls;
    FPressed: string;
    FOtherThread: Boolean;
    procedure Pressed(AButton: TMediaButton);
    procedure Pump;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure WindowsTakesPartFromTheFirstTrackOn;
    procedure WindowsShowsTheTrackAndItsState;
    procedure ACoverComesAndGoes;
    procedure ButtonsArriveOnce;
    procedure PlayAndPauseDoWhatTheySay;
    procedure AButtonOnItsWayAtTheEndIsHarmless;
    procedure WhatAnUpdateCosts;
  end;

implementation

const
  NO_COVER: TBytes = nil;

procedure TTestMediaControls.Pressed(AButton: TMediaButton);
const
  WORDS: array[TMediaButton] of string = ('Play', 'Pause', 'Stop', 'Next', 'Previous');
begin
  FPressed := FPressed + WORDS[AButton] + ' ';
  if GetCurrentThreadId <> MainThreadID then FOtherThread := True;
end;

procedure TTestMediaControls.Pump;
var
  I: Integer;
begin
  for I := 1 to 5 do
  begin
    Application.ProcessMessages;
    Sleep(5);
  end;
end;

procedure TTestMediaControls.SetUp;
begin
  FMedia := TMediaControls.Create;
  FMedia.OnButton := @Pressed;
  FPressed := '';
  FOtherThread := False;
end;

procedure TTestMediaControls.TearDown;
begin
  FreeAndNil(FMedia);
end;

{ a program that is open and plays nothing leaves the keys to other players }
procedure TTestMediaControls.WindowsTakesPartFromTheFirstTrackOn;
begin
  FMedia.Show(msStopped, False, '', '', '', NO_COVER);
  AssertFalse('Stopped', FMedia.Active);
  FMedia.Show(msPaused, True, 'T', 'A', 'B', NO_COVER);
  AssertFalse('Paused', FMedia.Active);
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  AssertEquals('No fault', '', FMedia.Error);
  AssertTrue('Playing', FMedia.Active);
  FMedia.Show(msStopped, False, '', '', '', NO_COVER);
  AssertTrue('and it stays: Play goes on after a stop', FMedia.Active);
end;

procedure TTestMediaControls.WindowsShowsTheTrackAndItsState;
const
  TITLE = 'Přísně tajné ♫ 日本';
begin
  FMedia.Show(msPlaying, True, TITLE, 'Björk; Θεός', 'Album', NO_COVER);
  AssertEquals('Playing', 3, FMedia.ShownState);
  AssertEquals(TITLE, FMedia.ShownTitle);
  AssertEquals('Björk; Θεός', FMedia.ShownArtist);
  AssertEquals('Album', FMedia.ShownAlbum);
  FMedia.Show(msPaused, True, TITLE, 'Björk; Θεός', 'Album', NO_COVER);
  AssertEquals('Paused', 4, FMedia.ShownState);
  FMedia.Show(msPlaying, True, 'Another', '', 'Album', NO_COVER);
  AssertEquals('Playing', 3, FMedia.ShownState);
  AssertEquals('Another', FMedia.ShownTitle);
  AssertEquals('no artist', '', FMedia.ShownArtist);
  FMedia.Show(msPlaying, True, 'Another', '', 'Second album', NO_COVER);
  AssertEquals('Second album', FMedia.ShownAlbum);
  FMedia.Show(msStopped, False, '', '', '', NO_COVER);
  AssertEquals('Stopped', 2, FMedia.ShownState);
  AssertEquals('The last track stays', 'Another', FMedia.ShownTitle);
  AssertEquals('', FMedia.Error);
end;

procedure TTestMediaControls.ACoverComesAndGoes;
var
  C, Same: TBytes;
  I: Integer;
begin
  { what is in it does not matter here: Windows opens it when it shows it }
  SetLength(C, 50000);
  for I := 0 to High(C) do C[I] := Byte(I * 7);
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  AssertFalse('None', FMedia.ShowsCover);
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', C);
  AssertTrue('The cover found later', FMedia.ShowsCover);
  Same := Copy(C);
  FMedia.Show(msPlaying, True, 'T2', 'A', 'B', Same);
  AssertTrue('The same one', FMedia.ShowsCover);
  FMedia.Show(msStopped, False, '', '', '', NO_COVER);
  AssertTrue('It stays with its track', FMedia.ShowsCover);
  FMedia.Show(msPlaying, True, 'T3', 'A', 'C', NO_COVER);
  AssertFalse('A track without one', FMedia.ShowsCover);
  AssertEquals('', FMedia.Error);
end;

procedure TTestMediaControls.ButtonsArriveOnce;
var
  I: Integer;
begin
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  for I := 0 to 9 do FMedia.Press(I);
  AssertEquals('Not from within the call', '', FPressed);
  Pump;
  AssertEquals('Play Pause Stop Next Previous ', FPressed);
  AssertFalse('On the main thread', FOtherThread);
  { the numbers of Windows }
  FPressed := '';
  FMedia.Press(2);
  Pump;
  AssertEquals('Stop ', FPressed);
  FMedia.Press(3);
  Pump;
  AssertEquals('Record is not used', 'Stop ', FPressed);
end;

procedure TTestMediaControls.PlayAndPauseDoWhatTheySay;
begin
  { long after the last switch }
  AssertTrue('Play, paused', MediaButtonSwitches(mbPlay, False, 5000));
  AssertFalse('Play, playing', MediaButtonSwitches(mbPlay, True, 5000));
  AssertTrue('Pause, playing', MediaButtonSwitches(mbPause, True, 5000));
  AssertFalse('Pause, paused', MediaButtonSwitches(mbPause, False, 5000));
  AssertFalse('Next', MediaButtonSwitches(mbNext, True, 5000));
  AssertFalse('Stop', MediaButtonSwitches(mbStop, True, 5000));
  { the second of two quick presses of the one key }
  AssertTrue('Pause again', MediaButtonSwitches(mbPause, False, 80));
  AssertTrue('Play again', MediaButtonSwitches(mbPlay, True, 80));
  AssertTrue('or the other one', MediaButtonSwitches(mbPlay, False, 80));
  AssertFalse('Next stays Next', MediaButtonSwitches(mbNext, False, 80));
end;

procedure TTestMediaControls.AButtonOnItsWayAtTheEndIsHarmless;
begin
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  FMedia.Press(6);
  FreeAndNil(FMedia);
  Pump;
  AssertEquals('Nobody is asked any more', '', FPressed);
  { and a new one works }
  FMedia := TMediaControls.Create;
  FMedia.OnButton := @Pressed;
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  AssertTrue(FMedia.Active);
  FMedia.Press(6);
  Pump;
  AssertEquals('Next ', FPressed);
end;

{ the time an update takes, printed with AULUMIC_MEDIA_COST=1 }
procedure TTestMediaControls.WhatAnUpdateCosts;
var
  C: TBytes;
  I: Integer;
  T0, T: QWord;
  Most: QWord;
begin
  if GetEnvironmentVariable('AULUMIC_MEDIA_COST') = '' then Exit;
  T0 := GetTickCount64;
  FMedia.Show(msPlaying, True, 'T', 'A', 'B', NO_COVER);
  WriteLn(StdErr, 'the first one: ', GetTickCount64 - T0, ' ms');
  Most := 0;
  T0 := GetTickCount64;
  for I := 1 to 50 do
  begin
    C := nil;
    SetLength(C, 5000000 + I);
    T := GetTickCount64;
    FMedia.Show(msPlaying, True, 'T' + IntToStr(I), 'A', 'B', C);
    T := GetTickCount64 - T;
    if T > Most then Most := T;
  end;
  WriteLn(StdErr, '50 tracks, covers of 5 MB: ', GetTickCount64 - T0, ' ms, the slowest ', Most, ' ms');
end;

initialization
  RegisterTest(TTestMediaControls);
end.
