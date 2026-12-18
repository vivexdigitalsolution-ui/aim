# The TC-web scrape, started by run-tcweb.bat (Windows Task Scheduler or a double-click).
# The window shows everything live (which model, what was saved, how far the round is) and the same lines go to logs\tcweb.log.
$ErrorActionPreference = 'Continue'
Set-Location $PSScriptRoot
$Host.UI.RawUI.WindowTitle = 'AIM TC-web scrape (running) - do not close until it says FINISHED'
New-Item -ItemType Directory -Force logs | Out-Null
$log = Join-Path $PSScriptRoot 'logs\tcweb.log'

# A "round" starts at 7:00 pm: the run starts at 7:30 pm and may pass midnight, so "done" means done since the last 7:00 pm (not since midnight).
$cut = (Get-Date).Date.AddHours(19)
if ((Get-Date) -lt $cut) { $cut = $cut.AddDays(-1) }
$env:SKIP_DONE_SINCE = $cut.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

function Say($t) { Write-Host $t; Add-Content -Path $log -Value $t -Encoding UTF8 }
Say ("==== started " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " (round since " + $cut.ToString('yyyy-MM-dd HH:mm') + ") ====")
cmd /c "node tcweb.js --from-db --write --take-over 2>&1" | ForEach-Object { Say $_ }
Say ("==== FINISHED " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + " (exit " + $LASTEXITCODE + ") ====")
if ($env:TCWEB_KEEP_OPEN -eq '1') { Read-Host 'Press Enter to close' }
