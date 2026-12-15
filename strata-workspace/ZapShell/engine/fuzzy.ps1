# ZapShell :: fuzzy.ps1
# Fuzzy matching + an interactive picker. This is what powers zsel, branch picking, env
# picking and the plugin dashboard. Scoring is deliberately cheap: single pass over the
# needle, no regex, and results memoised per (needle, candidate-set) so typing over a
# 5000-item list stays in the sub-millisecond range after the first pass.

function ZapFuzzyScore {
    param([string]$Needle, [string]$Haystack, $Cache)

    if (-not $Needle) { return 0 }
    $ck = "$Needle`t$Haystack"
    if ($Cache -and $Cache.ContainsKey($ck)) { return $Cache[$ck] }

    $score = 0
    $hi = 0
    $lastMatch = -2
    $tokenStart = $true

    for ($i = 0; $i -lt $Needle.Length; $i++) {
        $c = $Needle[$i]
        if ($c -eq ' ') { continue }

        $found = -1
        for ($j = $hi; $j -lt $Haystack.Length; $j++) {
            if ($Haystack[$j] -eq $c) { $found = $j; break }
        }
        if ($found -lt 0) {
            if ($Cache) { $Cache[$ck] = -1 }
            return -1
        }

        $gap = $found - $hi
        $score += 10
        if ($gap -eq 0) { $score += 6 }             # run of consecutive chars
        if ($gap -gt 0) { $score -= [math]::Min($gap, 8) }
        if ($tokenStart -or $hi -eq 0) { $score += 5 }
        $ch = $Haystack[$found]
        if ($ch -eq $c.ToUpper()) { $score += 2 }   # camel/pascal hump
        if ($found -eq 0) { $score += 8 }

        $hi = $found + 1
        $tokenStart = ($Haystack[$found] -match '[\\/_\-\.:\s]')
        $lastMatch = $found
    }

    # Shorter haystack wins ties; penalty for absolute paths in pickers.
    $score -= [math]::Max(0, $Haystack.Length - 40) / 10
    if ($lastMatch -lt 0) { return -1 }

    if ($Cache) { $Cache[$ck] = $score }
    return $score
}

function ZapFuzzy {
    param(
        [string]$Needle,
        [string[]]$Items,
        [int]$Limit = 50,
        $Cache
    )

    if (-not $Items) { return @() }
    if (-not $Cache) { $Cache = ZapStore 'fuzzy' }

    $results = New-Object System.Collections.ArrayList
    foreach ($item in $Items) {
        $s = ZapFuzzyScore $Needle $item $Cache
        if ($s -ge 0) {
            [void]$results.Add([pscustomobject]@{ value = $item; score = $s })
        }
    }

    return $results | Sort-Object -Property score -Descending | Select-Object -First $Limit
}

# Interactive picker (fzf replacement). Falls back to the best non-interactive match so the
# same code path is testable in a scripted session.
function ZapPick {
    param(
        [string[]]$Items,
        [string]$Prompt = 'pick',
        [string]$InitialQuery = '',
        [switch]$NonInteractive
    )

    if (-not $Items) { return $null }
    if ($Items.Count -eq 1) { return $Items[0] }

    if ($NonInteractive -or -not $global:Zap.Interactive -or -not [Environment]::UserInteractive) {
        $best = ZapFuzzy $InitialQuery $Items -Limit 1
        return $best[0].value
    }

    $cache = ZapStore 'fuzzy'
    $query = $InitialQuery
    $sel = 0

    function Draw($matches) {
        [Console]::CursorVisible = $false
        [Console]::Clear()
        Write-Host ("{0}> {1}" -f $Prompt, $query)
        if (-not $matches) { Write-Host '  (no match)'; return }
        $top = [math]::Min($matches.Count, 20)
        for ($i = 0; $i -lt $top; $i++) {
            $mark = if ($i -eq $sel) { '>' } else { ' ' }
            Write-Host ("  {0} {1}" -f $mark, $matches[$i].value)
        }
        Write-Host ("  {0} of {1}" -f $matches.Count, $Items.Count)
    }

    while ($true) {
        $matches = ZapFuzzy $query $Items -Limit 200 $cache
        if (-not $matches) { $matches = $Items | ForEach-Object { [pscustomobject]@{ value = $_; score = 0 } } }
        Draw $matches
        $key = [Console]::ReadKey($true)
        if ($key.Key -eq 'Enter') { [Console]::CursorVisible = $true; return $matches[$sel].value }
        if ($key.Key -eq 'Escape' -or $key.Key -eq 'Q') { [Console]::CursorVisible = $true; return $null }
        if ($key.Key -eq 'Backspace') {
            if ($query.Length -gt 0) { $query = $query.Substring(0, $query.Length - 1) }
            $sel = 0
        }
        elseif ($key.Key -eq 'DownArrow') { $sel = [math]::Min($sel + 1, $matches.Count - 1) }
        elseif ($key.Key -eq 'UpArrow') { $sel = [math]::Max($sel - 1, 0) }
        elseif ($key.KeyChar) { $query += $key.KeyChar; $sel = 0 }
    }
}
