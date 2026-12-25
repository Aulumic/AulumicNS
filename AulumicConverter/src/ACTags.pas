unit ACTags;

{ ==============================================================================
  Aulumic Converter - ACTags
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The tags and pictures of a source file, made ready for the new file. The
  source is read with the tag readers of Aulumic and never written to; the
  writers of the converter put the result into the new file (the comment and
  picture blocks of a FLAC file, the ID3v2 tag of a WAV, AIFF or DSF file, the
  APE tag of a Monkey's Audio file).

  Three ways:
  - An ID3 tag for a file that keeps an ID3 tag: the tag as it is, frame for
    frame, without the frames that describe the old file's encoding.
  - Anything else: the fields Aulumic shows (title, artist, album ...) as it
    reads them, and every other text field under its name - a field of a
    Vorbis comment becomes a TXXX frame of that name and the other way round.
    Frames of an ID3 tag that are no text are not carried over this way.
  - A track of a cue sheet: the tags of its file, with what the sheet says
    about the track in their place. The sheet itself, the lyrics and the
    track total of the file are left out.

  ReplayGain values are carried over only when the level of the sound stays
  what it was. A cue track gets the values its sheet gives.

  TagsAsExpected reads the new file as Aulumic would and compares the fields
  and the first picture with those of the source.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TTagTarget = (ttVorbis, ttId3, ttApe, ttMp4);

  TNewTags = record
    { there is something to write }
    Present: Boolean;
    { ttVorbis: the content of a comment block. ttId3: a whole ID3v2 tag.
      ttApe: a whole APE tag. ttMp4: the entries of the tag list of an MP4
      file, one after the other. }
    Comment: TBytes;
    { ttVorbis: the contents of picture blocks }
    Pictures: array of TBytes;
    { the tag of the source was not read to its end, or something of it does
      not fit the new file }
    Incomplete: Boolean;
    Note: string;
    { what a reader of the new file must find ('' and 0: not compared) }
    Title, Artist, AlbumArtist, Album, Genre, Composer, Performer, Work: string;
    TrackNumber, DiscNumber, Year: Integer;
    CheckCover: Boolean;
    Cover: TBytes;
    { the new file is marked as recorded with pre-emphasis: the source was
      and its sound did not go through the de-emphasis filter }
    Marked: Boolean;
  end;

const
  { the largest content of a block of a FLAC file }
  FLAC_BLOCK_MAX = (1 shl 24) - 1;

{ The tags of ASource (a music file or a track of a cue sheet) for a new file.
  ALevelKept: the sound keeps its level. A source marked as recorded with
  pre-emphasis gives a marked file (a cue track: PRE_EMPHASIS=1 for the FLAGS
  line of its sheet) unless ANoMark (a DSD file that becomes PCM). AVendor: the
  vendor text of a comment block. False (ATags.Present too) when the source has
  nothing to carry over. }
function BuildTags(const ASource: string; ATarget: TTagTarget; ALevelKept, ANoMark: Boolean;
  const AVendor: string; out ATags: TNewTags): Boolean;

{ A tag that holds the mark of a recording made with pre-emphasis alone (for a
  conversion that copies no tags) }
procedure BuildMarkTag(ATarget: TTagTarget; const AVendor: string; out ATags: TNewTags);

{ True when ANewFile reads as ATags says. AWhat: the first field that does not. }
function TagsAsExpected(const ANewFile: string; const ATags: TNewTags; out AWhat: string): Boolean;

{ A file name without ending for the new file of ASource: the name of the
  source, or for a track of a cue sheet its number and title }
function SuggestedName(const ASource: string): string;
{ The same for a track of a cue sheet whose title is known }
function CueTrackName(const ASource, ATitle: string): string;

{ Width, height and bits per pixel of a JPEG or PNG picture (0: not known) }
procedure PictureSize(const AData: TBytes; out AWidth, AHeight, ADepth: Integer);
{ The full path of a name, without asking a drive when it is one already:
  ExpandFileName changes to the drive of every path and back, which takes a
  third of a millisecond on a share and waits for a drive that sleeps }
function FullPath(const AName: string): string;

implementation
uses
  LazUTF8, AuAudioTypes, AudioTag, basetag, tag_id3v2, tag_vorbis, file_ape, file_m4a, ALMp4, ALMetadata;

const
  ID3_VERSION = 3;
  { a text frame larger than this is not written: a reader would pass over it }
  ID3_TEXT_MAX = 60000;
  ID3_COMMENT_CHARS = 30000;
  VORBIS_FIELD_MAX = 1 shl 20;
  NAME_MAX = 120;
  { an APE tag: head and foot, the most the whole tag may take, the flags }
  APE_HEAD_BYTES = 32;
  APE_TAG_MAX = 32 * 1024 * 1024;
  MP4_LIST_MAX = 32 * 1024 * 1024;
  { Aulumic's reader: a larger cover is not shown, and a field is read up to
    this many bytes }
  COVER_READ_MAX = 15728640;
  FIELD_READ_MAX = 512;
  PICTURE_FRONT = 3;               // the kind of a front cover
  APE_KEY_MAX = 255;
  { more items than this and a reader takes the tag for a damaged one }
  APE_ITEMS_MAX = 65536;
  APE_FLAG_HAS_HEADER = Cardinal(1) shl 31;
  APE_FLAG_IS_HEADER = Cardinal(1) shl 29;
  APE_KIND_BINARY = 2;
  { the pictures of an APE tag by their kind, in the order of the kinds of
    an ID3v2 picture }
  APE_COVER_KINDS: array[0..20] of string = ('Other', 'Icon', 'Other Icon', 'Front', 'Back', 'Leaflet', 'Media',
    'Lead Artist', 'Artist', 'Conductor', 'Band', 'Composer', 'Lyricist', 'Recording Location',
    'During Recording', 'During Performance', 'Video Capture', 'Fish', 'Illustration', 'Band Logotype',
    'Publisher Logotype');

  NOTE_UNREAD = 'The tag of the source could not be read to its end.';
  NOTE_LEFT = 'Not everything of the source''s tag fits the new file.';

  { fields Aulumic reads itself: taken from its reading, not from the frames }
  MAIN_NAMES: array[0..13] of string = ('TITLE', 'ARTIST', 'ALBUM', 'ALBUMARTIST', 'ALBUM ARTIST', 'GENRE',
    'COMPOSER', 'PERFORMER', 'WORK', 'COMMENT', 'TRACKNUMBER', 'TRACK', 'DISCNUMBER', 'DATE');
  { several values are several fields in a Vorbis comment }
  MULTI_NAMES: array[0..4] of string = ('ARTIST', 'ALBUMARTIST', 'GENRE', 'COMPOSER', 'PERFORMER');
  { what describes the old file, not the music }
  DROP_NAMES: array[0..12] of string = ('ENCODER', 'ENCODEDBY', 'ENCODED-BY', 'ENCODED BY', 'ENCODERSETTINGS',
    'ENCODING', 'WAVEFORMATEXTENSIBLE_CHANNEL_MASK', 'ITUNSMPB', 'ITUNNORM', 'ITUNPGAP', 'LENGTH', 'TLEN',
    'ENCODER SETTINGS');
  { what belongs to a whole file, not to one of the tracks cut from it }
  CUE_DROP_NAMES: array[0..4] of string = ('CUESHEET', 'ISRC', 'LYRICS', 'UNSYNCEDLYRICS', 'TRACKTOTAL');
  DROP_FRAMES: array[0..9] of string = ('TLEN', 'TENC', 'TSSE', 'TFLT', 'TLE', 'TEN', 'TSS', 'TFT', 'TSIZ', 'TSI');
  LEVEL_FRAMES: array[0..3] of string = ('RVA2', 'RVAD', 'RVA', 'RGAD');
  { the mark of a recording made with pre-emphasis, in both spellings }
  MARK_NAMES: array[0..1] of string = ('PRE_EMPHASIS', 'PRE-EMPHASIS');

  { text frames of an ID3 tag and the names of their fields in a Vorbis comment }
  PAIR_COUNT = 18;
  PAIR_FRAME: array[0..PAIR_COUNT - 1] of string = ('TCOP', 'TSRC', 'TPUB', 'TBPM', 'TIT1', 'TIT3', 'TEXT', 'TPE4',
    'TCMP', 'TSOP', 'TSOA', 'TSOT', 'TSO2', 'TKEY', 'TLAN', 'TMOO', 'TOPE', 'TOAL');
  PAIR_NAME: array[0..PAIR_COUNT - 1] of string = ('COPYRIGHT', 'ISRC', 'ORGANIZATION', 'BPM', 'GROUPING',
    'SUBTITLE', 'LYRICIST', 'REMIXER', 'COMPILATION', 'ARTISTSORT', 'ALBUMSORT', 'TITLESORT', 'ALBUMARTISTSORT',
    'KEY', 'LANGUAGE', 'MOOD', 'ORIGINALARTIST', 'ORIGINALALBUM');
  { the frames of an ID3v2.2 tag under their later names }
  OLD_COUNT = 22;
  OLD_FRAME: array[0..OLD_COUNT - 1] of string = ('TXX', 'TRK', 'TPA', 'TCR', 'TRC', 'TPB', 'TBP', 'TT1', 'TT3',
    'TXT', 'TP4', 'TCP', 'TSP', 'TSA', 'TST', 'TS2', 'TKE', 'TLA', 'TOA', 'TOT', 'COM', 'ULT');
  NEW_FRAME: array[0..OLD_COUNT - 1] of string = ('TXXX', 'TRCK', 'TPOS', 'TCOP', 'TSRC', 'TPUB', 'TBPM', 'TIT1',
    'TIT3', 'TEXT', 'TPE4', 'TCMP', 'TSOP', 'TSOA', 'TSOT', 'TSO2', 'TKEY', 'TLAN', 'TOPE', 'TOAL', 'COMM', 'USLT');

type
  TField = record
    Name, Value: string;
  end;

  TPicture = record
    Kind: Integer;
    Mime, Description: string;
    Data: TBytes;
  end;

  { The tags of a file as names and values }
  TFieldSet = class
  public
    Fields: array of TField;
    Pictures: array of TPicture;
    Entries: array of TBytes;   // of an MP4 file, for another one: as they are
    Left: Boolean;      // something was left out
    procedure Add(const AName, AValue: string);
    procedure Take(const AName: string);
    function Has(const AName: string): Boolean;
    function ValueOf(const AName: string): string;
  end;

function InList(const AName: string; const AList: array of string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AList) do
    if AList[I] = AName then Exit(True);
  Result := False;
end;

function IsLevelName(const AName: string): Boolean;
begin
  Result := (Pos('REPLAYGAIN_', AName) = 1) or (Pos('R128_', AName) = 1);
end;

{ A name a field of a Vorbis comment may have }
function NameAllowed(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := (AName <> '') and (Length(AName) <= 255);
  if Result then
    for I := 1 to Length(AName) do
      if (AName[I] < #$20) or (AName[I] > #$7D) or (AName[I] = '=') then Exit(False);
end;

{ TFieldSet }

{ A text that is not UTF-8 although its tag says so: a program wrote it in the
  code page of Windows. A long one may only be cut off inside a letter. }
function ValidText(const AText: string): string;
begin
  Result := AText;
  if (Length(AText) < FIELD_READ_MAX - 4) and (FindInvalidUTF8Codepoint(PChar(AText), Length(AText)) >= 0) then
    Result := WinCPToUTF8(AText);
end;

procedure TFieldSet.Add(const AName, AValue: string);
var
  N: Integer;
begin
  if (AName = '') or (Trim(AValue) = '') then Exit;
  N := Length(Fields);
  SetLength(Fields, N + 1);
  Fields[N].Name := AName;
  Fields[N].Value := ValidText(AValue);
end;

procedure TFieldSet.Take(const AName: string);
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to High(Fields) do
    if Fields[I].Name <> AName then
    begin
      if N <> I then Fields[N] := Fields[I];
      Inc(N);
    end;
  SetLength(Fields, N);
end;

function TFieldSet.Has(const AName: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(Fields) do
    if Fields[I].Name = AName then Exit(True);
  Result := False;
end;

function TFieldSet.ValueOf(const AName: string): string;
var
  I: Integer;
begin
  for I := 0 to High(Fields) do
    if Fields[I].Name = AName then Exit(Fields[I].Value);
  Result := '';
end;

{ --- pictures -------------------------------------------------------------- }

procedure PictureSize(const AData: TBytes; out AWidth, AHeight, ADepth: Integer);
var
  P, Len, Marker, Parts: Integer;
begin
  AWidth := 0;
  AHeight := 0;
  ADepth := 0;
  Len := Length(AData);
  if (Len >= 26) and (AData[0] = $89) and (AData[1] = $50) and (AData[2] = $4E) and (AData[3] = $47) then
  begin
    AWidth := (AData[16] shl 24) or (AData[17] shl 16) or (AData[18] shl 8) or AData[19];
    AHeight := (AData[20] shl 24) or (AData[21] shl 16) or (AData[22] shl 8) or AData[23];
    case AData[25] of
      0: Parts := 1;
      2: Parts := 3;
      4: Parts := 2;
      6: Parts := 4;
    else
      Parts := 0;     // a palette
    end;
    if Parts = 0 then ADepth := 24 else ADepth := AData[24] * Parts;
    if (AWidth <= 0) or (AHeight <= 0) then
    begin
      AWidth := 0;
      AHeight := 0;
      ADepth := 0;
    end;
    Exit;
  end;
  if (Len < 4) or (AData[0] <> $FF) or (AData[1] <> $D8) then Exit;
  { the segments of a JPEG file up to the one that says its size }
  P := 2;
  while P + 9 < Len do
  begin
    if AData[P] <> $FF then Exit;
    Marker := AData[P + 1];
    if Marker = $FF then
    begin
      Inc(P);
      Continue;
    end;
    if (Marker >= $C0) and (Marker <= $CF) and (Marker <> $C4) and (Marker <> $C8) and (Marker <> $CC) then
    begin
      AHeight := (AData[P + 5] shl 8) or AData[P + 6];
      AWidth := (AData[P + 7] shl 8) or AData[P + 8];
      ADepth := AData[P + 4] * AData[P + 9];
      Exit;
    end;
    if (Marker = $D9) or (Marker = $DA) then Exit;
    P := P + 2 + ((AData[P + 2] shl 8) or AData[P + 3]);
  end;
end;

procedure TakePictures(ATags: TTags; ASet: TFieldSet);
var
  I, N: Integer;
  Img: TImageElement;
begin
  for I := 0 to ATags.ImageCount - 1 do
  begin
    Img := ATags.Images[I];
    if (Img = nil) or (Img.Image = nil) or (Img.Image.Size <= 0) then Continue;
    N := Length(ASet.Pictures);
    SetLength(ASet.Pictures, N + 1);
    ASet.Pictures[N].Kind := Img.PictureType;
    ASet.Pictures[N].Mime := Img.MIMEType;
    ASet.Pictures[N].Description := Img.Description;
    SetLength(ASet.Pictures[N].Data, Img.Image.Size);
    Img.Image.Position := 0;
    Img.Image.ReadBuffer(ASet.Pictures[N].Data[0], Img.Image.Size);
    Img.Image.Position := 0;
  end;
end;

{ --- from the source ------------------------------------------------------- }

{ A number and the total behind its '/' }
procedure SplitTotal(const AText: string; out ATotal: string);
var
  P: Integer;
begin
  ATotal := '';
  P := Pos('/', AText);
  if P > 0 then ATotal := Trim(Copy(AText, P + 1, MaxInt));
  if StrToIntDef(ATotal, 0) <= 0 then ATotal := '';
end;

function LaterFrameName(const AId: string): string;
var
  I: Integer;
begin
  Result := UpperCase(Trim(AId));
  for I := 0 to OLD_COUNT - 1 do
    if OLD_FRAME[I] = Result then Exit(NEW_FRAME[I]);
end;

{ The fields beside those Aulumic reads itself }
procedure TakeOtherFields(ATags: TTags; ASet: TFieldSet);
var
  I, K: Integer;
  F: TFrameElement;
  Id, Name, Desc, Value, Total: string;
  HasComment: Boolean;
begin
  HasComment := False;
  for I := 0 to ATags.Count - 1 do
    if (ATags.Frames[I] <> nil) and SameText(Trim(ATags.Frames[I].ID), 'COMMENT') then HasComment := True;

  for I := 0 to ATags.Count - 1 do
  begin
    F := ATags.Frames[I];
    if (F = nil) or (F is TImageElement) then Continue;
    if F.Size > VORBIS_FIELD_MAX then
    begin
      ASet.Left := True;
      Continue;
    end;
    Name := '';
    Value := '';
    if ATags is TVorbisTags then
    begin
      Name := UpperCase(Trim(F.ID));
      Value := F.AsString;
      { without a COMMENT field, DESCRIPTION is the comment Aulumic reads }
      if (Name = 'DESCRIPTION') and not HasComment then Continue;
      if (Name = 'TRACKNUMBER') or (Name = 'DISCNUMBER') then
      begin
        SplitTotal(Value, Total);
        if Name = 'TRACKNUMBER' then Name := 'TRACKTOTAL' else Name := 'DISCTOTAL';
        if (Total <> '') and not ASet.Has(Name) then ASet.Add(Name, Total);
        Continue;
      end;
      if Name = 'TOTALTRACKS' then Name := 'TRACKTOTAL';
      if Name = 'TOTALDISCS' then Name := 'DISCTOTAL';
      if ((Name = 'TRACKTOTAL') or (Name = 'DISCTOTAL')) and ASet.Has(Name) then Continue;
    end
    else if F is TID3Frame then
    begin
      Id := LaterFrameName(F.ID);
      if Id = 'TXXX' then
      begin
        if not TID3Frame(F).SplitTextPair(Desc, Value) then Continue;
        Name := UpperCase(Trim(Desc));
      end
      else if (Id = 'TRCK') or (Id = 'TPOS') then
      begin
        SplitTotal(F.AsString, Total);
        if Id = 'TRCK' then Name := 'TRACKTOTAL' else Name := 'DISCTOTAL';
        if (Total <> '') and not ASet.Has(Name) then ASet.Add(Name, Total);
        Continue;
      end
      else if (Id = 'TDRC') or (Id = 'TYER') or (Id = 'TYE') then
        Continue     // the date comes from Aulumic's reading
      else
      begin
        for K := 0 to PAIR_COUNT - 1 do
          if PAIR_FRAME[K] = Id then Name := PAIR_NAME[K];
        if Name = '' then
        begin
          { a frame that is no text, or one without a field of its own }
          if (Length(Id) > 0) and (Id[1] <> 'T') and (Id <> 'COMM') then ASet.Left := True;
          Continue;
        end;
        Value := F.AsString;
      end;
    end
    else
      Continue;

    if InList(Name, MAIN_NAMES) or InList(Name, DROP_NAMES) then Continue;
    if not NameAllowed(Name) then
    begin
      ASet.Left := True;
      Continue;
    end;
    ASet.Add(Name, Value);
  end;
end;

{ What an MP4 file says that has no name as a field: the sign for an album of
  several artists becomes the field other formats have for it; the names to
  sort by, the tempo and the like go into another MP4 file as they are. What
  a shop wrote about the purchase stays behind. }
procedure TakeMp4Entries(const AFile: string; AKeep: Boolean; ASet: TFieldSet);
const
  SHOP: array[0..10] of string = ('apID', 'akID', 'atID', 'cnID', 'geID', 'plID', 'sfID', 'cmID', 'purd', 'ownr', 'xid ');
var
  M: TMp4File;
  I, K: Integer;
  Name: string;
begin
  M := TMp4File.Create(AFile, True, False);
  try
    for I := 0 to High(M.Tags) do
      if (M.Tags[I].Name = 'cpil') and (Length(M.Tags[I].Data) > 0) and (M.Tags[I].Data[High(M.Tags[I].Data)] = 1) and
        not ASet.Has('COMPILATION') then ASet.Add('COMPILATION', '1');
    if not AKeep then Exit;
    for K := 0 to M.TagBoxCount - 1 do
    begin
      Name := M.TagBoxName(K);
      if (Length(Name) <> 4) or (Name = '----') or (Name = 'covr') or (Name = 'cpil') or (Name = 'free') or
        (M4aFieldName(Name) <> '') or InList(Name, SHOP) then Continue;
      if (Length(M.TagBox(K)) < 8) or not CompareMem(@M.TagBox(K)[4], @Name[1], 4) then Continue;
      SetLength(ASet.Entries, Length(ASet.Entries) + 1);
      ASet.Entries[High(ASet.Entries)] := M.TagBox(K);
    end;
  finally
    M.Free;
  end;
end;

{ The ReplayGain lines of a cue sheet: "NAME: value" }
procedure AddLevelLines(const ALines: string; ASet: TFieldSet);
var
  L: TStringList;
  I, P: Integer;
  Name: string;
begin
  L := TStringList.Create;
  try
    L.Text := ALines;
    for I := 0 to L.Count - 1 do
    begin
      P := Pos(':', L[I]);
      if P < 2 then Continue;
      Name := UpperCase(Trim(Copy(L[I], 1, P - 1)));
      if IsLevelName(Name) and NameAllowed(Name) and not ASet.Has(Name) then
        ASet.Add(Name, Trim(Copy(L[I], P + 1, MaxInt)));
    end;
  finally
    L.Free;
  end;
end;

{ --- into the new file ----------------------------------------------------- }

procedure PutLE32(S: TStream; V: Cardinal);
begin
  V := NtoLE(V);
  S.WriteBuffer(V, 4);
end;

procedure PutBE32(S: TStream; V: Cardinal);
begin
  V := NtoBE(V);
  S.WriteBuffer(V, 4);
end;

procedure PutText(S: TStream; const AText: string);
begin
  if AText <> '' then S.WriteBuffer(AText[1], Length(AText));
end;

function StreamBytes(S: TMemoryStream): TBytes;
begin
  Result := nil;
  SetLength(Result, S.Size);
  if S.Size > 0 then Move(S.Memory^, Result[0], S.Size);
end;

procedure MakeVorbis(ASet: TFieldSet; const AVendor: string; var ATags: TNewTags);
var
  S: TMemoryStream;
  Lines: TStringList;
  Parts: TStringArray;
  I, K, W, H, D, N: Integer;
  Pic: TPicture;
begin
  Lines := TStringList.Create;
  S := TMemoryStream.Create;
  try
    for I := 0 to High(ASet.Fields) do
    begin
      if Length(ASet.Fields[I].Value) > VORBIS_FIELD_MAX then
      begin
        ASet.Left := True;
        Continue;
      end;
      if InList(ASet.Fields[I].Name, MULTI_NAMES) then
      begin
        Parts := ASet.Fields[I].Value.Split([';']);
        for K := 0 to High(Parts) do
          if Trim(Parts[K]) <> '' then Lines.Add(ASet.Fields[I].Name + '=' + Trim(Parts[K]));
      end
      else
        Lines.Add(ASet.Fields[I].Name + '=' + ASet.Fields[I].Value);
    end;
    PutLE32(S, Length(AVendor));
    PutText(S, AVendor);
    PutLE32(S, Lines.Count);
    for I := 0 to Lines.Count - 1 do
    begin
      PutLE32(S, Length(Lines[I]));
      PutText(S, Lines[I]);
    end;
    if S.Size > FLAC_BLOCK_MAX then
    begin
      { more text than a block holds: the new file gets none of it }
      S.Clear;
      PutLE32(S, Length(AVendor));
      PutText(S, AVendor);
      PutLE32(S, 0);
      ASet.Left := True;
    end;
    ATags.Comment := StreamBytes(S);

    for I := 0 to High(ASet.Pictures) do
    begin
      Pic := ASet.Pictures[I];
      S.Clear;
      PictureSize(Pic.Data, W, H, D);
      if Pic.Mime = '' then Pic.Mime := 'image/jpeg';
      PutBE32(S, Cardinal(Pic.Kind));
      PutBE32(S, Length(Pic.Mime));
      PutText(S, Pic.Mime);
      PutBE32(S, Length(Pic.Description));
      PutText(S, Pic.Description);
      PutBE32(S, W);
      PutBE32(S, H);
      PutBE32(S, D);
      PutBE32(S, 0);
      PutBE32(S, Length(Pic.Data));
      S.WriteBuffer(Pic.Data[0], Length(Pic.Data));
      if S.Size > FLAC_BLOCK_MAX then
      begin
        ASet.Left := True;
        if I = 0 then ATags.CheckCover := False;
        Continue;
      end;
      N := Length(ATags.Pictures);
      SetLength(ATags.Pictures, N + 1);
      ATags.Pictures[N] := StreamBytes(S);
    end;
  finally
    S.Free;
    Lines.Free;
  end;
end;

{ An APE tag (version 2): a head, the items, a foot. A text item holds the
  values of its field with a zero byte between them; a picture is an item of
  its kind that holds a file name, a zero byte and the picture. }
procedure MakeApe(ASet: TFieldSet; var ATags: TNewTags);
var
  Items: TMemoryStream;
  Keys: TStringList;
  Done: array of Boolean;
  Count, I, K, P: Integer;
  Name, Key, Value, Ext: string;
  Parts: TStringArray;
  Pic: TPicture;
  V: TBytes;

  function KeyAllowed(const AKey: string): Boolean;
  var
    C: Integer;
  begin
    Result := (Length(AKey) >= 2) and (Length(AKey) <= APE_KEY_MAX) and (Keys.IndexOf(AKey) < 0) and
      not (SameText(AKey, 'ID3') or SameText(AKey, 'TAG') or SameText(AKey, 'OggS') or SameText(AKey, 'MP+'));
    if Result then
      for C := 1 to Length(AKey) do
        if (AKey[C] < #$20) or (AKey[C] > #$7E) then Exit(False);
  end;

  function AddItem(const AKey: string; AFlags: Cardinal; const AData; ASize: Integer): Boolean;
  begin
    Result := KeyAllowed(AKey) and (Count < APE_ITEMS_MAX) and
      (Items.Size + 9 + Length(AKey) + ASize <= APE_TAG_MAX - 2 * APE_HEAD_BYTES);
    if not Result then
    begin
      ASet.Left := True;
      Exit;
    end;
    Keys.Add(AKey);
    PutLE32(Items, ASize);
    PutLE32(Items, AFlags);
    PutText(Items, AKey);
    Items.WriteByte(0);
    if ASize > 0 then Items.WriteBuffer(AData, ASize);
    Inc(Count);
  end;

  { every value of the field at AFrom, over all the fields of its name. A
    field of another name that would be written under the same name (YEAR
    beside DATE) says the same once more and is left out. }
  function ValuesOf(const AKey: string; AFrom: Integer): string;
  var
    M, Q: Integer;
  begin
    Result := '';
    for M := AFrom to High(ASet.Fields) do
    begin
      if Done[M] or not SameText(ApeKeyName(ASet.Fields[M].Name), AKey) then Continue;
      Done[M] := True;
      if not SameText(ASet.Fields[M].Name, ASet.Fields[AFrom].Name) then Continue;
      if Length(ASet.Fields[M].Value) > VORBIS_FIELD_MAX then
      begin
        ASet.Left := True;
        Continue;
      end;
      if InList(ASet.Fields[M].Name, MULTI_NAMES) then
        Parts := ASet.Fields[M].Value.Split([';'])
      else
      begin
        Parts := nil;
        SetLength(Parts, 1);
        Parts[0] := ASet.Fields[M].Value;
      end;
      for Q := 0 to High(Parts) do
        if Trim(Parts[Q]) <> '' then
        begin
          if Result <> '' then Result := Result + #0;
          Result := Result + Trim(Parts[Q]);
        end;
    end;
  end;

begin
  Done := nil;
  SetLength(Done, Length(ASet.Fields));
  Count := 0;
  Items := TMemoryStream.Create;
  Keys := TStringList.Create;
  try
    Keys.CaseSensitive := False;   // the names of items are compared without their case
    for I := 0 to High(ASet.Fields) do
    begin
      if Done[I] then Continue;
      Name := ASet.Fields[I].Name;
      { a total is written behind its number }
      if ((Name = 'TRACKTOTAL') and ASet.Has('TRACKNUMBER')) or ((Name = 'DISCTOTAL') and ASet.Has('DISCNUMBER')) then
      begin
        Done[I] := True;
        Continue;
      end;
      Key := ApeKeyName(Name);
      if (Name = 'TRACKNUMBER') or (Name = 'DISCNUMBER') then
      begin
        Done[I] := True;
        Value := ASet.Fields[I].Value;
        if Name = 'TRACKNUMBER' then Ext := ASet.ValueOf('TRACKTOTAL') else Ext := ASet.ValueOf('DISCTOTAL');
        if (Ext <> '') and (Pos('/', Value) = 0) then Value := Value + '/' + Ext;
      end
      else
        Value := ValuesOf(Key, I);
      if Value <> '' then AddItem(Key, 0, Value[1], Length(Value));
    end;

    for I := 0 to High(ASet.Pictures) do
    begin
      Pic := ASet.Pictures[I];
      K := Pic.Kind;
      if (K < 0) or (K > High(APE_COVER_KINDS)) then K := 0;
      Key := 'Cover Art (' + APE_COVER_KINDS[K] + ')';
      if SameText(Pic.Mime, 'image/png') then Ext := '.png' else Ext := '.jpg';
      V := nil;
      P := Length(Key) + Length(Ext) + 1;
      SetLength(V, P + Length(Pic.Data));
      Move(Key[1], V[0], Length(Key));
      Move(Ext[1], V[Length(Key)], Length(Ext));
      V[P - 1] := 0;
      if Length(Pic.Data) > 0 then Move(Pic.Data[0], V[P], Length(Pic.Data));
      { a second picture of a kind has no name of its own in this tag }
      if (Length(Pic.Data) = 0) or not AddItem(Key, APE_KIND_BINARY, V[0], Length(V)) then
        if I = 0 then ATags.CheckCover := False;
    end;

    ATags.Comment := nil;
    if Count > 0 then
    begin
      SetLength(ATags.Comment, 2 * APE_HEAD_BYTES + Items.Size);
      FillChar(ATags.Comment[0], Length(ATags.Comment), 0);
      for I := 0 to 1 do
      begin
        P := I * (APE_HEAD_BYTES + Items.Size);
        Move('APETAGEX'[1], ATags.Comment[P], 8);
        PCardinal(@ATags.Comment[P + 8])^ := NtoLE(Cardinal(2000));
        PCardinal(@ATags.Comment[P + 12])^ := NtoLE(Cardinal(Items.Size + APE_HEAD_BYTES));
        PCardinal(@ATags.Comment[P + 16])^ := NtoLE(Cardinal(Count));
        if I = 0 then PCardinal(@ATags.Comment[P + 20])^ := NtoLE(APE_FLAG_HAS_HEADER or APE_FLAG_IS_HEADER)
        else PCardinal(@ATags.Comment[P + 20])^ := NtoLE(APE_FLAG_HAS_HEADER);
      end;
      Move(Items.Memory^, ATags.Comment[APE_HEAD_BYTES], Items.Size);
    end;
  finally
    Keys.Free;
    Items.Free;
  end;
end;

{ The kind of a picture in the tag list of an MP4 file, from its first bytes
  (0: none an MP4 file can hold) }
function Mp4PictureKind(const AData: TBytes): Integer;
begin
  Result := 0;
  if Length(AData) < 8 then Exit;
  if (AData[0] = $FF) and (AData[1] = $D8) then Result := 13
  else if (AData[0] = $89) and (AData[1] = Ord('P')) and (AData[2] = Ord('N')) and (AData[3] = Ord('G')) then
    Result := 14
  else if (AData[0] = Ord('B')) and (AData[1] = Ord('M')) then Result := 27;
end;

{ The tag list of an MP4 file. The usual fields have an entry of their own
  with ONE text, several values as "A; B": players on Apple devices show the
  first text only. Every other field is a free-form entry under its name, each
  value a text of its own. Pictures have no kind in this list: the cover comes
  first. }
procedure MakeMp4(ASet: TFieldSet; var ATags: TNewTags);
var
  List, Pics: TMemoryStream;
  Done: array of Boolean;
  I, M, First: Integer;
  Head: Cardinal;
  Name, Entry, Value: string;
  Values: array of string;

  function AddEntry(const AEntry: TBytes): Boolean;
  begin
    Result := List.Size + Length(AEntry) <= MP4_LIST_MAX;
    if Result then List.WriteBuffer(AEntry[0], Length(AEntry))
    else ASet.Left := True;
  end;

  { "3" or "3/12" and a total from its own field, as the bytes of an entry }
  procedure AddNumber(const AEntry, AValue, ATotal: string; ALength: Integer);
  var
    P, N, Total: Integer;
    B: TBytes;
  begin
    P := Pos('/', AValue);
    Total := StrToIntDef(Trim(ATotal), 0);
    if P > 0 then
    begin
      N := StrToIntDef(Trim(Copy(AValue, 1, P - 1)), 0);
      if Total <= 0 then Total := StrToIntDef(Trim(Copy(AValue, P + 1, MaxInt)), 0);
    end
    else
      N := StrToIntDef(Trim(AValue), 0);
    if (Total < 0) or (Total > High(Word)) then Total := 0;
    if (Total = 0) and (Trim(ATotal) <> '') then ASet.Left := True;
    { a date as the number of a podcast does not fit: 65,535 at most }
    if (N <= 0) or (N > High(Word)) then
    begin
      ASet.Left := True;
      if AEntry = 'trkn' then ATags.TrackNumber := 0 else ATags.DiscNumber := 0;
      Exit;
    end;
    B := nil;
    SetLength(B, ALength);
    FillChar(B[0], ALength, 0);
    B[2] := N shr 8;
    B[3] := N and $FF;
    B[4] := Total shr 8;
    B[5] := Total and $FF;
    AddEntry(Mp4DataEntry(AEntry, 0, B));
  end;

  procedure AddPicture(AIndex: Integer);
  var
    Kind: Integer;
    Box: TBytes;
  begin
    Kind := Mp4PictureKind(ASet.Pictures[AIndex].Data);
    if (Kind = 0) or (List.Size + Pics.Size + Length(ASet.Pictures[AIndex].Data) + 64 > MP4_LIST_MAX) then
    begin
      ASet.Left := True;
      if AIndex = First then ATags.CheckCover := False;
      Exit;
    end;
    { one entry holds all pictures: only the part behind its head is taken }
    Box := Mp4DataEntry('covr', Kind, ASet.Pictures[AIndex].Data);
    Pics.WriteBuffer(Box[8], Length(Box) - 8);
  end;


begin
  Done := nil;
  SetLength(Done, Length(ASet.Fields));
  List := TMemoryStream.Create;
  Pics := TMemoryStream.Create;
  try
    for I := 0 to High(ASet.Fields) do
    begin
      if Done[I] then Continue;
      Name := ASet.Fields[I].Name;
      { a total is written with its number }
      if ((Name = 'TRACKTOTAL') and ASet.Has('TRACKNUMBER')) or ((Name = 'DISCTOTAL') and ASet.Has('DISCNUMBER')) then
        Continue;
      Entry := M4aEntryName(Name);
      if Entry = 'trkn' then
        AddNumber(Entry, ASet.Fields[I].Value, ASet.ValueOf('TRACKTOTAL'), 8)
      else if Entry = 'disk' then
        AddNumber(Entry, ASet.Fields[I].Value, ASet.ValueOf('DISCTOTAL'), 6)
      else
      begin
        { every value of the field, over all the fields of its name }
        Values := nil;
        Value := '';
        for M := I to High(ASet.Fields) do
        begin
          if Done[M] or (ASet.Fields[M].Name <> Name) then Continue;
          Done[M] := True;
          if Length(ASet.Fields[M].Value) > VORBIS_FIELD_MAX then
          begin
            ASet.Left := True;
            Continue;
          end;
          SetLength(Values, Length(Values) + 1);
          Values[High(Values)] := ASet.Fields[M].Value;
          if Value <> '' then Value := Value + '; ';
          Value := Value + ASet.Fields[M].Value;
        end;
        if Length(Values) = 0 then Continue;
        if Entry <> '' then AddEntry(Mp4TextEntry(Entry, [Value]))
        else
        begin
          { ReplayGain names in small letters, as other programs write them }
          if IsLevelName(Name) then Name := LowerCase(Name);
          AddEntry(Mp4FreeFormEntry(Name, Values));
          { what a player on an Apple device looks at for such an album }
          if (Name = 'COMPILATION') and (Trim(Values[0]) = '1') then
            AddEntry(Mp4DataEntry('cpil', 21, TBytes.Create(1)));
        end;
      end;
      Done[I] := True;
    end;

    { the front cover, wherever it stands in the source }
    First := 0;
    for I := High(ASet.Pictures) downto 0 do
      if ASet.Pictures[I].Kind = PICTURE_FRONT then First := I;
    if Length(ASet.Pictures) > 0 then
    begin
      ATags.Cover := ASet.Pictures[First].Data;
      if Length(ATags.Cover) > COVER_READ_MAX then ATags.CheckCover := False;
      AddPicture(First);
    end;
    for I := 0 to High(ASet.Pictures) do
      if I <> First then AddPicture(I);
    for I := 0 to High(ASet.Entries) do AddEntry(ASet.Entries[I]);
    if Pics.Size > 0 then
    begin
      Head := NtoBE(Cardinal(Pics.Size + 8));
      List.WriteBuffer(Head, 4);
      PutText(List, 'covr');
      List.WriteBuffer(Pics.Memory^, Pics.Size);
    end;
    ATags.Comment := StreamBytes(List);
  finally
    Pics.Free;
    List.Free;
  end;
end;

function CutChars(const AText: string; AChars: Integer): string;
begin
  if UTF8Length(AText) <= AChars then Result := AText
  else Result := UTF8Copy(AText, 1, AChars);
end;

procedure MakeId3(ASet: TFieldSet; var ATags: TNewTags);
var
  T: TID3Tags;
  S, Img: TMemoryStream;
  I, K: Integer;
  Name, Value, Id, Number: string;
  Done: array of Boolean;
  PicFrame: TID3Frame;

  procedure AddFrame(const AId, AText: string);
  var
    F: TID3Frame;
  begin
    if Trim(AText) = '' then Exit;
    if Length(AText) > ID3_TEXT_MAX then
    begin
      ASet.Left := True;
      Exit;
    end;
    F := TID3Frame.Create(AId);
    try
      F.Tagger := T;
      F.AsString := AText;
      T.Add(F);
    except
      F.Free;
      raise;
    end;
  end;

  procedure AddLong(const AId, AText: string);
  var
    F: TID3FrameComment;
  begin
    if Trim(AText) = '' then Exit;
    F := TID3FrameComment.Create(AId);
    try
      F.Tagger := T;
      F.Language := 'eng';
      F.AsString := CutChars(AText, ID3_COMMENT_CHARS);
      T.Add(F);
    except
      F.Free;
      raise;
    end;
  end;

  function WithTotal(const ANumberName, ATotalName: string): string;
  begin
    Result := ASet.ValueOf(ANumberName);
    if (Result <> '') and (ASet.ValueOf(ATotalName) <> '') then Result := Result + '/' + ASet.ValueOf(ATotalName);
  end;

  { every value of a name, joined }
  function Joined(AFrom: Integer): string;
  var
    J: Integer;
  begin
    Result := '';
    for J := AFrom to High(ASet.Fields) do
      if (not Done[J]) and (ASet.Fields[J].Name = ASet.Fields[AFrom].Name) then
      begin
        if Result <> '' then Result := Result + '; ';
        Result := Result + ASet.Fields[J].Value;
        Done[J] := True;
      end;
  end;

begin
  Done := nil;
  SetLength(Done, Length(ASet.Fields));
  T := TID3Tags.Create;
  S := TMemoryStream.Create;
  try
    T.Version := ID3_VERSION;
    for I := 0 to High(ASet.Fields) do
    begin
      if Done[I] then Continue;
      Name := ASet.Fields[I].Name;
      if (Name = 'TRACKTOTAL') or (Name = 'DISCTOTAL') then
      begin
        Done[I] := True;
        Continue;
      end;
      if Name = 'TRACKNUMBER' then
      begin
        Done[I] := True;
        AddFrame('TRCK', WithTotal('TRACKNUMBER', 'TRACKTOTAL'));
        Continue;
      end;
      if Name = 'DISCNUMBER' then
      begin
        Done[I] := True;
        AddFrame('TPOS', WithTotal('DISCNUMBER', 'DISCTOTAL'));
        Continue;
      end;
      Value := Joined(I);
      Id := '';
      case Name of
        'TITLE': Id := 'TIT2';
        'ARTIST': Id := 'TPE1';
        'ALBUM': Id := 'TALB';
        'ALBUMARTIST': Id := 'TPE2';
        'GENRE': Id := 'TCON';
        'COMPOSER': Id := 'TCOM';
        'PERFORMER': Id := 'TPE3';
        'LABEL', 'PUBLISHER': if not ASet.Has('ORGANIZATION') then Id := 'TPUB';
        'DATE':
          begin
            { a year alone is the year frame every reader knows }
            Number := Trim(Value);
            if (Length(Number) = 4) and (StrToIntDef(Number, 0) > 0) then Id := 'TYER' else Id := 'TDRC';
          end;
      end;
      if Id = '' then
        for K := 0 to PAIR_COUNT - 1 do
          if PAIR_NAME[K] = Name then Id := PAIR_FRAME[K];
      if Name = 'COMMENT' then AddLong('COMM', Value)
      else if (Name = 'LYRICS') or (Name = 'UNSYNCEDLYRICS') then AddLong('USLT', Value)
      else if Id <> '' then AddFrame(Id, Value)
      else AddFrame('TXXX', Name + #0 + Value);
    end;

    for I := 0 to High(ASet.Pictures) do
    begin
      Img := TMemoryStream.Create;
      try
        Img.WriteBuffer(ASet.Pictures[I].Data[0], Length(ASet.Pictures[I].Data));
        Img.Position := 0;
        PicFrame := TID3Frame.Create('APIC');
        try
          PicFrame.Tagger := T;
          PicFrame.LoadFromImageStream(Img, ASet.Pictures[I].Mime, Byte(ASet.Pictures[I].Kind), False);
          { a picture too large for a frame is left out }
          if PicFrame.Size = 0 then
          begin
            ASet.Left := True;
            if I = 0 then ATags.CheckCover := False;
            FreeAndNil(PicFrame);
          end
          else
            T.Add(PicFrame);
        except
          PicFrame.Free;
          raise;
        end;
      finally
        Img.Free;
      end;
    end;

    if T.Count > 0 then
    begin
      T.Padding := 0;
      T.WriteToStream(S);
      if T.LastWriteDroppedFrames then ASet.Left := True;
      ATags.Comment := StreamBytes(S);
    end;
  finally
    S.Free;
    T.Free;
  end;
end;

{ The ID3 tag of a file as it is, without the frames that describe the old
  file. False when nothing is left. }
function CopyId3(ATags: TID3Tags; ALevelKept, ADropMark: Boolean; var ANew: TNewTags): Boolean;
var
  I: Integer;
  F: TFrameElement;
  Id, Desc, Value: string;
  Drop: Boolean;
  S: TMemoryStream;
begin
  for I := ATags.Count - 1 downto 0 do
  begin
    F := ATags.Frames[I];
    if F = nil then Continue;
    Id := UpperCase(Trim(F.ID));
    Drop := InList(Id, DROP_FRAMES) or ((not ALevelKept) and InList(Id, LEVEL_FRAMES));
    if (not Drop) and ((Id = 'TXXX') or (Id = 'TXX')) and (F is TID3Frame) and
       TID3Frame(F).SplitTextPair(Desc, Value) then
    begin
      Desc := UpperCase(Trim(Desc));
      Drop := InList(Desc, DROP_NAMES) or ((not ALevelKept) and IsLevelName(Desc)) or
        (ADropMark and InList(Desc, MARK_NAMES));
    end;
    { the notes a program left about how it encoded the file }
    if (not Drop) and (F is TID3FrameComment) and (Pos('ITUN', UpperCase(TID3FrameComment(F).Description)) = 1) then
      Drop := True;
    if Drop then ATags.Remove(F);
  end;
  Result := ATags.Count > 0;
  if not Result then Exit;
  S := TMemoryStream.Create;
  try
    ATags.Padding := 0;
    ATags.WriteToStream(S);
    if ATags.LastWriteDroppedFrames then
    begin
      ANew.Incomplete := True;
      ANew.CheckCover := False;
    end;
    ANew.Comment := StreamBytes(S);
  finally
    S.Free;
  end;
end;

function BuildTags(const ASource: string; ATarget: TTagTarget; ALevelKept, ANoMark: Boolean;
  const AVendor: string; out ATags: TNewTags): Boolean;
var
  Reader: TTagReader;
  Src: TTags;
  Meta: TAudioMetadata;
  Fields: TFieldSet;
  Real: string;
  IsCue, HasTitle, Unread: Boolean;
  I: Integer;
begin
  ATags := Default(TNewTags);
  Result := False;
  Real := CueRealFile(ASource);
  IsCue := IsCuePath(ASource);
  Reader := GetFileTagsObject(Real);
  Fields := TFieldSet.Create;
  try
    Src := Reader.Tags;
    if Src = nil then Exit;
    if (Src.Count = 0) and (Src.ImageCount = 0) and not IsCue then Exit;
    Unread := Reader.LoadFailed;
    if Src is TID3Tags then
      Unread := Unread or TID3Tags(Src).HasUnreadableData or TID3Tags(Src).HasSkippedFrames;
    if Src is TVorbisTags then Unread := Unread or TVorbisTags(Src).ReadIncomplete;
    HasTitle := Trim(Reader.GetCommonTags.Title) <> '';

    Meta := ReadTrackMetadata(ASource, True, False, True);
    if not HasTitle and not IsCue then Meta.Title := '';
    if not (Src is TID3Tags) then
    begin
      Meta.Title := ValidText(Meta.Title);
      Meta.Artist := ValidText(Meta.Artist);
      Meta.AlbumArtist := ValidText(Meta.AlbumArtist);
      Meta.Album := ValidText(Meta.Album);
      Meta.Genre := ValidText(Meta.Genre);
      Meta.Composer := ValidText(Meta.Composer);
      Meta.Performer := ValidText(Meta.Performer);
      Meta.Work := ValidText(Meta.Work);
    end;
    ATags.Title := Meta.Title;
    ATags.Artist := Meta.Artist;
    ATags.AlbumArtist := Meta.AlbumArtist;
    ATags.Album := Meta.Album;
    ATags.Genre := Meta.Genre;
    ATags.Composer := Meta.Composer;
    ATags.Performer := Meta.Performer;
    ATags.Work := Meta.Work;
    ATags.TrackNumber := Meta.TrackNumber;
    ATags.DiscNumber := Meta.DiscNumber;
    ATags.Year := Meta.Year;
    ATags.CheckCover := True;
    if Meta.HasCover then ATags.Cover := Meta.CoverData;
    ATags.Marked := Meta.PreEmphasis and not ANoMark;

    if (ATarget = ttId3) and (Src is TID3Tags) and not IsCue then
      Result := CopyId3(TID3Tags(Src), ALevelKept, not ATags.Marked, ATags)
    else
    begin
      Fields.Add('TITLE', Meta.Title);
      Fields.Add('ARTIST', Meta.Artist);
      Fields.Add('ALBUM', Meta.Album);
      Fields.Add('ALBUMARTIST', Meta.AlbumArtist);
      Fields.Add('GENRE', Meta.Genre);
      Fields.Add('COMPOSER', Meta.Composer);
      Fields.Add('PERFORMER', Meta.Performer);
      Fields.Add('WORK', Meta.Work);
      if Meta.TrackNumber > 0 then Fields.Add('TRACKNUMBER', IntToStr(Meta.TrackNumber));
      if Meta.DiscNumber > 0 then Fields.Add('DISCNUMBER', IntToStr(Meta.DiscNumber));
      Fields.Add('DATE', Meta.DateStr);
      Fields.Add('COMMENT', Meta.Comment);
      TakeOtherFields(Src, Fields);
      if Reader is TM4aTagReader then TakeMp4Entries(Real, ATarget = ttMp4, Fields);
      TakePictures(Src, Fields);
      { the values of the whole file are not those of one of its tracks }
      if (not ALevelKept) or IsCue then
      begin
        for I := 0 to High(Fields.Fields) do
          if IsLevelName(Fields.Fields[I].Name) then Fields.Fields[I].Name := '';
        Fields.Take('');
      end;
      if IsCue then
      begin
        for I := 0 to High(CUE_DROP_NAMES) do
          Fields.Take(CUE_DROP_NAMES[I]);
        if ALevelKept then AddLevelLines(Meta.AllTags, Fields);
      end;
      { the mark: one field, or none when the filter has undone it }
      for I := 0 to High(MARK_NAMES) do
        Fields.Take(MARK_NAMES[I]);
      if ATags.Marked then Fields.Add(MARK_NAMES[0], '1');

      case ATarget of
        ttVorbis: MakeVorbis(Fields, AVendor, ATags);
        ttApe: MakeApe(Fields, ATags);
        ttMp4: MakeMp4(Fields, ATags);
      else
        MakeId3(Fields, ATags);
      end;
      if ATarget = ttVorbis then Result := (Length(Fields.Fields) > 0) or (Length(ATags.Pictures) > 0)
      else Result := Length(ATags.Comment) > 0;
      ATags.Incomplete := ATags.Incomplete or Fields.Left;
    end;

    ATags.Incomplete := ATags.Incomplete or Unread;
    if Unread then ATags.Note := NOTE_UNREAD
    else if ATags.Incomplete then ATags.Note := NOTE_LEFT;
    ATags.Present := Result;
  finally
    Fields.Free;
    Reader.Free;
  end;
end;

procedure BuildMarkTag(ATarget: TTagTarget; const AVendor: string; out ATags: TNewTags);
var
  Fields: TFieldSet;
begin
  ATags := Default(TNewTags);
  Fields := TFieldSet.Create;
  try
    Fields.Add(MARK_NAMES[0], '1');
    case ATarget of
      ttVorbis: MakeVorbis(Fields, AVendor, ATags);
      ttApe: MakeApe(Fields, ATags);
      ttMp4: MakeMp4(Fields, ATags);
    else
      MakeId3(Fields, ATags);
    end;
    ATags.Marked := True;
    ATags.Present := True;
  finally
    Fields.Free;
  end;
end;

function TagsAsExpected(const ANewFile: string; const ATags: TNewTags; out AWhat: string): Boolean;
var
  Meta: TAudioMetadata;

  { Several values read as "A; B" from fields of their own and as "A;B" from
    one field: the same values }
  function Plain(const S: string): string;
  begin
    Result := StringReplace(Trim(S), '; ', ';', [rfReplaceAll]);
  end;

  { Many fields of one name are read each by itself, and as one text only up
    to the length a field is read to: then its beginning must be the same }
  function CutOff(const AWant, AGot: string): Boolean;
  begin
    Result := (Length(AWant) > FIELD_READ_MAX) and (Length(AGot) < Length(AWant)) and
      (Length(AGot) >= FIELD_READ_MAX div 2) and (Copy(AWant, 1, Length(AGot)) = AGot);
  end;

  function Same(const AName, AWant, AGot: string): Boolean;
  begin
    Result := (AWant = '') or (Plain(AWant) = Plain(AGot)) or CutOff(Plain(AWant), Plain(AGot));
    if not Result and (AWhat = '') then AWhat := AName;
  end;

  function SameNumber(const AName: string; AWant, AGot: Integer): Boolean;
  begin
    Result := (AWant <= 0) or (AWant = AGot);
    if not Result and (AWhat = '') then AWhat := AName;
  end;

begin
  AWhat := '';
  Meta := ReadTrackMetadata(ANewFile, True, False, True);
  Result := Meta.ReadOk and not Meta.TagDamaged;
  if not Result then
  begin
    AWhat := 'the tag';
    Exit;
  end;
  Result := Same('title', ATags.Title, Meta.Title) and Same('artist', ATags.Artist, Meta.Artist) and
    Same('album artist', ATags.AlbumArtist, Meta.AlbumArtist) and Same('album', ATags.Album, Meta.Album) and
    Same('genre', ATags.Genre, Meta.Genre) and Same('composer', ATags.Composer, Meta.Composer) and
    Same('performer', ATags.Performer, Meta.Performer) and Same('work', ATags.Work, Meta.Work) and
    SameNumber('track number', ATags.TrackNumber, Meta.TrackNumber) and
    SameNumber('disc number', ATags.DiscNumber, Meta.DiscNumber) and SameNumber('year', ATags.Year, Meta.Year);
  if Result and (Meta.PreEmphasis <> ATags.Marked) then
  begin
    Result := False;
    AWhat := 'the pre-emphasis mark';
  end;
  if Result and ATags.CheckCover and (Length(ATags.Cover) > 0) then
  begin
    Result := Meta.HasCover and (Length(Meta.CoverData) = Length(ATags.Cover)) and
      (CompareByte(Meta.CoverData[0], ATags.Cover[0], Length(ATags.Cover)) = 0);
    if not Result then AWhat := 'picture';
  end;
end;

function CleanFileName(const AName: string): string;
const
  BAD = ['\', '/', ':', '*', '?', '"', '<', '>', '|'];
var
  I: Integer;
begin
  Result := AName;
  for I := 1 to Length(Result) do
    if (Result[I] in BAD) or (Result[I] < ' ') then Result[I] := '_';
  Result := CutChars(Trim(Result), NAME_MAX);
  { Windows takes no name that ends with a full stop or a space }
  while (Result <> '') and (Result[Length(Result)] in ['.', ' ']) do SetLength(Result, Length(Result) - 1);
  if Result = '' then Result := 'Track';
end;

function CueTrackName(const ASource, ATitle: string): string;
begin
  Result := CleanFileName(Format('%.2d %s', [CueTrackNumber(ASource), ATitle]));
end;

function FullPath(const AName: string): string;
var
  Whole: Boolean;
begin
  Whole := (Length(AName) >= 3) and (((AName[2] = ':') and (AName[3] = '\')) or ((AName[1] = '\') and (AName[2] = '\')));
  { nothing in it that would have to be worked out }
  if Whole and (Pos('/', AName) = 0) and (Pos('\.', AName) = 0) and (Pos('\\', AName, 3) = 0) then Result := AName
  else Result := ExpandFileName(AName);
end;

function SuggestedName(const ASource: string): string;
begin
  if IsCuePath(ASource) then Result := CueTrackName(ASource, ReadTrackTextTags(ASource).Title)
  else Result := CleanFileName(ChangeFileExt(ExtractFileName(ASource), ''));
end;

end.
