unit ACRoom;

{ ==============================================================================
  Aulumic Converter - ACRoom
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  Is there room for the new files? NewFileBytes estimates the size of one new
  file from what is known of its source; FreeRoomIn asks a drive for the room
  it has and FilesThere for files, without making a window wait for a drive
  that is asleep. Both are for the thread of the window: what it stops waiting
  for is looked after at the end of the program (LeaveThreadBehind).
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, ACConvert, ACSourceInfo;

type
  TInt64Array = array of Int64;
  TBooleanArray = array of Boolean;

const
  ROOM_WAIT_MS = 2500;
  SIZE_NOT_KNOWN = -1;

{ About how many bytes the new file has; exact for the formats that do not
  compress, but for tags and pictures. 0: not known. AUnchanged: the file goes
  along as it is. }
function NewFileBytes(const AFacts: TStreamFacts; const AInfo: TSourceInfo; const AOptions: TConvertOptions;
  AWholeFile, AUnchanged: Boolean): Int64;

{ What a conversion will find in a file, as far as its tags and head tell: for
  a file that was not opened yet }
function FactsOfInfo(const AInfo: TSourceInfo): TStreamFacts;

{ The sizes together; one that is not known counts as the others do on average }
function BytesTogether(const ASizes: array of Int64): Int64;

{ The free bytes for each folder, which need not be there yet; -1 when the
  drive gave no answer in time or cannot be asked }
function FreeRoomIn(const AFolders: array of string; AWaitMs: Integer = ROOM_WAIT_MS): TInt64Array; overload;
function FreeRoomIn(const AFolder: string; AWaitMs: Integer = ROOM_WAIT_MS): Int64; overload;
{ Which of the files are there; False when no answer came in time }
function FilesThere(const APaths: TStringArray; out AThere: TBooleanArray; AWaitMs: Integer = ROOM_WAIT_MS): Boolean;

{ 'drive D:' or '\\server\share' }
function DriveText(const AFolder: string): string;
{ '42 GB', '1.3 GB', '850 MB' }
function RoomText(ABytes: Int64): string;

implementation

uses
  Windows, AuAudioTypes, uAudioUtils, ACTags;

const
  { what FLAC and APE leave of music whose own ratio is not known }
  USUAL_RATIO = 0.65;

function NewFileBytes(const AFacts: TStreamFacts; const AInfo: TSourceInfo; const AOptions: TConvertOptions;
  AWholeFile, AUnchanged: Boolean): Int64;
var
  N: TNewFormat;
  Channels: Integer;
  Raw, Old, Kept, Used: Double;
  Mixed: Boolean;
begin
  Result := 0;
  if AUnchanged then Exit(AInfo.Size);
  N := NewFormatOf(AFacts, AOptions);
  if (not N.Possible) or (AInfo.Seconds <= 0) then Exit;
  Channels := AFacts.Channels;
  Mixed := False;
  if AFacts.Dsd and not N.Dsd then Channels := AFacts.OutChannels
  else if (Channels > 2) and not AFacts.Dsd and
          (AOptions.Stereo or N.Dsd or (AOptions.Target in STEREO_TARGETS) or (N.Rate <> AFacts.Rate) or (AFacts.CopyMask = 0)) then
  begin
    Channels := 2;
    Mixed := True;
  end;
  Raw := Double(AInfo.Seconds) * N.Rate * N.Bits / 8 * Channels;
  if AOptions.Target in [ctFlac, ctApe, ctAlac] then
  begin
    { how many bits of a sample hold sound: a 16-bit file made 24 bit has no more than before }
    Used := N.Bits;
    if (N.Rate = AFacts.Rate) and not (Mixed or AFacts.Dsd or AFacts.Lossy) then Used := Math.Min(N.Bits, AFacts.Bits);
    Kept := USUAL_RATIO;
    { how well this very music was compressed before: what was saved of each
      sample is saved again }
    if AWholeFile and (AInfo.Size > 0) and not (AFacts.Lossy or AFacts.Dsd) then
    begin
      Old := Double(AInfo.Seconds) * AFacts.Rate * AFacts.Bits / 8 * AFacts.Channels;
      if Old > 0 then
      begin
        Kept := AInfo.Size / Old;
        { one that was not compressed }
        if (Kept < 0.05) or (Kept > 0.95) then Kept := USUAL_RATIO;
      end;
      Used := Math.Max(Used - (1 - Kept) * AFacts.Bits, 0.1 * Used);
    end
    else
      Used := Used * Kept;
    Raw := Raw * Used / N.Bits;
  end;
  Result := Round(Raw);
end;

function FactsOfInfo(const AInfo: TSourceInfo): TStreamFacts;
begin
  Result := Default(TStreamFacts);
  Result.Opens := AInfo.Readable;
  Result.Channels := AInfo.Channels;
  Result.OutChannels := Math.Min(AInfo.Channels, 2);
  Result.Rate := AInfo.Rate;
  Result.Bits := AInfo.Bits;
  { whether it is the usual layout is not known; most are }
  Result.CopyMask := 1;
  if AInfo.Bits = 1 then
  begin
    Result.Dsd := True;
    Result.DsdRate := AInfo.Rate;
    Result.Rate := Math.Min(AInfo.Rate div 32, 352800);
    Result.Bits := 24;
  end
  else if AInfo.Bits = 0 then
  begin
    Result.Lossy := True;
    Result.Bits := 24;
  end;
end;

function BytesTogether(const ASizes: array of Int64): Int64;
var
  I, Known: Integer;
begin
  Result := 0;
  Known := 0;
  for I := 0 to High(ASizes) do
    if ASizes[I] <> SIZE_NOT_KNOWN then
    begin
      Inc(Known);
      Inc(Result, ASizes[I]);
    end;
  if Known > 0 then Result := Round(Result / Known * Length(ASizes));
end;

type
  { A question to a drive that may be asleep or gone. The caller waits for a
    moment only; a thread without an answer by then is left behind
    (uAudioUtils) and its answer never read. }
  TDriveAsk = class(TThread)
  public
    constructor Create;
  end;

  TRoomAsk = class(TDriveAsk)
  private
    FFolder: string;
    FFree: Int64;
  protected
    procedure Execute; override;
  end;

  TThereAsk = class(TDriveAsk)
  private
    FPaths: TStringArray;
    FThere: TBooleanArray;
  protected
    procedure Execute; override;
  end;

constructor TDriveAsk.Create;
begin
  inherited Create(True);
end;

{ True when it answered within AWaitMs. Without an answer the thread is no
  longer the caller's. }
function Answered(AAsk: TDriveAsk; AWaitMs: Int64): Boolean;
begin
  Result := WaitForSingleObject(AAsk.Handle, Math.Max(0, AWaitMs)) = WAIT_OBJECT_0;
  if not Result then LeaveThreadBehind(AAsk);
end;

procedure TRoomAsk.Execute;
var
  Dir, Top, Up: string;
  Free_, Total: Int64;
begin
  Dir := IncludeTrailingPathDelimiter(FFolder);
  Top := IncludeTrailingPathDelimiter(ExtractFileDrive(Dir));
  { the nearest folder that is there: another drive may be mounted in one.
    Above the drive or the share there is nothing to ask: '\' would be the
    drive this program runs on. }
  while Length(Dir) >= Length(Top) do
  begin
    Free_ := 0;
    Total := 0;
    if GetDiskFreeSpaceExW(PWideChar(UTF8Decode(LongPath(Dir))), @Free_, @Total, nil) then
    begin
      FFree := Free_;
      Exit;
    end;
    Up := ExtractFilePath(ExcludeTrailingPathDelimiter(Dir));
    if Length(Up) >= Length(Dir) then Exit;
    Dir := Up;
  end;
end;

procedure TThereAsk.Execute;
var
  I: Integer;
begin
  SetLength(FThere, Length(FPaths));
  for I := 0 to High(FPaths) do
  begin
    if Terminated then Exit;
    FThere[I] := FileExists(LongPath(FPaths[I]));
  end;
end;

function FreeRoomIn(const AFolders: array of string; AWaitMs: Integer): TInt64Array;
var
  Asks: array of TRoomAsk;
  Ends: QWord;
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AFolders));
  Asks := nil;
  SetLength(Asks, Length(AFolders));
  { all at the same time: two drives that sleep are not waited for in turn }
  for I := 0 to High(AFolders) do
  begin
    Result[I] := -1;
    if AFolders[I] = '' then Continue;
    Asks[I] := TRoomAsk.Create;
    Asks[I].FFolder := FullPath(AFolders[I]);
    Asks[I].FFree := -1;
    Asks[I].Start;
  end;
  Ends := GetTickCount64 + QWord(Math.Max(0, AWaitMs));
  for I := 0 to High(Asks) do
    if (Asks[I] <> nil) and Answered(Asks[I], Int64(Ends) - Int64(GetTickCount64)) then
    begin
      Result[I] := Asks[I].FFree;
      Asks[I].Free;
    end;
end;

function FreeRoomIn(const AFolder: string; AWaitMs: Integer): Int64;
begin
  Result := FreeRoomIn([AFolder], AWaitMs)[0];
end;

function FilesThere(const APaths: TStringArray; out AThere: TBooleanArray; AWaitMs: Integer): Boolean;
var
  Ask: TThereAsk;
begin
  AThere := nil;
  if Length(APaths) = 0 then Exit(True);
  Ask := TThereAsk.Create;
  Ask.FPaths := Copy(APaths);
  Ask.Start;
  Result := Answered(Ask, AWaitMs);
  if not Result then Exit;
  AThere := Ask.FThere;
  Ask.Free;
end;

function DriveText(const AFolder: string): string;
begin
  Result := ExtractFileDrive(FullPath(AFolder));
  if (Length(Result) = 2) and (Result[2] = ':') then Result := 'drive ' + UpperCase(Result);
end;

function RoomText(ABytes: Int64): string;
const
  MB = 1024 * 1024;
  GB = Int64(1024) * MB;
begin
  if ABytes >= 10 * GB then Result := Format('%d GB', [Round(ABytes / GB)])
  else if ABytes >= GB then Result := Format('%.1f GB', [ABytes / GB])
  else Result := Format('%d MB', [Round(ABytes / MB)]);
end;

end.
