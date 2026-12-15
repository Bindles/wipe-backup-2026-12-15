# spaced_rep.ps1 - spaced repetition scheduler for the champion system.
# Intervals: 1d, 3d, 7d, 21d. Pass advances, fail resets to 1d.
# ASCII-only strings: non-ASCII bytes in script files can break PowerShell string parsing under ANSI codepages.
# Usage:
#   ./spaced_rep.ps1 add "Coin Change" dp
#   ./spaced_rep.ps1 due
#   ./spaced_rep.ps1 pass "Coin Change"
#   ./spaced_rep.ps1 fail "Coin Change"
#   ./spaced_rep.ps1 report          # per-pillar pass rate; 90% gate at the 7d stage
#   ./spaced_rep.ps1 -DataFile path report   # test against a sample log

[CmdletBinding()]
param(
    [string]$Action = 'due',
    [string]$Problem,
    [string]$Pillar = 'general',
    [string]$DataFile = (Join-Path (Split-Path $PSScriptRoot -Parent) 'solved_log.json')
)

$Intervals = @(1, 3, 7, 21)

function Get-Log {
    if (Test-Path $DataFile) {
        $raw = Get-Content $DataFile -Raw
        if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
        $parsed = ConvertFrom-Json $raw
        if ($parsed -isnot [array]) { $parsed = @($parsed) }
        return $parsed
    }
    return @()
}

function Save-Log($log) {
    ConvertTo-Json -InputObject @($log) -Depth 5 | Set-Content $DataFile
}

function Find-Entry($log, $name) {
    return $log | Where-Object { $_.problem -ieq $name } | Select-Object -First 1
}

$today = (Get-Date).Date
$log = Get-Log

if ($Action -eq 'add') {
    if (-not $Problem) { Write-Output 'Usage: add "Problem Name" [pillar]'; exit 1 }
    if (Find-Entry $log $Problem) { Write-Output "'$Problem' already tracked."; exit 0 }
    $entry = [pscustomobject]@{
        problem = $Problem; pillar = $Pillar
        stage = 0; passes = 0; fails = 0
        added = $today.ToString('yyyy-MM-dd')
        due = $today.AddDays($Intervals[0]).ToString('yyyy-MM-dd')
    }
    Save-Log (@($log) + $entry)
    Write-Output "Added '$Problem' ($Pillar) - due $($entry.due)."
}
elseif ($Action -eq 'due') {
    $dueList = @($log | Where-Object { [datetime]$_.due -le $today } | Sort-Object due)
    if (-not $dueList) { Write-Output 'Nothing due today. Good.'; exit 0 }
    Write-Output ("Due today ({0}):" -f $today.ToString('yyyy-MM-dd'))
    foreach ($e in $dueList) {
        Write-Output ("  [{0}] {1} - stage {2}d, passes {3}, fails {4}" -f $e.pillar, $e.problem, $Intervals[$e.stage], $e.passes, $e.fails)
    }
}
elseif ($Action -eq 'pass' -or $Action -eq 'fail') {
    $e = Find-Entry $log $Problem
    if (-not $e) { Write-Output "Not tracked: '$Problem' - add it first."; exit 1 }
    if ($Action -eq 'pass') {
        $e.passes += 1
        $next = [Math]::Min($e.stage + 1, $Intervals.Count - 1)
        $e.stage = $next
        $e.due = $today.AddDays($Intervals[$next]).ToString('yyyy-MM-dd')
        Write-Output ("PASS '{0}' - next rep on {1}d ({2})." -f $e.problem, $Intervals[$next], $e.due)
    } else {
        $e.fails += 1
        $e.stage = 0
        $e.due = $today.AddDays(1).ToString('yyyy-MM-dd')
        Write-Output ("FAIL '{0}' - reset to 1d ({1}). Add it to the error log." -f $e.problem, $e.due)
    }
    Save-Log $log
}
elseif ($Action -eq 'report') {
    if (-not $log) { Write-Output 'Solved log is empty - add problems as you solve them.'; exit 0 }
    $reached7 = @($log | Where-Object { $_.stage -ge 2 })
    if (-not $reached7) { Write-Output 'No problem has reached the 7d stage yet.'; exit 0 }
    Write-Output 'Pillar pass rates at the 7d stage (gate: 90%):'
    foreach ($g in ($reached7 | Group-Object pillar | Sort-Object Name)) {
        $clean = @($g.Group | Where-Object { $_.fails -eq 0 }).Count
        $rate = 100.0 * $clean / $g.Count
        $gate = if ($rate -ge 90) { 'PASS - pillar unlocked' } else { 'locked' }
        Write-Output ("  {0,-10} {1,3}/{2,-3} {3,5:N1}%  {4}" -f $g.Name, $clean, $g.Count, $rate, $gate)
    }
}
else {
    Write-Output 'Unknown action. Use: add | due | pass | fail | report'
    exit 1
}
