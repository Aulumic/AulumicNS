unit ACJobs;

{ ==============================================================================
  AulumicConverter - ACJobs
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  A job: many files converted with one set of settings, several at a time.

  PlanTargets says where the new file of every source goes and what it is
  called. TConvertJob converts them on worker threads of low priority, every
  file by itself. Files that follow each other in one folder are looked at
  together: those that make one stream (ACConvert.AlbumRunLength) are an open
  run (ACConvert.TAlbumRun), and each worker takes a track of it. What such a
  run needs is done before the next files are begun, so albums are finished
  one after the other. An album that becomes DSD is one stream and belongs to
  one worker.

  The job has no window and calls nothing back: whoever shows it asks for
  its state (Counts, Progress, FileAt) as often as it likes, from any thread.
  =============================================================================}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs, ACConvert;

const
  { conversions at a time, at most }
  MAX_JOB_THREADS = 8;
  { the sub folder of opSubFolder when no name is given }
  DEFAULT_SUB_FOLDER = 'Converted';

type
  { where the new files go }
  TOutputPlace = (
    opBeside,     // into the folder of each source
    opFolder,     // into one folder, each source with its folder and those above it up to its root (RootOf)
    opSubFolder); // into a sub folder of the folder of each source

  TJobSettings = record
    Options: TConvertOptions;
    Place: TOutputPlace;
    Folder: string;       // opFolder; every album keeps its own folder in it
    SubFolder: string;    // opSubFolder: its name ('': DEFAULT_SUB_FOLDER)
    KeepSame: Boolean;    // a file that has the format already is not converted: it stays, or goes along unchanged
    CopyExtras: Boolean;  // covers and booklets go along with an album (ACExtras)
    AllExtras: Boolean;   // also with the albums that earlier jobs made
    Threads: Integer;     // conversions at a time; 0: DefaultJobThreads
  end;

  TJobState = (jsWaiting, jsRunning, jsDone,
    jsLeft,         // its new file was there already
    jsFailed, jsCancelled,
    jsSame);        // it has the wanted format already and lies where its new file would: nothing was made

  TJobFile = record
    Source, Target: string;
    State: TJobState;
    Progress: Double;     // 0 .. 1 while it runs
    AgainDB: Double;      // made a second time, lowered by this to prevent clipping (0: not)
    Res: TConvertResult;  // once it has ended
    Kept: Boolean;        // done by an earlier job: this one doesn't write it and doesn't count it
    ToHear: Boolean;      // Kept, but its level counts for its album: it is listened to
    Heard: Double;        // 0 .. 1: how much of it was
  end;

  { what a job is given for one file of the list }
  TJobItem = record
    Source: string;
    Root: string;         // opFolder: the folders below this one are repeated in the new folder ('': all of them)
    Kept: Boolean;        // its new file was made by an earlier job: it stays as it is
    Before: TJobFile;     // Kept: what it was at the end of that job
    Same: Boolean;        // known to have the wanted format already (ACConvert.HasTheFormat; the job looks for itself)
  end;
  TJobItems = array of TJobItem;

  { the name of a source's new file, without its ending }
  TNewNameFunc = function(const ASource: string): string of object;

  TJobCounts = record
    Total, Waiting, Running, Done, Left, Failed, Cancelled, Same: Integer;
    Copied: Integer;      // of Done: copied unchanged
    NotWhole: Integer;    // of Done: the source was damaged or cut short
  end;

  { an album whose tracks the workers convert }
  TOpenRun = class
    First, Count: Integer;
    Album: TAlbumRun;
    NextTrack: Integer;   // the first track no worker has looked at in this pass
    Working: Integer;     // workers that are inside
    destructor Destroy; override;
  end;

  TJobRange = record
    First, Count: Integer;
    Split: Boolean;       // one stream, or one file: not to be looked at again
    Run: TOpenRun;        // tkTrack: the album of the file First; tkRun: the album
  end;

  TJobTake = (tkGot, tkWait, tkEnd,
    tkTrack,        // a track of an open run
    tkRun,          // an open run goes on to its next step, or is closed
    tkExtras);      // the music is done: the last worker looks after the covers and booklets

  TJobAgain = record
    First, Count: Integer;
    DB: Double;
  end;

  { TConvertJob }

  TConvertJob = class
  private
    FLock: TCriticalSection;
    FFiles: array of TJobFile;
    FSources: array of string;
    FSettings: TJobSettings;
    FQueue: array of TJobRange;
    FLooking: Integer;            // ranges a worker is still cutting into streams
    FWorkers: array of TThread;
    FActive: Integer;
    FStarted, FCancel: Boolean;
    FStartTick, FEndTick: QWord;
    FRuns: array of TOpenRun;     // in the order they were begun
    FBusy: Integer;               // workers that hold files
    FAgain: array of TJobAgain;   // files and albums made a second time now
    FResting: Integer;            // workers that found nothing more to convert
    FExtrasRun: Boolean;          // covers and booklets are being copied, or were
    FExtrasNow: Boolean;
    FExtrasDone: Boolean;         // no: stopped before all of them were copied
    FExtras: TStringList;         // the copies that were made
    FExtrasBad: TStringList;      // those that could not be: the file, and why
    function Take(out ARange: TJobRange): TJobTake;
    function TakeFromRuns(out ARange: TJobRange; out ATake: TJobTake): Boolean;
    procedure RunRange(AWorker: TThread; ARange: TJobRange);
    function OpenRun(ARange: TJobRange): Boolean;
    procedure RunTrack(AWorker: TThread; ARange: TJobRange);
    procedure RunStep(AWorker: TThread; ARange: TJobRange);
    procedure ForgetAgain(AFirst: Integer);
    procedure NamesOf(ARange: TJobRange; out ASources, ATargets: TStringArray);
    procedure RangeFailed(ARange: TJobRange; const AMsg: string);
    function KeepFile(AWorker: TThread; AIndex: Integer): Boolean;
    procedure RunExtras(AWorker: TThread);
    procedure SetProgress(AFirst, ACount: Integer; AValue: Double);
    procedure SetTrack(AFirst, ACount, ACurrent: Integer; AFraction: Double);
    procedure SetChecked(AFirst, ACount: Integer; AFraction: Double);
    { AFirstRuns: the first file is being made already }
    procedure SetAgain(AFirst, ACount: Integer; ADB: Double; AFirstRuns: Boolean);
    function HasWork(AFirst, ACount: Integer): Boolean;
    procedure MarkCancelled(AFirst, ACount: Integer);
    procedure WorkerEnded;
    procedure RangeEnded;
    function StopAsked: Boolean;
  public
    { ASources: music files and tracks of cue sheets, in the order of the list }
    constructor Create(const ASources: array of string; const ASettings: TJobSettings);
    { the same with what an earlier job made; every other file is converted. A
      track that stays as it is still runs through the stream of its album. }
    constructor CreateItems(const AItems: array of TJobItem; const ASettings: TJobSettings);
    { a job that still runs is cancelled and waited for }
    destructor Destroy; override;
    procedure Start;
    { Files that are done stay; what is being written is taken away. }
    procedure Cancel;
    function Finished: Boolean;
    procedure WaitFor;
    function Count: Integer;
    function FileAt(AIndex: Integer): TJobFile;
    function Counts: TJobCounts;
    { 0 .. 1 over all files }
    function Progress: Double;
    { workers that have something to do now: at most ThreadCount }
    function BusyWorkers: Integer;
    { what is being made a second time now, lowered to prevent clipping: albums, single
      files, and the level of the first of them (dB, below 0) }
    procedure AgainRunning(out AAlbums, AFiles: Integer; out ADB: Double);
    function ThreadCount: Integer;
    { the music is done, covers and booklets are being copied }
    function CopyingExtras: Boolean;
    { all covers and booklets were copied, as far as they could be }
    function ExtrasDone: Boolean;
    { covers and booklets that were copied, and that could not be }
    procedure ExtraCounts(out ACopied, AFailed: Integer);
    function Cancelled: Boolean;
    { since Start, up to the end of the job }
    function Seconds: Double;
    { one sentence: how many files, how long, what went wrong }
    function Summary: string;
    { every file of this job under what became of it, the problems first; what
      is worth saying of a file is on lines under it }
    procedure Report(ALines: TStrings);
  end;

{ What is worth saying of a file that has ended: why it failed or was skipped,
  that it was lowered or clipped, what became of its tags. '' when all is well. }
function JobFileNote(const AFile: TJobFile): string;

{ True when the new file of this source goes into the folder of the source }
function LandsBeside(const AItem: TJobItem; const ASettings: TJobSettings): Boolean;

{ A name a folder can have: without the characters a path keeps for itself,
  without blanks and full stops at its two ends; DEFAULT_SUB_FOLDER when nothing
  is left }
function CleanFolderName(const AName: string): string;

const
  { the share of a file's progress that writing it takes; the rest is the
    check that reads it again }
  CONVERT_SHARE = 0.9;

{ the processor's cores but one, from 1 to 8 }
function DefaultJobThreads: Integer;
function DefaultJobSettings: TJobSettings;

{ The full name of the new file of every source. No two are the same, and
  none is the name of a source: a name that is taken gets " (2)", " (3)" ... }
procedure PlanTargets(const ASources: array of string; const ASettings: TJobSettings;
  out ATargets: TStringArray);
{ The same with the root of each source; a file that is kept has its name
  already. Two folders of one name from different places stay two: the second
  becomes "Name (2)". ANameOf: the names without reading a file (nil: ACTags.SuggestedName,
  which reads the title of a track of a cue sheet). }
procedure PlanItems(const AItems: array of TJobItem; const ASettings: TJobSettings;
  out ATargets: TStringArray; ANameOf: TNewNameFunc = nil);
{ The root of files that were added together: the folder they share, or the one
  above it where that is the folder of an album - it holds one of them, or a
  disc folder ("CD 1") with one - so an album never loses its folder. '' when
  they share nothing. }
function RootOf(const ASources: array of string): string;
{ 'CD1', 'Disc 02', 'disk 3 - Live' }
function IsDiscFolderName(const AName: string): Boolean;
{ Everything of the settings that shapes a new file or decides its place: a
  file done with one text is not done for another }
function JobKeyOf(const ASettings: TJobSettings): string;

implementation

uses
  Math, LazUTF8, AuAudioTypes, ACTags, ACExtras;

const

  ES_SYSTEM_REQUIRED = $00000001;
  ES_CONTINUOUS = $80000000;

function SetExecState(AFlags: Cardinal): Cardinal; stdcall; external 'kernel32' name 'SetThreadExecutionState';

function DefaultJobThreads: Integer;
begin
  Result := TThread.ProcessorCount - 1;
  if Result < 1 then Result := 1;
  if Result > MAX_JOB_THREADS then Result := MAX_JOB_THREADS;
end;

function CleanFolderName(const AName: string): string;
const
  NOT_IN_A_NAME = ['\', '/', ':', '*', '?', '"', '<', '>', '|'];
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(AName) do
    if (not (AName[I] in NOT_IN_A_NAME)) and (AName[I] >= ' ') then Result := Result + AName[I];
  Result := Trim(Result);
  while (Result <> '') and (Result[Length(Result)] in ['.', ' ']) do SetLength(Result, Length(Result) - 1);
  while (Result <> '') and (Result[1] in ['.', ' ']) do Delete(Result, 1, 1);
  if Result = '' then Result := DEFAULT_SUB_FOLDER;
end;

function DefaultJobSettings: TJobSettings;
begin
  Result := Default(TJobSettings);
  Result.Options := DefaultConvertOptions;
  Result.Place := opBeside;
end;

{ the folder of the music file, with its delimiter }
function FolderOf(const ASource: string): string;
begin
  Result := ExtractFilePath(FullPath(CueRealFile(ASource)));
end;

function StartsWith(const AText, AStart: string): Boolean;
begin
  Result := (Length(AText) >= Length(AStart)) and
    (UTF8CompareText(Copy(AText, 1, Length(AStart)), AStart) = 0);
end;

{ the folder all sources lie in or below; '' when there is none }
function SharedFolder(const ASources: array of string): string;
var
  I: Integer;
  F, Parent: string;
begin
  Result := '';
  if Length(ASources) = 0 then Exit;
  Result := FolderOf(ASources[0]);
  for I := 1 to High(ASources) do
  begin
    F := FolderOf(ASources[I]);
    while (Result <> '') and not StartsWith(F, Result) do
    begin
      Parent := ExtractFilePath(ExcludeTrailingPathDelimiter(Result));
      if (Parent = Result) or (Length(Parent) >= Length(Result)) then Result := '' else Result := Parent;
    end;
    if Result = '' then Exit;
  end;
  { a drive letter alone shares nothing worth keeping }
  if (Result <> '') and (Result[Length(Result)] <> PathDelim) then Result := '';
end;

function IsDiscFolderName(const AName: string): Boolean;
const
  WORDS: array[0..3] of string = ('cd', 'disc', 'disk', 'dvd');
var
  S: string;
  I, P, Digits: Integer;
begin
  Result := False;
  S := LowerCase(Trim(AName));
  for I := 0 to High(WORDS) do
  begin
    if Copy(S, 1, Length(WORDS[I])) <> WORDS[I] then Continue;
    P := Length(WORDS[I]) + 1;
    while (P <= Length(S)) and (S[P] in [' ', '-', '_', '.', '#']) do Inc(P);
    Digits := 0;
    while (P <= Length(S)) and (S[P] in ['0'..'9']) do
    begin
      Inc(P);
      Inc(Digits);
    end;
    { more digits are a year or a name, a letter behind them another word }
    Exit((Digits in [1, 2]) and ((P > Length(S)) or not (S[P] in ['a'..'z', #128..#255])));
  end;
end;

{ the folder right below ABase on the way to ADir ('': ADir is ABase) }
function FirstBelow(const ADir, ABase: string): string;
var
  P: Integer;
begin
  Result := Copy(ADir, Length(ABase) + 1, MaxInt);
  P := Pos(PathDelim, Result);
  if P > 0 then SetLength(Result, P - 1);
end;

function RootOf(const ASources: array of string): string;
var
  Parent: string;

  function OfAnAlbum(const ABase: string): Boolean;
  var
    I: Integer;
    Below: string;
  begin
    Result := True;
    for I := 0 to High(ASources) do
    begin
      Below := FirstBelow(FolderOf(ASources[I]), ABase);
      if (Below = '') or IsDiscFolderName(Below) then Exit;
    end;
    Result := False;
  end;

begin
  Result := SharedFolder(ASources);
  while (Result <> '') and OfAnAlbum(Result) do
  begin
    Parent := ExtractFilePath(ExcludeTrailingPathDelimiter(Result));
    { the top of a drive has no folder above it }
    if (Parent = '') or (Parent[Length(Parent)] <> PathDelim) or (Length(Parent) >= Length(Result)) then Exit;
    Result := Parent;
  end;
end;

procedure PlanTargets(const ASources: array of string; const ASettings: TJobSettings;
  out ATargets: TStringArray);
var
  Items: TJobItems;
  Root: string;
  I: Integer;
begin
  Items := nil;
  SetLength(Items, Length(ASources));
  Root := RootOf(ASources);
  for I := 0 to High(ASources) do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := ASources[I];
    Items[I].Root := Root;
  end;
  PlanItems(Items, ASettings, ATargets);
end;

procedure PlanItems(const AItems: array of TJobItem; const ASettings: TJobSettings;
  out ATargets: TStringArray; ANameOf: TNewNameFunc);
var
  Seen, TopFrom, TopNames: TStringList;
  Tops: array of string;          // the new name of each first folder, by the number TopFrom keeps
  Dir, Name, Ext, Full: string;
  I, N: Integer;

  { the folder without its root; its first folder, and that one's whole path in
    small letters }
  function OwnPathOf(const ADir, ARoot: string; out ATop, AFrom: string): string;
  begin
    if (ARoot <> '') and StartsWith(ADir, ARoot) then Result := Copy(ADir, Length(ARoot) + 1, MaxInt)
    else
      { nothing shared: the whole path, the drive as a folder }
      Result := StringReplace(ADir, ':', '', [rfReplaceAll]);
    while (Result <> '') and (Result[1] = PathDelim) do Delete(Result, 1, 1);
    ATop := FirstBelow(Result, '');
    AFrom := UTF8LowerCase(Copy(ADir, 1, Length(ADir) - Length(Result) + Length(ATop)));
  end;

  procedure TakeTop(const AFrom, ANewTop: string);
  begin
    TopNames.Add(UTF8LowerCase(ANewTop));
    SetLength(Tops, Length(Tops) + 1);
    Tops[High(Tops)] := ANewTop;
    TopFrom.AddObject(AFrom, TObject(PtrInt(High(Tops))));
  end;

  { The path of a source's folder below the new folder. Its first folder gets a
    number when a folder of that name from another place has it. }
  function PathBelow(const ADir, ARoot: string): string;
  var
    Top, NewTop, From: string;
    K: Integer;
  begin
    Result := OwnPathOf(ADir, ARoot, Top, From);
    if Top = '' then Exit;
    K := TopFrom.IndexOf(From);
    if K >= 0 then NewTop := Tops[PtrInt(TopFrom.Objects[K])]
    else
    begin
      NewTop := Top;
      K := 1;
      while TopNames.IndexOf(UTF8LowerCase(NewTop)) >= 0 do
      begin
        Inc(K);
        NewTop := Top + Format(' (%d)', [K]);
      end;
      TakeTop(From, NewTop);
    end;
    Result := NewTop + Copy(Result, Length(Top) + 1, MaxInt);
  end;

  { A file that stays has its place below the new folder: the folder it came
    from keeps the name it got then, also when the one that made it a second
    of its name has left the list }
  procedure KeepTop(const AItem: TJobItem; const ANewFolder: string);
  var
    Top, From, Dir_: string;
  begin
    if AItem.Before.Target = '' then Exit;
    Dir_ := ExtractFilePath(FullPath(AItem.Before.Target));
    if not StartsWith(Dir_, ANewFolder) then Exit;
    OwnPathOf(FolderOf(AItem.Source), AItem.Root, Top, From);
    if (Top = '') or (TopFrom.IndexOf(From) >= 0) then Exit;
    Dir_ := FirstBelow(Dir_, ANewFolder);
    if Dir_ <> '' then TakeTop(From, Dir_);
  end;

begin
  ATargets := nil;
  SetLength(ATargets, Length(AItems));
  Ext := TargetExtension(ASettings.Options.Target);
  Seen := TStringList.Create;
  TopFrom := TStringList.Create;
  TopNames := TStringList.Create;
  try
    { all of them hold small letters }
    Seen.UseLocale := False;
    Seen.CaseSensitive := True;
    Seen.Sorted := True;
    Seen.Duplicates := dupIgnore;
    TopNames.UseLocale := False;
    TopNames.CaseSensitive := True;
    TopNames.Sorted := True;
    TopFrom.UseLocale := False;
    TopFrom.CaseSensitive := True;
    TopFrom.Sorted := True;
    Tops := nil;
    { the name of a source is taken: no new file gets it; nor that of a new
      file that stays }
    for I := 0 to High(AItems) do
    begin
      Seen.Add(UTF8LowerCase(FullPath(CueRealFile(AItems[I].Source))));
      if AItems[I].Kept and (AItems[I].Before.Target <> '') then Seen.Add(UTF8LowerCase(FullPath(AItems[I].Before.Target)));
    end;
    if ASettings.Place = opFolder then
    begin
      Full := IncludeTrailingPathDelimiter(FullPath(ASettings.Folder));
      for I := 0 to High(AItems) do
        if AItems[I].Kept then KeepTop(AItems[I], Full);
    end;
    for I := 0 to High(AItems) do
    begin
      Dir := FolderOf(AItems[I].Source);
      if ASettings.Place = opFolder then
        Dir := IncludeTrailingPathDelimiter(FullPath(ASettings.Folder)) + PathBelow(Dir, AItems[I].Root)
      else if ASettings.Place = opSubFolder then
        Dir := Dir + CleanFolderName(ASettings.SubFolder) + PathDelim;
      if AItems[I].Kept then
      begin
        ATargets[I] := AItems[I].Before.Target;
        Continue;
      end;
      { a file that stays where it is needs no name }
      if AItems[I].Same and ASettings.KeepSame and (UTF8CompareText(Dir, FolderOf(AItems[I].Source)) = 0) then
      begin
        ATargets[I] := FullPath(AItems[I].Source);
        Continue;
      end;
      if Assigned(ANameOf) then Name := ANameOf(AItems[I].Source)
      else Name := SuggestedName(AItems[I].Source);
      Full := Dir + Name + Ext;
      N := 1;
      while Seen.IndexOf(UTF8LowerCase(Full)) >= 0 do
      begin
        Inc(N);
        Full := Dir + Name + Format(' (%d)', [N]) + Ext;
      end;
      Seen.Add(UTF8LowerCase(Full));
      ATargets[I] := Full;
    end;
  finally
    TopNames.Free;
    TopFrom.Free;
    Seen.Free;
  end;
end;

function LandsBeside(const AItem: TJobItem; const ASettings: TJobSettings): Boolean;
begin
  case ASettings.Place of
    opBeside: Result := True;
    { with its own folders repeated below their root, it lands where it lies }
    opFolder: Result := (ASettings.Folder <> '') and
        (UTF8CompareText(IncludeTrailingPathDelimiter(ASettings.Folder), AItem.Root) = 0);
  else
    Result := False;
  end;
end;

function JobKeyOf(const ASettings: TJobSettings): string;
begin
  with ASettings.Options do
  begin
    Result := Format('%d/%d/%d/%d', [Ord(Target), Ord(CopyTags), Ord(PreventClipping), Resampler.Quality]);
    if Target = ctDsf then Result := Result + Format('/dsd%d', [DsdRate])
    else Result := Result + Format('/%d/%d/%d/%d', [SampleRate, Ord(RateAtMost), Bits, Ord(Stereo)]);
    Result := Result + Format('/%d/%d', [DsdGainDB, Ord(DsdLowPass)]);
    if Target = ctFlac then Result := Result + Format('/f%d', [FlacLevel]);
    if Target = ctApe then Result := Result + Format('/a%d', [ApeLevel]);
  end;
  if ASettings.KeepSame then Result := Result + '/same';
  case ASettings.Place of
    opFolder: Result := Result + '|' + UTF8LowerCase(FullPath(ExcludeTrailingPathDelimiter(ASettings.Folder)));
    opSubFolder: Result := Result + '\' + UTF8LowerCase(CleanFolderName(ASettings.SubFolder));
  end;
end;

type
  { TJobWorker }

  TJobWorker = class(TThread)
  private
    FJob: TConvertJob;
    FFirst, FCount: Integer;      // the files it converts now
    FSawTrack: Boolean;           // the conversion says which of them it writes
  protected
    procedure Execute; override;
  public
    constructor Create(AJob: TConvertJob);
    { the files its conversion speaks of from now on }
    procedure Holds(AFirst, ACount: Integer);
    function Tell(AStage: TConvertStage; AFraction: Double): Boolean;
    { a copy beside the files of the list: only whether to stop }
    function TellNothing(AStage: TConvertStage; AFraction: Double): Boolean;
  end;

constructor TJobWorker.Create(AJob: TConvertJob);
begin
  FJob := AJob;
  inherited Create(True);
  FreeOnTerminate := False;
end;

procedure TJobWorker.Holds(AFirst, ACount: Integer);
begin
  FFirst := AFirst;
  FCount := ACount;
  FSawTrack := False;
end;

function TJobWorker.Tell(AStage: TConvertStage; AFraction: Double): Boolean;
begin
  if AStage = cgAgain then
  begin
    { a stream that clipped begins again, lower }
    FJob.SetAgain(FFirst, FCount, AFraction, True);
    Exit(not FJob.StopAsked);
  end;
  if AStage = cgTrack then
  begin
    { the files of an album as one stream are written one after the other }
    FSawTrack := True;
    if AFraction < 0 then AFraction := 0;
    FJob.SetTrack(FFirst, FCount, FFirst + Trunc(AFraction), Frac(AFraction));
    Exit(not FJob.StopAsked);
  end;
  if AFraction < 0 then AFraction := 0;
  if AFraction > 1 then AFraction := 1;
  if AStage = cgCheck then FJob.SetChecked(FFirst, FCount, AFraction)
  else if not FSawTrack then FJob.SetProgress(FFirst, FCount, AFraction * CONVERT_SHARE);
  Result := not FJob.StopAsked;
end;

function TJobWorker.TellNothing(AStage: TConvertStage; AFraction: Double): Boolean;
begin
  Result := not FJob.StopAsked;
end;

procedure TJobWorker.Execute;
var
  R: TJobRange;
  Ended: Boolean;
begin
  { the PC does not go to sleep while files are converted }
  SetExecState(ES_CONTINUOUS or ES_SYSTEM_REQUIRED);
  try
    Ended := False;
    repeat
      case FJob.Take(R) of
        tkGot:
          try
            try
              FJob.RunRange(Self, R);
            except
              on E: Exception do FJob.RangeFailed(R, E.Message);
            end;
          finally
            FJob.RangeEnded;
          end;
        tkTrack:
          try
            try
              FJob.RunTrack(Self, R);
            except
              on E: Exception do FJob.RangeFailed(R, E.Message);
            end;
          finally
            FJob.RangeEnded;
          end;
        tkRun:
          try
            try
              FJob.RunStep(Self, R);
            except
              on E: Exception do FJob.RangeFailed(R, E.Message);
            end;
          finally
            FJob.RangeEnded;
          end;
        tkExtras: FJob.RunExtras(Self);
        tkWait: Sleep(5);
        tkEnd: Ended := True;
      end;
    until Ended;
  finally
    SetExecState(ES_CONTINUOUS);
    FJob.WorkerEnded;
  end;
end;

{ TOpenRun }

destructor TOpenRun.Destroy;
begin
  Album.Free;
  inherited Destroy;
end;

{ TConvertJob }

constructor TConvertJob.Create(const ASources: array of string; const ASettings: TJobSettings);
var
  Items: TJobItems;
  Root: string;
  I: Integer;
begin
  Items := nil;
  SetLength(Items, Length(ASources));
  Root := RootOf(ASources);
  for I := 0 to High(ASources) do
  begin
    Items[I] := Default(TJobItem);
    Items[I].Source := ASources[I];
    Items[I].Root := Root;
  end;
  CreateItems(Items, ASettings);
end;

constructor TConvertJob.CreateItems(const AItems: array of TJobItem; const ASettings: TJobSettings);
var
  Targets: TStringArray;
  I, First: Integer;

  procedure Put(AFirst, ACount: Integer);
  begin
    if not HasWork(AFirst, ACount) then Exit;
    SetLength(FQueue, Length(FQueue) + 1);
    FQueue[High(FQueue)].First := AFirst;
    FQueue[High(FQueue)].Count := ACount;
    FQueue[High(FQueue)].Split := ACount = 1;
  end;

begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FExtras := TStringList.Create;
  FExtrasBad := TStringList.Create;
  FSettings := ASettings;
  if FSettings.Threads <= 0 then FSettings.Threads := DefaultJobThreads;
  if FSettings.Threads > MAX_JOB_THREADS then FSettings.Threads := MAX_JOB_THREADS;
  PlanItems(AItems, FSettings, Targets);
  SetLength(FSources, Length(AItems));
  for I := 0 to High(AItems) do FSources[I] := AItems[I].Source;
  { for as long as the job lives, none of its new files replaces one of them }
  ProtectSources(FSources);
  SetLength(FFiles, Length(AItems));
  for I := 0 to High(AItems) do
  begin
    if AItems[I].Kept then
    begin
      FFiles[I] := AItems[I].Before;
      if FFiles[I].State <> jsSame then FFiles[I].State := jsDone;
      FFiles[I].Kept := True;
    end
    else
      FFiles[I] := Default(TJobFile);
    FFiles[I].Source := AItems[I].Source;
    FFiles[I].Target := Targets[I];
  end;
  { files that follow each other in one folder wait together }
  First := 0;
  for I := 1 to Length(FFiles) do
    if (I = Length(FFiles)) or (UTF8CompareText(FolderOf(FSources[I]), FolderOf(FSources[First])) <> 0) then
    begin
      Put(First, I - First);
      First := I;
    end;
end;

destructor TConvertJob.Destroy;
var
  I: Integer;
begin
  Cancel;
  for I := 0 to High(FWorkers) do
  begin
    FWorkers[I].WaitFor;
    FWorkers[I].Free;
  end;
  { none is left unless a worker broke off }
  for I := 0 to High(FRuns) do
  begin
    FRuns[I].Album.Free;
    FRuns[I].Free;
  end;
  UnprotectSources(FSources);
  FExtrasBad.Free;
  FExtras.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TConvertJob.Start;
var
  I, N: Integer;
begin
  if FStarted then Exit;
  FStarted := True;
  FStartTick := GetTickCount64;
  FEndTick := FStartTick;
  N := FSettings.Threads;
  if N > Length(FFiles) then N := Length(FFiles);
  SetLength(FWorkers, N);
  FActive := N;
  for I := 0 to N - 1 do
  begin
    FWorkers[I] := TJobWorker.Create(Self);
    FWorkers[I].Priority := tpLower;
  end;
  for I := 0 to N - 1 do FWorkers[I].Start;
end;

{ a file of these is still to be made (kept files are not) }
function TConvertJob.HasWork(AFirst, ACount: Integer): Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := AFirst to AFirst + ACount - 1 do
    if not FFiles[I].Kept then Exit;
  Result := False;
end;

{ under the lock }
procedure TConvertJob.MarkCancelled(AFirst, ACount: Integer);
var
  I: Integer;
begin
  for I := AFirst to AFirst + ACount - 1 do
    if not FFiles[I].Kept then FFiles[I].State := jsCancelled;
end;

procedure TConvertJob.Cancel;
var
  I: Integer;
begin
  FLock.Enter;
  try
    if FCancel then Exit;
    FCancel := True;
    { what no worker has begun }
    for I := 0 to High(FQueue) do MarkCancelled(FQueue[I].First, FQueue[I].Count);
    FQueue := nil;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.StopAsked: Boolean;
begin
  Result := FCancel;
end;

function TConvertJob.Take(out ARange: TJobRange): TJobTake;
var
  I: Integer;
begin
  ARange := Default(TJobRange);
  FLock.Enter;
  try
    if TakeFromRuns(ARange, Result) then
    begin
      Inc(FBusy);
      Exit;
    end;
    if FCancel then Exit(tkEnd);
    if Length(FQueue) = 0 then
    begin
      { a worker that is cutting a folder into streams may hand files back, and
        an album goes on when its last track of this step is made }
      if (FLooking > 0) or (Length(FRuns) > 0) then Exit(tkWait);
      { nothing comes back any more. Every worker is told so once, after its
        last file: for the last one all files have ended. }
      Inc(FResting);
      if FSettings.CopyExtras and (FResting = Length(FWorkers)) and not FExtrasRun then
      begin
        FExtrasRun := True;
        FExtrasNow := True;
        Exit(tkExtras);
      end;
      Exit(tkEnd);
    end;
    ARange := FQueue[0];
    for I := 1 to High(FQueue) do FQueue[I - 1] := FQueue[I];
    SetLength(FQueue, Length(FQueue) - 1);
    if not ARange.Split then Inc(FLooking);
    Inc(FBusy);
    Result := tkGot;
  finally
    FLock.Leave;
  end;
end;

{ The next thing to do for an album that was begun; under the lock }
function TConvertJob.TakeFromRuns(out ARange: TJobRange; out ATake: TJobTake): Boolean;
var
  I: Integer;
  R: TOpenRun;
begin
  ARange := Default(TJobRange);
  ATake := tkWait;
  Result := True;
  for I := 0 to High(FRuns) do
  begin
    R := FRuns[I];
    if not FCancel then
      while R.NextTrack < R.Count do
      begin
        Inc(R.NextTrack);
        if not R.Album.NeedsWork(R.NextTrack - 1) then Continue;
        Inc(R.Working);
        ARange.Run := R;
        ARange.First := R.First + R.NextTrack - 1;
        ARange.Count := 1;
        ATake := tkTrack;
        Exit;
      end;
    if R.Working = 0 then
    begin
      { nobody else looks at it until this worker is done with it }
      Inc(R.Working);
      ARange.Run := R;
      ARange.First := R.First;
      ARange.Count := R.Count;
      ATake := tkRun;
      Exit;
    end;
  end;
  Result := False;
end;

{ What a conversion or a copy says of a file; under the lock of the job }
procedure SetResult(var AFile: TJobFile; const ARes: ACConvert.TConvertResult);
begin
  AFile.Res := ARes;
  case ARes.Status of
    csDone:
      begin
        AFile.State := jsDone;
        if ARes.TargetFile <> '' then AFile.Target := ARes.TargetFile;
      end;
    csTargetExists: AFile.State := jsLeft;
    csCancelled: AFile.State := jsCancelled;
  else
    AFile.State := jsFailed;
  end;
  AFile.Progress := 1;
end;

{ What nobody else has caught: the files that were running have failed }
procedure TConvertJob.RangeFailed(ARange: TJobRange; const AMsg: string);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := ARange.First to ARange.First + ARange.Count - 1 do
      if (not FFiles[I].Kept) and (FFiles[I].State = jsRunning) then
      begin
        FFiles[I].State := jsFailed;
        FFiles[I].Res.Status := csWriteFailed;
        FFiles[I].Res.Message := AMsg;
        FFiles[I].Progress := 1;
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.RunRange(AWorker: TThread; ARange: TJobRange);
var
  Src, Tgt: array of string;
  Got: TConvertResults;
  I, N: Integer;
  Why: string;
  Stop, Opened: Boolean;
  One: ACConvert.TConvertResult;
begin
  Src := nil;
  Tgt := nil;
  Got := nil;
  if not ARange.Split then
  begin
    { until it is known whether the workers that find nothing get something of it }
    try
      { the files at its start that make one stream are this worker's; the
        others go back to the front of the queue }
      SetLength(Src, ARange.Count);
      for I := 0 to ARange.Count - 1 do Src[I] := FFiles[ARange.First + I].Source;
      try
        N := AlbumRunLength(Src, 0, FSettings.Options, @StopAsked);
      except
        N := 1;
      end;
      if (N < 1) or (N > ARange.Count) then N := 1;
      FLock.Enter;
      try
        if HasWork(ARange.First + N, ARange.Count - N) then
        begin
          if FCancel then MarkCancelled(ARange.First + N, ARange.Count - N)
          else
          begin
            SetLength(FQueue, Length(FQueue) + 1);
            for I := High(FQueue) downto 1 do FQueue[I] := FQueue[I - 1];
            FQueue[0].First := ARange.First + N;
            FQueue[0].Count := ARange.Count - N;
            FQueue[0].Split := ARange.Count - N = 1;
          end;
        end;
        ARange.Count := N;
      finally
        FLock.Leave;
      end;
      Opened := HasWork(ARange.First, N) and OpenRun(ARange);
    finally
      FLock.Enter;
      Dec(FLooking);
      FLock.Leave;
    end;
    if Opened then Exit;
  end;
  if not HasWork(ARange.First, ARange.Count) then Exit;

  FLock.Enter;
  try
    Stop := FCancel;
    if Stop then MarkCancelled(ARange.First, ARange.Count)
    else
      for I := ARange.First to ARange.First + ARange.Count - 1 do
        if not FFiles[I].Kept then
        begin
          FFiles[I].State := jsRunning;
          FFiles[I].Progress := 0;
        end;
  finally
    FLock.Leave;
  end;
  if Stop then Exit;
  if (ARange.Count = 1) and KeepFile(AWorker, ARange.First) then Exit;
  NamesOf(ARange, Src, Tgt);
  TJobWorker(AWorker).Holds(ARange.First, ARange.Count);
  Why := '';
  try
    ConvertAlbum(Src, Tgt, FSettings.Options, @TJobWorker(AWorker).Tell, Got);
  except
    on E: Exception do
    begin
      Got := nil;
      Why := E.Message;
      if Why = '' then Why := E.ClassName;
    end;
  end;

  FLock.Enter;
  try
    for I := 0 to ARange.Count - 1 do
    begin
      if FFiles[ARange.First + I].Kept then Continue;
      if Length(Got) = ARange.Count then One := Got[I]
      else
      begin
        One := Default(ACConvert.TConvertResult);
        One.Status := csWriteFailed;
        One.Message := Why;
      end;
      SetResult(FFiles[ARange.First + I], One);
    end;
    ForgetAgain(ARange.First);
  finally
    FLock.Leave;
  end;
end;

{ under the lock }
procedure TConvertJob.ForgetAgain(AFirst: Integer);
var
  I: Integer;
begin
  for I := 0 to High(FAgain) do
    if FAgain[I].First = AFirst then
    begin
      Delete(FAgain, I, 1);
      Break;
    end;
end;

{ The sources of a range and the names of its new files; '' for a file that is
  only heard }
procedure TConvertJob.NamesOf(ARange: TJobRange; out ASources, ATargets: TStringArray);
var
  I: Integer;
begin
  { planned as a file that stays, but it is to be converted: it was changed
    since the list looked at it. Its own name is not free. }
  for I := ARange.First to ARange.First + ARange.Count - 1 do
    if (not FFiles[I].Kept) and
       (UTF8CompareText(FullPath(FFiles[I].Target), FullPath(CueRealFile(FFiles[I].Source))) = 0) then
    begin
      FLock.Enter;
      try
        FFiles[I].Target := ChangeFileExt(FFiles[I].Target, '') + ' (2)' + ExtractFileExt(FFiles[I].Target);
      finally
        FLock.Leave;
      end;
    end;
  ASources := nil;
  ATargets := nil;
  SetLength(ASources, ARange.Count);
  SetLength(ATargets, ARange.Count);
  for I := 0 to ARange.Count - 1 do
  begin
    ASources[I] := FFiles[ARange.First + I].Source;
    if FFiles[ARange.First + I].Kept then ATargets[I] := ''
    else ATargets[I] := FFiles[ARange.First + I].Target;
  end;
end;

{ The files of the range as an album whose tracks every worker may take; False
  when it is to be converted by one }
function TConvertJob.OpenRun(ARange: TJobRange): Boolean;
var
  Src, Tgt: TStringArray;
  R: TOpenRun;
  I: Integer;
  One: ACConvert.TConvertResult;
begin
  Result := False;
  if ARange.Count < 2 then Exit;
  NamesOf(ARange, Src, Tgt);
  R := TOpenRun.Create;
  try
    R.Album := OpenAlbumRun(Src, Tgt, FSettings.Options, @StopAsked);
  except
    { the conversion as one stream says what is wrong }
    FreeAndNil(R.Album);
  end;
  if R.Album = nil then
  begin
    R.Free;
    Exit;
  end;
  R.First := ARange.First;
  R.Count := ARange.Count;
  FLock.Enter;
  try
    { those that are there already }
    for I := 0 to R.Count - 1 do
    begin
      One := R.Album.ResultOf(I);
      if (not FFiles[R.First + I].Kept) and (One.Status <> csCancelled) then SetResult(FFiles[R.First + I], One);
      FFiles[R.First + I].ToHear := FFiles[R.First + I].Kept and R.Album.NeedsWork(I);
    end;
    SetLength(FRuns, Length(FRuns) + 1);
    FRuns[High(FRuns)] := R;
  finally
    FLock.Leave;
  end;
  Result := True;
end;

{ One track of an album }
procedure TConvertJob.RunTrack(AWorker: TThread; ARange: TJobRange);
var
  Track: Integer;
  One: ACConvert.TConvertResult;
begin
  Track := ARange.First - ARange.Run.First;
  FLock.Enter;
  try
    if FFiles[ARange.First].State = jsWaiting then
    begin
      FFiles[ARange.First].State := jsRunning;
      FFiles[ARange.First].Progress := 0;
    end;
  finally
    FLock.Leave;
  end;
  TJobWorker(AWorker).Holds(ARange.First, 1);
  try
    try
      ARange.Run.Album.ConvertTrack(Track, @TJobWorker(AWorker).Tell);
    except
      on E: Exception do RangeFailed(ARange, E.Message);
    end;
    One := ARange.Run.Album.ResultOf(Track);
    FLock.Enter;
    try
      { it failed: said at once }
      if (FFiles[ARange.First].State = jsRunning) and (One.Status <> csCancelled) then
        SetResult(FFiles[ARange.First], One);
      FFiles[ARange.First].Heard := 1;
    finally
      FLock.Leave;
    end;
  finally
    { the album goes on when its last track of this pass has ended, however }
    FLock.Enter;
    Dec(ARange.Run.Working);
    FLock.Leave;
  end;
end;

{ All tracks of an album went through this pass: what comes next }
procedure TConvertJob.RunStep(AWorker: TThread; ARange: TJobRange);
var
  R: TOpenRun;
  I: Integer;
  Step: TRunStep;
  Why: string;
  One: ACConvert.TConvertResult;
begin
  R := ARange.Run;
  Why := '';
  Step := rsEnd;
  if not StopAsked then
    try
      Step := R.Album.Next;
      if Step = rsWhole then
      begin
        TJobWorker(AWorker).Holds(R.First, R.Count);
        R.Album.ConvertWhole(@TJobWorker(AWorker).Tell);
        Step := rsEnd;
      end;
    except
      on E: Exception do
      begin
        Step := rsEnd;
        Why := E.Message;
        if Why = '' then Why := E.ClassName;
      end;
    end;
  if Step = rsAgain then
  begin
    try
      SetAgain(R.First, R.Count, R.Album.LoweredTo, False);
    finally
      FLock.Enter;
      R.NextTrack := 0;
      Dec(R.Working);
      FLock.Leave;
    end;
    Exit;
  end;
  FLock.Enter;
  try
    for I := 0 to R.Count - 1 do
    begin
      if FFiles[R.First + I].ToHear then FFiles[R.First + I].Heard := 1;
      if FFiles[R.First + I].State in [jsWaiting, jsRunning, jsFailed] then
      begin
        One := R.Album.ResultOf(I);
        { a worker broke off with it, and said why }
        if (One.Status = csCancelled) and (FFiles[R.First + I].State = jsFailed) then Continue;
        if (One.Status = csCancelled) and (Why <> '') then
        begin
          One.Status := csWriteFailed;
          One.Message := Why;
        end;
        SetResult(FFiles[R.First + I], One);
      end;
    end;
    ForgetAgain(R.First);
  finally
    FLock.Leave;
  end;
  { what has no name yet is deleted here, before the album is out of the list
    and the job can end }
  try
    FreeAndNil(R.Album);
  finally
    FLock.Enter;
    try
      for I := 0 to High(FRuns) do
        if FRuns[I] = R then
        begin
          Delete(FRuns, I, 1);
          Break;
        end;
    finally
      FLock.Leave;
    end;
    R.Free;
  end;
end;

{ A file that has the wanted format already: it stays where it is, or goes
  into the new folder unchanged. False when it is to be converted. }
function TConvertJob.KeepFile(AWorker: TThread; AIndex: Integer): Boolean;
var
  Source, NewName: string;
  Got: ACConvert.TConvertResult;
begin
  Source := FFiles[AIndex].Source;
  NewName := FFiles[AIndex].Target;
  Result := FSettings.KeepSame and IsOfTargetKind(Source, FSettings.Options.Target);
  if not Result then Exit;
  try
    Result := HasTheFormat(Source, ReadStreamFacts(Source), FSettings.Options);
  except
    { the conversion says what is wrong with it }
    Result := False;
  end;
  if not Result then Exit;
  Got := Default(ACConvert.TConvertResult);
  if UTF8CompareText(ExtractFilePath(FullPath(NewName)), FolderOf(Source)) = 0 then
  begin
    FLock.Enter;
    try
      FFiles[AIndex].State := jsSame;
      FFiles[AIndex].Target := '';
      FFiles[AIndex].Progress := 1;
    finally
      FLock.Leave;
    end;
    Exit;
  end;
  TJobWorker(AWorker).Holds(AIndex, 1);
  CopyUnchanged(Source, NewName, FSettings.Options.IfExists, @TJobWorker(AWorker).Tell, Got);
  FLock.Enter;
  try
    SetResult(FFiles[AIndex], Got);
  finally
    FLock.Leave;
  end;
end;

{ Covers and booklets, once every file of the list has ended }
procedure TConvertJob.RunExtras(AWorker: TThread);
var
  Made: array of TMadeFile;
  Extras: TExtraFiles;
  Got: ACConvert.TConvertResult;
  Root: string;
  I: Integer;
  Cut: Boolean;
begin
  Cut := False;
  try
    Made := nil;
    SetLength(Made, Length(FFiles));
    for I := 0 to High(FFiles) do
    begin
      Made[I].Source := FFiles[I].Source;
      { the albums of an earlier job have theirs: what was taken out of the
        new folder since then does not come back }
      if (FFiles[I].State = jsDone) and (FSettings.AllExtras or not FFiles[I].Kept) then Made[I].Target := FFiles[I].Target;
    end;
    Root := '';
    if FSettings.Place = opFolder then Root := FullPath(FSettings.Folder);
    Extras := PlanExtras(Made, Root, @StopAsked);
    Cut := StopAsked;
    for I := 0 to High(Extras) do
    begin
      if StopAsked then Cut := True;
      if Cut then Break;
      if Extras[I].Target = '' then
      begin
        { a folder with too many of them }
        FLock.Enter;
        try
          FExtrasBad.Add(Extras[I].Source);
          FExtrasBad.Add(Format('More than %d pictures and PDF files: this does not look like an album.', [EXTRAS_MAX]));
        finally
          FLock.Leave;
        end;
        Continue;
      end;
      { one that is there already stays, whatever is said of music files }
      CopyUnchanged(Extras[I].Source, Extras[I].Target, ieLeave, @TJobWorker(AWorker).TellNothing, Got);
      FLock.Enter;
      try
        case Got.Status of
          csDone: FExtras.Add(Got.TargetFile);
          csTargetExists: ;
          csCancelled: Cut := True;
        else
          FExtrasBad.Add(Extras[I].Source);
          FExtrasBad.Add(Got.Message);
        end;
      finally
        FLock.Leave;
      end;
    end;
  except
    { a folder that cannot be listed: its music is done all the same }
    on E: Exception do
    begin
      FLock.Enter;
      try
        FExtrasBad.Add(E.Message);
        FExtrasBad.Add('');
      finally
        FLock.Leave;
      end;
    end;
  end;
  FLock.Enter;
  try
    FExtrasNow := False;
    FExtrasDone := not Cut;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.CopyingExtras: Boolean;
begin
  FLock.Enter;
  try
    Result := FExtrasNow;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.ExtrasDone: Boolean;
begin
  FLock.Enter;
  try
    Result := FExtrasDone;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.ExtraCounts(out ACopied, AFailed: Integer);
begin
  FLock.Enter;
  try
    ACopied := FExtras.Count;
    AFailed := FExtrasBad.Count div 2;
  finally
    FLock.Leave;
  end;
end;

{ An album as one stream: the files in front of ACurrent are written, ACurrent
  is AFraction written, those behind it wait their turn }
procedure TConvertJob.SetTrack(AFirst, ACount, ACurrent: Integer; AFraction: Double);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := AFirst to AFirst + ACount - 1 do
      with FFiles[I] do
        if State in [jsWaiting, jsRunning] then
          if I < ACurrent then
          begin
            State := jsRunning;
            Progress := CONVERT_SHARE;
          end
          else if I = ACurrent then
          begin
            State := jsRunning;
            Progress := EnsureRange(AFraction, 0.0, 1.0) * CONVERT_SHARE;
          end
          else
          begin
            State := jsWaiting;
            Progress := 0;
          end;
  finally
    FLock.Leave;
  end;
end;

{ The check reads the new files again one after the other: AFraction is how
  far it is over all of them }
procedure TConvertJob.SetChecked(AFirst, ACount: Integer; AFraction: Double);
var
  I, Nr, Written: Integer;
begin
  FLock.Enter;
  try
    Written := 0;
    for I := AFirst to AFirst + ACount - 1 do
      if not FFiles[I].Kept then Inc(Written);
    Nr := 0;
    for I := AFirst to AFirst + ACount - 1 do
      with FFiles[I] do
        if not Kept then
        begin
          if State in [jsWaiting, jsRunning] then
          begin
            State := jsRunning;
            Progress := CONVERT_SHARE + EnsureRange(AFraction * Written - Nr, 0.0, 1.0) * (1 - CONVERT_SHARE);
          end;
          Inc(Nr);
        end;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.RangeEnded;
begin
  FLock.Enter;
  try
    Dec(FBusy);
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.BusyWorkers: Integer;
begin
  FLock.Enter;
  try
    Result := FBusy;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.SetAgain(AFirst, ACount: Integer; ADB: Double; AFirstRuns: Boolean);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := AFirst to AFirst + ACount - 1 do
      with FFiles[I] do
        if State in [jsWaiting, jsRunning] then
        begin
          AgainDB := ADB;
          Progress := 0;
          { the others wait their turn }
          if AFirstRuns and (I = AFirst) then State := jsRunning else State := jsWaiting;
        end;
    ForgetAgain(AFirst);
    SetLength(FAgain, Length(FAgain) + 1);
    FAgain[High(FAgain)].First := AFirst;
    FAgain[High(FAgain)].Count := ACount;
    FAgain[High(FAgain)].DB := ADB;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.AgainRunning(out AAlbums, AFiles: Integer; out ADB: Double);
var
  I: Integer;
begin
  AAlbums := 0;
  AFiles := 0;
  ADB := 0;
  FLock.Enter;
  try
    for I := 0 to High(FAgain) do
    begin
      if FAgain[I].Count > 1 then Inc(AAlbums) else Inc(AFiles);
      if I = 0 then ADB := FAgain[I].DB;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.SetProgress(AFirst, ACount: Integer; AValue: Double);
var
  I: Integer;
begin
  FLock.Enter;
  try
    for I := AFirst to AFirst + ACount - 1 do
      if FFiles[I].State = jsRunning then FFiles[I].Progress := AValue
      else if FFiles[I].ToHear and (ACount = 1) then FFiles[I].Heard := AValue;
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.WorkerEnded;
begin
  FLock.Enter;
  try
    Dec(FActive);
    if FActive = 0 then FEndTick := GetTickCount64;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.Finished: Boolean;
begin
  FLock.Enter;
  try
    Result := FStarted and (FActive = 0);
  finally
    FLock.Leave;
  end;
end;

procedure TConvertJob.WaitFor;
begin
  if not FStarted then Exit;
  while not Finished do Sleep(5);
end;

function TConvertJob.Count: Integer;
begin
  Result := Length(FFiles);
end;

function TConvertJob.FileAt(AIndex: Integer): TJobFile;
begin
  FLock.Enter;
  try
    Result := FFiles[AIndex];
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.Counts: TJobCounts;
var
  I: Integer;
begin
  Result := Default(TJobCounts);
  FLock.Enter;
  try
    for I := 0 to High(FFiles) do
    begin
      if FFiles[I].Kept then Continue;
      Inc(Result.Total);
      case FFiles[I].State of
        jsWaiting: Inc(Result.Waiting);
        jsRunning: Inc(Result.Running);
        jsDone:
          begin
            Inc(Result.Done);
            if FFiles[I].Res.Unchanged then Inc(Result.Copied);
            if SourceNotWhole(FFiles[I].Res) then Inc(Result.NotWhole);
          end;
        jsSame: Inc(Result.Same);
        jsLeft: Inc(Result.Left);
        jsFailed: Inc(Result.Failed);
        jsCancelled: Inc(Result.Cancelled);
      end;
    end;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.Progress: Double;
var
  I, N: Integer;
  Sum: Double;
begin
  Result := 1;
  Sum := 0;
  N := 0;
  FLock.Enter;
  try
    for I := 0 to High(FFiles) do
    begin
      if FFiles[I].Kept then
      begin
        { a track that is listened to takes as long as one that is written }
        if FFiles[I].ToHear then
        begin
          Inc(N);
          Sum := Sum + FFiles[I].Heard;
        end;
        Continue;
      end;
      Inc(N);
      case FFiles[I].State of
        jsWaiting: ;
        jsRunning: Sum := Sum + FFiles[I].Progress;
      else
        Sum := Sum + 1;
      end;
    end;
    if N > 0 then Result := Sum / N;
  finally
    FLock.Leave;
  end;
end;

function TConvertJob.ThreadCount: Integer;
begin
  Result := FSettings.Threads;
end;

function TConvertJob.Cancelled: Boolean;
begin
  Result := FCancel;
end;

function TConvertJob.Seconds: Double;
var
  Last: QWord;
begin
  if not FStarted then Exit(0);
  FLock.Enter;
  try
    if FActive = 0 then Last := FEndTick else Last := GetTickCount64;
  finally
    FLock.Leave;
  end;
  Result := (Last - FStartTick) / 1000;
end;

function JobFileNote(const AFile: TJobFile): string;
var
  Missing: string;

  procedure Note(const AText: string);
  begin
    if Result <> '' then Result := Result + '; ';
    Result := Result + AText;
  end;

begin
  Result := '';
  case AFile.State of
    jsFailed: Result := AFile.Res.Message;
    jsLeft: Result := 'A file with the new name exists already.';
    jsSame: Result := 'It has the wanted format already.';
    jsDone:
      begin
        if AFile.Res.DamagedParts = 1 then Note('the original is damaged: a part of it is silence in the new file')
        else if AFile.Res.DamagedParts > 1 then
          Note(Format('the original is damaged: %d parts of it are silence in the new file', [AFile.Res.DamagedParts]));
        if AFile.Res.MissingSeconds > 0 then
        begin
          if AFile.Res.MissingSeconds < 1.5 then Missing := '1 second'
          else if AFile.Res.MissingSeconds < 60 then Missing := Format('%d seconds', [Round(AFile.Res.MissingSeconds)])
          else Missing := Format('%d:%.2d', [Round(AFile.Res.MissingSeconds) div 60, Round(AFile.Res.MissingSeconds) mod 60]);
          Note('the original is cut off: about ' + Missing + ' of it is missing');
        end;
        if AFile.Res.Unchanged then Note('it has the wanted format already');
        if AFile.Res.LoweredDB < 0 then
          Note(Format('lowered by %.1f dB to prevent clipping', [-AFile.Res.LoweredDB], DefaultFormatSettings));
        if AFile.Res.ClippedSamples = 1 then Note('1 sample clipped')
        else if AFile.Res.ClippedSamples > 1 then Note(Format('%d samples clipped', [AFile.Res.ClippedSamples]));
        if AFile.Res.TagNote <> '' then Note(AFile.Res.TagNote);
      end;
  end;
end;
function TConvertJob.Summary: string;
var
  C: TJobCounts;
  S: Double;
  Time: string;
  Extras, ExtrasBad: Integer;

  function Files(N: Integer): string;
  begin
    if N = 1 then Result := '1 file' else Result := Format('%d files', [N]);
  end;

begin
  C := Counts;
  S := Seconds;
  if S >= 60 then Time := Format('%d min %d s', [Trunc(S) div 60, Trunc(S) mod 60])
  else Time := Format('%d s', [Round(S)]);
  if Cancelled and (C.Cancelled > 0) then
    Result := Format('Cancelled: %d of %s converted', [C.Done - C.Copied, Files(C.Total)])
  else if C.Total = 0 then
  begin
    { started for the covers and booklets alone }
    Result := 'The files are converted already.';
    ExtraCounts(Extras, ExtrasBad);
    if (Extras = 0) and (ExtrasBad = 0) and not Cancelled then Result := Result + ' There are no covers or booklets to copy.';
  end
  else if (C.Same > 0) and (C.Same = C.Total) then
  begin
    if C.Total = 1 then Result := 'Nothing to convert: the file has the wanted format already.'
    else Result := Format('Nothing to convert: all %d files have the wanted format already.', [C.Total]);
    Exit;
  end
  else
  if (C.Copied > 0) and (C.Copied = C.Done) then
  begin
    Result := Files(C.Copied) + ' copied unchanged and checked in ' + Time;
    C.Copied := 0;
  end
  else
    { every new file was read back and compared with what was written }
    Result := Files(C.Done - C.Copied) + ' converted and checked in ' + Time;
  if C.Copied > 0 then Result := Result + Format(', %d copied unchanged', [C.Copied]);
  if C.Same = 1 then Result := Result + ', 1 kept as it is'
  else if C.Same > 1 then Result := Result + Format(', %d kept as they are', [C.Same]);
  if C.Left > 0 then Result := Result + Format(', %d skipped', [C.Left]);
  if C.Failed > 0 then Result := Result + Format(', %d failed', [C.Failed]);
  if C.NotWhole = 1 then Result := Result + ', 1 made from a damaged original'
  else if C.NotWhole > 1 then Result := Result + Format(', %d made from damaged originals', [C.NotWhole]);
  if C.Total > 0 then Result := Result + '.';
  ExtraCounts(Extras, ExtrasBad);
  if Extras = 1 then Result := Result + ' 1 cover or booklet copied.'
  else if Extras > 1 then Result := Result + Format(' %d covers and booklets copied.', [Extras]);
  if ExtrasBad = 1 then Result := Result + ' 1 cover or booklet could not be copied.'
  else if ExtrasBad > 1 then Result := Result + Format(' %d covers and booklets could not be copied.', [ExtrasBad]);
  if Cancelled and (C.Cancelled = 0) and FSettings.CopyExtras and not ExtrasDone then
    Result := Result + ' Cancelled before all covers and booklets were copied.';
end;

procedure TConvertJob.Report(ALines: TStrings);
const
  INDENT = '    ';

  procedure Group(const ATitle: string; AState: TJobState; ANoted: Boolean; ACopied: Boolean = False;
    ANotWhole: Boolean = False);
  var
    I, N: Integer;
    F: TJobFile;
    Note: string;
    Lines: TStringList;
  begin
    N := 0;
    Lines := TStringList.Create;
    try
      for I := 0 to Count - 1 do
      begin
        F := FileAt(I);
        if F.Kept or (F.State <> AState) or (F.Res.Unchanged and (AState = jsDone) and not ACopied) then Continue;
        if ACopied and not F.Res.Unchanged then Continue;
        if (AState = jsDone) and (SourceNotWhole(F.Res) <> ANotWhole) then Continue;
        Note := JobFileNote(F);
        { the heading says why }
        if ACopied or (AState = jsSame) then Note := ''
        else if (AState = jsDone) and ((Note <> '') <> ANoted) then Continue;
        Inc(N);
        Lines.Add(F.Source);
        if AState in [jsDone, jsLeft] then Lines.Add(INDENT + '-> ' + F.Target);
        if Note <> '' then Lines.Add(INDENT + Note);
      end;
      if N = 0 then Exit;
      if ALines.Count > 0 then ALines.Add('');
      ALines.Add(Format('%s (%d)', [ATitle, N]));
      ALines.AddStrings(Lines);
    finally
      Lines.Free;
    end;
  end;

  { AStep: the lines of one file; the second of them, if there is one, is a note }
  procedure Extras(const ATitle: string; AList: TStrings; AStep: Integer);
  var
    I: Integer;
  begin
    if AList.Count = 0 then Exit;
    if ALines.Count > 0 then ALines.Add('');
    ALines.Add(Format('%s (%d)', [ATitle, AList.Count div AStep]));
    for I := 0 to AList.Count - 1 do
      if I mod AStep = 0 then ALines.Add(AList[I])
      else if AList[I] <> '' then ALines.Add(INDENT + AList[I]);
  end;

begin
  ALines.Clear;
  Group('FAILED', jsFailed, True);
  Group('CONVERTED, BUT THE ORIGINAL IS DAMAGED', jsDone, True, False, True);
  Extras('COVERS AND BOOKLETS NOT COPIED', FExtrasBad, 2);
  Group('CANCELLED', jsCancelled, True);
  Group('SKIPPED', jsLeft, True);
  Group('CONVERTED, WITH A NOTE', jsDone, True);
  Group('CONVERTED', jsDone, False);
  Group('COPIED UNCHANGED: THEY HAVE THE WANTED FORMAT', jsDone, False, True);
  Group('KEPT AS THEY ARE: THEY HAVE THE WANTED FORMAT', jsSame, False);
  Extras('COVERS AND BOOKLETS', FExtras, 1);
end;

end.
