unit ALDeemphSource;

{$mode objfpc}{$H+}

{ ==============================================================================
  AulumicNS - ALDeemphSource
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  De-emphasis as a stage of the source chain: the samples of a PCM source
  that was recorded with pre-emphasis, through the filter of AuDeemphasis.
  It stands behind the file source (behind the cut of a cue track and the
  mix to stereo) and in front of the resampler, so everything after it sees
  the recording as it was meant to sound.

  It takes 16, 24 or 32 bit and hands out 32 bit, so the filtered samples
  keep their fractions; rate and channels are the source's. The filter
  never raises a level, but a peak may come out a hair above the highest
  one that went in, so the samples are limited to full scale before they
  are rounded.

  The filter's memory. A seek clears it (what it held belongs to another
  place of the music; the first samples after it settle within a
  millisecond). A track that follows without a break takes the memory of
  the track before (PrepareGapless), so the tracks of an album that are
  played one after the other come out as one run of samples.
  =============================================================================}

interface

uses
  ALReaders, ALAudioTypes, AuDeemphasis;

type
  TDeemphasisSource = class(TAudioSource)
  private
    FBase: TAudioSource;
    FFilter: TDeemphasis;
    FChannels: Integer;
    FTemp: array of Byte;
    // bytes at the start of FTemp that the base handed out behind its last
    // whole frame: the beginning of the next frame
    FCarry: Integer;
    FWork: array of Double;
  public
    // Owns ABase from its first statement on
    constructor Create(ABase: TAudioSource);
    destructor Destroy; override;
    function GetSampleRate: cardinal; override;
    function GetChannels: word; override;
    function GetBitsPerSample: word; override;
    function GetProgress: double; override;
    function GetDuration: double; override;
    function ReadData(Buffer: Pointer; BytesToRead: integer): integer; override;
    procedure Seek(Percent: double); override;
    procedure PrepareGapless(Previous: TAudioSource); override;
    procedure SetDSDGain(GainDB: double); override;
    procedure SetTargetBitDepth(Bits: word); override;
    function CheckClipping: boolean; override;
    function FindLayer(AClass: TClass): TAudioSource; override;
    function ChannelRoles: TChannelRoles; override;
    // The bit depth of the wrapped source
    function SourceBits: Integer;
  end;

// ASource plays through a de-emphasis stage; ASourceBits: the bit depth of
// what that stage reads (0 without one)
function DeemphasisOf(ASource: TAudioSource; out ASourceBits: Integer): Boolean;

implementation

const
  TEMP_FRAMES = 8192;
  FULL_SCALE_MAX = 2147483647.0;
  FULL_SCALE_MIN = -2147483648.0;

function DeemphasisOf(ASource: TAudioSource; out ASourceBits: Integer): Boolean;
var
  L: TAudioSource;
begin
  ASourceBits := 0;
  Result := False;
  if ASource = nil then Exit;
  L := ASource.FindLayer(TDeemphasisSource);
  if L = nil then Exit;
  ASourceBits := TDeemphasisSource(L).SourceBits;
  Result := True;
end;

constructor TDeemphasisSource.Create(ABase: TAudioSource);
begin
  inherited Create;
  FBase := ABase;
  FChannels := ABase.GetChannels;
  FFilter := TDeemphasis.Create(ABase.GetSampleRate, FChannels);
  // (the filter keeps as many channels as it has room for; a source with
  // more is not wrapped by the factory)
  FChannels := FFilter.Channels;
  SetLength(FTemp, (TEMP_FRAMES + 1) * FChannels * 4);
  SetLength(FWork, TEMP_FRAMES * FChannels);
end;

destructor TDeemphasisSource.Destroy;
begin
  FFilter.Free;
  FBase.Free;
  inherited;
end;

function TDeemphasisSource.GetSampleRate: cardinal;
begin
  Result := FBase.GetSampleRate;
end;

function TDeemphasisSource.GetChannels: word;
begin
  Result := FBase.GetChannels;
end;

function TDeemphasisSource.GetBitsPerSample: word;
begin
  Result := 32;
end;

function TDeemphasisSource.SourceBits: Integer;
begin
  Result := FBase.GetBitsPerSample;
end;

function TDeemphasisSource.GetProgress: double;
begin
  Result := FBase.GetProgress;
end;

function TDeemphasisSource.GetDuration: double;
begin
  Result := FBase.GetDuration;
end;

procedure TDeemphasisSource.Seek(Percent: double);
begin
  FBase.Seek(Percent);
  FFilter.Reset;
  FCarry := 0;
end;

procedure TDeemphasisSource.PrepareGapless(Previous: TAudioSource);
var
  Prev: TAudioSource;
begin
  if Assigned(Previous) then
  begin
    Prev := Previous.FindLayer(TDeemphasisSource);
    if Assigned(Prev) then
      FFilter.TakeMemoryOf(TDeemphasisSource(Prev).FFilter);
  end;
  FBase.PrepareGapless(Previous);
end;

procedure TDeemphasisSource.SetDSDGain(GainDB: double);
begin
  FBase.SetDSDGain(GainDB);
end;

procedure TDeemphasisSource.SetTargetBitDepth(Bits: word);
begin
  inherited SetTargetBitDepth(Bits);
  FBase.SetTargetBitDepth(Bits);
end;

{ a sample the filter took above full scale and limited, or one the base
  limited }
function TDeemphasisSource.CheckClipping: boolean;
begin
  Result := FBase.CheckClipping or FClipped;
  FClipped := False;
end;

function TDeemphasisSource.FindLayer(AClass: TClass): TAudioSource;
begin
  if Self is AClass then
    Result := Self
  else
    Result := FBase.FindLayer(AClass);
end;

function TDeemphasisSource.ChannelRoles: TChannelRoles;
begin
  Result := FBase.ChannelRoles;
end;

function TDeemphasisSource.ReadData(Buffer: Pointer; BytesToRead: integer): integer;
var
  InBytes, InFrame, Wanted, Done, Chunk, Got, Frames, Count, I, Total: Integer;
  PIn: PByte;
  POut: PInteger;
  V: Double;
begin
  Result := 0;
  if (Buffer = nil) or (BytesToRead <= 0) then Exit;
  InBytes := FBase.GetBitsPerSample div 8;
  if (InBytes < 2) or (InBytes > 4) or (FBase.GetChannels <> FChannels) then Exit;
  InFrame := InBytes * FChannels;
  Wanted := BytesToRead div (4 * FChannels);
  Done := 0;
  POut := PInteger(Buffer);
  while Done < Wanted do
  begin
    Chunk := Wanted - Done;
    if Chunk > TEMP_FRAMES then Chunk := TEMP_FRAMES;
    { a base may hand out a frame in two reads: its first bytes wait in front }
    if FCarry >= InFrame then FCarry := 0;
    Got := FBase.ReadData(@FTemp[FCarry], Chunk * InFrame - FCarry);
    if Got <= 0 then Break;
    Total := FCarry + Got;
    Frames := Total div InFrame;
    FCarry := Total - Frames * InFrame;
    if Frames <= 0 then Continue;
    Count := Frames * FChannels;
    // to the scale of 32 bits
    PIn := @FTemp[0];
    case InBytes of
      2:
        for I := 0 to Count - 1 do
        begin
          FWork[I] := PSmallInt(PIn)^ * 65536.0;
          Inc(PIn, 2);
        end;
      3:
        for I := 0 to Count - 1 do
        begin
          FWork[I] := (Integer(PIn[0]) or (Integer(PIn[1]) shl 8) or (Integer(ShortInt(PIn[2])) shl 16)) * 256.0;
          Inc(PIn, 3);
        end;
    else
      for I := 0 to Count - 1 do
      begin
        FWork[I] := PInteger(PIn)^;
        Inc(PIn, 4);
      end;
    end;
    FFilter.Process(@FWork[0], Frames);
    for I := 0 to Count - 1 do
    begin
      V := FWork[I];
      if V > FULL_SCALE_MAX then
      begin
        V := FULL_SCALE_MAX;
        FClipped := True;
      end
      else if V < FULL_SCALE_MIN then
      begin
        V := FULL_SCALE_MIN;
        FClipped := True;
      end;
      POut^ := Round(V);
      Inc(POut);
    end;
    { the bytes behind the last whole frame go to the front }
    if FCarry > 0 then Move(FTemp[Frames * InFrame], FTemp[0], FCarry);
    Inc(Done, Frames);
    if Total < Chunk * InFrame then Break;
  end;
  Result := Done * 4 * FChannels;
end;

end.
