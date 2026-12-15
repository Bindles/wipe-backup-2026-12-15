# ZapShell :: history.ps1
# History as an engine feature rather than a plugin afterthought: dedupe, frecency, prefix
# search and cross-session sharing through a single append-only file. PSReadLine's own history
# stays the source of truth for the buffer; this layer adds scoring and the shared view that
# makes recall fast.

function ZapHistoryPath {
    $dir = ZapGet history.dir
    if ($dir) { return Join-Path $global:Zap.DataDir $dir }
    return Join-Path $global:Zap.DataDir 'history.jsonl'
}

function ZapHistoryAppend {
    param([string]$Line)

    if (-not $Line) { return $null }
    $max = ZapGet history.max_item
    if ($Line.Length -gt $max) { $Line = $Line.Substring(0, $max) }

    $store = ZapStore 'history'
    if (-not $store.seen) { $store.seen = @{} }

    if (ZapGet history.dedupe) {
        if ($store.seen.ContainsKey($Line)) { return $null }
        $store.seen[$Line] = $true
    }

    if (-not (ZapHasFeature CanWriteCache)) { return $null }
    $path = ZapHistoryPath

    try {
        New-Item -ItemType File -Path $path -Force -ErrorAction SilentlyContinue | Out-Null
        $entry = [ordered]@{ t = (Get-Date).ToString('s'); cwd = (Get-Location).Path; cmd = $Line }
        Add-Content -Path $path -Value (ZapJson $entry 6) -ErrorAction Stop
    } catch {
        ZapLog warn "history append failed: $($_.Exception.Message)" 'history'
        return $null
    }
    return $Line
}

function ZapHistoryRead {
    param([int]$Limit = 0)

    $path = ZapHistoryPath
    if (-not (Test-Path -Path $path)) { return @() }

    $entries = New-Object System.Collections.ArrayList
    foreach ($raw in Get-Content -Path $path -ErrorAction SilentlyContinue) {
        if (-not $raw) { continue }
        $e = ZapFromJson $raw 6
        if ($e) { [void]$entries.Add($e) }
    }

    $size = ZapGet history.size
    if ($Limit -gt 0) { return $entries | Select-Object -Last $Limit }
    if ($entries.Count -gt $size) { return $entries | Select-Object -Last $size }
    return $entries
}

# Frecency = fuzzy score + time decay + usage count.
function ZapHistorySearch {
    param(
        [string]$Query,
        [int]$Limit = 20,
        [switch]$Prefix,
        [switch]$CurrentDir
    )

    $entries = ZapHistoryRead
    $store = ZapStore 'history'
    $cache = ZapStore 'fuzzy'
    if (-not $store.counts) { $store.counts = @{} }

    $pool = $entries
    if ($CurrentDir) { $pool = $pool | Where-Object { $_.cwd -eq (Get-Location).Path } }
    if ($Prefix -and $Query) { $pool = $pool | Where-Object { $_.cmd -like "$Query*" } }

    $now = Get-Date
    $decay = [double](ZapGet history.decay)
    if ($decay -le 0) { $decay = 0.5 }

    $scored = New-Object System.Collections.ArrayList
    foreach ($e in $pool) {
        $s = 0.0

        if ($Query) {
            $f = ZapFuzzyScore $Query $e.cmd $cache
            if ($f -lt 0) { continue }
            $s += $f
        }

        try {
            $when = [DateTime]::Parse([string]$e.t)
            $ageHours = [math]::Max(0.0, ($now - $when).TotalHours)
            $s += [math]::Pow(0.5, ($ageHours / [math]::Max(1, $decay * 24))) * 20
        } catch { }

        $count = 0
        if ($store.counts.ContainsKey($e.cmd)) { $count = $store.counts[$e.cmd] }
        $store.counts[$e.cmd] = $count + 1
        $s += [math]::Min($count, 20) * 2

        if ($CurrentDir -and $e.cwd -eq (Get-Location).Path) { $s += 6 }

        [void]$scored.Add([pscustomobject]@{ cmd = $e.cmd; cwd = $e.cwd; t = $e.t; score = [math]::Round($s, 2) })
    }

    return $scored | Sort-Object -Property score -Descending | Select-Object -First $Limit
}
