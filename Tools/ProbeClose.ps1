# Closes the program again and again while its threads are at work (the debug
# build's --test-close, see src\app\AuMainForm_closetest.inc) and looks at how
# it ended. Several scratch copies run side by side, each with its own music,
# library and mix of work; the moment of the close is random. Nothing is played
# on a device, no window has to be in front, nothing is killed.
#
#   -Rounds <n>       closings per copy (6)
#   -Only <letters>   one mix alone (see the letters in AuMainForm_closetest.inc)
#   -Seed <n>         the same moments again
#
# A closing is good when the exit code is 0, no processor fault was met on any
# thread, no window's layout went round in circles, heaptrc.log says 0 unfreed blocks and ShutdownTraceLog.txt was not
# written. With a late drive the program may end while a thread still hangs
# (the note in ShutdownTraceLog.txt, no memory report): that is meant so. Exit code = bad closings. Addresses in the report are looked up with
# Tools\FindCodeAddress.ps1 -Exe ... of the debug build.
param([int]$Rounds = 6, [string]$Only = '', [int]$Seed = 0)

$proj = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $proj 'bin\Debug\AulumicNS.exe'
$root = Join-Path $proj 'lib\CloseRuns'
$ff = Join-Path $proj 'lib\ffmpeg\ffmpeg-9.1-essentials_build\bin\ffmpeg.exe'
if (-not (Test-Path $exe)) { 'no debug build'; exit 100 }
$rnd = if ($Seed) { New-Object Random $Seed } else { New-Object Random }

# what is at work, the longest wait before the close, how long a reader hangs, and
# the scaling as DPI (left out: the one of the screen)
$mixes = @(
  @('spgcb', 2500, 0),       # everything that only reads
  @('rpgcb', 4000, 0),       # the ReplayGain scan writes tags in between
  @('tpgc', 2000, 0),        # tags being saved
  @('pg', 1500, 0),          # music and spectrograms
  @('e', 500, 0),            # closed as it comes up
  @('pgk', 1500, 0),         # the booklet viewer
  @('gh', 2500, 0),          # the help and the main window minimized, maximized, brought back, with spectrograms
  @('gh', 2500, 0, 240),     # and at another scaling than the screen's
  @('pgm', 2000, 0),         # the remote's server, with connections (this script)
  @('pn', 1500, 0),          # Artist Info and the check for a newer version: real requests, few
  # a drive that answers late: reading, the ReplayGain scan, tags being saved
  @('spgcb', 1500, 6000),
  @('rpg', 2500, 6000),
  @('tpg', 1500, 6000)
)
if ($Only) { $mixes = @($mixes | Where-Object { $_[0] -eq $Only -and -not $_[2] }); if (-not $mixes.Count) { $mixes = @(, @($Only, 2500, 0)) } }

# ---- the music: noise (it cannot be packed, so reading it takes its time) ----
$music = Join-Path $root 'Music'
if (-not (Test-Path "$music\Noise")) {
  New-Item -ItemType Directory -Force "$music\Noise\A", "$music\Noise\B" | Out-Null
  $p = @()
  foreach ($n in 1..4) {
    $dir = if ($n -le 2) { 'A' } else { 'B' }
    $a = "-v error -f lavfi -i anoisesrc=d=240:c=pink:r=44100:a=0.4:seed=$n -ac 2 -metadata title=`"Noise $n`" -metadata artist=Test -metadata album=`"Noise $dir`" -metadata track=$n `"$music\Noise\$dir\0$n Noise.flac`""
    $p += Start-Process $ff -ArgumentList $a -PassThru -WindowStyle Hidden
  }
  $p | ForEach-Object { $_.WaitForExit() }
  $p = Start-Process $exe -ArgumentList "`"--make-demo-library=$music`"" -PassThru -Wait
  # many small files keep the library scan busy
  foreach ($n in 2..12) { Copy-Item "$music\Demo Music" "$music\Demo Music $n" -Recurse }
}

# ---- one folder per copy ----
$lanes = @()
foreach ($m in $mixes) {
  $d = Join-Path $root ('run-' + $m[0] + $(if ($m[2]) { '-late' } else { '' }) + $(if ($m[3]) { "-$($m[3])dpi" } else { '' }))
  $new = -not (Test-Path "$d\Music")
  if ($new) { New-Item -ItemType Directory -Force $d | Out-Null; Copy-Item $music $d -Recurse }
  Copy-Item $exe $d -Force
  $lanes += [pscustomobject]@{ Dir = $d; What = $m[0]; Max = $m[1]; Stuck = $m[2]; Dpi = $m[3]; Round = 0; Proc = $null; Bad = 0; Left = 0; Rounds = $(if ($m[2]) { [math]::Ceiling($Rounds / 2) } elseif ($m[0] -match 'n') { [math]::Min(4, $Rounds) } else { $Rounds }); Net = @(); Since = $null; Hung = $false
    First = -not (Test-Path "$d\Data\Library\library.adb"); Seen = @{}; Ends = @(); Lines = @() }
}

function Start-Lane($l) {
  Remove-Item "$($l.Dir)\ShutdownTraceLog.txt", "$($l.Dir)\heaptrc.log", "$($l.Dir)\report.txt" -ErrorAction SilentlyContinue
  $a = @("`"--test-close=$($l.Dir)\report.txt`"")
  if ($l.First) { $a += "`"--add-folder=$($l.Dir)\Music`"", '--test-close-after=100' }
  else {
    $a += "--test-close-what=$($l.What)", "--test-close-after=$($rnd.Next(0, $l.Max))"
    if ($l.Stuck) { $a += "--test-close-stuck=$($l.Stuck)" }
    if ($l.Dpi) { $a += "--shot-dpi=$($l.Dpi)" }
    if ($l.What -eq 'e') { $a += "`"--add-folder=$($l.Dir)\Music`"" }
  }
  $l.Proc = Start-Process "$($l.Dir)\AulumicNS.exe" -ArgumentList $a -PassThru -WorkingDirectory $l.Dir
  $null = $l.Proc.Handle
  $l.Since = Get-Date
}

# connections to the remote's server of a copy: some ask for the page and read
# it, some say half a request, some nothing; the older ones are let go
$ask = [Text.Encoding]::ASCII.GetBytes("GET / HTTP/1.1`r`nHost: 127.0.0.1:18790`r`n`r`n")
function Send-Requests($l) {
  foreach ($c in $l.Net) {
    try {
      if ($c.Connected -and -not $c.Tag) { $c.Tag = 1; $n = @(0, 20, $ask.Length)[$rnd.Next(3)]; if ($n) { $c.GetStream().Write($ask, 0, $n) }; $script:asked++ }
    } catch { }
  }
  while ($l.Net.Count -gt 12) { $l.Net[0].Close(); $l.Net = @($l.Net | Select-Object -Skip 1) }
  $c = New-Object Net.Sockets.TcpClient | Add-Member -NotePropertyName Tag -NotePropertyValue 0 -PassThru
  try { $null = $c.BeginConnect('127.0.0.1', 18790, $null, $null); $l.Net += $c } catch { }
}
$asked = 0

function Read-Lane($l) {
  $l.Proc.WaitForExit()          # (the exit time is only there after it)
  $rep = @(Get-Content "$($l.Dir)\report.txt" -ErrorAction SilentlyContinue)
  $why = @()
  if ($l.Proc.ExitCode -ne 0) { $why += "exit code $($l.Proc.ExitCode)" }
  $f = @($rep | Where-Object { $_ -like 'FAULT*' })
  if ($f.Count) { $why += "$($f.Count) faults" }
  # a layout that never comes to rest: an error window in front of the user
  $lay = @($rep | Where-Object { $_ -like 'raised ELayoutException*' })
  if ($lay.Count) { $why += "$($lay.Count) layout errors" }
  $heap = @(Get-Content "$($l.Dir)\heaptrc.log" -ErrorAction SilentlyContinue | Where-Object { $_ -match 'unfreed memory blocks' })
  $trace = @(Get-Content "$($l.Dir)\ShutdownTraceLog.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -match 'EXCEPTION|NOTE' })
  $left = $l.Stuck -and $trace.Count -eq 1 -and $trace[0] -match 'NOTE: A thread is still running'
  if ($left) { $l.Left++; $trace = @() }
  elseif (-not $heap.Count) { $why += 'no memory report' }
  elseif ($heap[0] -notmatch '^0 unfreed') {
    # with a late drive the program keeps what a hanging thread may still use
    if ($l.Stuck) { $l.Lines += "       round $($l.Round): kept for a hanging thread: $($heap[0])" } else { $why += $heap[0] }
  }
  if ($trace.Count) { $why += 'ShutdownTraceLog.txt: ' + ($trace -join ' / ') }
  $work = @($rep | Where-Object { $_ -like 'at work:*' })
  $t = if ($work.Count) { ($work[0] -replace '^at work:\s*', '') -split ' ' | Where-Object { $_ } } else { @() }
  foreach ($w in $t) { $k = $w -replace ':.*', ''; $l.Seen[$k] = 1 + [int]$l.Seen[$k] }
  $raised = @($rep | Where-Object { $_ -like 'raised*closing*' } | Group-Object { ($_ -split ' ')[1] } | ForEach-Object { "$($_.Name) x$($_.Count)" })
  if ($why.Count) {
    $l.Bad++
    $keep = "$($l.Dir)\bad-$(Get-Date -Format HHmmss)-$($l.Round)"
    New-Item -ItemType Directory -Force $keep | Out-Null
    Copy-Item "$($l.Dir)\report.txt", "$($l.Dir)\ShutdownTraceLog.txt", "$($l.Dir)\heaptrc.log" $keep -ErrorAction SilentlyContinue
    $l.Lines += "  BAD  round $($l.Round) [$($t -join ' ')]: $($why -join '; ')"
  }
  if ($raised.Count) { $l.Lines += "       round $($l.Round): raised while closing: $($raised -join ', ')" }
  if (Test-Path "$($l.Dir)\report.txt") { $l.Ends += ($l.Proc.ExitTime - (Get-Item "$($l.Dir)\report.txt").LastWriteTime).TotalSeconds }
}

foreach ($l in $lanes) { Start-Lane $l }
while ($lanes | Where-Object { $_.Proc }) {
  Start-Sleep -Milliseconds 100
  foreach ($l in $lanes) {
    if (-not $l.Proc) { continue }
    if (-not $l.Proc.HasExited) {
      if ($l.What -match 'm' -and -not $l.First) { 1..3 | ForEach-Object { Send-Requests $l } }
      # with a late drive it may only be writing: the list of the thousands of
      # blocks kept for the hanging thread, in the debug build alone
      if ($l.Stuck -and ((Get-Date) - $l.Since).TotalSeconds -gt 90 -and (Get-Content "$($l.Dir)\heaptrc.log" -TotalCount 9 -ErrorAction SilentlyContinue | Where-Object { $_ -match '[1-9]\d* unfreed memory blocks' })) {
        $l.Lines += "       round $($l.Round): closed; still writing the list of what is kept for a hanging thread (process $($l.Proc.Id), left alone; no more rounds here)"
        $l.Left++
        $l.Proc = $null
        continue
      }
      if (((Get-Date) - $l.Since).TotalSeconds -gt 90) { $l.Lines += "  BAD  round $($l.Round): still running after 90 s (process $($l.Proc.Id), left alone)"; $l.Bad++; $l.Proc = $null }
      continue
    }
    if (-not $l.First) { Read-Lane $l } elseif ($l.Proc.ExitCode -ne 0) { $l.Lines += "  BAD  the first run: exit code $($l.Proc.ExitCode)"; $l.Bad++ }
    $l.First = $false
    $l.Round++
    if ($l.Round -le $l.Rounds) { Start-Lane $l } else { $l.Proc = $null }
  }
}
$bad = 0
foreach ($l in $lanes) {
  $bad += $l.Bad
  $e = $l.Ends | Measure-Object -Maximum -Average
  "{0,-7}{1,-5} {2} closings, {3} bad; from the close to the end {4:N1} s, at most {5:N1} s" -f $l.What, $(if ($l.Stuck) { 'late' } elseif ($l.Dpi) { $l.Dpi } else { '' }), $l.Ends.Count, $l.Bad, $e.Average, $e.Maximum
  '       at work at the close: ' + (($l.Seen.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name) $($_.Value)" }) -join ', ')
  if ($l.Stuck) { "       ended with a thread still hanging: $($l.Left)" }
  $l.Lines
}
if ($lanes | Where-Object { $_.What -match 'm' }) { "requests to the remote's server: $asked" }
"bad closings: $bad"
exit $bad
