# sunday_review.ps1 - the whole Sunday loop in one command. Runs the three tools against
# the real data files, using the tier set at placement.
# ASCII-only strings: non-ASCII bytes in script files can break PowerShell string parsing under ANSI codepages.
# Usage:
#   ./sunday_review.ps1                 # production run (tier B until placement is set)
#   ./sunday_review.ps1 -Tier A
#   ./sunday_review.ps1 -ErrorLog C:\path\sample_error_log.md -SolvedLog C:\path\sample_solved_log.json -ContestLog C:\path\sample_contest_log.md   # test mode

[CmdletBinding()]
param(
    [string]$Tier = 'B',
    [int]$Days = 7,
    [int]$Window = 4,
    [string]$ErrorLog,
    [string]$SolvedLog,
    [string]$ContestLog
)

$root = Split-Path $PSScriptRoot -Parent
if (-not $ErrorLog) { $ErrorLog = Join-Path $root 'error_log.md' }
if (-not $SolvedLog) { $SolvedLog = Join-Path $root 'solved_log.json' }
if (-not $ContestLog) { $ContestLog = Join-Path $root 'contest_log.md' }

Write-Output ('=== Sunday digest: ' + (Get-Date).Date.ToString('yyyy-MM-dd') + ' | tier ' + $Tier + ' ===')

Write-Output ''
Write-Output ('--- 1. Error log, last ' + $Days + ' days ---')
& (Join-Path $PSScriptRoot 'weekly_review.ps1') -Days $Days -DataFile $ErrorLog

Write-Output ''
Write-Output '--- 2. Spaced-rep gates at the 7d stage ---'
& (Join-Path $PSScriptRoot 'spaced_rep.ps1') -Action report -DataFile $SolvedLog

Write-Output ''
Write-Output ('--- 3. Contest moving averages (window ' + $Window + ') ---')
& (Join-Path $PSScriptRoot 'contest_tracker.ps1') -Tier $Tier -Window $Window -DataFile $ContestLog

Write-Output ''
Write-Output 'Close the loop manually: the top two categories above become Monday drill focus;'
Write-Output 'the contest averages above say whether the tier target is holding. Record both in progress_tracker.md.'
