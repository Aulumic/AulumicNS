{%MainUnit AuMainForm.pas}
{ ==============================================================================
  AulumicNS - AuMainForm_mediatest.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  --test-media=<report> [--add-folder=<music>] (debug build): sends the codes of
  the media keys through Windows, as a keyboard with those keys does, and looks
  at what the player does and at what Windows shows of it - with the main
  window, the mini player, the full screen view, a dialog and another program in
  front. The music goes into an output without a device. The keys reach every
  program: with another player open, that one may start. Writes the report and
  closes; the exit code is the number of failures. Run it from a scratch copy.
  =============================================================================}

{$IFDEF DEBUG}
const
  MEDIA_FRONT_SELF = 0;
  MEDIA_FRONT_OTHER = 1;
  STATE_WORDS: array[TPlaybackState] of string = ('stopped', 'playing', 'paused', 'maintenance');

{ one press of the key AKey, as a keyboard sends it }
procedure SendMediaKey(AKey: Word);
var
  K: array[0..1] of TInput;
begin
  FillChar(K, SizeOf(K), 0);
  K[0]._Type := INPUT_KEYBOARD;
  K[0].ki.wVk := AKey;
  K[0].ki.dwFlags := KEYEVENTF_EXTENDEDKEY;
  K[1] := K[0];
  K[1].ki.dwFlags := KEYEVENTF_EXTENDEDKEY or KEYEVENTF_KEYUP;
  SendInput(2, @K[0], SizeOf(TInput));
end;

procedure TMainForm.BeginMediaTest;
begin
  FMediaFile := Application.GetOptionValue('test-media');
  FMediaLog := TStringList.Create;
  FMediaOther := GetForegroundWindow;
  GSilentSpeed := 1;             // Previous goes to the track before only in the first seconds
  FPlayback.Engine.OutputFactory := @MakeSilentOutput;
  FMediaT0 := GetTickCount64;
  FMediaTimer := TAuTimer.Create(Self);
  FMediaTimer.Interval := 500;
  FMediaTimer.OnTimer := @MediaTestTick;
  FMediaTimer.Enabled := True;
end;

procedure TMainForm.MediaDialogAsync(Data: PtrInt);
begin
  ShowPrefsPage(-1);
end;

{ every tick judges the step before and does the next one }
procedure TMainForm.MediaTestTick(Sender: TObject);
var
  State: Integer;

  procedure Say(const S: string);
  begin
    FMediaLog.Add(S);
  end;

  procedure Fail(const S: string);
  begin
    Inc(FMediaFails);
    Say('  FAILED: ' + S);
  end;

  { the step: what is sent, and what is to come of it }
  procedure Expect(const AName: string; AState: TPlaybackState; AIndex: Integer; const AKeys: array of Word);
  var
    I: Integer;
  begin
    FMediaName := AName;
    FMediaState := AState;
    FMediaIndex := AIndex;
    for I := 0 to High(AKeys) do SendMediaKey(AKeys[I]);
  end;

  procedure Judge;
  const
    WIN: array[TPlaybackState] of Integer = (2, 3, 4, 0);
  begin
    if FMediaName = '' then Exit;
    Say(SysUtils.Format('%s: %s, track %d', [FMediaName, STATE_WORDS[FPlayback.State], FPlayback.CurrentIndex]));
    if FPlayback.State <> FMediaState then Fail('wanted: ' + STATE_WORDS[FMediaState]);
    if (FMediaIndex >= 0) and (FPlayback.CurrentIndex <> FMediaIndex) then Fail(SysUtils.Format('wanted: track %d', [FMediaIndex]));
    if FMedia = nil then Exit;
    if FMedia.Error <> '' then Fail(FMedia.Error);
    State := FMedia.ShownState;
    if State <> WIN[FPlayback.State] then Fail(SysUtils.Format('Windows shows the state %d', [State]));
    if (FPlayback.State <> psStopped) and ((FMedia.ShownTitle <> FCurrentMeta.Title) or
       (FMedia.ShownArtist <> FCurrentMeta.Artist) or (FMedia.ShownAlbum <> FCurrentMeta.Album)) then
      Fail('Windows shows: ' + FMedia.ShownTitle + ' / ' + FMedia.ShownArtist + ' / ' + FMedia.ShownAlbum);
    if (FPlayback.State <> psStopped) and (FMedia.ShowsCover <> (Length(NowInfo.Cover) > 0)) then
      Fail('the cover');
    FMediaName := '';
  end;

  procedure Front(AWhat: Integer);
  begin
    if AWhat = MEDIA_FRONT_SELF then SetForegroundWindow(Handle) else SetForegroundWindow(FMediaOther);
    if (AWhat = MEDIA_FRONT_SELF) <> (GetForegroundWindow = Handle) then Fail('the window to be in front is not');
  end;

const
  KEY_PLAY = VK_MEDIA_PLAY_PAUSE;
  KEY_NEXT = VK_MEDIA_NEXT_TRACK;
  KEY_PREV = VK_MEDIA_PREV_TRACK;
  KEY_STOP = VK_MEDIA_STOP;
var
  L: TTrackList;
begin
  if FMediaStep = 0 then
  begin
    if (FLibrary.IsScanning or (FLibrary.GetTrackCount < 10)) and (GetTickCount64 - FMediaT0 < 30000) then Exit;
    L := TTrackList.Create;
    try
      FLibrary.GetAllTracks(L);
      FPl.AddTracks(L);
    finally
      L.Free;
    end;
    Say(SysUtils.Format('%d tracks', [FPl.EntryCount]));
  end;
  Judge;
  Inc(FMediaStep);
  case FMediaStep of
    1: begin Front(MEDIA_FRONT_SELF); if FMedia <> nil then Fail('Windows takes part before anything played'); end;
    2: Expect('main window, first Play', psPlaying, 0, [KEY_PLAY]);
    3: Expect('main window, Pause', psPaused, 0, [KEY_PLAY]);
    4: Expect('main window, Play', psPlaying, 0, [KEY_PLAY]);
    5: Expect('main window, Next', psPlaying, 1, [KEY_NEXT]);
    6: Expect('main window, Previous', psPlaying, 0, [KEY_PREV]);
    7: Expect('main window, Next twice', psPlaying, 2, [KEY_NEXT, KEY_NEXT]);
    8: Expect('main window, Play/Pause four times', psPlaying, 2, [KEY_PLAY, KEY_PLAY, KEY_PLAY, KEY_PLAY]);
    9: Expect('main window, Stop', psStopped, -1, [KEY_STOP]);
    10: Expect('main window, Play after Stop', psPlaying, -1, [KEY_PLAY]);
    11: begin FMediaBase := FPlayback.CurrentIndex; Front(MEDIA_FRONT_OTHER); end;
    12: Expect('another program, Pause', psPaused, FMediaBase, [KEY_PLAY]);
    13: Expect('another program, Next while paused', psPlaying, FMediaBase + 1, [KEY_NEXT]);
    14: ;
    15: begin FMediaBase := FPlayback.CurrentIndex; Expect('another program, Next', psPlaying, FMediaBase + 1, [KEY_NEXT]); end;
    16: Expect('another program, Previous', psPlaying, FMediaBase, [KEY_PREV]);
    17: Expect('another program, Stop', psStopped, -1, [KEY_STOP]);
    18: Expect('another program, Play after Stop', psPlaying, -1, [KEY_PLAY]);
    19: MnMiniPlayer(nil);
    20: ;
    21: begin FMediaBase := FPlayback.CurrentIndex; if FMini = nil then Fail('no mini player') else SetForegroundWindow(FMini.Handle); end;
    22: Expect('mini player, Pause', psPaused, FMediaBase, [KEY_PLAY]);
    23: Expect('mini player, Play/Pause three times', psPlaying, FMediaBase, [KEY_PLAY, KEY_PLAY, KEY_PLAY]);
    24: Expect('mini player, Next', psPlaying, FMediaBase + 1, [KEY_NEXT]);
    25: MnFullScreen(nil);
    26, 27: ;
    28: if FFull = nil then Fail('no full screen view') else Expect('full screen, Pause', psPaused, FMediaBase + 1, [KEY_PLAY]);
    29: Expect('full screen, Play', psPlaying, FMediaBase + 1, [KEY_PLAY]);
    30: MnFullScreen(nil);
    31: ;
    32: Application.QueueAsyncCall(@MediaDialogAsync, 0);
    33: ;
    34: if Screen.ActiveCustomForm = Self then Fail('no dialog') else Expect('Preferences, Pause', psPaused, FMediaBase + 1, [KEY_PLAY]);
    35: Expect('Preferences, Play', psPlaying, FMediaBase + 1, [KEY_PLAY]);
    36: if Screen.ActiveCustomForm <> Self then Screen.ActiveCustomForm.ModalResult := mrCancel;
    37: FMedia.Press(3);           // Record: nothing here answers it
    38: Expect('a button that is not used', psPlaying, FMediaBase + 1, []);
  else
    begin
      FMediaTimer.Enabled := False;
      Say(SysUtils.Format('%d failed', [FMediaFails]));
      FMediaLog.SaveToFile(FMediaFile);
      FreeAndNil(FMediaLog);
      ExitCode := FMediaFails;
      { the close, with a key on its way }
      SendMediaKey(KEY_NEXT);
      SendMediaKey(KEY_PLAY);
      PostMessage(Handle, WM_CLOSE, 0, 0);
    end;
  end;
end;
{$ENDIF}
