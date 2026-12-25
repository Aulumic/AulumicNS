unit ACFileList;

{ ==============================================================================
  Aulumic Converter - ACFileList
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The files to convert: music files, each once, in the order they were added.
  They come from single paths, from folders (walked with their sub folders),
  from the command line and from a text file that lists them (UTF-8, one path
  per line). A path may also be a track of a cue sheet, written as the music
  file's path with the track number in front of its extension ("Album|03.flac").

  A music file that a cue sheet cuts into tracks (a sheet beside it, or one in
  its tags) is taken as those tracks, and a cue file as the music files it
  names.

  The files of a folder, and files of one folder that are added together, are
  in the order File Explorer shows them in (2 before 10): Windows hands over
  what was selected in another order, and the tracks of an album have to follow
  each other. The order of a text file is kept.

  The files of one folder stand together, whenever they were added: a file
  joins those of its folder, by its name. The folders keep the order in which
  they came.

  The list holds no window. A path is taken when the file is there and its
  extension is one the decoders know; of a file only its tags are read, and
  only to look for a cue sheet.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ACJobs;

type
  TConvertItem = record
    Path: string;      // as it was added: a music file or a track of a cue sheet
    Name: string;      // the file name; a track of a cue sheet with its number
    Folder: string;    // without the delimiter at its end
    Format: string;    // FLAC, WAV ...
    Root: string;      // ACJobs.RootOf the files it was added with: it stays, whatever else joins the list
    Last: TJobFile;    // what the last job made of it
    LastKey: string;   // the settings of that job (ACJobs.JobKeyOf); '': no job yet
  end;

  { TConvertList }

  TConvertList = class
  private
    FItems: array of TConvertItem;
    FCount: Integer;
    FSeen: TStringList;          // the paths in the list, in small letters
    FSkipped: Integer;
    FFirstAdded: Integer;
    function GetItem(I: Integer): TConvertItem;
    function AddFolder(const ADir: string): Integer;
    function TakePath(const APath: string): Integer;
    procedure SetRoots(AFirst: Integer);
    procedure GroupByFolder(AFirst: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    { One music file or one track of a cue sheet. False when it is in the list
      already, is not there or is no music file (the last two are counted in
      Skipped). }
    function AddFile(const APath: string): Boolean;
    { A file or a folder with everything below it; the number of files added }
    function AddPath(const APath: string): Integer;
    function AddPaths(const APaths: array of string): Integer;
    { The paths a text file lists; -1 when the file cannot be read }
    function AddListFile(const AFile: string): Integer;
    { what a job made of a file }
    procedure SetLast(I: Integer; const AFile: TJobFile; const AKey: string);
    { ARows: positions in the list, in any order }
    procedure Remove(const ARows: array of Integer);
    procedure Clear;
    property Count: Integer read FCount;
    property Items[I: Integer]: TConvertItem read GetItem; default;
    { where the first of the files that were added last stands, -1: none }
    property FirstAdded: Integer read FFirstAdded;
    { paths that were handed over and not taken, since the list was made or
      ResetSkipped was called }
    property Skipped: Integer read FSkipped write FSkipped;
    procedure ResetSkipped;
  end;

{ The lines of a text file in UTF-8 (a byte order mark is passed over, empty
  lines are left out). False when the file cannot be read. }
function ReadListFile(const AFile: string; ALines: TStrings): Boolean;

type
  TTextWidthFunc = function(const S: string): Single of object;

{ APath as it fits AMaxW: whole, or its end behind an ellipsis - as many
  folder names from the end as fit, else the end of the last one. The end
  of a path names the album; its start is the same for most files. }
function PathTail(const APath: string; AMaxW: Single; AWidth: TTextWidthFunc): string;

implementation

uses
  LazUTF8, AuAudioTypes, uAudioUtils, ALCueSheet,
  { reads the cue sheet a file carries in its tags }
  {%H-}ALMetadata;

const
  { a file that another program is still writing carries this in its name }
  TEMP_NAME_MARK = '.~.';

function ReadListFile(const AFile: string; ALines: TStrings): Boolean;
var
  F: TFileStream;
  S, Line: string;
  I, Start: Integer;
begin
  Result := False;
  S := '';
  try
    F := TFileStream.Create(LongPath(AFile), fmOpenRead or fmShareDenyWrite);
    try
      SetLength(S, F.Size);
      if F.Size > 0 then F.ReadBuffer(S[1], F.Size);
    finally
      F.Free;
    end;
  except
    Exit;
  end;
  Start := 1;
  if (Length(S) >= 3) and (S[1] = #$EF) and (S[2] = #$BB) and (S[3] = #$BF) then Start := 4;
  for I := Start to Length(S) + 1 do
    if (I > Length(S)) or (S[I] in [#10, #13]) then
    begin
      Line := Trim(Copy(S, Start, I - Start));
      if Line <> '' then ALines.Add(Line);
      Start := I + 1;
    end;
  Result := True;
end;

function StrCmpLogicalW(A, B: PWideChar): LongInt; stdcall; external 'shlwapi.dll';

function CompareAsExplorer(const A, B: string): Integer;
begin
  Result := StrCmpLogicalW(PWideChar(UTF8Decode(A)), PWideChar(UTF8Decode(B)));
  if Result = 0 then Result := CompareStr(A, B);
end;

function CompareNames(AList: TStringList; A, B: Integer): Integer;
begin
  Result := CompareAsExplorer(AList[A], AList[B]);
end;

{ TConvertList }

constructor TConvertList.Create;
begin
  inherited Create;
  FSeen := TStringList.Create;
  FSeen.Sorted := True;
  FSeen.CaseSensitive := True;
end;

destructor TConvertList.Destroy;
begin
  FSeen.Free;
  inherited Destroy;
end;

function TConvertList.GetItem(I: Integer): TConvertItem;
begin
  if (I < 0) or (I >= FCount) then Result := Default(TConvertItem)
  else Result := FItems[I];
end;

procedure TConvertList.ResetSkipped;
begin
  FSkipped := 0;
end;

function TConvertList.AddFile(const APath: string): Boolean;
var
  Real, Key: string;
  It: TConvertItem;
  Tracks: TStringList;
  I: Integer;
begin
  Result := False;
  if APath = '' then Exit;
  { a file with a cue sheet stands for the tracks the sheet cuts it into }
  if not IsCuePath(APath) then
  begin
    Tracks := TStringList.Create;
    try
      if IsValidMusicFile(APath) and (CueTrackPathsOf(APath, Tracks) > 0) then
      begin
        for I := 0 to Tracks.Count - 1 do
          if AddFile(Tracks[I]) then Result := True;
        Exit;
      end;
    finally
      Tracks.Free;
    end;
  end;
  Real := CueRealFile(APath);
  if (not IsValidMusicFile(Real)) or (Pos(TEMP_NAME_MARK, ExtractFileName(Real)) > 0) or
     (not AuFileExists(APath)) then
  begin
    Inc(FSkipped);
    Exit;
  end;
  Key := UTF8LowerCase(APath);
  if FSeen.IndexOf(Key) >= 0 then Exit;
  FSeen.Add(Key);
  It := Default(TConvertItem);
  It.Path := APath;
  It.Name := ExtractFileName(Real);
  if IsCuePath(APath) then It.Name := It.Name + Format(' (track %d)', [CueTrackNumber(APath)]);
  It.Folder := ExcludeTrailingPathDelimiter(ExtractFilePath(Real));
  It.Format := FormatNameOf(Real);
  if FCount = Length(FItems) then SetLength(FItems, FCount * 2 + 64);
  FItems[FCount] := It;
  Inc(FCount);
  Result := True;
end;

{ The files of a folder by name, then its sub folders by name }
function TConvertList.AddFolder(const ADir: string): Integer;
var
  Dir: string;
  SR: TSearchRec;
  Files, Dirs: TStringList;
  I, Before: Integer;
begin
  Result := 0;
  Dir := IncludeTrailingPathDelimiter(ADir);
  Files := TStringList.Create;
  Dirs := TStringList.Create;
  try
    if FindFirst(LongPath(Dir + '*'), faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then Dirs.Add(SR.Name)
        { other files of a folder (covers, booklets) are no reason to count }
        else if IsValidMusicFile(SR.Name) and (Pos(TEMP_NAME_MARK, SR.Name) = 0) then Files.Add(SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    Files.CustomSort(@CompareNames);
    Dirs.CustomSort(@CompareNames);
    for I := 0 to Files.Count - 1 do
    begin
      Before := FCount;
      AddFile(Dir + Files[I]);
      Inc(Result, FCount - Before);
    end;
    for I := 0 to Dirs.Count - 1 do
      Inc(Result, AddFolder(Dir + Dirs[I]));
  finally
    Files.Free;
    Dirs.Free;
  end;
end;

{ Files that came together share a root: where they go below one new folder
  doesn't change when other files join the list }
procedure TConvertList.SetRoots(AFirst: Integer);
var
  Paths: array of string;
  Root: string;
  I: Integer;
begin
  if AFirst >= FCount then Exit;
  Paths := nil;
  SetLength(Paths, FCount - AFirst);
  for I := AFirst to FCount - 1 do Paths[I - AFirst] := FItems[I].Path;
  Root := RootOf(Paths);
  for I := AFirst to FCount - 1 do FItems[I].Root := Root;
end;

{ The files from AFirst on were added now and stand at the end. }
procedure TConvertList.GroupByFolder(AFirst: Integer);
type
  TGroup = record
    Files: array of Integer;
    Count: Integer;
    Before: Boolean;        // it was in the list already
    Sorted: Boolean;        // and its files are in the order of their names
  end;
var
  Folders: TStringList;
  Groups: array of TGroup;
  New: array of TConvertItem;
  G, I, K, N, Low_, High_: Integer;
  InPlace: Boolean;

  function NameOf(AItem: Integer): string;
  begin
    Result := ExtractFileName(FItems[AItem].Path);
  end;

begin
  FFirstAdded := -1;
  if AFirst >= FCount then Exit;
  Groups := nil;
  Folders := TStringList.Create;
  try
    Folders.UseLocale := False;
    Folders.CaseSensitive := True;
    Folders.Sorted := True;
    for I := 0 to FCount - 1 do
    begin
      if not Folders.Find(UTF8LowerCase(FItems[I].Folder), K) then
      begin
        G := Length(Groups);
        SetLength(Groups, G + 1);
        Groups[G] := Default(TGroup);
        Groups[G].Before := I < AFirst;
        Groups[G].Sorted := True;
        Folders.AddObject(UTF8LowerCase(FItems[I].Folder), TObject(PtrInt(G)));
      end
      else
        G := PtrInt(Folders.Objects[K]);
      with Groups[G] do
      begin
        if Count = Length(Files) then SetLength(Files, Count * 2 + 16);
        K := Count;
        if Before and (I < AFirst) then
          Sorted := Sorted and ((Count = 0) or (CompareAsExplorer(NameOf(Files[Count - 1]), NameOf(I)) <= 0))
        else if Before then
        begin
          { it goes where the files beside it go }
          FItems[I].Root := FItems[Files[0]].Root;
          if Sorted then
          begin
            Low_ := 0;
            High_ := Count;
            while Low_ < High_ do
            begin
              K := (Low_ + High_) div 2;
              if CompareAsExplorer(NameOf(Files[K]), NameOf(I)) <= 0 then Low_ := K + 1 else High_ := K;
            end;
            K := Low_;
          end;
        end;
        for N := Count downto K + 1 do Files[N] := Files[N - 1];
        Files[K] := I;
        Inc(Count);
      end;
    end;
  finally
    Folders.Free;
  end;
  New := nil;
  SetLength(New, FCount);
  N := 0;
  InPlace := True;
  for G := 0 to High(Groups) do
    for K := 0 to Groups[G].Count - 1 do
    begin
      if Groups[G].Files[K] <> N then InPlace := False;
      if (Groups[G].Files[K] >= AFirst) and (FFirstAdded < 0) then FFirstAdded := N;
      New[N] := FItems[Groups[G].Files[K]];
      Inc(N);
    end;
  if not InPlace then
    for I := 0 to FCount - 1 do FItems[I] := New[I];
end;

procedure TConvertList.SetLast(I: Integer; const AFile: TJobFile; const AKey: string);
begin
  if (I < 0) or (I >= FCount) then Exit;
  FItems[I].Last := AFile;
  FItems[I].Last.Kept := False;
  FItems[I].LastKey := AKey;
end;

function TConvertList.AddPath(const APath: string): Integer;
var
  Before: Integer;
begin
  Before := FCount;
  Result := TakePath(APath);
  SetRoots(Before);
  GroupByFolder(Before);
end;

function TConvertList.TakePath(const APath: string): Integer;
var
  Files: TStringList;
  I, Before: Integer;
begin
  Result := 0;
  if APath = '' then Exit;
  if (not IsCuePath(APath)) and DirectoryExists(LongPath(APath)) then Result := AddFolder(APath)
  else if SameText(ExtractFileExt(APath), '.cue') then
  begin
    { a cue file stands for the music files it names }
    Files := TStringList.Create;
    try
      CueMusicFilesOf(APath, Files);
      Before := FCount;
      for I := 0 to Files.Count - 1 do AddFile(Files[I]);
      Result := FCount - Before;
      if Files.Count = 0 then Inc(FSkipped);
    finally
      Files.Free;
    end;
  end
  else
  begin
    Before := FCount;
    AddFile(APath);
    Result := FCount - Before;
  end;
end;

function TConvertList.AddPaths(const APaths: array of string): Integer;
var
  Folders: TStringList;
  Parts: array of TStringList;     // the paths of each folder
  Dir: string;
  I, K, Before: Integer;
begin
  Result := 0;
  Before := FCount;
  Parts := nil;
  Folders := TStringList.Create;
  try
    Folders.UseLocale := False;
    Folders.CaseSensitive := True;
    Folders.Sorted := True;
    for I := 0 to High(APaths) do
    begin
      Dir := UTF8LowerCase(ExtractFilePath(ExcludeTrailingPathDelimiter(APaths[I])));
      if not Folders.Find(Dir, K) then
      begin
        SetLength(Parts, Length(Parts) + 1);
        Parts[High(Parts)] := TStringList.Create;
        Folders.AddObject(Dir, Parts[High(Parts)]);
        Folders.Find(Dir, K);
      end;
      TStringList(Folders.Objects[K]).Add(APaths[I]);
    end;
    for I := 0 to High(Parts) do
    begin
      Parts[I].CustomSort(@CompareNames);
      for K := 0 to Parts[I].Count - 1 do Inc(Result, TakePath(Parts[I][K]));
    end;
  finally
    for I := 0 to High(Parts) do Parts[I].Free;
    Folders.Free;
  end;
  SetRoots(Before);
  GroupByFolder(Before);
end;

function TConvertList.AddListFile(const AFile: string): Integer;
var
  L: TStringList;
  I, Before: Integer;
begin
  Result := 0;
  Before := FCount;
  L := TStringList.Create;
  try
    if not ReadListFile(AFile, L) then Exit(-1);
    for I := 0 to L.Count - 1 do Inc(Result, TakePath(L[I]));
    SetRoots(Before);
    GroupByFolder(Before);
  finally
    L.Free;
  end;
end;

procedure TConvertList.Remove(const ARows: array of Integer);
var
  Gone: array of Boolean;
  I, N: Integer;
begin
  if FCount = 0 then Exit;
  Gone := nil;
  SetLength(Gone, FCount);
  for I := 0 to High(ARows) do
    if (ARows[I] >= 0) and (ARows[I] < FCount) then Gone[ARows[I]] := True;
  N := 0;
  FSeen.Clear;
  for I := 0 to FCount - 1 do
    if not Gone[I] then
    begin
      if N <> I then FItems[N] := FItems[I];
      FSeen.Add(UTF8LowerCase(FItems[N].Path));
      Inc(N);
    end;
  for I := N to FCount - 1 do FItems[I] := Default(TConvertItem);
  FCount := N;
end;

procedure TConvertList.Clear;
begin
  FItems := nil;
  FCount := 0;
  FSeen.Clear;
end;

function PathTail(const APath: string; AMaxW: Single; AWidth: TTextWidthFunc): string;
const
  DOTS = #$E2#$80#$A6;   // the ellipsis
var
  I, N: Integer;
  Tail: string;
begin
  Result := APath;
  if (APath = '') or (AMaxW <= 0) or (AWidth(APath) <= AMaxW) then Exit;
  { whole folder names from the end: the shortest tail that begins at a
    delimiter and fits }
  Result := '';
  for I := 2 to Length(APath) do
    if APath[I] in ['\', '/'] then
    begin
      Tail := DOTS + Copy(APath, I, MaxInt);
      if AWidth(Tail) <= AMaxW then
      begin
        Result := Tail;
        Exit;
      end;
    end;
  { not even the last name fits: the end of it, letter by letter (whole
    characters of UTF-8) }
  N := UTF8Length(APath);
  for I := 1 to N do
  begin
    Tail := DOTS + UTF8Copy(APath, I + 1, N);
    if AWidth(Tail) <= AMaxW then
    begin
      Result := Tail;
      Exit;
    end;
  end;
  Result := DOTS;
end;
end.
