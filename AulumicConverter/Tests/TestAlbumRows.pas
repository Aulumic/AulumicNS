unit TestAlbumRows;

{ ==============================================================================
  Aulumic Converter tests - TestAlbumRows
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  The rows of the list with its albums, what they say, and what the list says
  of a file: the format its new file will have is the one the conversion makes,
  for every kind of source and every setting that decides it.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpcunit, testregistry, ACConvert, ACWriters, ACAlbumRows, ACSourceInfo;

type
  TBoolArray = array of Boolean;

type

  { TTestAlbumRows }

  TTestAlbumRows = class(TTestCase)
  private
    FDir: string;
    FPaths: array of string;
    FFacts: array of TStreamFacts;
    procedure MakeWav(const AName: string; ARate, AChannels, ABits: Integer);
    procedure MakeDsf(const AName, AFromWav: string; AMultiple: Integer);
    procedure MakeSources;
    function Made(const AFolders: array of string): TRowFiles;
    function RunsOfTheConversion(const AOpt: TConvertOptions): string;
    function OptText(const AOpt: TConvertOptions): string;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure FilesOfOneFolderAreAnAlbum;
    procedure TheListFollowsTheFilesBeingConverted;
    procedure AnAlbumIsNamedByItsTagElseByItsFolder;
    procedure TheKeyFromTheFactsIsTheKeyOfTheChainBuilt;
    procedure TheNewFormatIsThatOfTheNewFile;
    procedure TheStreamsOfAFolderAreWhatIsExpected;
    procedure TheStoreOpensEveryFileForItsFacts;
    procedure AnAlbumRowTakesItsTracksAlong;
    procedure TheFilesOfTheRowsAndTheRowsOfTheFiles;
    procedure TheLineUnderTheListForAnAlbum;
    procedure AnAlbumWithoutAJobSaysNothing;
    procedure TheStateOfAnAlbumInAJob;
    procedure TheCoresAndTheLength;
    procedure ADamagedOriginalShowsOnItsAlbum;
  end;

implementation

uses
  ALCueSheet, ACJobs, uOSUtils;

const
  TARGETS: array[0..4] of TConvertTarget = (ctWav, ctFlac, ctDsf, ctApe, ctAlac);
  RATES: array[0..7] of Integer = (0, 44100, 48000, 88200, 96000, 176400, 352800, 705600);
  DSD_RATES: array[0..3] of Integer = (0, 64, 128, 512);

procedure DeleteTree(const ADir: string);
var
  SR: TSearchRec;
  D: string;
begin
  D := IncludeTrailingPathDelimiter(ADir);
  if not DirectoryExists(D) then Exit;
  if FindFirst(D + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then DeleteTree(D + SR.Name)
      else DeleteFile(D + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(ExcludeTrailingPathDelimiter(D));
end;

procedure TTestAlbumRows.SetUp;
begin
  FDir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    Format('AulumicConverterTests-%d', [GetProcessID]) + PathDelim;
  DeleteTree(FDir);
  ForceDirectories(FDir + 'A');
  ForceDirectories(FDir + 'B');
  ForgetCueSheets;
  FPaths := nil;
  FFacts := nil;
end;

procedure TTestAlbumRows.TearDown;
begin
  DeleteTree(FDir);
end;

procedure TTestAlbumRows.MakeWav(const AName: string; ARate, AChannels, ABits: Integer);
var
  F: TFileStream;
  W: TWavWriter;
  Data: array of Byte;
  I, C, P, Step, V, Frames: Integer;
  Mask: Cardinal;
begin
  Frames := ARate div 10;
  Step := ABits div 8;
  Data := nil;
  SetLength(Data, Frames * AChannels * Step);
  P := 0;
  for I := 0 to Frames - 1 do
    for C := 0 to AChannels - 1 do
    begin
      V := Round(Sin(2 * Pi * (220 + 110 * C) * I / ARate) * 0.3 * 2147483647);
      V := SarLongint(V, 32 - ABits);
      Data[P] := Byte(V and $FF);
      Data[P + 1] := Byte((V shr 8) and $FF);
      if Step > 2 then Data[P + 2] := Byte((V shr 16) and $FF);
      Inc(P, Step);
    end;
  Mask := 0;
  if AChannels > 2 then Mask := UsualChannelMask(AChannels);
  F := TFileStream.Create(FDir + AName, fmCreate);
  try
    W := TWavWriter.Create(F, ARate, AChannels, ABits, Mask, Length(Data));
    try
      W.Write(@Data[0], Length(Data));
      W.Finish;
    finally
      W.Free;
    end;
  finally
    F.Free;
  end;
end;

procedure TTestAlbumRows.MakeDsf(const AName, AFromWav: string; AMultiple: Integer);
var
  Opt: TConvertOptions;
  Res: TConvertResult;
begin
  Opt := DefaultConvertOptions;
  Opt.Target := ctDsf;
  Opt.DsdRate := AMultiple;
  Res := Default(TConvertResult);
  AssertTrue('made ' + AName + ': ' + Res.Message, ConvertFile(FDir + AFromWav, FDir + AName, Opt, nil, Res));
end;

{ Two folders with every kind of neighbour: the same format, another rate,
  another bit depth, more channels, one channel, DSD at three rates, and a
  file that is not there. In list order. }
procedure TTestAlbumRows.MakeSources;
const
  NAMES: array[0..15] of string = ('A\01.wav', 'A\02.wav', 'A\03.wav', 'A\04.wav', 'A\05.wav', 'A\06.wav',
    'A\07.wav', 'A\08.wav', 'B\01.dsf', 'B\02.dsf', 'B\03.dsf', 'B\04.dsf', 'B\05.dsf', 'B\06.dsf', 'B\07.wav',
    'B\08.wav');
var
  I: Integer;
begin
  MakeWav('A\01.wav', 44100, 2, 16);
  MakeWav('A\02.wav', 44100, 2, 16);
  MakeWav('A\03.wav', 44100, 2, 24);
  MakeWav('A\04.wav', 96000, 2, 24);
  MakeWav('A\05.wav', 96000, 2, 24);
  MakeWav('A\06.wav', 48000, 6, 24);
  MakeWav('A\07.wav', 48000, 6, 24);
  { A\08.wav is not made }
  MakeWav('B\07.wav', 44100, 1, 16);
  MakeWav('B\08.wav', 44100, 2, 16);
  MakeDsf('B\01.dsf', 'B\08.wav', 64);
  MakeDsf('B\02.dsf', 'B\08.wav', 64);
  MakeDsf('B\03.dsf', 'B\07.wav', 64);
  MakeDsf('B\04.dsf', 'B\08.wav', 128);
  MakeDsf('B\05.dsf', 'B\08.wav', 256);
  MakeDsf('B\06.dsf', 'B\08.wav', 512);
  SetLength(FPaths, Length(NAMES));
  SetLength(FFacts, Length(NAMES));
  for I := 0 to High(NAMES) do
  begin
    FPaths[I] := FDir + NAMES[I];
    FFacts[I] := ReadStreamFacts(FPaths[I]);
  end;
end;

function TTestAlbumRows.Made(const AFolders: array of string): TRowFiles;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(AFolders));
  for I := 0 to High(AFolders) do
    Result[I].Path := 'C:\Music\' + AFolders[I] + '\' + Format('%.2d.flac', [I + 1]);
end;

{ '0+2 5+3 ': files 0 and 1 are one stream, and files 5 to 7 }
function TTestAlbumRows.RunsOfTheConversion(const AOpt: TConvertOptions): string;
var
  I, L: Integer;
begin
  Result := '';
  I := 0;
  while I <= High(FPaths) do
  begin
    L := AlbumRunLength(FPaths, I, AOpt);
    if L > 1 then Result := Result + Format('%d+%d ', [I, L]);
    Inc(I, L);
  end;
end;

function TTestAlbumRows.OptText(const AOpt: TConvertOptions): string;
begin
  Result := Format('target %d, rate %d, stereo %d, DSD rate %d, filter %d', [Ord(AOpt.Target), AOpt.SampleRate,
    Ord(AOpt.Stereo), AOpt.DsdRate, Ord(AOpt.DsdLowPass)]);
end;

procedure TTestAlbumRows.FilesOfOneFolderAreAnAlbum;
var
  R: TAlbumRows;
begin
  R := BuildAlbumRows(Made(['One', 'One', 'One', 'Two', 'Three', 'Three']));
  AssertEquals('two albums of three and two, a file on its own: rows', 8, Length(R));
  AssertTrue('the album comes first', R[0].IsAlbum);
  AssertEquals('its first file', 0, R[0].First);
  AssertEquals('its files', 3, R[0].Count);
  AssertEquals('a file knows its album', 0, R[2].Parent);
  AssertFalse('one file in a folder is no album', R[4].IsAlbum);
  AssertEquals('and has none', -1, R[4].Parent);
  AssertEquals('it is the fourth file', 3, R[4].First);
  AssertTrue('the second album', R[5].IsAlbum);
  AssertEquals('its files', 2, R[5].Count);
  AssertEquals('its last file', 5, R[7].First);
  AssertEquals('its album', 5, R[7].Parent);
  AssertEquals('the row of a file', 6, RowOfFile(R, 4));
  AssertEquals('no such file', -1, RowOfFile(R, 6));
  AssertEquals('no file, no row', 0, Length(BuildAlbumRows([])));
  { the same folder again further on is another album }
  R := BuildAlbumRows(Made(['One', 'One', 'Two', 'One', 'One']));
  AssertEquals('two albums around a file', 7, Length(R));
end;

{ three albums of ten files: rows 0, 11 and 22 are the albums; ten rows in view }
procedure TTestAlbumRows.TheListFollowsTheFilesBeingConverted;
var
  F: TRowFiles;
  R: TAlbumRows;
  I: Integer;
begin
  F := nil;
  SetLength(F, 30);
  for I := 0 to 29 do
    F[I].Path := Format('C:\Music\%d\%.2d.flac', [I div 10, I]);
  R := BuildAlbumRows(F);
  AssertEquals('rows', 33, Length(R));
  AssertEquals('at the start the first file is in view', -1, FollowRow(R, 0, 3, -1, -1, 0, 10));
  AssertEquals('the list was elsewhere: to the album with its first file', 0, FollowRow(R, 0, 3, -1, -1, 20, 10));
  AssertEquals('all in view', -1, FollowRow(R, 3, 6, 0, 3, 0, 10));
  AssertEquals('the last one left the view: the first goes to the top', 7, FollowRow(R, 6, 9, 5, 8, 0, 10));
  AssertEquals('more run than there is room for: no move at every look', -1, FollowRow(R, 6, 29, 6, 29, 7, 10));
  AssertEquals('the next album, with its own row', 11, FollowRow(R, 10, 10, 9, 9, 1, 10));
  AssertEquals('the person scrolled away', -1, FollowRow(R, 6, 9, 5, 8, 20, 10));
  AssertEquals('and stays there', -1, FollowRow(R, 9, 12, 5, 8, 20, 10));
  AssertEquals('until what runs is in view again', 21, FollowRow(R, 19, 29, 5, 8, 20, 10));
end;

procedure TTestAlbumRows.AnAlbumIsNamedByItsTagElseByItsFolder;
var
  F: TRowFiles;
  R: TAlbumRows;
begin
  F := Made(['Kind of Folder', 'Kind of Folder', 'Other', 'Other']);
  F[0].Album := 'Blue';
  F[1].Album := ' Blue ';
  F[2].Album := 'Green';
  R := BuildAlbumRows(F);
  AssertEquals('the tag the files share', 'Blue', R[0].Title);
  AssertEquals('the folder when they share none', 'Other', R[3].Title);
  F[0].Album := '';
  F[1].Album := '';
  AssertEquals('the folder when there is no tag', 'Kind of Folder', BuildAlbumRows(F)[0].Title);
  AssertEquals('a track of a cue sheet lies where its file lies', 'Live',
    FolderNameOf('C:\Music\Live\Concert|03.flac'));
end;

procedure TTestAlbumRows.TheKeyFromTheFactsIsTheKeyOfTheChainBuilt;
var
  Opt: TConvertOptions;
  T, R, S, D, L, I, M, Joined, Same: Integer;
begin
  MakeSources;
  Joined := 0;
  Same := 0;
  for T := 0 to High(TARGETS) do
    for R := 0 to High(RATES) do
      for S := 0 to 1 do
        for D := 0 to High(DSD_RATES) do
          for L := 0 to 1 do
          for M := 0 to 1 do
          begin
            if (TARGETS[T] <> ctDsf) and (D > 0) then Continue;
            { a limit: only where there is a rate, and not beside every other setting }
            if (M = 1) and ((R = 0) or (S = 1) or (TARGETS[T] = ctDsf)) then Continue;
            Opt := DefaultConvertOptions;
            Opt.Target := TARGETS[T];
            Opt.SampleRate := RATES[R];
            Opt.RateAtMost := M = 1;
            Opt.Stereo := S = 1;
            Opt.DsdRate := DSD_RATES[D];
            Opt.DsdLowPass := L = 1;
            for I := 0 to High(FPaths) do
            begin
              AssertEquals(ExtractFileName(FPaths[I]) + ' with ' + OptText(Opt), OpenedStreamKey(FPaths[I], Opt),
                StreamKeyOf(FFacts[I], Opt));
              if StreamKeyOf(FFacts[I], Opt) <> '' then Inc(Joined);
              { a file that is not converted at all is part of no stream }
              if HasTheFormat(FPaths[I], FFacts[I], Opt) then
              begin
                AssertEquals(ExtractFileName(FPaths[I]) + ' has the format, ' + OptText(Opt), '', StreamKeyOf(FFacts[I], Opt));
                Inc(Same);
              end;
            end;
          end;
  AssertTrue('the settings tried join files', Joined > 500);
  AssertTrue('and some files have the format already', Same > 50);
  AssertFalse('a file that is not there opens', FFacts[7].Opens);
  AssertTrue('a DSD file is known as one', FFacts[8].Dsd and FFacts[8].Opens);
  AssertEquals('with its rate', 2822400, FFacts[8].DsdRate);
  AssertTrue('the DSD stage hands out a lower rate itself where it can', FFacts[13].Decim[True] <> 0);
end;

{ What the column New file says is what a conversion makes, of every kind of
  source }
procedure TTestAlbumRows.TheNewFormatIsThatOfTheNewFile;
var
  Opt: TConvertOptions;
  Res: TConvertResult;
  N: TNewFormat;
  C, I, Made_: Integer;
  Name: string;
begin
  MakeSources;
  Made_ := 0;
  for C := 0 to 5 do
  begin
    Opt := DefaultConvertOptions;
    Opt.IfExists := ieReplace;
    case C of
      0: Opt.Target := ctFlac;
      1: Opt.Target := ctWav;
      2: begin Opt.Target := ctFlac; Opt.SampleRate := 48000; Opt.RateAtMost := True; end;
      3: begin Opt.Target := ctApe; Opt.SampleRate := 96000; Opt.Bits := 16; end;
      4: Opt.Target := ctDsf;
      5: begin Opt.Target := ctAiff; Opt.SampleRate := 192000; Opt.RateAtMost := True; Opt.Bits := 24; end;
    end;
    for I := 0 to High(FPaths) do
    begin
      N := NewFormatOf(FFacts[I], Opt);
      AssertEquals('it can be converted', FFacts[I].Opens, N.Possible);
      if not N.Possible then Continue;
      Name := FDir + 'new' + TargetExtension(Opt.Target);
      if not ConvertFile(FPaths[I], Name, Opt, nil, Res) then Continue;
      Inc(Made_);
      AssertEquals(Format('rate, %s, case %d', [ExtractFileName(FPaths[I]), C]), Res.OutRate, N.Rate);
      AssertEquals(Format('bits, %s, case %d', [ExtractFileName(FPaths[I]), C]), Res.OutBits, N.Bits);
      AssertEquals('DSD', Opt.Target = ctDsf, N.Dsd);
      { a file that has the format: a conversion changes nothing of it }
      if HasTheFormat(FPaths[I], FFacts[I], Opt) then
      begin
        AssertEquals(ExtractFileName(FPaths[I]) + ': channels', FFacts[I].Channels, Res.OutChannels);
        AssertEquals(ExtractFileName(FPaths[I]) + ': rate', Res.InRate, Res.OutRate);
        AssertEquals(ExtractFileName(FPaths[I]) + ': bits', Res.InBits, Res.OutBits);
        AssertFalse(ExtractFileName(FPaths[I]) + ' is mixed', Res.Mixed);
      end;
    end;
  end;
  AssertTrue('files were made', Made_ > 80);
end;

procedure TTestAlbumRows.TheStreamsOfAFolderAreWhatIsExpected;
var
  Opt: TConvertOptions;
begin
  MakeSources;
  Opt := DefaultConvertOptions;
  Opt.Target := ctFlac;
  { nothing is resampled: PCM files go one by one; DSD files of one rate together, and DSD512 beside DSD256,
    whose DSD stage hands out the same 352.8 kHz }
  AssertEquals('as the files are', '8+3 12+2 ', RunsOfTheConversion(Opt));
  Opt.SampleRate := 96000;
  { 16 bit at 44.1 kHz; 24 bit alone; 96 kHz stays; the two of six channels;
    DSD64 x 3; the other DSD rates alone; mono and stereo apart }
  AssertEquals('to 96 kHz', '0+2 5+2 8+3 ', RunsOfTheConversion(Opt));
end;

procedure TTestAlbumRows.TheStoreOpensEveryFileForItsFacts;
var
  Store: TSourceInfoStore;
  Opt: TConvertOptions;
  Facts: TStreamFacts;
  Info: TSourceInfo;
  I: Integer;
  Until_: QWord;
begin
  MakeSources;
  Opt := DefaultConvertOptions;
  Opt.SampleRate := 96000;
  Store := TSourceInfoStore.Create;
  try
    AssertFalse('nothing is known of a file nobody asked for', Store.GetFacts(FPaths[0], Facts));
    for I := 0 to High(FPaths) do Store.Want(FPaths[I]);
    Until_ := GetTickCount64 + 20000;
    while ((Store.Pending > 0) or (Store.FactsPending > 0)) and (GetTickCount64 < Until_) do Sleep(10);
    AssertEquals('every file was opened', 0, Store.FactsPending);
    for I := 0 to High(FPaths) do
    begin
      AssertTrue('read: ' + FPaths[I], Store.Get(FPaths[I], Info));
      AssertTrue('opened: ' + FPaths[I], Store.GetFacts(FPaths[I], Facts));
      AssertEquals('the same facts: ' + FPaths[I], StreamKeyOf(FFacts[I], Opt), StreamKeyOf(Facts, Opt));
      AssertEquals('opens: ' + FPaths[I], FFacts[I].Opens, Facts.Opens);
    end;
    AssertEquals('one answer a file', Length(FPaths), Store.FactsVersion);
    AssertEquals('and the list''s own count is not touched', Length(FPaths), Store.Version);
    Store.Want(FPaths[0]);
    Sleep(50);
    AssertEquals('a file is opened once', Length(FPaths), Store.FactsVersion);
  finally
    Store.Free;
  end;
end;

function Sel(const ARows: TAlbumRows; const AOn: array of Integer): TBoolArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(ARows));
  for I := 0 to High(AOn) do Result[AOn[I]] := True;
end;

function SelText(const A: array of Boolean): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(A) do if A[I] then Result := Result + IntToStr(I) + ' ';
end;

procedure TTestAlbumRows.AnAlbumRowTakesItsTracksAlong;
var
  R: TAlbumRows;
  S, Was: TBoolArray;
begin
  { rows: 0 album (1, 2, 3), 4 a file, 5 album (6, 7) }
  R := BuildAlbumRows(Made(['One', 'One', 'One', 'Two', 'Three', 'Three']));
  AssertEquals('rows', 8, Length(R));
  Was := Sel(R, []);
  S := Sel(R, [0]);
  SyncAlbumSelection(R, S, Was);
  AssertEquals('a click on the album takes its tracks', '0 1 2 3 ', SelText(S));
  AssertTrue('and it is remembered', Was[0]);
  { a Ctrl+click on one of its tracks: the album is no longer all chosen }
  S[2] := False;
  SyncAlbumSelection(R, S, Was);
  AssertEquals('the album lets go, the other tracks stay', '1 3 ', SelText(S));
  { a Ctrl+click on the album again }
  S[0] := True;
  SyncAlbumSelection(R, S, Was);
  AssertEquals('all of it again', '0 1 2 3 ', SelText(S));
  { a Ctrl+click that takes the album away }
  S[0] := False;
  SyncAlbumSelection(R, S, Was);
  AssertEquals('its tracks go with it', '', SelText(S));
  { a click on one track }
  S := Sel(R, [6]);
  SyncAlbumSelection(R, S, Was);
  AssertEquals('one track is one track', '6 ', SelText(S));
  { Shift over every track of an album }
  S := Sel(R, [4, 6, 7]);
  SyncAlbumSelection(R, S, Was);
  AssertEquals('an album all of whose tracks are chosen is chosen', '4 5 6 7 ', SelText(S));
  { a click on a track of it after that }
  S := Sel(R, [7]);
  SyncAlbumSelection(R, S, Was);
  AssertEquals('only that track', '7 ', SelText(S));
end;

procedure TTestAlbumRows.TheFilesOfTheRowsAndTheRowsOfTheFiles;
var
  R: TAlbumRows;
  F, Rows: TIntArray;
begin
  R := BuildAlbumRows(Made(['One', 'One', 'One', 'Two', 'Three', 'Three']));
  F := FilesOfRows(R, Sel(R, [0, 1, 2, 3, 7]));
  AssertEquals('files', 4, Length(F));
  AssertEquals('the album''s first', 0, F[0]);
  AssertEquals('the last file', 5, F[3]);
  Rows := RowsOfFiles(R, [0, 1, 2, 5]);
  AssertEquals('the album and its files and one more', 5, Length(Rows));
  AssertEquals('the album first', 0, Rows[0]);
  AssertEquals('the file of the other album', 7, Rows[4]);
  Rows := RowsOfFiles(R, [4, 5]);
  AssertEquals('both files of the second album with it', 3, Length(Rows));
  AssertEquals('its row', 5, Rows[0]);
  AssertEquals('no file, no row', 0, Length(RowsOfFiles(R, [])));
  AssertEquals('a file beyond the list', 0, Length(RowsOfFiles(R, [9])));
end;

procedure TTestAlbumRows.TheLineUnderTheListForAnAlbum;
var
  R: TAlbumRows;
  Infos: array of TSourceInfo;
  I: Integer;
begin
  R := BuildAlbumRows(Made(['One', 'One', 'One']));
  Infos := nil;
  SetLength(Infos, 3);
  for I := 0 to 2 do
  begin
    Infos[I].Readable := True;
    Infos[I].Bits := 24;
    Infos[I].Rate := 96000;
    Infos[I].Seconds := 1200 + I;
  end;
  AssertEquals('what they share', '3 tracks, 1:00:03, FLAC, 24 bit, 96 kHz',
    AlbumDetails(R[0], ['FLAC', 'FLAC', 'FLAC'], Infos, [True, True, True]));
  Infos[1].Rate := 48000;
  AssertEquals('what they do not share is left out', '3 tracks, 1:00:03, FLAC, 24 bit',
    AlbumDetails(R[0], ['FLAC', 'FLAC', 'FLAC'], Infos, [True, True, True]));
  AssertEquals('mixed formats', '3 tracks, 1:00:03, 24 bit',
    AlbumDetails(R[0], ['FLAC', 'WAV', 'FLAC'], Infos, [True, True, True]));
  AssertEquals('while a file is still read', '3 tracks, FLAC ...',
    AlbumDetails(R[0], ['FLAC', 'FLAC', 'FLAC'], Infos, [True, False, True]));
  AssertEquals('the count', '3 tracks', AlbumCountText(R[0]));
end;

procedure TTestAlbumRows.AnAlbumWithoutAJobSaysNothing;
var
  R: TAlbumRows;
  St: TAlbumJobState;
begin
  R := BuildAlbumRows(Made(['One', 'One']));
  St := AlbumJobState(nil, R[0]);
  AssertEquals('no text', '', St.Text);
  AssertFalse('no bar', St.Bar);
end;

procedure TTestAlbumRows.TheStateOfAnAlbumInAJob;
var
  F: array of TJobFile;
  St: TAlbumJobState;
  I: Integer;
begin
  F := nil;
  SetLength(F, 4);
  St := AlbumStateOf(F);
  AssertEquals('all wait', 'Waiting', St.Text);
  AssertFalse('no bar yet', St.Bar);
  { the first track written, the second half written, two to come }
  F[0].State := jsRunning;
  F[0].Progress := CONVERT_SHARE;
  F[1].State := jsRunning;
  F[1].Progress := CONVERT_SHARE / 2;
  St := AlbumStateOf(F);
  AssertTrue('a bar while it runs', St.Bar);
  AssertEquals('one and a half of four', 0.375, St.Fraction, 1e-9);
  AssertEquals('as a percentage', '38 %', St.Text);
  for I := 0 to 3 do
  begin
    F[I].State := jsDone;
    F[I].Progress := 1;
  end;
  St := AlbumStateOf(F);
  AssertEquals('done', 'Done', St.Text);
  AssertFalse('no bar then', St.Bar);
  AssertTrue('all well', St.Done and (St.Failed = 0) and not St.Clipped);
  F[2].Res.LoweredDB := -0.5;
  AssertEquals('lowered', 'Done, lowered', AlbumStateOf(F).Text);
  F[1].State := jsFailed;
  AssertEquals('one failed', '1 failed', AlbumStateOf(F).Text);
  AssertEquals('counted', 1, AlbumStateOf(F).Failed);
  AssertFalse('no tick then', AlbumStateOf(F).Done);
  for I := 0 to 3 do F[I].State := jsFailed;
  AssertEquals('all of them failed', 'Failed', AlbumStateOf(F).Text);
  for I := 0 to 3 do F[I].State := jsLeft;
  AssertEquals('all there already', 'Skipped', AlbumStateOf(F).Text);
  AssertFalse('nothing was made: no tick', AlbumStateOf(F).Done);
  F[0].State := jsDone;
  AssertTrue('one that was made', AlbumStateOf(F).Done);
  F[0].State := jsLeft;
  F[3].State := jsCancelled;
  AssertEquals('cancelled', 'Cancelled', AlbumStateOf(F).Text);
  AssertEquals('no files', '', AlbumStateOf([]).Text);
  { made again: the first track is written again, the second waits again }
  for I := 0 to 3 do
  begin
    F[I].State := jsWaiting;
    F[I].Progress := 0;
    F[I].AgainDB := -0.37;
  end;
  F[0].State := jsRunning;
  St := AlbumStateOf(F);
  AssertEquals('made again while it runs', -0.37, St.AgainDB, 1e-9);
  AssertTrue('with its bar from the start', St.Bar);
  F[0].State := jsDone;
  F[0].Progress := 1;
  F[1].State := jsRunning;
  AssertEquals('still while a track waits', -0.37, AlbumStateOf(F).AgainDB, 1e-9);
  for I := 0 to 3 do F[I].State := jsDone;
  AssertEquals('not once it is done', 0.0, AlbumStateOf(F).AgainDB);
end;

procedure TTestAlbumRows.TheCoresAndTheLength;
begin
  AssertEquals('Converting on 3 of 8 cores', CoresText(3, 8));
  { (what is shown follows the PC's notation: 0,4 on a PC with a comma) }
  AssertEquals('0.4 dB', PointNotation(LowerText(-0.37)));
  AssertEquals('never nothing', '0.1 dB', PointNotation(LowerText(-0.01)));
  AssertEquals('pass 2 of 2', AgainText);
  AssertEquals('an album is in pass 2 of 2, 0.4 dB lower to avoid clipping', PointNotation(AgainStatusText(1, 0, -0.37)));
  AssertEquals('a file is in pass 2 of 2, 2.9 dB lower to avoid clipping', PointNotation(AgainStatusText(0, 1, -2.93)));
  AssertEquals('2 albums are in pass 2 of 2, lower, to avoid clipping', PointNotation(AgainStatusText(2, 0, -0.37)));
  AssertEquals('3 files are in pass 2 of 2, lower, to avoid clipping', PointNotation(AgainStatusText(0, 3, -0.37)));
  AssertEquals('2 albums and files are in pass 2 of 2, lower, to avoid clipping', PointNotation(AgainStatusText(1, 1, -0.37)));
  AssertEquals('nothing', '', AgainStatusText(0, 0, 0));
  AssertEquals('never more than there are', 'Converting on 8 of 8 cores', CoresText(9, 8));
  AssertEquals('one', 'Converting on 1 of 1 core', CoresText(1, 1));
  AssertEquals('4:32', 272, SecondsOf('4:32'));
  AssertEquals('1:02:10', 3730, SecondsOf('1:02:10'));
  AssertEquals('no length', 0, SecondsOf('--:--'));
  AssertEquals('nothing', 0, SecondsOf(''));
  AssertEquals('4:32', LengthText(272));
  AssertEquals('1:02:10', LengthText(3730));
  AssertEquals('', LengthText(0));
end;

{ A track whose original was damaged is told on the row of its album, before
  a level that was lowered }
procedure TTestAlbumRows.ADamagedOriginalShowsOnItsAlbum;
var
  F: array[0..2] of TJobFile;
  I: Integer;
  S: TAlbumJobState;
begin
  for I := 0 to 2 do
  begin
    F[I] := Default(TJobFile);
    F[I].State := jsDone;
    F[I].Res.LoweredDB := -1;
  end;
  AssertEquals('Done, lowered', AlbumStateOf(F).Text);
  AssertFalse(AlbumStateOf(F).Damaged);
  F[1].Res.DamagedParts := 2;
  S := AlbumStateOf(F);
  AssertEquals('Done, damaged', S.Text);
  AssertTrue('with its sign', S.Damaged);
  F[1].Res.DamagedParts := 0;
  F[2].Res.MissingSeconds := 3;
  AssertEquals('one that is cut off', 'Done, damaged', AlbumStateOf(F).Text);
  F[0].State := jsRunning;
  AssertFalse('not while it runs', AlbumStateOf(F).Damaged);
end;

initialization
  RegisterTest(TTestAlbumRows);

end.
