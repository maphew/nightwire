# Installs the nightwire layout, its theme and its mods into Herdr.
# It never overwrites or deletes. If a name is already taken, it stops and
# changes nothing, unless you pass -Update: then it first moves the old files
# to nightwire-backups/<time>/ in the Herdr home and keeps your machine.js.
# It leaves keys.json alone; see INSTALL.md for the two optional shortcuts.
# Usage: powershell -ExecutionPolicy Bypass -File install.ps1            (Herdr home ~/.config/herdr-app)
#        powershell -ExecutionPolicy Bypass -File install.ps1 -Update    (replace an earlier install)
#        $env:HERDR_APP_HOME = 'D:\path'; .\install.ps1
# Works in Windows PowerShell 5.1 and PowerShell 7+. Run it from a terminal in
# your desktop session; over SSH, herdr-app check cannot open its window.
[CmdletBinding()]
param(
  [switch]$Update,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$Rest
)

$ErrorActionPreference = 'Stop'

$updateMode = 0
if ($Update) { $updateMode = 1 }
foreach ($a in $Rest) {
  switch ($a) {
    '--update' { $updateMode = 1 }
    default {
      [Console]::Error.WriteLine("Usage: install.ps1 [-Update]")
      exit 2
    }
  }
}

$SRC = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $SRC) { $SRC = $PSScriptRoot }
if ($env:HERDR_APP_HOME) { $HOME_DIR = $env:HERDR_APP_HOME } else { $HOME_DIR = Join-Path $HOME '.config/herdr-app' }
$NAME = 'nightwire'
$MODS = 'sidebar status pane home agent-list more agents machines fleet exchange' -split ' '

if (-not (Test-Path -LiteralPath $HOME_DIR -PathType Container)) {
  [Console]::Error.WriteLine("Herdr home not found: $HOME_DIR. Start Herdr once, then run this again.")
  exit 1
}
if (-not (Get-Command herdr-app -ErrorAction SilentlyContinue)) {
  [Console]::Error.WriteLine("herdr-app is not on PATH. Start Herdr once, then run this again.")
  exit 1
}

# 1. Stop if any name is taken, unless this is an update.
$taken = @()
foreach ($f in @("layouts/$NAME.json", "layouts/$NAME.svg", "themes/$NAME.json")) {
  if (Test-Path -LiteralPath (Join-Path $HOME_DIR $f)) { $taken += $f }
}
foreach ($m in $MODS) {
  if (Test-Path -LiteralPath (Join-Path $HOME_DIR "mods/$NAME-$m")) { $taken += "mods/$NAME-$m" }
}
if ($taken.Count -gt 0 -and $updateMode -eq 0) {
  [Console]::Error.WriteLine("These already exist in ${HOME_DIR}: $($taken -join ' ')")
  [Console]::Error.WriteLine("Nothing was copied. To replace an earlier install, run: install.ps1 -Update")
  exit 1
}

# 2. On an update, move the old files aside. Nothing is deleted.
$BACKUP = ''
if ($taken.Count -gt 0) {
  $BACKUP = Join-Path $HOME_DIR "$NAME-backups/$(Get-Date -Format 'yyyyMMdd-HHmmss')-$PID"
  foreach ($f in $taken) {
    $dest = Join-Path $BACKUP $f
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
    Move-Item -LiteralPath (Join-Path $HOME_DIR $f) -Destination $dest
  }
  Write-Output "Moved the old files to $BACKUP"
}

# 3. Copy. Mods first, so the layout finds them when it loads.
New-Item -ItemType Directory -Force -Path (Join-Path $HOME_DIR 'mods'), (Join-Path $HOME_DIR 'layouts'), (Join-Path $HOME_DIR 'themes') | Out-Null
foreach ($m in $MODS) {
  Copy-Item -Recurse -Path (Join-Path $SRC "mods/$NAME-$m") -Destination (Join-Path $HOME_DIR "mods/$NAME-$m")
}
# On an update, put your machine.js (machine names and colours) back in each mod.
if ($BACKUP) {
  foreach ($m in $MODS) {
    $old = Join-Path $BACKUP "mods/$NAME-$m/machine.js"
    $new = Join-Path $HOME_DIR "mods/$NAME-$m/machine.js"
    if ((Test-Path -LiteralPath $old -PathType Leaf) -and (Test-Path -LiteralPath $new -PathType Leaf)) {
      $oldBytes = [IO.File]::ReadAllBytes($old)
      $newBytes = [IO.File]::ReadAllBytes($new)
      $same = $oldBytes.Length -eq $newBytes.Length -and [Linq.Enumerable]::SequenceEqual($oldBytes, $newBytes)
      if (-not $same) {
        Copy-Item -LiteralPath $old -Destination $new -Force
        Write-Output "kept your machine.js: $NAME-$m"
      }
    }
  }
}
Copy-Item -LiteralPath (Join-Path $SRC "themes/$NAME.json") -Destination (Join-Path $HOME_DIR 'themes')
Copy-Item -LiteralPath (Join-Path $SRC "layouts/$NAME.svg") -Destination (Join-Path $HOME_DIR 'layouts')
Copy-Item -LiteralPath (Join-Path $SRC "layouts/$NAME.json") -Destination (Join-Path $HOME_DIR 'layouts')

# 4. Check each mod. With no desktop session (over SSH, for example) Herdr
# can't open the window that check needs, which is not a fault in the mod.
$fail = 0
$headless = 0
$prevEAP = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
foreach ($m in $MODS) {
  $out = (& herdr-app check (Join-Path $HOME_DIR "mods/$NAME-$m") 2>&1 | Out-String)
  if ($LASTEXITCODE -eq 0) {
    Write-Output "check passed: $NAME-$m"
  } elseif ($out -match '(?i)headless') {
    [Console]::Error.WriteLine("not checked: $NAME-$m (no desktop session)")
    $headless = 1
  } else {
    [Console]::Error.WriteLine("check FAILED: $NAME-$m")
    $fail = 1
  }
}
$ErrorActionPreference = $prevEAP
if ($headless -ne 0) {
  [Console]::Error.WriteLine("Everything was copied, but herdr-app check can't run without a desktop session.")
  [Console]::Error.WriteLine("From a terminal in your desktop session, run: herdr-app check $HOME_DIR/mods/<name>")
}
if ($fail -ne 0) {
  [Console]::Error.WriteLine("Run: herdr-app check $HOME_DIR/mods/<name> to see the error.")
}
if ($fail -ne 0 -or $headless -ne 0) {
  if ($BACKUP) { [Console]::Error.WriteLine("Your previous files are in $BACKUP") }
  exit 1
}

# 5. Show the layout. Ctrl-Shift-L switches back.
$ErrorActionPreference = 'Continue'
& herdr-app do layout.switch "{\"name\":\"$NAME\"}" *> $null
$ErrorActionPreference = $prevEAP
if ($LASTEXITCODE -eq 0) {
  Write-Output "Switched to the $NAME layout."
} else {
  Write-Output "Installed. Herdr is not running: switch with Ctrl-Shift-L after it starts."
}
Write-Output "To give your machines short names and colours, edit MACHINES in machine.js (see INSTALL.md)."
Write-Output "Optional: the Exchange panel and the role templates are described in INSTALL.md."
