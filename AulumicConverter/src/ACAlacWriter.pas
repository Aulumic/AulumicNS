unit ACAlacWriter;

{ ==============================================================================
  Aulumic Converter - ACAlacWriter
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The writer of Apple Lossless files (.m4a): the encoder, and the MP4 file
  around its packets. 16 and 24 bit, one or two channels.

  The encoder, written after the published format. A packet holds 4096
  samples of every channel (the last one fewer). Two channels may be stored as
  a weighted sum and their difference (five weights are tried on the start of
  the packet). Each of the two is predicted by a short filter that follows the
  signal, of 4 or 8 places (both are run, the shorter result is kept), and
  what is left is written with an adaptive Golomb-Rice code that has a short
  form for runs of zeros. The low byte of 24-bit samples lies uncoded in front.
  A packet that would come out longer than its samples is stored as they are.
  The filter of a packet starts with the weights the packet before ended with,
  and they are written into it: every packet can be decoded by itself.

  The arithmetic wraps at 32 bit exactly as the decoder's does; the routines
  that need it have their range checks off, and nothing in them indexes by a
  number that comes from a file.

  The file: 'ftyp', the packets in 'mdat', and behind them 'moov' with the
  tables and the tags, so nothing is laid out before the sound is known. Eight
  bytes of a 'free' box in front of 'mdat' become its 64-bit size when the
  sound passes 4 GB. The times in the file are zero: the same sound gives the
  same bytes.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ACWriters;

const
  ALAC_PACKET_FRAMES = 4096;

type
  { The weights of one predictor }
  TAlacCoefs = array[0..7] of SmallInt;

  { TAlacWriter }

  TAlacWriter = class(TPcmWriter)
  private
    FStart: Int64;                 // where the file begins in the stream it is given
    { the sound not yet in a packet }
    FPending: array of Byte;
    FPendingBytes: Integer;
    { the packet being made: the channels, the low bytes, sum and difference }
    FLeft, FRight: array of Integer;
    FLow: array of Byte;
    FMix: array[0..1] of array of Integer;
    { what the predictor left of it: per channel and filter length }
    FRest: array[0..1, 0..1] of array of Integer;
    FTrial: array of Integer;
    { the weights the packet before ended with }
    FCoefs: array[0..1, 0..1] of TAlacCoefs;
    { the bits of the packet }
    FOut: array of Byte;
    FOutLen: Integer;
    FAcc: QWord;
    FAccBits: Integer;
    { the tables of the file }
    FSizes: array of Cardinal;
    FPackets: Integer;
    FChunks: array of Int64;
    FChunkCount: Integer;
    FFrames: Int64;
    FLastFrames: Integer;
    FMaxPacket: Cardinal;
    FSound: Int64;                 // bytes of packets
    FTagList: TBytes;
    procedure PutBits(AValue: Cardinal; ABits: Integer);
    procedure FlushBits;
    function Code(AIn: PInteger; ACount, ABits: Integer; AWrite: Boolean): Int64;
    procedure Mix(ACount, ARes: Integer);
    procedure Prepare(ABuf: PByte; ACount: Integer);
    procedure EncodePacket(ABuf: PByte; ACount: Integer);
    procedure StorePacket(ACount: Integer);
    function CookieBytes: TBytes;
    function Description: TMemoryStream;
  protected
    function BitsAllowed(ABits: Integer): Boolean; override;
    procedure WriteHeader; override;
    procedure WriteSound(ABuf: PByte; ABytes: Integer); override;
    procedure FinishFile; override;
  public
    { AStream must allow going back }
    constructor Create(AStream: TStream; ARate, AChannels, ABits: Integer);
    { The entries of the file's tag list, one after the other, each with its
      box header }
    procedure SetTagList(const AEntries: TBytes);
    { a file of this kind takes no ID3v2 tag }
    procedure SetId3Tag(const ATag: TBytes); override;
    property PacketCount: Integer read FPackets;
  end;

var
  { From how much sound on 'mdat' gets a 64-bit size, and the packets a
    32-bit table of positions. A variable, so a test can try the large form
    with a small file. }
  AlacPlainLimit: Int64 = Int64($FFFFFFFF) - 65536;

implementation

const
  ID_SCE = 0;                      // an element of one channel
  ID_CPE = 1;                      // a channel pair
  ID_END = 7;

  { the adaptive Golomb-Rice code; the first three also stand in the settings
    the file gives its decoder }
  PB = 40;                         // how fast the mean follows the values
  MB = 10;                         // the mean a packet begins with
  KB = 14;                         // the most bits of a remainder
  MAX_RUN = 255;
  QBSHIFT = 9;
  QB = 1 shl QBSHIFT;
  MMULSHIFT = 2;
  MDENSHIFT = QBSHIFT - MMULSHIFT - 1;
  MOFF = 1 shl (MDENSHIFT - 2);
  BITOFF = 24;
  MAX_PREFIX = 9;
  RUN_BITS = 16;
  MEAN_CLAMP = $FFFF;

  DEN_SHIFT = 9;                   // the weights are parts of 512
  PB_FACTOR = 4;                   // PB as the settings say it
  MIX_BITS = 2;                    // the weights of the sum are quarters
  ORDERS: array[0..1] of Integer = (4, 8);
  { the weights of a filter that has seen nothing yet }
  START_COEFS: array[0..2] of SmallInt = (1216, -928, -64);

  FTYP_BYTES = 28;
  MDAT_AT = FTYP_BYTES + 8;        // behind 'ftyp' and the eight bytes of 'free'
  SOUND_AT = MDAT_AT + 8;
  CHUNK_PACKETS = 10;

  ERR_ALAC_FORMAT = 'A format no Apple Lossless file can be written in.';
  ERR_ALAC_ID3 = 'An Apple Lossless file takes no ID3 tag.';
  ERR_ALAC_EMPTY = 'An Apple Lossless file needs sound.';
  ERR_ALAC_BITS = 'Apple Lossless: a packet came out longer than its room.';

function Lead(AValue: Cardinal): Integer; inline;
begin
  if AValue = 0 then Result := 32
  else Result := 31 - Integer(BsrDWord(AValue));
end;

{$push}{$R-}{$Q-}
{ What a filter of AOrder places leaves of ACount values. ACoefs follow the
  signal: they come in as the packet tells them to the decoder and go out as
  they are behind the last value. Mirrors the decoder's step for step. }
procedure Predict(AIn, AOut: PInteger; ACount: Integer; var ACoefs: TAlacCoefs; AOrder, ABits: Integer);
var
  C: PSmallInt;
  P: PInteger;
  J, K, Top, Sum, Del, Rest, Dd, Up: Integer;
begin
  Up := 32 - ABits;
  C := @ACoefs[0];
  AOut[0] := AIn[0];
  J := 1;
  { until the filter has enough behind it: the difference to the one before }
  while (J <= AOrder) and (J < ACount) do
  begin
    AOut[J] := SarLongint((AIn[J] - AIn[J - 1]) shl Up, Up);
    Inc(J);
  end;
  while J < ACount do
  begin
    P := AIn + J - 1;
    Top := P[-AOrder];
    if AOrder = 8 then
      Sum := C[0] * (P[0] - Top) + C[1] * (P[-1] - Top) + C[2] * (P[-2] - Top) + C[3] * (P[-3] - Top) +
        C[4] * (P[-4] - Top) + C[5] * (P[-5] - Top) + C[6] * (P[-6] - Top) + C[7] * (P[-7] - Top)
    else
      Sum := C[0] * (P[0] - Top) + C[1] * (P[-1] - Top) + C[2] * (P[-2] - Top) + C[3] * (P[-3] - Top);
    Del := AIn[J] - Top - SarLongint(Sum + 1 shl (DEN_SHIFT - 1), DEN_SHIFT);
    Del := SarLongint(Del shl Up, Up);
    AOut[J] := Del;
    { the weights move by one each, the oldest value's first, until what they
      change is as much as the prediction was off }
    if Del > 0 then
    begin
      Rest := Del;
      K := AOrder - 1;
      while K >= 0 do
      begin
        Dd := Top - P[-K];
        if Dd > 0 then
        begin
          Dec(C[K]);
          Rest := Rest - (AOrder - K) * SarLongint(Dd, DEN_SHIFT);
        end
        else if Dd < 0 then
        begin
          Inc(C[K]);
          Rest := Rest - (AOrder - K) * SarLongint(-Dd, DEN_SHIFT);
        end;
        if Rest <= 0 then Break;
        Dec(K);
      end;
    end
    else if Del < 0 then
    begin
      Rest := Del;
      K := AOrder - 1;
      while K >= 0 do
      begin
        Dd := Top - P[-K];
        if Dd > 0 then
        begin
          Inc(C[K]);
          Rest := Rest - (AOrder - K) * SarLongint(-Dd, DEN_SHIFT);
        end
        else if Dd < 0 then
        begin
          Dec(C[K]);
          Rest := Rest - (AOrder - K) * SarLongint(Dd, DEN_SHIFT);
        end;
        if Rest >= 0 then Break;
        Dec(K);
      end;
    end;
    Inc(J);
  end;
end;
{$pop}

{ TAlacWriter }

constructor TAlacWriter.Create(AStream: TStream; ARate, AChannels, ABits: Integer);
var
  C, K, I: Integer;
begin
  if (AChannels < 1) or (AChannels > 2) then raise EWriterError.Create(ERR_ALAC_FORMAT);
  FStart := AStream.Position;
  SetLength(FPending, ALAC_PACKET_FRAMES * AChannels * (ABits div 8));
  SetLength(FLeft, ALAC_PACKET_FRAMES);
  SetLength(FRight, ALAC_PACKET_FRAMES);
  SetLength(FLow, ALAC_PACKET_FRAMES * AChannels);
  SetLength(FTrial, ALAC_PACKET_FRAMES);
  for C := 0 to 1 do
  begin
    SetLength(FMix[C], ALAC_PACKET_FRAMES);
    for K := 0 to High(ORDERS) do
    begin
      SetLength(FRest[C, K], ALAC_PACKET_FRAMES);
      for I := 0 to High(TAlacCoefs) do
        if I <= High(START_COEFS) then FCoefs[C, K][I] := START_COEFS[I] else FCoefs[C, K][I] := 0;
    end;
  end;
  { a packet is never longer than its samples and its head }
  SetLength(FOut, ALAC_PACKET_FRAMES * AChannels * (ABits div 8) + 64);
  inherited Create(AStream, ARate, AChannels, ABits, 0);
end;

function TAlacWriter.BitsAllowed(ABits: Integer): Boolean;
begin
  Result := (ABits = 16) or (ABits = 24);
end;

procedure TAlacWriter.SetId3Tag(const ATag: TBytes);
begin
  if Length(ATag) > 0 then raise EWriterError.Create(ERR_ALAC_ID3);
end;

procedure TAlacWriter.SetTagList(const AEntries: TBytes);
begin
  FTagList := AEntries;
end;

{ The lowest ABits (up to 32) bits of AValue }
procedure TAlacWriter.PutBits(AValue: Cardinal; ABits: Integer);
begin
  if ABits <= 0 then Exit;
  if ABits < 32 then AValue := AValue and ((Cardinal(1) shl ABits) - 1);
  FAcc := (FAcc shl ABits) or AValue;
  Inc(FAccBits, ABits);
  while FAccBits >= 8 do
  begin
    if FOutLen >= Length(FOut) then raise EWriterError.Create(ERR_ALAC_BITS);
    Dec(FAccBits, 8);
    FOut[FOutLen] := Byte((FAcc shr FAccBits) and $FF);
    Inc(FOutLen);
  end;
  { what is written is taken away: the bits left are fewer than eight }
  FAcc := FAcc and ((QWord(1) shl FAccBits) - 1);
end;

procedure TAlacWriter.FlushBits;
begin
  if FAccBits > 0 then PutBits(0, 8 - FAccBits);
end;

{ The code of ACount values: its length in bits, and with AWrite the bits.
  ABits: the width of a value that is stored uncoded. }
{$push}{$R-}{$Q-}
function TAlacWriter.Code(AIn: PInteger; ACount, ABits: Integer; AWrite: Boolean): Int64;
var
  C, K, Zeros: Integer;
  Mean, M, N, ZMode: Cardinal;

  { a run of ones and a zero for the whole part, then the rest in ABase bits:
    one bit less for 0 }
  procedure Put(ABase: Integer; AUncoded: Integer; AValue: Cardinal); inline;
  var
    Divisor: Cardinal;
    Pre, Rest: Integer;
  begin
    Divisor := (Cardinal(1) shl ABase) - 1;
    if AValue >= Divisor * MAX_PREFIX then
    begin
      Inc(Result, MAX_PREFIX + AUncoded);
      if AWrite then
      begin
        PutBits((1 shl MAX_PREFIX) - 1, MAX_PREFIX);
        PutBits(AValue, AUncoded);
      end;
    end
    else
    begin
      Pre := AValue div Divisor;
      Rest := AValue - Cardinal(Pre) * Divisor;
      if Rest = 0 then
      begin
        Inc(Result, Pre + ABase);
        if AWrite then PutBits(((Cardinal(1) shl Pre) - 1) shl ABase, Pre + ABase);
      end
      else
      begin
        Inc(Result, Pre + 1 + ABase);
        if AWrite then PutBits((((Cardinal(1) shl Pre) - 1) shl (ABase + 1)) or Cardinal(Rest + 1), Pre + 1 + ABase);
      end;
    end;
  end;

begin
  Result := 0;
  Mean := MB;
  ZMode := 0;
  C := 0;
  while C < ACount do
  begin
    M := Mean shr QBSHIFT;
    K := 31 - Lead(M + 3);
    if K > KB then K := KB;
    { the sign in the lowest bit; behind a run of zeros the value is not zero
      and counts one less }
    if AIn[C] < 0 then N := (Cardinal(-AIn[C]) shl 1) - 1 - ZMode
    else N := (Cardinal(AIn[C]) shl 1) - ZMode;
    Inc(C);
    Put(K, ABits, N);
    { Decoders differ on this one value behind a run of zeros: some follow the
      rule below, others compare N + 1 with the clamp and lose their way in
      the rest of the packet. A code that needs it is never chosen. }
    if (ZMode = 1) and (N = MEAN_CLAMP) and not AWrite then Exit(High(Int64) div 8);
    Mean := PB * (N + ZMode) + Mean - ((PB * Mean) shr QBSHIFT);
    if N > MEAN_CLAMP then Mean := MEAN_CLAMP;
    ZMode := 0;
    { a small mean: how many zeros follow }
    if ((Mean shl MMULSHIFT) < QB) and (C < ACount) then
    begin
      ZMode := 1;
      Zeros := 0;
      while (C < ACount) and (AIn[C] = 0) do
      begin
        Inc(C);
        Inc(Zeros);
      end;
      K := Lead(Mean) - BITOFF + Integer((Mean + MOFF) shr MDENSHIFT);
      Put(K, RUN_BITS, Zeros);
      Mean := 0;
    end;
  end;
end;

{ Sum and difference of the first ACount samples, with ARes quarters of the
  left channel in the sum; 0: the channels as they are }
procedure TAlacWriter.Mix(ACount, ARes: Integer);
var
  I: Integer;
  L, R, U, V: PInteger;
begin
  L := @FLeft[0];
  R := @FRight[0];
  U := @FMix[0][0];
  V := @FMix[1][0];
  if ARes = 0 then
  begin
    Move(L^, U^, ACount * SizeOf(Integer));
    Move(R^, V^, ACount * SizeOf(Integer));
  end
  else
    for I := 0 to ACount - 1 do
    begin
      U[I] := SarLongint(ARes * L[I] + ((1 shl MIX_BITS) - ARes) * R[I], MIX_BITS);
      V[I] := L[I] - R[I];
    end;
end;

{ The samples of a packet by channel; of 24 bit the low byte by itself }
procedure TAlacWriter.Prepare(ABuf: PByte; ACount: Integer);
var
  I: Integer;
  S: PSmallInt;
begin
  if FBits = 16 then
  begin
    S := PSmallInt(ABuf);
    for I := 0 to ACount - 1 do
    begin
      FLeft[I] := S^;
      Inc(S);
      if FChannels = 2 then
      begin
        FRight[I] := S^;
        Inc(S);
      end;
    end;
  end
  else
    for I := 0 to ACount - 1 do
    begin
      FLow[I * FChannels] := ABuf[0];
      FLeft[I] := PSmallInt(ABuf + 1)^;
      Inc(ABuf, 3);
      if FChannels = 2 then
      begin
        FLow[I * 2 + 1] := ABuf[0];
        FRight[I] := PSmallInt(ABuf + 1)^;
        Inc(ABuf, 3);
      end;
    end;
end;
{$pop}

procedure TAlacWriter.EncodePacket(ABuf: PByte; ACount: Integer);
var
  Bits, Shifted, Res, BestRes, Trial, C, K, I, ByteCount: Integer;
  Size, Best, Total, Plain: Int64;
  Now_: TAlacCoefs;
  Started: array[0..1, 0..1] of TAlacCoefs;
  Order: array[0..1] of Integer = (0, 0);
begin
  FOutLen := 0;
  FAcc := 0;
  FAccBits := 0;
  Prepare(ABuf, ACount);
  if FBits = 24 then Shifted := 1 else Shifted := 0;
  Bits := FBits - Shifted * 8 + FChannels - 1;

  { the weight of the sum: tried on the first part of the packet }
  BestRes := 0;
  if FChannels = 2 then
  begin
    Trial := (ACount + 3) div 4;
    Best := High(Int64);
    for Res := 0 to 1 shl MIX_BITS do
    begin
      Mix(Trial, Res);
      Size := 0;
      for C := 0 to 1 do
      begin
        Now_ := FCoefs[C, 1];
        Predict(@FMix[C][0], @FTrial[0], Trial, Now_, ORDERS[1], Bits);
        Inc(Size, Code(@FTrial[0], Trial, Bits, False));
      end;
      if Size < Best then
      begin
        Best := Size;
        BestRes := Res;
      end;
    end;
    Mix(ACount, BestRes);
  end
  else
    Move(FLeft[0], FMix[0][0], ACount * SizeOf(Integer));

  { the length of the filter, for each channel by itself }
  Started := FCoefs;
  Total := 0;
  for C := 0 to FChannels - 1 do
  begin
    Best := High(Int64);
    for K := 0 to High(ORDERS) do
    begin
      Predict(@FMix[C][0], @FRest[C, K][0], ACount, FCoefs[C, K], ORDERS[K], Bits);
      Size := 16 * ORDERS[K] + Code(@FRest[C, K][0], ACount, Bits, False);
      if Size < Best then
      begin
        Best := Size;
        Order[C] := K;
      end;
    end;
    Inc(Total, Best + 16);
  end;
  Inc(Total, 16 + Int64(Shifted) * 8 * FChannels * ACount);
  Plain := Int64(FBits) * FChannels * ACount;

  if FChannels = 2 then PutBits(ID_CPE, 3) else PutBits(ID_SCE, 3);
  PutBits(0, 4);
  PutBits(0, 12);
  if ACount <> ALAC_PACKET_FRAMES then PutBits(1, 1) else PutBits(0, 1);
  if Total < Plain then
  begin
    PutBits(Shifted, 2);
    PutBits(0, 1);
    if ACount <> ALAC_PACKET_FRAMES then PutBits(ACount, 32);
    if BestRes = 0 then PutBits(0, 8) else PutBits(MIX_BITS, 8);
    PutBits(BestRes, 8);
    for C := 0 to FChannels - 1 do
    begin
      K := Order[C];
      PutBits(DEN_SHIFT, 8);
      PutBits((PB_FACTOR shl 5) or ORDERS[K], 8);
      for I := 0 to ORDERS[K] - 1 do
        PutBits(Word(Started[C, K][I]), 16);
    end;
    if Shifted > 0 then
      for I := 0 to ACount * FChannels - 1 do
        PutBits(FLow[I], 8);
    for C := 0 to FChannels - 1 do
      Code(@FRest[C, Order[C]][0], ACount, Bits, True);
  end
  else
  begin
    { as it is }
    PutBits(0, 2);
    PutBits(1, 1);
    if ACount <> ALAC_PACKET_FRAMES then PutBits(ACount, 32);
    ByteCount := FBits div 8;
    for I := 0 to ACount * FChannels - 1 do
    begin
      for K := ByteCount - 1 downto 0 do
        PutBits(ABuf[K], 8);
      Inc(ABuf, ByteCount);
    end;
  end;
  PutBits(ID_END, 3);
  FlushBits;
  StorePacket(ACount);
end;

procedure TAlacWriter.StorePacket(ACount: Integer);
begin
  if FPackets = Length(FSizes) then SetLength(FSizes, FPackets + FPackets div 2 + 1024);
  if FPackets mod CHUNK_PACKETS = 0 then
  begin
    if FChunkCount = Length(FChunks) then SetLength(FChunks, FChunkCount + FChunkCount div 2 + 128);
    FChunks[FChunkCount] := SOUND_AT + FSound;
    Inc(FChunkCount);
  end;
  FSizes[FPackets] := FOutLen;
  Inc(FPackets);
  if Cardinal(FOutLen) > FMaxPacket then FMaxPacket := FOutLen;
  Put(FOut[0], FOutLen);
  Inc(FSound, FOutLen);
  Inc(FFrames, ACount);
  FLastFrames := ACount;
end;

procedure TAlacWriter.WriteHeader;
begin
  PutBE32(FTYP_BYTES);
  PutTag('ftyp');
  PutTag('M4A ');
  PutBE32(512);
  PutTag('M4A ');
  PutTag('mp42');
  PutTag('isom');
  PutBE32(8);
  PutTag('free');
  PutBE32(8);
  PutTag('mdat');
end;

procedure TAlacWriter.WriteSound(ABuf: PByte; ABytes: Integer);
var
  N, Whole: Integer;
begin
  Whole := Length(FPending);
  while ABytes > 0 do
  begin
    if (FPendingBytes = 0) and (ABytes >= Whole) then
    begin
      EncodePacket(ABuf, ALAC_PACKET_FRAMES);
      N := Whole;
    end
    else
    begin
      N := Whole - FPendingBytes;
      if N > ABytes then N := ABytes;
      Move(ABuf^, FPending[FPendingBytes], N);
      Inc(FPendingBytes, N);
      if FPendingBytes = Whole then
      begin
        FPendingBytes := 0;
        EncodePacket(@FPending[0], ALAC_PACKET_FRAMES);
      end;
    end;
    Inc(ABuf, N);
    Dec(ABytes, N);
  end;
end;

{ The settings a decoder is given }
function TAlacWriter.CookieBytes: TBytes;

  procedure Set32(AAt: Integer; AValue: Cardinal);
  begin
    Result[AAt] := Byte(AValue shr 24);
    Result[AAt + 1] := Byte((AValue shr 16) and $FF);
    Result[AAt + 2] := Byte((AValue shr 8) and $FF);
    Result[AAt + 3] := Byte(AValue and $FF);
  end;

var
  Rate: Int64;
begin
  Result := nil;
  SetLength(Result, 24);
  Set32(0, ALAC_PACKET_FRAMES);
  Result[4] := 0;
  Result[5] := FBits;
  Result[6] := PB;
  Result[7] := MB;
  Result[8] := KB;
  Result[9] := FChannels;
  Result[10] := MAX_RUN shr 8;
  Result[11] := MAX_RUN and $FF;
  Set32(12, FMaxPacket);
  Rate := Round(FSound * 8.0 * FRate / FFrames);
  if Rate > High(Cardinal) then Rate := 0;
  Set32(16, Cardinal(Rate));
  Set32(20, FRate);
end;

{ 'moov': what the file is, where each packet lies, the tags }
function TAlacWriter.Description: TMemoryStream;
var
  S: TMemoryStream;
  Open: array[0..15] of Int64;
  Depth, I, Version: Integer;
  Cookie: TBytes;
  Entries: Cardinal;

  procedure W16(V: Word);
  begin
    V := NtoBE(V);
    S.WriteBuffer(V, 2);
  end;

  procedure W32(V: Cardinal);
  begin
    V := NtoBE(V);
    S.WriteBuffer(V, 4);
  end;

  procedure W64(V: QWord);
  begin
    V := NtoBE(V);
    S.WriteBuffer(V, 8);
  end;

  procedure Text(const T: AnsiString);
  begin
    S.WriteBuffer(T[1], Length(T));
  end;

  procedure Zeros(ACount: Integer);
  var
    Z: Integer;
  begin
    for Z := 1 to ACount do S.WriteByte(0);
  end;

  procedure Start(const AType: AnsiString);
  begin
    Open[Depth] := S.Position;
    Inc(Depth);
    W32(0);
    Text(AType);
  end;

  { a box with a version and flags }
  procedure StartFull(const AType: AnsiString; AVersion, AFlags: Cardinal);
  begin
    Start(AType);
    W32((AVersion shl 24) or AFlags);
  end;

  procedure Stop;
  var
    Here: Int64;
  begin
    Dec(Depth);
    Here := S.Position;
    S.Position := Open[Depth];
    W32(Cardinal(Here - Open[Depth]));
    S.Position := Here;
  end;

  { two times (not told) and what stands between them and the length }
  procedure Times(AWithId, AWithScale: Boolean);
  begin
    if Version = 1 then Zeros(16) else Zeros(8);
    if AWithId then
    begin
      W32(1);
      W32(0);
    end;
    if AWithScale then W32(FRate);
    if Version = 1 then W64(FFrames) else W32(FFrames);
  end;

  procedure Matrix;
  begin
    W32($10000); Zeros(12);
    W32($10000); Zeros(12);
    W32($40000000);
  end;

begin
  Result := TMemoryStream.Create;
  S := Result;
  try
    Depth := 0;
    if FFrames > High(Cardinal) then Version := 1 else Version := 0;
    Start('moov');
      StartFull('mvhd', Version, 0);
        Times(False, True);
        W32($10000);               // plays at its own speed
        W16($100);                 // and level
        Zeros(10);
        Matrix;
        Zeros(24);
        W32(2);                    // the number a next track would have
      Stop;
      Start('trak');
        StartFull('tkhd', Version, 3);
          Times(True, False);
          Zeros(8);
          W16(0);
          W16(0);
          W16($100);
          W16(0);
          Matrix;
          Zeros(8);
        Stop;
        Start('mdia');
          StartFull('mdhd', Version, 0);
            Times(False, True);
            W16($55C4);            // no language
            W16(0);
          Stop;
          StartFull('hdlr', 0, 0);
            W32(0);
            Text('soun');
            Zeros(12);
            Text('SoundHandler');
            S.WriteByte(0);
          Stop;
          Start('minf');
            StartFull('smhd', 0, 0);
              W32(0);
            Stop;
            Start('dinf');
              StartFull('dref', 0, 0);
                W32(1);
                StartFull('url ', 0, 1);   // the sound is in this file
                Stop;
              Stop;
            Stop;
            Start('stbl');
              StartFull('stsd', 0, 0);
                W32(1);
                Start('alac');
                  Zeros(6);
                  W16(1);
                  Zeros(8);
                  W16(FChannels);
                  W16(FBits);
                  W32(0);
                  { a rate above 65535 does not fit here; the decoder's
                    settings name it }
                  if FRate > 65535 then W32(0) else W32(Cardinal(FRate) shl 16);
                  StartFull('alac', 0, 0);
                    Cookie := CookieBytes;
                    S.WriteBuffer(Cookie[0], Length(Cookie));
                  Stop;
                Stop;
              Stop;
              StartFull('stts', 0, 0);
                if (FPackets = 1) or (FLastFrames = ALAC_PACKET_FRAMES) then
                begin
                  W32(1);
                  W32(FPackets);
                  W32(FLastFrames);
                end
                else
                begin
                  W32(2);
                  W32(FPackets - 1);
                  W32(ALAC_PACKET_FRAMES);
                  W32(1);
                  W32(FLastFrames);
                end;
              Stop;
              StartFull('stsc', 0, 0);
                if (FChunkCount = 1) or (FPackets mod CHUNK_PACKETS = 0) then Entries := 1 else Entries := 2;
                W32(Entries);
                W32(1);
                if FChunkCount = 1 then W32(FPackets) else W32(CHUNK_PACKETS);
                W32(1);
                if Entries = 2 then
                begin
                  W32(FChunkCount);
                  W32(FPackets mod CHUNK_PACKETS);
                  W32(1);
                end;
              Stop;
              StartFull('stsz', 0, 0);
                W32(0);
                W32(FPackets);
                for I := 0 to FPackets - 1 do W32(FSizes[I]);
              Stop;
              if FSound > AlacPlainLimit then
              begin
                StartFull('co64', 0, 0);
                W32(FChunkCount);
                for I := 0 to FChunkCount - 1 do W64(FChunks[I]);
              end
              else
              begin
                StartFull('stco', 0, 0);
                W32(FChunkCount);
                for I := 0 to FChunkCount - 1 do W32(Cardinal(FChunks[I]));
              end;
              Stop;
            Stop;
          Stop;
        Stop;
      Stop;
      if Length(FTagList) > 0 then
      begin
        Start('udta');
          StartFull('meta', 0, 0);
            StartFull('hdlr', 0, 0);
              W32(0);
              Text('mdirappl');
              Zeros(9);
            Stop;
            Start('ilst');
              S.WriteBuffer(FTagList[0], Length(FTagList));
            Stop;
          Stop;
        Stop;
      end;
    Stop;
  except
    Result.Free;
    raise;
  end;
end;

procedure TAlacWriter.FinishFile;
var
  M: TMemoryStream;
  EndPos: Int64;
begin
  if FPendingBytes > 0 then
  begin
    EncodePacket(@FPending[0], FPendingBytes div FrameBytes);
    FPendingBytes := 0;
  end;
  if FPackets = 0 then raise EWriterError.Create(ERR_ALAC_EMPTY);
  M := Description;
  try
    Put(M.Memory^, M.Size);
  finally
    M.Free;
  end;
  EndPos := FStream.Position;
  if FSound > AlacPlainLimit then
  begin
    { the place of 'free' becomes the head of 'mdat', with a size of 64 bit }
    FStream.Position := FStart + FTYP_BYTES;
    PutBE32(1);
    PutTag('mdat');
    PutBE32(Cardinal((FSound + 16) shr 32));
    PutBE32(Cardinal((FSound + 16) and $FFFFFFFF));
  end
  else
  begin
    FStream.Position := FStart + MDAT_AT;
    PutBE32(Cardinal(FSound + 8));
  end;
  FStream.Position := EndPos;
end;

end.
