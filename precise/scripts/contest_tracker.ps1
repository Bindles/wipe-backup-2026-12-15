# contest_tracker.ps1 - parses contest_log.md, computes the trailing-window averages that
# the plan says single weeks should never stand on, and checks them against tier targets.
# Tier comes from placement (diagnostic.md bands): A/B/C. Tier D is drills-only, no contests.
# ASCII-only strings: non-ASCII bytes in script files can break PowerShell string parsing under ANSI codepages.
# Usage:
#   ./contest_tracker.ps1                    # window 4, tier C default (placement from contest rating)
#   ./contest_tracker.ps1 -Tier A
#   ./contest_tracker.ps1 -Window 3
#   ./contest_tracker.ps1 -DataFile C:\path\sample_contest_log.md

[CmdletBinding()]
param(
    [string]$Tier = 'C',
    [int]$Window = 4,
    [string]$DataFile = (Join-Path (Split-Path $PSScriptRoot -Parent) 'contest_log.md')
)

if ($Tier -eq 'D') {
    Write-Output 'Tier D: contests are not expected yet - run the drills until pillar 1 passes the 90% gate, then place again.'
    exit 0
}

$targets = @{
    A = @{ solves = 3; penalty = 1; medMax = 99; note = 'hard attempted every contest' }
    B = @{ solves = 2; penalty = 2; medMax = 40; note = 'mediums AC under 40 min' }
    C = @{ solves = 1; penalty = 1; medMax = 45; note = 'mediums only, accuracy over reach' }
}
if (-not $targets.ContainsKey($Tier)) { Write-Output 'Tier must be A, B, C, or D.'; exit 1 }

$entries = @(Get-Content $DataFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -match '^(\d{4}-\d{2}-\d{2})\s*\|\s*(.+?)\s*\|\s*(\d)\s*/\s*4\s*\|\s*(\d+)\s*\|\s*([0-9.]+)') {
        [pscustomobject]@{
            date = [datetime]$Matches[1]
            contest = $Matches[2]
            solves = [int]$Matches[3]
            penalty = [int]$Matches[4]
            medMin = [double]$Matches[5]
        }
    }
})

if (-not $entries) { Write-Output "No contest entries in $DataFile - log contests as they happen."; exit 0 }

Write-Output ("Contests parsed: {0}" -f $entries.Count)

$windowN = [Math]::Min($Window, $entries.Count)
$recent = @($entries | Select-Object -Last $windowN)

Write-Output ('--- last {0} contests ---' -f $windowN)
foreach ($e in $recent) {
    Write-Output ("  {0} | {1,-18} solves {2}/4, penalty {3}, med avg {4,5:N1} min" -f $e.date.ToString('yyyy-MM-dd'), $e.contest, $e.solves, $e.penalty, $e.medMin)
}

$solvesMA = ($recent | Measure-Object -Property solves -Average).Average
$penaltyMA = ($recent | Measure-Object -Property penalty -Average).Average
$attempted = @($recent | Where-Object { $_.medMin -gt 0 })
$medMA = 0.0
if ($attempted) { $medMA = ($attempted | Measure-Object -Property medMin -Average).Average }

Write-Output ('--- moving averages (window {0}) ---' -f $windowN)
Write-Output ("  solves {0,2:N2} / target {1} : {2}" -f $solvesMA, $targets[$Tier].solves, $(if ($solvesMA -ge $targets[$Tier].solves) { 'ON TARGET' } else { 'BELOW' }))
Write-Output ("  penalty {0,2:N2} / target <= {1} : {2}" -f $penaltyMA, $targets[$Tier].penalty, $(if ($penaltyMA -le $targets[$Tier].penalty) { 'ON TARGET' } else { 'BELOW' }))
Write-Output ("  medium avg {0,2:N1} min / target <= {1} : {2}" -f $medMA, $targets[$Tier].medMax, $(if ($medMA -le $targets[$Tier].medMax) { 'ON TARGET' } else { 'BELOW' }))
Write-Output ("  focus note: {0}" -f $targets[$Tier].note)

if ($entries.Count -ge (2 * $Window)) {
    $prev = @($entries | Select-Object -Skip ($entries.Count - 2 * $Window) -First $Window)
    $solvesPrev = ($prev | Measure-Object -Property solves -Average).Average
    Write-Output ('--- trend (window before the last) ---')
    Write-Output ("  solves {0:N2} -> {1:N2} ({2})" -f $solvesPrev, $solvesMA, $(if ($solvesMA -ge $solvesPrev) { 'up/flat' } else { 'down' }))
    $penaltyPrev = ($prev | Measure-Object -Property penalty -Average).Average
    Write-Output ("  penalty {0:N2} -> {1:N2} ({2})" -f $penaltyPrev, $penaltyMA, $(if ($penaltyMA -le $penaltyPrev) { 'up/flat' } else { 'down' }))
    Write-Output 'A single good week means nothing - the trend is the signal.'
}
