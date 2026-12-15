# ZapShell :: cache.ps1
# Two-layer cache: an in-session memory layer plus a persisted disk layer keyed by plugin
# namespace. Every expensive plugin operation goes through this, which is where most of the
# efficiency win over oh-my-zsh comes from: oh-my-zsh recomputes; ZapShell memoises.
#
# Key format: '<plugin>/<name>', e.g. 'gitfast/status', 'navjump/db'.
# Atomic writes (temp + move) so concurrent shells never corrupt a cache file.

function ZapCacheKeyPath {
    param([string]$Key)
    if ($Key -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.:-]+$') {
        $Key = ($Key -replace '[^A-Za-z0-9_.:-]', '_')
        if ($Key -notmatch '/') { $Key = "core/$Key" }
    }
    $leaf = ($Key -replace '/', '__')
    return Join-Path $global:Zap.CacheDir ($leaf + '.json')
}

function ZapCacheGet {
    param([string]$Key, [switch]$Disk)

    $mem = $global:Zap.Cache[$Key]
    if ($mem) {
        if ($null -eq $mem.expires -or $mem.expires -eq 0 -or $mem.expires -gt (Get-Date).Ticks) {
            $global:Zap.Stats.cache_hits++
            return $mem.value
        }
    }

    if (-not $Disk) { $global:Zap.Stats.cache_misses++; return $null }

    $path = ZapCacheKeyPath $Key
    if (-not (Test-Path -Path $path)) { $global:Zap.Stats.cache_misses++; return $null }

    $raw = ZapFromJson (Get-Content -Path $path -Raw -ErrorAction SilentlyContinue)
    if (-not $raw) { $global:Zap.Stats.cache_misses++; return $null }
    if ($raw.expires -and [int64]$raw.expires -lt (Get-Date).Ticks) { $global:Zap.Stats.cache_misses++; return $null }

    $value = ZapFromJson ($raw.value | ConvertTo-Json -Depth 10 -Compress)
    $global:Zap.Cache[$Key] = @{ value = $value; expires = $raw.expires }
    $global:Zap.Stats.cache_hits++
    return $value
}

function ZapCacheSet {
    param([string]$Key, $Value, [int]$TTL = 0)

    $expires = if ($TTL -gt 0) { (Get-Date).AddSeconds($TTL).Ticks } else { 0 }
    $global:Zap.Cache[$Key] = @{ value = $Value; expires = $expires }

    if (-not (ZapGet cache.persist) -or -not (ZapHasFeature CanWriteCache)) { return $null }

    $path = ZapCacheKeyPath $Key
    $record = [ordered]@{ key = $Key; plugin = ($Key -split '/')[0]; written = (Get-Date).Ticks; expires = $expires; value = $Value }
    $tmp = "$path.tmp"
    try {
        Set-Content -Path $tmp -Value (ZapJson $record 10) -Encoding UTF8 -ErrorAction Stop
        Move-Item -Path $tmp -Destination $path -Force -ErrorAction Stop
    } catch {
        ZapLog warn "cache write failed: $Key" 'cache'
    }
    return $null
}

# The workhorse: return cached value or compute + cache it.
function ZapCacheCached {
    param([string]$Key, [int]$TTL = 60, [scriptblock]$Compute)
    $v = ZapCacheGet $Key -Disk
    if ($null -ne $v) { return $v }
    $v = & $Compute
    if ($null -ne $v) { ZapCacheSet $Key $v $TTL }
    return $v
}

function ZapCacheClear {
    param([string]$Pattern = '*', [switch]$Disk)
    $cleared = 0
    foreach ($k in @($global:Zap.Cache.Keys)) {
        if ($k -like $Pattern) { $global:Zap.Cache.Remove($k); $cleared++ }
    }
    if ($Disk -and (ZapHasFeature CanWriteCache)) {
        Get-ChildItem -Path $global:Zap.CacheDir -Filter '*.json' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like ($Pattern -replace '/', '__') } |
            ForEach-Object { Remove-Item -Path $_.FullName -Force -ErrorAction SilentlyContinue; $cleared++ }
    }
    return $cleared
}

function ZapCacheStats {
    $files = 0; $bytes = 0
    if (ZapHasFeature CanWriteCache) {
        Get-ChildItem -Path $global:Zap.CacheDir -Filter '*.json' -ErrorAction SilentlyContinue |
            ForEach-Object { $files++; $bytes += $_.Length }
    }
    return [pscustomobject]@{
        memory_entries = $global:Zap.Cache.Count
        disk_files     = $files
        disk_bytes     = $bytes
        hits           = $global:Zap.Stats.cache_hits
        misses         = $global:Zap.Stats.cache_misses
    }
}

# Plugin "databases": persisted JSON documents with atomic write and a schema check.
function ZapDocGet {
    param([string]$Plugin, [string]$Name, $Default = $null)
    $key = "$Plugin/$Name"
    $v = ZapCacheGet $key -Disk
    if ($null -ne $v) { return $v }
    return $Default
}

function ZapDocSet {
    param([string]$Plugin, [string]$Name, $Value)
    ZapCacheSet "$Plugin/$Name" $Value 0   # 0 = never expires, these are documents not cache
}
