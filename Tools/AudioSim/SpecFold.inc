{%MainUnit AudioSim.lpr}
{ ==============================================================================
  AulumicNS tools - SpecFold.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  What the spectrum's tap folds into its bars (AudioSim specfold <file>).
  The file goes through the program's chain (BuildConfig; DSD to PCM, --lpf=0 for DSD without the 30 kHz filter), and the mean of its
  two channels is brought down to 44.1 .. 48 kHz three ways:

    now        every DECIM-th mean of DECIM frames, as TSpectrumTap does
    ref        a long windowed-sinc low-pass (Kaiser, --reftaps per output
               frame, pass band to 20 kHz) before taking every DECIM-th frame
    cand       a short one (--taps per output frame, --beta, --cut in kHz)

  Each is analysed as the display does (TSpectrumAnalyser, sixths of an
  octave, a picture every 2048 samples) and the bands' power is averaged over
  the file. Printed per band from 2 kHz: the three levels in dB and how far
  'now' and 'cand' lie above 'ref'. --secs limits the length (0: whole file).
  ============================================================================}

type
  TFoldFir = record
    Decim, Len: Integer;
    Taps: array of Double;
    Hist: array of Double;     // the newest Len inputs, twice (no wrap in the sum)
    At, Fill: Integer;
  end;

procedure FoldFirInit(var F: TFoldFir; ADecim, ATapsPerOut: Integer; ACutHz, AInRate, ABeta: Double);
var
  I: Integer;
  M, X, W, Fc, Sum: Double;
begin
  F.Decim := ADecim;
  F.Len := ATapsPerOut * ADecim;
  if F.Len < 1 then F.Len := 1;
  SetLength(F.Taps, F.Len);
  SetLength(F.Hist, 2 * F.Len);
  for I := 0 to High(F.Hist) do F.Hist[I] := 0;
  F.At := 0;
  F.Fill := 0;
  Fc := ACutHz / AInRate;
  M := (F.Len - 1) / 2;
  Sum := 0;
  for I := 0 to F.Len - 1 do
  begin
    X := I - M;
    if Abs(X) < 1e-9 then W := 2 * Fc else W := Sin(2 * Pi * Fc * X) / (Pi * X);
    if F.Len > 1 then
      W := W * BesselI0(ABeta * Sqrt(Max(0.0, 1 - Sqr(X / (M + 0.5))))) / BesselI0(ABeta);
    F.Taps[I] := W;
    Sum := Sum + W;
  end;
  for I := 0 to F.Len - 1 do F.Taps[I] := F.Taps[I] / Sum;
end;

{ one input; True with AOut when an output is due }
function FoldFirPush(var F: TFoldFir; V: Double; out AOut: Double): Boolean;
var
  I: Integer;
  S: Double;
begin
  F.Hist[F.At] := V;
  F.Hist[F.At + F.Len] := V;
  Inc(F.At);
  if F.At >= F.Len then F.At := 0;
  Inc(F.Fill);
  Result := F.Fill >= F.Decim;
  AOut := 0;
  if not Result then Exit;
  F.Fill := 0;
  S := 0;
  { Hist[At .. At + Len - 1] runs from the oldest to the newest }
  for I := 0 to F.Len - 1 do S := S + F.Taps[I] * F.Hist[F.At + I];
  AOut := S;
end;

procedure SpecFold(const AFile: string);
const
  HOP = 2048;
var
  C: TPlayThreadConfig;
  Src: TAudioSource;
  InRate, OutRate, Decim, Got, Frames, I, B, Bands, Ch, MaxFrames, Done: Integer;
  Buf: array of LongInt;
  Rate2, V, O, Secs: Double;
  RefF, CandF: TFoldFir;
  Rings: array[0..2] of array of Single;
  Counts: array[0..2] of Integer;
  An: TSpectrumAnalyser;
  Sum: array[0..2] of array of Double;
  Pics: array[0..2] of Integer;
  Fill: Integer;
  Acc: Double;
  FS: TFormatSettings;

  procedure Put(AKind: Integer; AVal: Double);
  var
    K: Integer;
  begin
    Rings[AKind][Counts[AKind]] := AVal;
    Inc(Counts[AKind]);
    if Counts[AKind] = SPECTRUM_N then
    begin
      An.Analyse(@Rings[AKind][0], Rate2);
      for K := 0 to Bands - 1 do
        Sum[AKind][K] := Sum[AKind][K] + Power(10, An.BandDb(K) / 10);
      Inc(Pics[AKind]);
      { the next picture overlaps: keep the newest SPECTRUM_N - HOP }
      Move(Rings[AKind][HOP], Rings[AKind][0], (SPECTRUM_N - HOP) * SizeOf(Single));
      Counts[AKind] := SPECTRUM_N - HOP;
    end;
  end;

  function Db(AKind, ABand: Integer): Double;
  begin
    if Pics[AKind] = 0 then Exit(-200);
    Result := 10 * Log10(Max(1e-30, Sum[AKind][ABand] / Pics[AKind]));
  end;

begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  C := BuildConfig(AFile);
  C.ResamplePCM := False;
  { DSD as PCM: the spectrum never sees a stream sent as DSD }
  C.UseDoP := False;
  Src := CreateSourceFor(C, C.DsdGainDB, nil, AFile, InRate, OutRate);
  if Src = nil then begin WriteLn('FOLD cannot open'); Exit; end;
  try
    Src.SetTargetBitDepth(32);
    if Src.GetBitsPerSample <> 32 then Src := TBitDepthConverterSource.Create(Src, 32);
    Ch := Src.GetChannels;
    OutRate := Src.GetSampleRate;
    Decim := 1;
    while OutRate div (Decim + 1) >= 44100 do Inc(Decim);
    Rate2 := OutRate / Decim;
    WriteLn('FOLD file=', ExtractFileName(AFile), ' rate=', OutRate, ' channels=', Ch, ' decim=', Decim,
      ' analysed_rate=', FormatFloat('0', Rate2, FS));
    FoldFirInit(RefF, Decim, OptInt('reftaps', 256), 20500, OutRate, 12);
    FoldFirInit(CandF, Decim, OptInt('taps', 16), OptFloat('cut', 20) * 1000, OutRate, OptFloat('beta', 7));
    An := TSpectrumAnalyser.Create(6);
    try
      Bands := SPECTRUM_FINE_BANDS;
      for I := 0 to 2 do
      begin
        SetLength(Rings[I], SPECTRUM_N);
        SetLength(Sum[I], Bands);
        for B := 0 to Bands - 1 do Sum[I][B] := 0;
        Counts[I] := 0;
        Pics[I] := 0;
      end;
      Secs := OptFloat('secs', 60);
      if Secs > 0 then MaxFrames := Round(Secs * OutRate) else MaxFrames := MaxInt;
      SetLength(Buf, 8192 * Ch);
      Fill := 0;
      Acc := 0;
      Done := 0;
      repeat
        Got := Src.ReadData(@Buf[0], Length(Buf) * 4);
        if Got <= 0 then Break;
        Frames := Got div (4 * Ch);
        for I := 0 to Frames - 1 do
        begin
          if Ch >= 2 then V := (Buf[I * Ch] + Buf[I * Ch + 1]) * (0.5 / 2147483648.0)
          else V := Buf[I * Ch] / 2147483648.0;
          { now: the plain mean }
          Acc := Acc + V;
          Inc(Fill);
          if Fill >= Decim then
          begin
            Put(0, Acc / Decim);
            Acc := 0;
            Fill := 0;
          end;
          if FoldFirPush(RefF, V, O) then Put(1, O);
          if FoldFirPush(CandF, V, O) then Put(2, O);
        end;
        Inc(Done, Frames);
      until Done >= MaxFrames;
      WriteLn('FOLD pictures=', Pics[0]);
      WriteLn('FOLD band_hz      ref_db   now_db  cand_db   now-ref  cand-ref');
      for B := 0 to Bands - 1 do
        if An.BandHz(B) >= 2000 then
          WriteLn(Format('FOLD %8.0f  %8.1f %8.1f %8.1f  %8.2f  %8.2f', [An.BandHz(B), Db(1, B), Db(0, B), Db(2, B),
            Db(0, B) - Db(1, B), Db(2, B) - Db(1, B)], FS));
    finally
      An.Free;
    end;
  finally
    Src.Free;
  end;
end;

{ What the tap costs the play thread (AudioSim spectapcost): TSpectrumTap.Add
  per frame at the rates of the files, and what that is of one CPU there. }
procedure SpecTapCost;
const
  RATES: array[0..7] of Integer = (44100, 48000, 88200, 96000, 192000, 352800, 705600, 1411200);
  FRAMES = 1 shl 22;
var
  Tap: TSpectrumTap;
  R, I, Pass: Integer;
  T0, Best: Int64;
  Ns: Double;
  FS: TFormatSettings;
  V: array of Double;
  Plain: array of Single;
begin
  Plain := nil;
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  V := nil;
  SetLength(V, FRAMES);
  for I := 0 to FRAMES - 1 do V[I] := Sin(I * 0.001) * 0.5;
  for R := 0 to High(RATES) do
  begin
    Tap := TSpectrumTap.Create;
    try
      Tap.SetStreamRate(RATES[R]);
      Best := High(Int64);
      for Pass := 1 to 5 do
      begin
        T0 := NowUs;
        for I := 0 to FRAMES - 1 do Tap.Add(V[I]);
        if NowUs - T0 < Best then Best := NowUs - T0;
      end;
      Ns := Best * 1000.0 / FRAMES;
      WriteLn(Format('SPECTAP rate=%d ns_per_frame=%.2f cpu_percent=%.3f', [RATES[R], Ns, Ns * RATES[R] * 1e-7], FS));
    finally
      Tap.Free;
    end;
  end;
  { the same stores into a plain array, for comparison }
  SetLength(Plain, 131072);
  Best := High(Int64);
  for Pass := 1 to 5 do
  begin
    T0 := NowUs;
    for I := 0 to FRAMES - 1 do Plain[I and 131071] := V[I];
    if NowUs - T0 < Best then Best := NowUs - T0;
  end;
  WriteLn(Format('SPECTAP plain_store ns_per_frame=%.2f', [Best * 1000.0 / FRAMES], FS));
end;
