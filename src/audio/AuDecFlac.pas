unit AuDecFlac;

{ ==============================================================================
  AulumicNS - AuDecFlac
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The FLAC decoder, in Pascal. Implements the complete format:
  STREAMINFO, SEEKTABLE, VORBIS_COMMENT (ReplayGain); frames with fixed or
  variable block size; subframes CONSTANT, VERBATIM, FIXED (order 0 - 4) and
  LPC (order 1 - 32); Rice coding with 4 / 5 bit parameters and escaped
  partitions; independent, left/side, side/right and mid/side stereo; wasted
  bits; 4 - 32 bits per sample. Samples are computed with 64-bit integers so
  32-bit streams (33-bit side channel) are exact.

  The MD5 signature of the decoded audio from STREAMINFO is exposed so the
  test program can prove the decoder is bit exact.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, AuAudioTypes, AuDecoder;

type
  TAuFlacSeekPoint = record
    Sample, Offset: QWord;
  end;

  { TAuFlacDecoder }

  TAuFlacDecoder = class(TAuDecoder)
  private
    FFile: TStream;
    FFileSize: Int64;
    { input window }
    FData: array of Byte;
    FLen, FIdx: Integer;
    FWinStart: Int64;          // file offset of FData[0]
    FEof: Boolean;
    { bit reader }
    FBits: QWord;
    FBitCount: Integer;
    { stream }
    FFirstFrame: Int64;
    FMinBlock, FMaxBlock: Integer;
    FSeek: array of TAuFlacSeekPoint;
    FMd5: array[0..15] of Byte;
    { decoded block }
    FSub: array of array of Int64;
    FBlock: array of Int32;     // interleaved samples of the current frame
    FBlockFrames, FBlockPos: Integer;
    FBlockFirst: Int64;         // sample number of the first sample in FBlock
    FDamagedFrames: Integer;    // frames given as silence (checksum or content wrong)
    FDamagedRun: Integer;       // of them, those in a row up to now
    { the sample number the next frame should begin with when the stream is
      read straight on (-1: not known - the file's first frame, after a seek),
      and the samples of silence that stand for frames lost in front of the
      frame in FBlock }
    FExpect: Int64;
    FGap: Int64;
    procedure Refill(Need: Integer);
    function ByteAt: Byte; inline;
    function FilePos: Int64; inline;
    procedure ByteAlign;
    function ReadBits(N: Integer): QWord; inline;
    function ReadSigned(N: Integer): Int64; inline;
    function ReadUnary: Cardinal;
    function ReadUtf8Number: QWord;
    procedure SeekFile(Pos: Int64);
    function ParseHeader(out BlockSize, Bps, ChanAssign: Integer; out FirstSample: Int64): Boolean;
    function DecodeFrame: Boolean;
    procedure DecodeSubframe(Ch, BlockSize, Bps: Integer);
    procedure DecodeResidual(BlockSize, Order: Integer; Dest: PInt64);
    procedure RicePartition(N, Param: Integer; Dest: PInt64);
    procedure ResumeAfterBadFrame(StartPos: Int64);
    procedure StoreBlock(CA, BlockSize, NCh: Integer);
    function FindNextFrame(out FirstSample: Int64): Boolean;
    procedure ReadMetadata;
    procedure FindLength;
  public
    destructor Destroy; override;
    procedure Open(const AFileName: string); override;
    function ReadPcm(Dest: PInt32; MaxFrames: Integer): Integer; override;
    procedure Seek(Frame: Int64); override;
    { frames whose checksum or content was wrong: each was given as silence
      of its length, and the stream went on at the next frame }
    property DamagedFrames: Integer read FDamagedFrames;
    { the MD5 of the whole sound as the file names it; False when the file
      names none (sixteen zero bytes) }
    function StreamMd5(out AMd5: TFlacMd5): Boolean;
  end;

  TLpcCoefs = array[0..31] of Int64;

{ Makes the samples of a subframe from its residual (see the implementation);
  in the interface for the tests }
{ Coefs[Order ..] must be 0 up to index 11: the sums are written out for 4, 8
  or 12 coefficients }
procedure LpcRestore(S: PInt64; const Coefs: TLpcCoefs; Order, Shift, BlockSize: Integer);

{ The checksum at the end of a frame (CRC-16, polynomial x^16 + x^15 + x^2 + 1,
  begun at 0, highest bit first) of Count bytes; in the interface for the tests }
function FlacCrc16(P: PByte; Count: Integer): Word;

implementation

function TAuFlacDecoder.StreamMd5(out AMd5: TFlacMd5): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to 15 do
  begin
    AMd5[I] := FMd5[I];
    if FMd5[I] <> 0 then Result := True;
  end;
end;

const
  { damaged frames in a row that are given as silence; one more and the
    stream ends there with the format error (a file whose frames all fail is
    not played as silence from end to end) }
  MAX_DAMAGED_RUN = 16;
  WindowSize = 4 * 1024 * 1024;
  { how much of the file is in the window when a frame begins. The largest
    frame the format allows - 8 channels of 65,535 samples, Rice coded at
    35 bits a sample - is 2.3 MB }
  MinAhead = 3 * 1024 * 1024;
  { the most zero bits in a row that are counted; more is no FLAC data }
  MAX_ZERO_RUN = Cardinal($40000000);
  GUARD_SUB   = Int64(AU_GUARD);
  GUARD_BLOCK = Int32(AU_GUARD and $7FFFFFFF);

var
  Crc8Table: array[0..255] of Byte;
  { row 0: the checksum of one byte; row K: of that byte with K zero bytes
    behind it, so eight bytes can be taken in one step }
  Crc16Table: array[0..7, 0..255] of Word;

{ The checksum tables and the frame checksum shift bits out of bytes and
  words, the sample arithmetic of the format wraps at 64 bits: those routines
  run without range and overflow checks. Everything else of the unit - what
  reads the file's numbers and indexes the window with them - is checked in a
  build that has the checks on. }
{$push}{$R-}{$Q-}
procedure InitCrc8;
var
  I, J, K: Integer;
  C: Byte;
  W: Word;
begin
  for I := 0 to 255 do
  begin
    C := I;
    for J := 0 to 7 do
      if C and $80 <> 0 then C := (C shl 1) xor $07 else C := C shl 1;
    Crc8Table[I] := C;
  end;
  { the frame's CRC-16: polynomial x^16 + x^15 + x^2 + 1 }
  for I := 0 to 255 do
  begin
    W := Word(I shl 8);
    for J := 0 to 7 do
      if W and $8000 <> 0 then W := Word((W shl 1) xor $8005) else W := Word(W shl 1);
    Crc16Table[0, I] := W;
  end;
  for K := 1 to 7 do
    for I := 0 to 255 do
    begin
      W := Crc16Table[K - 1, I];
      Crc16Table[K, I] := Word((W shl 8) xor Crc16Table[0, W shr 8]);
    end;
end;

function FlacCrc16(P: PByte; Count: Integer): Word;
var
  C: Cardinal;
begin
  C := 0;
  while Count >= 8 do
  begin
    C := C xor ((Cardinal(P[0]) shl 8) or P[1]);
    C := Crc16Table[7, C shr 8] xor Crc16Table[6, C and $FF] xor
         Crc16Table[5, P[2]] xor Crc16Table[4, P[3]] xor
         Crc16Table[3, P[4]] xor Crc16Table[2, P[5]] xor
         Crc16Table[1, P[6]] xor Crc16Table[0, P[7]];
    Inc(P, 8);
    Dec(Count, 8);
  end;
  while Count > 0 do
  begin
    C := ((C shl 8) and $FFFF) xor Crc16Table[0, (C shr 8) xor P^];
    Inc(P);
    Dec(Count);
  end;
  Result := Word(C);
end;

{$pop}

{ ---- input window and bit reader ---- }

destructor TAuFlacDecoder.Destroy;
begin
  FFile.Free;
  inherited Destroy;
end;

{ makes sure at least Need bytes after FIdx are in the window (or EOF) }
procedure TAuFlacDecoder.Refill(Need: Integer);
var
  Keep, N: Integer;
begin
  if FLen - FIdx >= Need then Exit;
  if FEof then Exit;
  Keep := FLen - FIdx;
  if Keep > 0 then Move(FData[FIdx], FData[0], Keep);
  FWinStart := FWinStart + FIdx;
  FIdx := 0;
  FLen := Keep;
  FFile.Position := FWinStart + FLen;
  N := FFile.Read(FData[FLen], WindowSize - FLen);
  if N <= 0 then FEof := True;
  Inc(FLen, Math.Max(N, 0));
  if FWinStart + FLen >= FFileSize then FEof := True;
end;

function TAuFlacDecoder.ByteAt: Byte;
begin
  if FIdx >= FLen then
  begin
    Refill(1);
    if FIdx >= FLen then raise EAuAudio.CreateKind(aekFormat, 'FLAC: unexpected end of file');
  end;
  Result := FData[FIdx];
  Inc(FIdx);
end;

function TAuFlacDecoder.FilePos: Int64;
begin
  Result := FWinStart + FIdx - FBitCount div 8;
end;

{ drops the bits up to the next byte boundary; unread whole bytes go back to the window }
procedure TAuFlacDecoder.ByteAlign;
begin
  FBitCount := FBitCount - FBitCount mod 8;
  Dec(FIdx, FBitCount div 8);
  FBitCount := 0;
  FBits := 0;
end;

procedure TAuFlacDecoder.SeekFile(Pos: Int64);
begin
  FBitCount := 0;
  FBits := 0;
  if (Pos >= FWinStart) and (Pos < FWinStart + FLen) then
  begin
    FIdx := Integer(Pos - FWinStart);
    Refill(MinAhead);
    Exit;
  end;
  FWinStart := Pos;
  FIdx := 0;
  FLen := 0;
  FEof := False;
  Refill(MinAhead);
end;

function TAuFlacDecoder.ReadBits(N: Integer): QWord;
begin
  if N = 0 then Exit(0);
  if N < 0 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: a negative bit count');
  if N > 64 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: more than 64 bits at once');
  if N > 56 then
  begin
    Result := ReadBits(N - 32) shl 32;
    Result := Result or ReadBits(32);
    Exit;
  end;
  while FBitCount < N do
  begin
    FBits := (FBits shl 8) or ByteAt;
    Inc(FBitCount, 8);
  end;
  Dec(FBitCount, N);
  Result := (FBits shr FBitCount) and ((QWord(1) shl N) - 1);
end;

function TAuFlacDecoder.ReadSigned(N: Integer): Int64;
begin
  if N = 0 then Exit(0);
  Result := Int64(ReadBits(N) shl (64 - N));
  Result := SarInt64(Result, 64 - N);
end;

{ number of 0 bits before the next 1 bit (the 1 is consumed) }
function TAuFlacDecoder.ReadUnary: Cardinal;
var
  V: QWord;
  Top: Integer;
begin
  Result := 0;
  repeat
    if FBitCount = 0 then
    begin
      { fast path: whole zero bytes }
      while True do
      begin
        if FIdx >= FLen then Refill(1);
        if FIdx >= FLen then raise EAuAudio.CreateKind(aekFormat, 'FLAC: unexpected end of file');
        if FData[FIdx] <> 0 then Break;
        Inc(FIdx);
        Inc(Result, 8);
        if Result >= MAX_ZERO_RUN then raise EAuAudio.CreateKind(aekFormat, 'FLAC: too many zero bits');
      end;
      FBits := FData[FIdx];
      Inc(FIdx);
      FBitCount := 8;
    end;
    if FBitCount = 64 then V := FBits else V := FBits and ((QWord(1) shl FBitCount) - 1);
    if V = 0 then
    begin
      Inc(Result, FBitCount);
      FBitCount := 0;
    end
    else
    begin
      Top := BsrQWord(V);
      Inc(Result, FBitCount - 1 - Top);
      FBitCount := Top;
      Exit;
    end;
  until False;
end;

function TAuFlacDecoder.ReadUtf8Number: QWord;
var
  B: Byte;
  N, I: Integer;
begin
  B := ReadBits(8);
  if B and $80 = 0 then Exit(B);
  if B and $E0 = $C0 then begin Result := B and $1F; N := 1; end
  else if B and $F0 = $E0 then begin Result := B and $0F; N := 2; end
  else if B and $F8 = $F0 then begin Result := B and $07; N := 3; end
  else if B and $FC = $F8 then begin Result := B and $03; N := 4; end
  else if B and $FE = $FC then begin Result := B and $01; N := 5; end
  else if B = $FE then begin Result := 0; N := 6; end
  else raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid frame number');
  for I := 1 to N do
  begin
    B := ReadBits(8);
    if B and $C0 <> $80 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid frame number');
    Result := (Result shl 6) or (B and $3F);
  end;
end;

{ ---- metadata ---- }

procedure TAuFlacDecoder.ReadMetadata;
var
  Last: Boolean;
  BType, Len, I, N, K: Integer;
  U, CountU: Cardinal;
  Hdr: Byte;
  Start: Int64;
  SR: Cardinal;
  Ch, Bps: Integer;
  Total: QWord;
  S: string;

  function U32LE: Cardinal;
  begin
    Result := ReadBits(8);
    Result := Result or (Cardinal(ReadBits(8)) shl 8);
    Result := Result or (Cardinal(ReadBits(8)) shl 16);
    Result := Result or (Cardinal(ReadBits(8)) shl 24);
  end;

  function ReadStr(L: Integer): string;
  var
    J: Integer;
  begin
    SetLength(Result, L);
    for J := 1 to L do Result[J] := Chr(ReadBits(8));
  end;

begin
  Last := False;
  SR := 0; Ch := 0; Bps := 0; Total := 0;
  while not Last do
  begin
    Hdr := ReadBits(8);
    Last := Hdr and $80 <> 0;
    BType := Hdr and $7F;
    Len := ReadBits(24);
    Start := FilePos;
    case BType of
      0:  { STREAMINFO }
        begin
          FMinBlock := ReadBits(16);
          FMaxBlock := ReadBits(16);
          ReadBits(24);
          ReadBits(24);
          SR := ReadBits(20);
          Ch := ReadBits(3) + 1;
          Bps := ReadBits(5) + 1;
          Total := ReadBits(36);
          for I := 0 to 15 do FMd5[I] := ReadBits(8);
        end;
      3:  { SEEKTABLE }
        begin
          N := Len div 18;
          { no more points than the file has bytes for }
          if Int64(N) * 18 > FFileSize - Start then N := 0;
          SetLength(FSeek, N);
          K := 0;
          for I := 0 to N - 1 do
          begin
            FSeek[K].Sample := ReadBits(64);
            FSeek[K].Offset := ReadBits(64);
            ReadBits(16);
            if FSeek[K].Sample <> High(QWord) then Inc(K);   // a placeholder point is left out
          end;
          SetLength(FSeek, K);
        end;
      4:  { VORBIS_COMMENT (little endian lengths) }
        begin
          U := U32LE;
          if U > Cardinal(Len) then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid Vorbis comment');
          ReadStr(U);
          CountU := U32LE;
          while CountU > 0 do
          begin
            Dec(CountU);
            U := U32LE;
            if Int64(U) > Start + Len - FilePos then Break;
            S := ReadStr(U);
            ApplyVorbisComment(S, FRg, FTags);
          end;
        end;
    end;
    SeekFile(Start + Len);
  end;
  if (SR = 0) or (Ch = 0) then raise EAuAudio.CreateKind(aekFormat, 'FLAC: missing STREAMINFO');
  FInfo.Kind := skPcmInt;
  FInfo.Codec := 'FLAC';
  FInfo.SampleRate := SR;
  FInfo.Channels := Ch;
  FInfo.BitsPerSample := Bps;
  if Total = 0 then FInfo.TotalFrames := -1 else FInfo.TotalFrames := Total;
end;

procedure TAuFlacDecoder.Open(const AFileName: string);
var
  Id3Size: Integer;
  B: array[0..9] of Byte;
begin
  try
    FFile := AuOpenFile(AFileName, fmOpenRead or fmShareDenyWrite);
  except
    on E: Exception do raise EAuAudio.CreateKind(aekFile, 'Cannot open file: ' + E.Message);
  end;
  FFileSize := FFile.Size;
  SetLength(FData, WindowSize);
  SeekFile(0);
  { an ID3v2 tag in front of the stream (not standard, but seen) }
  if (FLen >= 10) and (FData[0] = Ord('I')) and (FData[1] = Ord('D')) and (FData[2] = Ord('3')) then
  begin
    Move(FData[0], B, 10);
    Id3Size := (B[6] and $7F) shl 21 or (B[7] and $7F) shl 14 or (B[8] and $7F) shl 7 or (B[9] and $7F);
    SeekFile(10 + Id3Size);
  end;
  if (ReadBits(8) <> Ord('f')) or (ReadBits(8) <> Ord('L')) or (ReadBits(8) <> Ord('a')) or (ReadBits(8) <> Ord('C')) then
    raise EAuAudio.CreateKind(aekFormat, 'Not a FLAC file');
  ReadMetadata;
  FFirstFrame := FilePos;
  SetLength(FSub, FInfo.Channels);
  if FInfo.TotalFrames < 0 then FindLength;
  SeekFile(FFirstFrame);
  FBlockFrames := 0;
  FBlockPos := 0;
  FBlockFirst := 0;
  FPos := 0;
  FDamagedFrames := 0;
  FDamagedRun := 0;
  FExpect := -1;
  FGap := 0;
end;

{ STREAMINFO gives no length (an encoder writing into a pipe, a stream
  recording): the frames at the end of the file are decoded, and the last one
  whose checksum is right gives it - its first sample and its size. The end is
  searched in a larger part of the file until a frame is found }
procedure TAuFlacDecoder.FindLength;
var
  Back, Last: Int64;
  Damaged: Integer;
begin
  Last := 0;
  Back := 1024 * 1024;
  repeat
    if Back > FFileSize - FFirstFrame then Back := FFileSize - FFirstFrame;
    SeekFile(FFileSize - Back);
    FBlockFrames := 0;
    FBlockPos := 0;
    FDamagedRun := 0;
    FExpect := -1;
    FGap := 0;
    try
      while True do
      begin
        Damaged := FDamagedFrames;
        if not DecodeFrame then Break;
        if FDamagedFrames = Damaged then Last := Math.Max(Last, FBlockFirst + FBlockFrames);
      end;
    except
      on EAuAudio do ;
    end;
    if (Last > 0) or (Back >= FFileSize - FFirstFrame) then Break;
    Back := Back * 4;
  until False;
  if Last > 0 then FInfo.TotalFrames := Last;
end;

{ ---- frames ---- }

{ parses a frame header at the current (byte aligned) position; False when it
  is not a valid header of this stream (wrong sync, reserved values, CRC-8
  mismatch, another bit depth or channel count, the file ends inside it) }
function TAuFlacDecoder.ParseHeader(out BlockSize, Bps, ChanAssign: Integer; out FirstSample: Int64): Boolean;
var
  StartIdx, I: Integer;
  Sync, BsCode, SrCode, SsCode: Integer;
  Variable: Boolean;
  Num: QWord;
  Crc: Byte;
begin
  Result := False;
  BlockSize := 0; Bps := 0; ChanAssign := 0; FirstSample := 0;
  Refill(MinAhead);
  if FLen - FIdx < 6 then Exit;
  StartIdx := FIdx;
  try
    Sync := ReadBits(15);
    if Sync <> $7FFC then Exit;
    Variable := ReadBits(1) = 1;
    BsCode := ReadBits(4);
    SrCode := ReadBits(4);
    ChanAssign := ReadBits(4);
    SsCode := ReadBits(3);
    if ReadBits(1) <> 0 then Exit;
    if (BsCode = 0) or (SrCode = 15) or (ChanAssign > 10) or (SsCode = 3) then Exit;
    Num := ReadUtf8Number;
    case BsCode of
      1: BlockSize := 192;
      2..5: BlockSize := 576 shl (BsCode - 2);
      6: BlockSize := ReadBits(8) + 1;
      7: BlockSize := ReadBits(16) + 1;
    else
      BlockSize := 256 shl (BsCode - 8);
    end;
    case SrCode of
      12: ReadBits(8);
      13, 14: ReadBits(16);
    end;
    case SsCode of
      0: Bps := FInfo.BitsPerSample;
      1: Bps := 8;
      2: Bps := 12;
      4: Bps := 16;
      5: Bps := 20;
      6: Bps := 24;
      7: Bps := 32;
    end;
    { CRC-8 over the header bytes }
    Crc := 0;
    for I := StartIdx to FIdx - 1 - FBitCount div 8 do Crc := Crc8Table[Crc xor FData[I]];
    if ReadBits(8) <> Crc then Exit;
    if Variable then FirstSample := Num
    else FirstSample := Int64(Num) * FMinBlock;
  except
    on EAuAudio do Exit;       // the file ends inside the header
  end;
  if (Bps <> FInfo.BitsPerSample) or (BlockSize > 65535) then Exit;
  { a frame of another channel count is no frame of this stream }
  if ChanAssign <= 7 then I := ChanAssign + 1 else I := 2;
  if I <> FInfo.Channels then Exit;
  Result := True;
end;

procedure TAuFlacDecoder.DecodeResidual(BlockSize, Order: Integer; Dest: PInt64);
var
  Method, PartOrder, Parts, P, ParamBits, Esc, Param, N, I, RawBits: Integer;
begin
  Method := ReadBits(2);
  if Method > 1 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: reserved residual coding');
  if Method = 0 then begin ParamBits := 4; Esc := 15; end
  else begin ParamBits := 5; Esc := 31; end;
  PartOrder := ReadBits(4);
  Parts := 1 shl PartOrder;
  for P := 0 to Parts - 1 do
  begin
    N := BlockSize shr PartOrder;
    if P = 0 then Dec(N, Order);
    if N < 0 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid residual partition');
    Param := ReadBits(ParamBits);
    if Param = Esc then
    begin
      RawBits := ReadBits(5);
      for I := 0 to N - 1 do
      begin
        Dest^ := ReadSigned(RawBits);
        Inc(Dest);
      end;
    end
    else
    begin
      RicePartition(N, Param, Dest);
      Inc(Dest, N);
    end;
  end;
end;

{$push}{$R-}{$Q-}
{ N residuals of one partition, each a count of zero bits up to a one bit and
  then Param bits.

  The bit reader's state is taken into local variables and filled four bytes
  at a time while at least eight bytes of the window lie ahead - enough for
  both fills a residual can need (Param is at most 30, so one fill of 32 bits
  is enough for it). A residual whose one bit is not among the bits held -
  that takes more than 32 zero bits - and every residual near the end of the
  window is
  read by ReadUnary and ReadBits, which fill the window and say when the file
  ends. The state is put back before either is called and when the partition
  is done: FBits holds the unread bits in its low FBitCount bits (up to 64),
  FIdx is the next byte, as everywhere else. }
procedure TAuFlacDecoder.RicePartition(N, Param: Integer; Dest: PInt64);
var
  Bits, V, U, Mask: QWord;
  Cnt, Idx, Top, I: Integer;
  Data: PByte;
  Q: Cardinal;
begin
  Mask := (QWord(1) shl Param) - 1;
  I := 0;
  while I < N do
  begin
    Bits := FBits;
    Cnt := FBitCount;
    Idx := FIdx;
    Data := @FData[0];
    while (I < N) and (Idx + 8 <= FLen) do
    begin
      if Cnt <= 32 then
      begin
        Bits := (Bits shl 32) or BEtoN(PCardinal(Data + Idx)^);
        Inc(Idx, 4);
        Inc(Cnt, 32);
      end;
      if Cnt = 64 then V := Bits else V := Bits and ((QWord(1) shl Cnt) - 1);
      if V = 0 then Break;
      Top := BsrQWord(V);
      Q := Cnt - 1 - Top;
      Cnt := Top;
      if Cnt < Param then
      begin
        Bits := (Bits shl 32) or BEtoN(PCardinal(Data + Idx)^);
        Inc(Idx, 4);
        Inc(Cnt, 32);
      end;
      Dec(Cnt, Param);
      U := (QWord(Q) shl Param) or ((Bits shr Cnt) and Mask);
      Dest^ := Int64(U shr 1) xor -Int64(U and 1);
      Inc(Dest);
      Inc(I);
    end;
    FBits := Bits;
    FBitCount := Cnt;
    FIdx := Idx;
    if I >= N then Exit;
    Q := ReadUnary;
    U := (QWord(Q) shl Param) or ReadBits(Param);
    Dest^ := Int64(U shr 1) xor -Int64(U and 1);
    Inc(Dest);
    Inc(I);
  end;
end;

{ Makes the samples of a subframe from its residual: S[0 .. Order - 1] are the
  warm-up samples, S[Order ..] holds the residual and gets the samples. Each
  sample is its residual plus the sum of the Order samples before it, each
  times its coefficient, shifted right.

  Orders up to 12 (what encoders write) run with the sum written out for 4, 8
  or 12 coefficients; the coefficients above the order are 0, so the sum is
  the same number. Such a sum reads up to 12 samples back, so the first
  samples - those with fewer than that many in front of them - and every
  order above 12 take the loop over the coefficients. }
procedure LpcRestore(S: PInt64; const Coefs: TLpcCoefs; Order, Shift, BlockSize: Integer);
var
  I, J, Width, First: Integer;
  Sum: Int64;
  P: PInt64;
  C0, C1, C2, C3, C4, C5, C6, C7, C8, C9, C10, C11: Int64;
begin
  if Order <= 4 then Width := 4
  else if Order <= 8 then Width := 8
  else if Order <= 12 then Width := 12
  else Width := BlockSize;
  First := Width;
  if First > BlockSize then First := BlockSize;
  for I := Order to First - 1 do
  begin
    Sum := 0;
    for J := 0 to Order - 1 do Sum := Sum + Coefs[J] * S[I - 1 - J];
    S[I] := S[I] + SarInt64(Sum, Shift);
  end;
  if First >= BlockSize then Exit;
  C0 := Coefs[0]; C1 := Coefs[1]; C2 := Coefs[2]; C3 := Coefs[3];
  C4 := Coefs[4]; C5 := Coefs[5]; C6 := Coefs[6]; C7 := Coefs[7];
  C8 := Coefs[8]; C9 := Coefs[9]; C10 := Coefs[10]; C11 := Coefs[11];
  P := @S[First];
  case Width of
    4:
      for I := First to BlockSize - 1 do
      begin
        P^ := P^ + SarInt64(C0 * P[-1] + C1 * P[-2] + C2 * P[-3] + C3 * P[-4], Shift);
        Inc(P);
      end;
    8:
      for I := First to BlockSize - 1 do
      begin
        P^ := P^ + SarInt64(C0 * P[-1] + C1 * P[-2] + C2 * P[-3] + C3 * P[-4] +
                            C4 * P[-5] + C5 * P[-6] + C6 * P[-7] + C7 * P[-8], Shift);
        Inc(P);
      end;
    12:
      for I := First to BlockSize - 1 do
      begin
        P^ := P^ + SarInt64(C0 * P[-1] + C1 * P[-2] + C2 * P[-3] + C3 * P[-4] +
                            C4 * P[-5] + C5 * P[-6] + C6 * P[-7] + C7 * P[-8] +
                            C8 * P[-9] + C9 * P[-10] + C10 * P[-11] + C11 * P[-12], Shift);
        Inc(P);
      end;
  end;
end;

procedure TAuFlacDecoder.DecodeSubframe(Ch, BlockSize, Bps: Integer);
var
  SType, Wasted, Order, I, J, Prec, Shift: Integer;
  Zeros: Cardinal;
  S: PInt64;
  Coefs: TLpcCoefs;
  V: Int64;
begin
  if ReadBits(1) <> 0 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: subframe padding bit set');
  SType := ReadBits(6);
  Wasted := 0;
  if ReadBits(1) = 1 then
  begin
    Zeros := ReadUnary;
    { a sample keeps at least one bit; a negative size would read nothing and
      step the reader back in front of the frame }
    if Zeros >= Cardinal(Bps - 1) then raise EAuAudio.CreateKind(aekFormat, 'FLAC: more wasted bits than the sample has');
    Wasted := Integer(Zeros) + 1;
    Dec(Bps, Wasted);
  end;
  if Length(FSub[Ch]) < BlockSize + 1 then SetLength(FSub[Ch], BlockSize + 1);
  FSub[Ch][BlockSize] := GUARD_SUB;
  S := @FSub[Ch][0];
  if SType = 0 then
  begin
    V := ReadSigned(Bps);
    for I := 0 to BlockSize - 1 do S[I] := V;
  end
  else if SType = 1 then
  begin
    for I := 0 to BlockSize - 1 do S[I] := ReadSigned(Bps);
  end
  else if (SType >= 8) and (SType <= 12) then
  begin
    Order := SType - 8;
    if Order > BlockSize then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid predictor order');
    for I := 0 to Order - 1 do S[I] := ReadSigned(Bps);
    DecodeResidual(BlockSize, Order, @S[Order]);
    case Order of
      1: for I := 1 to BlockSize - 1 do S[I] := S[I] + S[I - 1];
      2: for I := 2 to BlockSize - 1 do S[I] := S[I] + 2 * S[I - 1] - S[I - 2];
      3: for I := 3 to BlockSize - 1 do S[I] := S[I] + 3 * S[I - 1] - 3 * S[I - 2] + S[I - 3];
      4: for I := 4 to BlockSize - 1 do S[I] := S[I] + 4 * S[I - 1] - 6 * S[I - 2] + 4 * S[I - 3] - S[I - 4];
    end;
  end
  else if SType >= 32 then
  begin
    Order := SType - 31;
    if Order > BlockSize then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid LPC order');
    for I := 0 to Order - 1 do S[I] := ReadSigned(Bps);
    Prec := ReadBits(4) + 1;
    if Prec = 16 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: invalid LPC precision');
    Shift := ReadSigned(5);
    if Shift < 0 then raise EAuAudio.CreateKind(aekFormat, 'FLAC: negative LPC shift');
    FillChar(Coefs, SizeOf(Coefs), 0);
    for J := 0 to Order - 1 do Coefs[J] := ReadSigned(Prec);
    DecodeResidual(BlockSize, Order, @S[Order]);
    LpcRestore(S, Coefs, Order, Shift, BlockSize);
  end
  else
    raise EAuAudio.CreateKind(aekFormat, 'FLAC: reserved subframe type');
  if Wasted > 0 then
    for I := 0 to BlockSize - 1 do S[I] := S[I] shl Wasted;
end;

{ The channels as they are stored (left and side, side and right, mid and
  side) become left and right, and the frame's samples go into FBlock, one
  frame of all channels after the other. The buffers have a guard value
  behind the frame's samples; one that changed raises EAuGuard. }
procedure TAuFlacDecoder.StoreBlock(CA, BlockSize, NCh: Integer);
var
  Ch, I: Integer;
  A, B, M: Int64;
  L, R: PInt64;
  O: PInt32;
begin
  if CA >= 8 then
  begin
    L := @FSub[0][0];
    R := @FSub[1][0];
    case CA of
      8: for I := 0 to BlockSize - 1 do R[I] := L[I] - R[I];              // left / side
      9: for I := 0 to BlockSize - 1 do L[I] := L[I] + R[I];              // side / right
      10: for I := 0 to BlockSize - 1 do                                  // mid / side
          begin
            M := (L[I] shl 1) or (R[I] and 1);
            A := M + R[I];
            B := M - R[I];
            L[I] := SarInt64(A, 1);
            R[I] := SarInt64(B, 1);
          end;
    end;
  end;
  if Length(FBlock) < BlockSize * NCh + 1 then SetLength(FBlock, BlockSize * NCh + 1);
  FBlock[BlockSize * NCh] := GUARD_BLOCK;
  O := @FBlock[0];
  if NCh = 2 then
  begin
    L := @FSub[0][0];
    R := @FSub[1][0];
    for I := 0 to BlockSize - 1 do
    begin
      O[2 * I] := Int32(L[I]);
      O[2 * I + 1] := Int32(R[I]);
    end;
  end
  else
    for Ch := 0 to NCh - 1 do
    begin
      L := @FSub[Ch][0];
      for I := 0 to BlockSize - 1 do O[I * NCh + Ch] := Int32(L[I]);
    end;
  for Ch := 0 to NCh - 1 do
    if FSub[Ch][BlockSize] <> GUARD_SUB then
      raise EAuGuard.Create('FLAC decoder: a channel buffer was written past its end');
  if FBlock[BlockSize * NCh] <> GUARD_BLOCK then
    raise EAuGuard.Create('FLAC decoder: the frame buffer was written past its end');
end;
{$pop}

{ Where the reader goes on after a frame whose checksum was wrong. When a
  frame header follows right here, the frame had its length and only its
  content was damaged: the stream goes on here. Otherwise the damage made the
  frame read too much or too little, and the next frame is looked for from
  behind this frame's sync code - a frame that was read into is found again. }
procedure TAuFlacDecoder.ResumeAfterBadFrame(StartPos: Int64);
var
  Here, First: Int64;
  BS, Bps, CA: Integer;
begin
  Here := FilePos;
  if Here >= FFileSize then Exit;
  if ParseHeader(BS, Bps, CA, First) then SeekFile(Here)
  else SeekFile(StartPos + 2);
end;

function TAuFlacDecoder.DecodeFrame: Boolean;
var
  BlockSize, Bps, CA, Ch, NCh: Integer;
  StartPos, Start: Int64;
  Crc: Word;
  Bad: Boolean;
  First: Int64;
begin
  Result := False;
  ByteAlign;
  Refill(MinAhead);
  if FIdx >= FLen then Exit;
  { where the frame begins in the file. A whole frame is in the window from
    here on (MinAhead), so its bytes are there for the checksum - unless
    damaged content made the reader run on and the window moved }
  StartPos := FilePos;
  if not ParseHeader(BlockSize, Bps, CA, First) then
  begin
    { lost sync (damaged file): search the next frame, from the byte after
      the place a header was expected }
    SeekFile(StartPos + 1);
    if not FindNextFrame(First) then Exit;
    StartPos := FilePos;
    if not ParseHeader(BlockSize, Bps, CA, First) then Exit;
  end;
  if CA <= 7 then NCh := CA + 1 else NCh := 2;
  if NCh <> FInfo.Channels then raise EAuAudio.CreateKind(aekFormat, 'FLAC: channel count changes');
  { a frame whose content cannot be decoded or whose checksum is wrong (a bad
    sector, a broken download) is silence of its length; the next frame is
    looked for after its header }
  Bad := False;
  try
    for Ch := 0 to NCh - 1 do
    begin
      { the side channel has one bit more }
      if ((CA = 8) and (Ch = 1)) or ((CA = 9) and (Ch = 0)) or ((CA = 10) and (Ch = 1)) then
        DecodeSubframe(Ch, BlockSize, Bps + 1)
      else
        DecodeSubframe(Ch, BlockSize, Bps);
    end;
    ByteAlign;
    Crc := 0;
    Start := StartPos - FWinStart;
    if (Start >= 0) and (FIdx >= Start) and (FIdx <= FLen) then
    begin
      Crc := FlacCrc16(@FData[Start], FIdx - Integer(Start));
      Bad := ReadBits(16) <> Crc;
      if Bad then ResumeAfterBadFrame(StartPos);
    end
    else
    begin
      Bad := True;       // the window moved: the frame was not what it said
      SeekFile(StartPos + 2);
    end;
  except
    on EAuAudio do
    begin
      Bad := True;
      SeekFile(StartPos + 2);
    end;
  end;
  if not Bad then FDamagedRun := 0;
  if Bad then
  begin
    Inc(FDamagedRun);
    if FDamagedRun > MAX_DAMAGED_RUN then
      raise EAuAudio.CreateKind(aekFormat, 'FLAC: too many damaged frames in a row');
    Inc(FDamagedFrames);
    if Length(FBlock) < BlockSize * NCh + 1 then SetLength(FBlock, BlockSize * NCh + 1);
    FillChar(FBlock[0], BlockSize * NCh * SizeOf(Int32), 0);
    FBlockFrames := BlockSize;
    FBlockPos := 0;
    FBlockFirst := First;
    if FExpect >= 0 then Inc(FExpect, BlockSize);
    Exit(True);
  end;
  StoreBlock(CA, BlockSize, NCh);
  { A good frame that begins later than the stream expects: the frames in
    between were lost (their headers were not found). Silence of that length
    stands for them, so the track keeps its length. The frame's own checksum
    was right and its place lies inside the track - a false header with a
    wild number does not get that far. }
  if (FExpect >= 0) and (First > FExpect) and (FInfo.TotalFrames > 0) and (First < FInfo.TotalFrames) then
  begin
    FGap := First - FExpect;
    Inc(FDamagedFrames);
  end;
  FExpect := First + BlockSize;
  FBlockFrames := BlockSize;
  FBlockPos := 0;
  FBlockFirst := First;
  Result := True;
end;

{ scans forward byte by byte for a valid frame header and stops in front of it }
function TAuFlacDecoder.FindNextFrame(out FirstSample: Int64): Boolean;
var
  Save: Int64;
  BS, Bps, CA: Integer;
begin
  Result := False;
  FirstSample := 0;
  ByteAlign;
  while True do
  begin
    Refill(MinAhead);
    if FIdx + 1 >= FLen then Exit;
    if (FData[FIdx] = $FF) and (FData[FIdx + 1] and $FE = $F8) then
    begin
      Save := FilePos;
      if ParseHeader(BS, Bps, CA, FirstSample) and (CA <= 10) then
      begin
        SeekFile(Save);
        Exit(True);
      end;
      SeekFile(Save + 1);
    end
    else
      Inc(FIdx);
  end;
end;

function TAuFlacDecoder.ReadPcm(Dest: PInt32; MaxFrames: Integer): Integer;
var
  N, Ch: Integer;
begin
  Result := 0;
  Ch := FInfo.Channels;
  while Result < MaxFrames do
  begin
    if (FGap = 0) and (FBlockPos >= FBlockFrames) then
    begin
      if (FInfo.TotalFrames >= 0) and (FPos >= FInfo.TotalFrames) then Break;
      if not DecodeFrame then Break;
    end;
    if FGap > 0 then
    begin
      { the silence of lost frames comes before the frame that follows them }
      N := MaxFrames - Result;
      if FGap < N then N := Integer(FGap);
      if (FInfo.TotalFrames >= 0) and (FPos + N > FInfo.TotalFrames) then N := FInfo.TotalFrames - FPos;
      if N <= 0 then Break;
      FillChar(Dest[Result * Ch], N * Ch * SizeOf(Int32), 0);
      Dec(FGap, N);
      Inc(Result, N);
      Inc(FPos, N);
      Continue;
    end;
    N := FBlockFrames - FBlockPos;
    if N > MaxFrames - Result then N := MaxFrames - Result;
    if (FInfo.TotalFrames >= 0) and (FPos + N > FInfo.TotalFrames) then N := FInfo.TotalFrames - FPos;
    if N <= 0 then Break;
    Move(FBlock[FBlockPos * Ch], Dest[Result * Ch], N * Ch * SizeOf(Int32));
    Inc(FBlockPos, N);
    Inc(Result, N);
    Inc(FPos, N);
  end;
end;

procedure TAuFlacDecoder.Seek(Frame: Int64);
var
  I, Best: Integer;
  Est, Back: Int64;
  First: Int64;
  Tries, WasDamaged, WasRun: Integer;
  Found: Boolean;
begin
  if Frame < 0 then Frame := 0;
  FExpect := -1;
  FGap := 0;
  if (FInfo.TotalFrames >= 0) and (Frame >= FInfo.TotalFrames) then
  begin
    FPos := FInfo.TotalFrames;
    FBlockFrames := 0;
    FBlockPos := 0;
    SeekFile(FFileSize);
    Exit;
  end;
  { 1. a start position: the seek table, otherwise an estimate }
  Best := -1;
  for I := 0 to High(FSeek) do
    if (FSeek[I].Sample <= QWord(Frame)) and ((Best < 0) or (FSeek[I].Sample > FSeek[Best].Sample)) then Best := I;
  { A point of the table is taken only when the frame found at its place is
    the one it names or a later one that still begins at or before the target:
    a table that belongs to another file (a cut that kept the table of the
    whole) points anywhere, or outside the file. What is found at such a place
    is no damaged frame of the stream and is not counted as one. }
  Found := False;
  if (Best >= 0) and (FSeek[Best].Offset < QWord(FFileSize - FFirstFrame)) then
  begin
    WasDamaged := FDamagedFrames;
    WasRun     := FDamagedRun;
    SeekFile(FFirstFrame + Int64(FSeek[Best].Offset));
    try
      Found := DecodeFrame and (FBlockFirst <= Frame) and (QWord(FBlockFirst) >= FSeek[Best].Sample);
    except
      on EAuAudio do Found := False;
    end;
    if not Found then
    begin
      FDamagedFrames := WasDamaged;
      FDamagedRun    := WasRun;
    end;
  end;
  if not Found then
  begin
    Back := 0;
    Tries := 0;
    repeat
      if FInfo.TotalFrames > 0 then
        Est := FFirstFrame + Round((FFileSize - FFirstFrame) * (Frame / FInfo.TotalFrames)) - Back
      else
        Est := FFirstFrame;
      if Est < FFirstFrame then Est := FFirstFrame;
      SeekFile(Est);
      if not FindNextFrame(First) then First := High(Int64);
      if First <= Frame then
      begin
        if not DecodeFrame then raise EAuAudio.CreateKind(aekFormat, 'FLAC: seek failed');
        Break;
      end;
      if Est = FFirstFrame then
      begin
        SeekFile(FFirstFrame);
        if not DecodeFrame then raise EAuAudio.CreateKind(aekFormat, 'FLAC: seek failed');
        Break;
      end;
      if Back = 0 then Back := 64 * 1024 else Back := Back * 4;
      Inc(Tries);
    until Tries > 30;
  end;
  { 2. decode forward to the frame that holds the target sample; a frame that
    does not move the position on ends the search }
  while FBlockFirst + FBlockFrames <= Frame do
  begin
    First := FBlockFirst;
    if not DecodeFrame then Break;
    if FBlockFirst <= First then Break;
  end;
  FBlockPos := Integer(Math.Max(0, Math.Min(Frame - FBlockFirst, FBlockFrames)));
  FGap := 0;
  FPos := FBlockFirst + FBlockPos;
end;

initialization
  InitCrc8;

end.
