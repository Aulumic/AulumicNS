unit ACExtras;

{ ==============================================================================
  Aulumic Converter - ACExtras
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The covers and booklets that go along with an album: the pictures and PDF
  files of its folder, and of the folders in it that hold no music (Scans,
  Artwork). Only an album whose music is all in the list takes them along - a
  single song does not. An album in disc folders (CD1, CD2) also takes those
  of the folder around them, when every disc is in the list. Folders that are
  no album - the desktop, the downloads, the top of a drive, one with
  hundreds of pictures - give nothing.

  PlanExtras lists folders, so it runs on a worker of the job; nothing is
  copied here.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  { one file of the list that was made: where it came from and what became of it }
  TMadeFile = record
    Source: string;      // a music file (or a track of a cue sheet)
    Target: string;      // its new file; '': none was made
  end;

  TExtraFile = record
    Source: string;
    Target: string;      // '': Source is a folder that holds more than EXTRAS_MAX of them; none is taken
  end;
  TExtraFiles = array of TExtraFile;

  TExtraStop = function: Boolean of object;

{ AFiles: every file of the list. ANewRoot: the one folder all new files went
  into ('' when they lie next to the originals): the folder around disc
  folders is only repeated below it. AStop is asked before each folder. }
function PlanExtras(const AFiles: array of TMadeFile; const ANewRoot: string; AStop: TExtraStop = nil): TExtraFiles;

function IsExtraFile(const AName: string): Boolean;

{ One of the folders Windows keeps for a person, or the top of a drive or
  share: music lies in it, but it is no album }
function IsNoAlbum(const ADir: string): Boolean;

const
  EXTRAS_MAX = 200;

implementation

uses
  Windows, LazUTF8, AuAudioTypes, uAudioUtils, ACTags, ACJobs;

const
  TEMP_MARK = '.~.';
  { folders in folders in the album's folder; deeper ones are something else }
  MAX_DEPTH = 4;
  EXTRA_EXTS: array[0..9] of string = ('.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.tif', '.tiff', '.jfif', '.pdf');

type
  TNames = array of string;

  { what a folder holds, itself: names without a path }
  TListing = record
    Music, Extras, Folders: TNames;
  end;

function IsExtraFile(const AName: string): Boolean;
var
  Ext: string;
  I: Integer;
begin
  Result := False;
  Ext := LowerCase(ExtractFileExt(AName));
  for I := 0 to High(EXTRA_EXTS) do
    if Ext = EXTRA_EXTS[I] then Exit(Pos(TEMP_MARK, AName) = 0);
end;

type
  TKnownFolders = array[0..14] of TGUID;

const
  { profile, desktop, documents, downloads, music, pictures, videos, OneDrive;
    those everybody shares: the folder itself, desktop, documents, downloads,
    music, pictures, videos }
  KNOWN_FOLDERS: TKnownFolders = (
    '{5E6C858F-0E22-4760-9AFE-EA3317B67173}', '{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}',
    '{FDD39AD0-238F-46AF-ADB4-6C85480369C7}', '{374DE290-123F-4565-9164-39C4925E467B}',
    '{4BD8D571-6D19-48D3-BE97-422220080E43}', '{33E28130-4E1E-4676-835A-98395C3BC3BB}',
    '{18989B1D-99B5-455B-841C-AB7C74E4DDFC}', '{A52BBA46-E9E1-435F-B3D9-28DAA648C0F6}',
    '{DFDF76A2-C82A-4D63-906A-5644AC457385}', '{C4AA340D-F20F-4863-AFEF-F87EF2E6BA25}',
    '{ED4824AF-DCE4-45A8-81E2-FC7965083634}', '{3D644C9B-1FB8-4F30-9B45-F670235F79C0}',
    '{3214FAB5-9757-4298-BB61-92A9DEAA44FF}', '{B6EBFB86-6907-413C-9AF7-4FC2ABF07CC5}',
    '{2400183A-6185-49FB-A2D8-4A392A602BA3}');
  { a second OneDrive: that of a company }
  ONEDRIVES: array[0..1] of string = ('OneDriveConsumer', 'OneDriveCommercial');

function SHGetKnownFolderPath(const AId: TGUID; AFlags: DWORD; AToken: THandle; out APath: PWideChar): HRESULT; stdcall;
  external 'shell32.dll';
procedure CoTaskMemFree(P: Pointer); stdcall; external 'ole32.dll';

function IsNoAlbum(const ADir: string): Boolean;
var
  Dir: string;
  P: PWideChar;
  I: Integer;
begin
  Dir := ExcludeTrailingPathDelimiter(FullPath(ADir));
  Result := UTF8CompareText(Dir, ExtractFileDrive(Dir)) = 0;
  for I := 0 to High(KNOWN_FOLDERS) do
  begin
    if Result then Exit;
    P := nil;
    if SHGetKnownFolderPath(KNOWN_FOLDERS[I], 0, 0, P) = S_OK then
      Result := UTF8CompareText(Dir, ExcludeTrailingPathDelimiter(UTF8Encode(UnicodeString(P)))) = 0;
    CoTaskMemFree(P);
  end;
  for I := 0 to High(ONEDRIVES) do
    if (not Result) and (SysUtils.GetEnvironmentVariable(ONEDRIVES[I]) <> '') then
      Result := UTF8CompareText(Dir, ExcludeTrailingPathDelimiter(UTF8Encode(
        SysUtils.GetEnvironmentVariable(UnicodeString(ONEDRIVES[I]))))) = 0;
end;

procedure Put(var ANames: TNames; const AName: string);
begin
  SetLength(ANames, Length(ANames) + 1);
  ANames[High(ANames)] := AName;
end;

{ ADir ends with its delimiter. Hidden files stay behind: other programs keep
  small copies of covers that way. }
function ListFolder(const ADir: string): TListing;
var
  SR: TSearchRec;
begin
  Result := Default(TListing);
  if FindFirst(LongPath(ADir) + '*', faAnyFile, SR) <> 0 then
  begin
    SysUtils.FindClose(SR);
    Exit;
  end;
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') or (SR.Attr and (FILE_ATTRIBUTE_HIDDEN or FILE_ATTRIBUTE_SYSTEM) <> 0) then Continue;
      if SR.Attr and faDirectory <> 0 then
      begin
        { a link to a folder leads out of the album }
        if SR.Attr and FILE_ATTRIBUTE_REPARSE_POINT = 0 then Put(Result.Folders, SR.Name);
      end
      else if IsValidMusicFile(SR.Name) then
      begin
        if Pos(TEMP_MARK, SR.Name) = 0 then Put(Result.Music, SR.Name);
      end
      else if IsExtraFile(SR.Name) then Put(Result.Extras, SR.Name);
    until FindNext(SR) <> 0;
  finally
    SysUtils.FindClose(SR);
  end;
end;

function PlanExtras(const AFiles: array of TMadeFile; const ANewRoot: string; AStop: TExtraStop): TExtraFiles;
var
  { in small letters: the music files of the list, their folders, the folders
    looked at }
  Known, Sources, Seen: TStringList;
  List: TExtraFiles;
  I: Integer;

  function Key(const APath: string): string;
  begin
    Result := UTF8LowerCase(APath);
  end;

  function Stop: Boolean;
  begin
    Result := Assigned(AStop) and AStop();
  end;

  procedure Take(const ASource, ATarget: string);
  begin
    SetLength(List, Length(List) + 1);
    List[High(List)].Source := ASource;
    List[High(List)].Target := ATarget;
  end;

  { The pictures and booklets of a folder in the album's folder and of those in
    it. False when there is music anywhere in it: then nothing of it was taken. }
  function TakeQuietFolder(const ADir, ATarget: string; ADepth: Integer): Boolean;
  var
    L: TListing;
    J, Was: Integer;
  begin
    if (ADepth > MAX_DEPTH) or Stop then Exit(False);
    Was := Length(List);
    L := ListFolder(ADir);
    Result := Length(L.Music) = 0;
    if Result then
      for J := 0 to High(L.Folders) do
        if not TakeQuietFolder(ADir + L.Folders[J] + PathDelim, ATarget + L.Folders[J] + PathDelim, ADepth + 1) then
          Result := False;
    if not Result then
    begin
      SetLength(List, Was);
      Exit;
    end;
    for J := 0 to High(L.Extras) do Take(ADir + L.Extras[J], ATarget + L.Extras[J]);
  end;

  { every music file in ADir and below it is in the list }
  function AllListed(const ADir: string; ADepth: Integer): Boolean;
  var
    L: TListing;
    J: Integer;
  begin
    Result := False;
    if (ADepth > MAX_DEPTH) or Stop then Exit;
    L := ListFolder(ADir);
    for J := 0 to High(L.Music) do
      if Known.IndexOf(Key(ADir + L.Music[J])) < 0 then Exit;
    for J := 0 to High(L.Folders) do
      if not AllListed(ADir + L.Folders[J] + PathDelim, ADepth + 1) then Exit;
    Result := True;
  end;

  { the folder ADir itself, and those in it without music; a new folder that
    was made in it is passed over }
  procedure TakeFolder(const ADir, ATarget: string; const L: TListing);
  var
    J, Was: Integer;
    Sub: string;
  begin
    if IsNoAlbum(ADir) then Exit;
    Was := Length(List);
    for J := 0 to High(L.Extras) do Take(ADir + L.Extras[J], ATarget + L.Extras[J]);
    for J := 0 to High(L.Folders) do
    begin
      Sub := ADir + L.Folders[J] + PathDelim;
      if Key(Sub) <> Key(ATarget) then TakeQuietFolder(Sub, ATarget + L.Folders[J] + PathDelim, 1);
    end;
    if Length(List) - Was > EXTRAS_MAX then
    begin
      SetLength(List, Was);
      Take(ADir, '');
    end;
  end;

  procedure LookAt(const ADir, ATarget: string);
  var
    L: TListing;
    J: Integer;
    Parent, ParentTarget, Root: string;
  begin
    if Stop or (Key(ADir) = Key(ATarget)) then Exit;
    L := ListFolder(ADir);
    { an album of which only some songs are converted keeps its pictures }
    for J := 0 to High(L.Music) do
      if Known.IndexOf(Key(ADir + L.Music[J])) < 0 then Exit;
    TakeFolder(ADir, ATarget, L);
    { the folder around the discs of an album }
    if (ANewRoot = '') or not IsDiscFolderName(ExtractFileName(ExcludeTrailingPathDelimiter(ADir))) then Exit;
    Parent := ExtractFilePath(ExcludeTrailingPathDelimiter(ADir));
    ParentTarget := ExtractFilePath(ExcludeTrailingPathDelimiter(ATarget));
    Root := IncludeTrailingPathDelimiter(ANewRoot);
    if (Length(ParentTarget) <= Length(Root)) or (Key(Copy(ParentTarget, 1, Length(Root))) <> Key(Root)) then Exit;
    { one with music of the list in it has its own turn }
    if (Sources.IndexOf(Key(Parent)) >= 0) or (Seen.IndexOf(Key(Parent)) >= 0) then Exit;
    Seen.Add(Key(Parent));
    { asked first: these folders are large }
    if IsNoAlbum(Parent) then Exit;
    if AllListed(Parent, 0) then TakeFolder(Parent, ParentTarget, ListFolder(Parent));
  end;

  function NewList: TStringList;
  begin
    Result := TStringList.Create;
    { compared by their bytes }
    Result.UseLocale := False;
    Result.CaseSensitive := True;
    Result.Sorted := True;
    Result.Duplicates := dupIgnore;
  end;

var
  Dir, Real: string;
begin
  List := nil;
  Known := NewList;
  Sources := NewList;
  Seen := NewList;
  try
    for I := 0 to High(AFiles) do
    begin
      Real := FullPath(CueRealFile(AFiles[I].Source));
      Known.Add(Key(Real));
      if AFiles[I].Target <> '' then Sources.Add(Key(ExtractFilePath(Real)));
    end;
    for I := 0 to High(AFiles) do
      if AFiles[I].Target <> '' then
      begin
        Dir := ExtractFilePath(FullPath(CueRealFile(AFiles[I].Source)));
        if Seen.IndexOf(Key(Dir)) >= 0 then Continue;
        Seen.Add(Key(Dir));
        LookAt(Dir, ExtractFilePath(FullPath(AFiles[I].Target)));
      end;
  finally
    Seen.Free;
    Sources.Free;
    Known.Free;
  end;
  Result := List;
end;

end.
