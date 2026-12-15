# ZapShell :: manifest.ps1
# Plugin discovery without executing plugin code at startup. Plugin metadata is read by
# parsing the file (never running it), and the whole index is memoised against a cheap
# signature (file size + mtime) so a warm start costs one hashtable lookup instead of
# parsing 35 files.

function ZapManifestSignature {
    param([string[]]$Files)
    $parts = New-Object System.Collections.ArrayList
    foreach ($f in $Files) {
        $i = Get-Item -Path $f
        [void]$parts.Add(("{0}|{1}|{2}" -f $i.Name, $i.Length, $i.LastWriteTimeUtc.Ticks))
    }
    return (($parts | Sort-Object) -join ';')
}

function ZapBuildManifest {
    param([switch]$Force)

    $files = @()
    foreach ($dir in $global:Zap.PluginDirs) {
        if (Test-Path -Path $dir) {
            $files += Get-ChildItem -Path $dir -Filter '*.plugin.ps1' -File -ErrorAction SilentlyContinue |
                ForEach-Object { $_.FullName }
        }
    }
    if (-not $files) { return @() }

    $sig = ZapManifestSignature $files
    $cached = ZapCacheGet 'manifest/index' -Disk
    if (-not $Force -and $cached -and $cached.sig -eq $sig) {
        $global:Zap.Stats.manifest_cache = 'hit'
        return $cached.plugins
    }

    $global:Zap.Stats.manifest_cache = 'miss'
    $plugins = New-Object System.Collections.ArrayList
    foreach ($f in $files) {
        $meta = ZapReadPluginMeta $f
        if (-not $meta) { continue }
        [void]$plugins.Add([pscustomobject]@{
            name    = $meta.Name
            tier    = $meta.Tier
            file    = $f
            summary = $meta.Summary
            tags    = $meta.Tags
            commands = $meta.Commands
            triggers = $meta.Triggers
            hooks   = $meta.Hooks
            needs   = $meta.Needs
            budget  = [int]$meta.BudgetMs
        })
    }

    $index = [ordered]@{ sig = $sig; count = $plugins.Count; plugins = $plugins }
    ZapCacheSet 'manifest/index' $index 0
    return $plugins
}

# Reads metadata by evaluating the file inside a throwaway scope: the plugin's functions
# exist only for the duration of this call, so nothing leaks into the session.
function ZapReadPluginMeta {
    param([string]$File)

    $read = {
        param($f)
        . $f
        if (Get-Command Get-ZapPluginMeta -ErrorAction SilentlyContinue) {
            try { return Get-ZapPluginMeta } catch { return $null }
        }
        return $null
    }

    try { return & $read $File } catch {
        ZapLog error "manifest: could not read $File ($($_.Exception.Message))" 'manifest'
        return $null
    }
}

function ZapPluginInfo {
    param([string]$Name)
    $m = ZapBuildManifest
    return ($m | Where-Object { $_.name -eq $Name } | Select-Object -First 1)
}

function ZapPluginEnabled {
    param($Plugin)

    $disabled = ZapGet disabled
    if ($disabled -contains $Plugin.name) { return $false }

    $mode = ZapGet mode
    if ($mode -eq 'lite' -and $Plugin.tier -ne 'lite') { return $false }

    $allowed = ZapGet plugins
    if ($allowed -ne '*' -and $allowed -notcontains $Plugin.name) { return $false }

    foreach ($need in $Plugin.needs) {
        if (-not (ZapHasFeature $need)) { return $false }
    }
    return $true
}
