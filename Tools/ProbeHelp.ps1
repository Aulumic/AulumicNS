<#
  Checks the help window with the real window: copies the debug build to
  scratch folders, runs it with --help-probe and prints the reports. The work
  is shared by six copies (--help-probe-part); the one that needs the mouse
  comes first and the others start when it has let the mouse go.

  The probe (AuHelp.RunHelpProbe) scrolls through the whole help text down
  and up, by program and with the mouse wheel; goes to every topic; pulls the
  window to many sizes, maximizes and restores it; drags the lower edge of
  the picture panel with the real mouse; enlarges the picture; changes the
  text size; hides and shows the window. At every step it checks that the
  picture of the section at the top of the text is the one shown, that it is
  really on the screen, and that a topic's heading stands under the picture.

  It opens and closes the groups of the topic list, too.

  Real mouse input for a few seconds (the pointer moves); help windows are in
  front for about a minute and a half. AulumicNS must not be running.
  Exit code = number of failed checks (100+ = the run itself failed).
  Run it after a change to AuHelp or to the help text's pictures.
#>
param([switch]$NoBuild, [int]$TimeoutSec = 900)

$proj = Split-Path -Parent $PSScriptRoot
if (Get-Process AulumicNS -ErrorAction SilentlyContinue) { 'AulumicNS is running: close it first'; exit 100 }
if (-not $NoBuild) {
  $b = & C:\Lazarus\lazbuild.exe --build-mode=Debug (Join-Path $proj 'AulumicNS.lpi') 2>&1
  $b | Select-String 'Error:|Fatal:' | ForEach-Object { $_.Line }
  if ($LASTEXITCODE -ne 0) { 'the debug build failed'; exit 101 }
}
$root = Join-Path $env:TEMP ('AulumicNS-helpprobe-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
$exe = Join-Path $proj 'bin\Debug\AulumicNS.exe'
$runs = @()
function Start-Part([string]$Name) {
  $dir = Join-Path $root $Name
  New-Item -ItemType Directory -Force $dir | Out-Null
  Copy-Item $exe $dir
  $report = Join-Path $dir 'report.txt'
  $p = Start-Process (Join-Path $dir 'AulumicNS.exe') -ArgumentList "`"--help-probe=$report`"", "--help-probe-part=$Name" -PassThru
  $null = $p.Handle
  [pscustomobject]@{ Name = $Name; Dir = $dir; Report = $report; Process = $p }
}
$clock = [Diagnostics.Stopwatch]::StartNew()
$fails = 0
$broken = 0
try {
  $mouse = Start-Part 'mouse'
  $runs += $mouse
  while (-not (Test-Path ($mouse.Report + '.drags-done')) -and -not $mouse.Process.HasExited -and
    $clock.Elapsed.TotalSeconds -lt $TimeoutSec) { Start-Sleep -Milliseconds 200 }
  foreach ($n in 'wheeldown', 'wheelup', 'wheelhigh', 'topics', 'sizes') { $runs += Start-Part $n }
  foreach ($r in $runs) {
    $left = [Math]::Max(1000, ($TimeoutSec - $clock.Elapsed.TotalSeconds) * 1000)
    if (-not $r.Process.WaitForExit([int]$left)) { $r.Process.Kill(); "$($r.Name): timed out"; $broken = 102; continue }
    if (Test-Path $r.Report) { Get-Content $r.Report } else { "$($r.Name): no report was written"; $broken = 103; continue }
    $h = Join-Path $r.Dir 'heaptrc.log'
    if (Test-Path $h) { Get-Content $h | Select-String 'unfreed memory blocks' | ForEach-Object { 'heaptrc: ' + $_.Line } }
    "$($r.Name): exit code $($r.Process.ExitCode)"
    ''
    $fails += $r.Process.ExitCode
  }
  "all parts: $fails failures, $([int]$clock.Elapsed.TotalSeconds) s"
  if ($broken) { exit $broken }
  exit $fails
}
finally {
  Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}
