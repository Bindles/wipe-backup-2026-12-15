# weekly_review.ps1 - error-log analyzer. Counts categories over the last N days and
# prints the top two, which define next week's focus (per the plan, not vibes).
# Entry format: date | problem | what went wrong | category | fix
# Categories: P pattern-misID, I implementation bug, C complexity surprise, M math gap, T time management.
# ASCII-only strings: non-ASCII bytes in script files can break PowerShell string parsing under ANSI codepages.
# Usage:
#   ./weekly_review.ps1                 # last 7 days of ../error_log.md
#   ./weekly_review.ps1 -Days 14 -DataFile C:\path\sample_error_log.md

[CmdletBinding()]
param(
    [int]$Days = 7,
    [string]$DataFile = (Join-Path (Split-Path $PSScriptRoot -Parent) 'error_log.md')
)

$labels = @{ P = 'pattern misidentification'; I = 'implementation bug'; C = 'complexity surprise'; M = 'math/proof gap'; T = 'time management' }
$cutoff = (Get-Date).Date.AddDays(-$Days)

if (-not (Test-Path $DataFile)) { Write-Output "No error log at $DataFile."; exit 1 }

$entries = @(Get-Content $DataFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -match '^\s*(\d{4}-\d{2}-\d{2})\s*\|\s*(.+?)\s*\|\s*(.+?)\s*\|\s*([PIMCT])\s*\|') {
        $d = [datetime]$Matches[1]
        if ($d -ge $cutoff) {
            [pscustomobject]@{ date = $d; problem = $Matches[2]; category = $Matches[4] }
        }
    }
})

Write-Output ("Error entries in the last {0} days ({1} to {2}): {3}" -f $Days, $cutoff.ToString('yyyy-MM-dd'), (Get-Date).Date.ToString('yyyy-MM-dd'), $entries.Count)
if (-not $entries) { Write-Output 'No entries - log the mistakes you made, not just the solves.'; exit 0 }

$counts = $entries | Group-Object category | Sort-Object Count -Descending
foreach ($g in $counts) {
    Write-Output ("  {0} - {1,-27} {2}" -f $g.Name, $labels[$g.Name], $g.Count)
}
Write-Output '---'
Write-Output 'Next week focus (top two categories):'
$counts | Select-Object -First 2 | ForEach-Object { Write-Output ("  {0} - {1}" -f $_.Name, $labels[$_.Name]) }
Write-Output 'Panic entries (T) are a leading indicator: watch for time-management creep as difficulty rises.'
