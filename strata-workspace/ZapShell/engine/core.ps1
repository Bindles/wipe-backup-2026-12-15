# ZapShell :: core.ps1
# Session state, paths, feature probes, and the tiny primitives every plugin uses.
#
# Design notes:
#  - Single shared state object ($global:Zap). Every engine file and plugin reads it
#    through accessor functions, never by mutating globals directly.
#  - Runtime feature probing instead of hard version checks: the same code path runs on
#    PowerShell 7 (full features) and on stock Windows PowerShell 5.1 (degraded), so a
#    plugin never has to care which shell it is in.
#  - Nothing here touches the console except when explicitly asked. Startup is cheap.

$global:ZapVersion = '1.0.0'

if (-not $global:Zap) {
    $global:Zap = [ordered]@{
        Version    = $global:ZapVersion
        Root       = $null
        EngineDir  = $null
        ThemeDir   = $null
        PluginDirs = @()
        DataDir    = $null
        CacheDir   = $null

        State       = @{}   # plugin name -> activation record
        Store       = @{}   # plugin name -> private key/value store
        Hooks       = @{}   # hook name  -> ordered list of [pscustomobject]
        Completions = @{}   # command    -> scriptblock
        Keys        = @{}   # chord      -> handler record
        Segments    = @()   # prompt segment registry
        Aliases     = @{}   # alias -> owner plugin
        Stats       = [ordered]@{
            activates    = 0
            load_ms      = 0.0
            per_plugin   = @{}
            cache_hits   = 0
            cache_misses = 0
            hook_calls   = 0
        }
        Features    = @{}
        Log         = New-Object System.Collections.ArrayList
        Cache       = @{}
        Interactive = $false
        Theme       = 'zap-default'
        LastExit    = 0
        LastRuntime = 0.0
    }
}

function Init-ZapPaths {
    param([string]$Root)

    if (-not $Root) {
        # Prefer an explicit root, then the installed location, then the repo.
        $Root = if ($env:ZAP_ROOT) { $env:ZAP_ROOT }
        elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'ZapShell' }
        else { Join-Path ([Environment]::GetFolderPath('UserProfile')) '.zapshell' }
    }

    $global:Zap.Root       = $Root
    $global:Zap.EngineDir  = Join-Path $Root 'engine'
    $global:Zap.ThemeDir   = Join-Path $Root 'themes'
    $global:Zap.PluginDirs = @((Join-Path $Root 'plugins/lite'), (Join-Path $Root 'plugins/full'))

    $data = if ($env:ZAP_DATA) { $env:ZAP_DATA } else { Join-Path $Root 'data' }
    $global:Zap.DataDir  = $data
    $global:Zap.CacheDir = Join-Path $data 'cache'

    foreach ($d in @($data, $global:Zap.CacheDir)) {
        if (-not (Test-Path -Path $d)) {
            try { New-Item -ItemType Directory -Path $d -Force | Out-Null } catch { }
        }
    }
}

function Probe-ZapFeatures {
    $f = @{}

    $f.PsVersion = [System.Version]::new(5, 1)
    if ($PSVersionTable.PSVersion) { $f.PsVersion = $PSVersionTable.PSVersion }
    $f.IsPS7 = ($f.PsVersion.Major -ge 7)

    # PSReadLine: present, version, and whether we are actually in an interactive readline.
    $f.PSReadLine = $false
    $f.PSReadLineVersion = $null
    $f.HasPredictiveIntellisense = $false
    $f.HasColor2 = $false
    try {
        $mod = Get-Module PSReadLine
        if (-not $mod) { $mod = Get-Module -ListAvailable -Name PSReadLine | Select-Object -First 1 }
        if ($mod) {
            $f.PSReadLine = $true
            $f.PSReadLineVersion = $mod.Version
            $f.HasPredictiveIntellisense = ($mod.Version -ge [System.Version]::new(2, 1))
            $f.HasColor2 = ($mod.Version -ge [System.Version]::new(2, 3))
        }
    } catch { }

    $f.Interactive = [Environment]::UserInteractive -and -not [Console]::IsOutputRedirected
    $global:Zap.Interactive = $f.Interactive

    # External programs, probed once at startup and cached by the plugin that uses them.
    foreach ($exe in 'git', 'rg', 'fzf', 'jq', 'curl') {
        $f["has_$exe"] = [bool](Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue)
    }

    # ANSI: enabled on Windows terminals when output is not redirected.
    $f.Ansi = $f.Interactive
    if ($f.Ansi -and $env:OS -like 'Windows*') {
        try {
            if (-not $f.IsPS7) {
                $term = $env:TERM_PROGRAM
                if ($term -match 'wt|Hyper|VSCode') { $f.Ansi = $true }
                else { $f.Ansi = [bool]$env:WT_SESSION -or [bool]$env:TERM_PROGRAM }
            }
        } catch { $f.Ansi = $true }
    }

    $f.CanWriteCache = $true
    try {
        $probe = Join-Path $global:Zap.CacheDir '.probe'
        Set-Content -Path $probe -Value 'x' -ErrorAction Stop
        Remove-Item -Path $probe -ErrorAction SilentlyContinue
    } catch { $f.CanWriteCache = $false }

    $f.ConfigMode = if ($env:ZAP_MODE) { $env:ZAP_MODE } else { 'standard' }
    $f.Os = if ($env:OS -like 'Windows*') { 'windows' } elseif ($env:OS -eq 'Darwin') { 'macos' } else { 'linux' }

    $global:Zap.Features = $f
    return $f
}

function ZapHasFeature {
    param([string]$Name)
    return [bool]($global:Zap.Features[$Name])
}

function ZapLog {
    param([string]$Level = 'info', [string]$Message, [string]$From = 'core')
    $entry = [pscustomobject]@{ t = (Get-Date).ToString('HH:mm:ss'); level = $Level; from = $From; message = $Message }
    [void]$global:Zap.Log.Add($entry)
    if ($Level -eq 'error' -or ($Level -eq 'debug' -and $env:ZAP_DEBUG)) {
        Write-Host ("[zap:{0}] {1}" -f $Level, $Message)
    }
    return $entry
}

# --- primitives plugins rely on -------------------------------------------------

function ZapJson {
    param($Value, [int]$Depth = 8)
    return ($Value | ConvertTo-Json -Depth $Depth -Compress)
}

function ZapFromJson {
    param([string]$Text, [int]$Depth = 8)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    try { return ($Text | ConvertFrom-Json) } catch { return $null }
}

function ZapColor {
    param([string]$Code, [string]$Text)
    if (-not (ZapHasFeature 'Ansi')) { return $Text }
    return "`e[$Code" + $Text + "`e[0m"
}

function ZapStrip {
    param([string]$Text)
    return ($Text -replace '\x1b\[[0-9;]*m', '')
}

function ZapWidth {
    param([string]$Text)
    return (ZapStrip $Text).Length
}

function ZapStore {
    # Per-plugin private store, lazily created. Keys survive a session only unless a plugin
    # explicitly persists them through ZapCache.
    param([string]$Plugin)
    if (-not $global:Zap.Store[$Plugin]) { $global:Zap.Store[$Plugin] = @{} }
    return $global:Zap.Store[$Plugin]
}

# Safe external runner: never shells out through string interpolation, always uses the
# argument array form, returns { code, out, err, ms }.
function ZapRun {
    param([string]$Exe, [string[]]$Args = @(), [int]$TimeoutMs = 4000)
    $r = @{ code = 0; out = ''; err = ''; ms = 0.0 }
    if (-not (Get-Command $Exe -CommandType Application -ErrorAction SilentlyContinue)) {
        $r.err = "not found: $Exe"; $r.code = 127; return [pscustomobject]$r
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $out = & $Exe @Args 2>&1
        $r.out = ($out | Out-String).TrimEnd()
        $r.code = $LASTEXITCODE
    } catch {
        $r.err = $_.Exception.Message
        $r.code = 1
    }
    $sw.Stop()
    $r.ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
    return [pscustomobject]$r
}
