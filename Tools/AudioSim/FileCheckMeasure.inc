{ ==============================================================================
  AulumicNS tools - FileCheckMeasure.inc
  Copyright (C) 2026 Andy
  Licensed under the GNU General Public License, version 3 (see LICENSE).

  filecheck <file or folder> [--threads=2]: checks the music files (a folder
  with its sub folders) with the program's file check (AuFileCheck), as its
  window does: on worker threads in the background mode of Windows. Prints one
  line per file that is not fine, then the count, the time and the processor
  time. Read only.
  =============================================================================}

procedure FileCheckCollect(const ADir: string; AList: TStrings);
var
  SR: TSearchRec;
  D: string;
begin
  D := IncludeTrailingPathDelimiter(ADir);
  if FindFirst(D + '*', faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;
      if (SR.Attr and faDirectory) <> 0 then FileCheckCollect(D + SR.Name, AList)
      else if IsValidMusicFile(D + SR.Name) then AList.Add(D + SR.Name);
    until FindNext(SR) <> 0;
  finally
    SysUtils.FindClose(SR);
  end;
end;

procedure FileCheckMeasure(const APath: string);
var
  Paths: TStringList;
  Job: TFileCheckJob;
  T0: QWord;
  C0, C1, K0, K1, Dummy: TFileTime;
  I, Shown: Integer;
  F: TFileCheckFinding;
  Cpu: Double;
begin
  Paths := TStringList.Create;
  try
    if DirectoryExists(APath) then FileCheckCollect(APath, Paths)
    else Paths.Add(APath);
    Paths.Sort;
    GetProcessTimes(GetCurrentProcess, Dummy, Dummy, K0, C0);
    T0 := GetTickCount64;
    { --background=0: the usual disk priority (what the background mode costs) }
    FileCheckBackgroundMode := OptInt('background', 1) <> 0;
    Job := TFileCheckJob.Create(Paths, OptInt('threads', 2));
    try
      Job.Start;
      Shown := 0;
      while not Job.Finished do
      begin
        Sleep(50);
        while Shown < Job.FindingCount do
        begin
          F := Job.Finding(Shown);
          WriteLn('FINDING ', FileCheckText(F.Res), ' | ', F.Path);
          Inc(Shown);
        end;
      end;
      for I := Shown to Job.FindingCount - 1 do
      begin
        F := Job.Finding(I);
        WriteLn('FINDING ', FileCheckText(F.Res), ' | ', F.Path);
      end;
      GetProcessTimes(GetCurrentProcess, Dummy, Dummy, K1, C1);
      Cpu := (Int64(QWord(C1)) - Int64(QWord(C0)) + Int64(QWord(K1)) - Int64(QWord(K0))) / 1e7;
      WriteLn(Format('FILECHECK files=%d fine=%d findings=%d threads=%d wall_s=%.1f cpu_s=%.1f',
        [Job.Total, Job.Fine, Job.FindingCount, OptInt('threads', 2), (GetTickCount64 - T0) / 1000, Cpu]));
    finally
      Job.Free;
    end;
  finally
    Paths.Free;
  end;
end;
