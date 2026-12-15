# ZapShell :: config.ps1
# One config, one place. Layered merge (defaults -> user file -> host file -> env), path-based
# reads, and a schema so a typo in a key name is caught at load instead of silently ignored.
#
# Precedence (later wins):
#   engine defaults
#   <user config>   (ZAP_CONFIG or dataDir/zap.json)
#   <host config>   (.zap.local.json next to the user config, for per-machine overrides)
#   environment     (ZAP_MODE, ZAP_THEME, ZAP_<SECTION>_<KEY>)

$global:ZapDefaults = [ordered]@{
    mode             = 'standard'      # lite | standard | full
    plugins          = @('*')          # '*' = all plugins for the enabled tiers
    disabled         = @()
    theme            = 'zap-default'
    startup_budget_ms = 150
    lazy             = $true

    cache    = @{ ttl = 60; persist = $true; dir = 'cache' }
    history  = @{ share = $true; dedupe = $true; size = 10000; max_item = 2048; prefix_search = $true }
    readline = @{
        predictive   = $true
        predictive_view = 'HistoryAndFile'
        max_predictive = 10
        bell         = $false
        cursorstyle  = 'Vertical'
        historysize  = 20000
        continuation = 'Inverted'
    }
    keys     = @{}
    segments = @('exit', 'dir', 'git', 'runtime', 'jobs')
    prompt   = @{ max_width = 60; newline = $true; show_runtime = $true; runtime_ms_warn = 500 }
    git      = @{ cache_ttl = 5; no_optional_locks = $true; status_in_prompt = $true; fetch_ahead_warn = 20 }
    nav      = @{ decay = 0.5; min_score = 1.0; db = 'navjump/db'; max_dir = 5000 }
    perf     = @{ autotune = $true; report_on_startup = $false }
    network  = @{ enabled = $false; timeout_ms = 3000 }
}

function ZapConfigPath {
    if ($env:ZAP_CONFIG) { return $env:ZAP_CONFIG }
    return Join-Path $global:Zap.DataDir 'zap.json'
}

function ZapConfigLoad {
    $merged = @{}
    foreach ($k in $global:ZapDefaults.Keys) { $merged[$k] = $global:ZapDefaults[$k] }

    $path = ZapConfigPath
    if (Test-Path -Path $path) {
        $doc = ZapFromJson (Get-Content -Path $path -Raw)
        if ($doc) { $merged = ZapConfigMerge $merged $doc }
    }

    $local = Join-Path (Split-Path -Path $path) '.zap.local.json'
    if (Test-Path -Path $local) {
        $doc = ZapFromJson (Get-Content -Path $local -Raw)
        if ($doc) { $merged = ZapConfigMerge $merged $doc }
    }

    # Environment overrides: ZAP_MODE, ZAP_THEME, and ZAP_<SECTION>_<KEY>.
    if ($env:ZAP_MODE)  { $merged.mode  = $env:ZAP_MODE }
    if ($env:ZAP_THEME) { $merged.theme = $env:ZAP_THEME }
    foreach ($e in Get-ChildItem Env: | Where-Object { $_.Name -like 'ZAP_*' }) {
        $name = $e.Name -replace '^ZAP_', ''
        if ($name -match '^([A-Za-z]+)_(.+)$') {
            $section = $matches[1].ToLower()
            $key = $matches[2].ToLower()
            if ($merged[$section] -is [System.Collections.IDictionary]) { $merged[$section][$key] = $e.Value }
        }
    }

    $global:Zap.Config = $merged
    ZapConfigValidate
    return $merged
}

function ZapConfigMerge {
    param($Base, $Over)
    $out = @{}
    foreach ($k in $Base.Keys) { $out[$k] = $Base[$k] }
    if (-not $Over) { return $out }
    foreach ($k in $Over.PSObject.Properties.Name) {
        $v = $Over.$k
        if ($out[$k] -is [System.Collections.IDictionary] -and $v -is [System.Collections.IDictionary]) {
            $out[$k] = ZapConfigMerge $out[$k] $v
        } elseif ($out[$k] -is [System.Collections.IDictionary] -and $v -is [pscustomobject]) {
            $out[$k] = ZapConfigMerge $out[$k] $v
        } else {
            $out[$k] = $v
        }
    }
    return $out
}

function ZapConfigValidate {
    $known = @($global:ZapDefaults.Keys)
    $cfg = $global:Zap.Config
    foreach ($k in $cfg.Keys) {
        if ($known -notcontains $k) { ZapLog warn "unknown config section: $k" 'config' }
    }
    if ($cfg.mode -notin @('lite', 'standard', 'full')) {
        ZapLog warn "invalid mode '$($cfg.mode)', using standard" 'config'
        $cfg.mode = 'standard'
    }
    return $cfg
}

function ZapGet {
    param([string]$Path)
    $cfg = $global:Zap.Config
    if (-not $cfg) { return $null }
    $parts = $Path -split '\.'
    $node = $cfg[$parts[0]]
    for ($i = 1; $i -lt $parts.Count; $i++) {
        if ($node -is [System.Collections.IDictionary]) { $node = $node[$parts[$i]] }
        elseif ($node -is [pscustomobject] -and $node.PSObject.Properties[$parts[$i]]) { $node = $node.($parts[$i]) }
        else { return $null }
    }
    return $node
}

function ZapSet {
    param([string]$Path, $Value, [switch]$Save)

    $cfg = $global:Zap.Config
    if (-not $cfg) { $cfg = ZapConfigLoad }
    $parts = $Path -split '\.'
    $node = $cfg
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        if ($node[$parts[$i]] -is [System.Collections.IDictionary]) {
            $node = $node[$parts[$i]]
        } else {
            $node[$parts[$i]] = @{}
            $node = $node[$parts[$i]]
        }
    }
    $node[$parts[-1]] = $Value

    if ($Save) { ZapConfigSave }
    return $Value
}

function ZapConfigSave {
    if (-not (ZapHasFeature CanWriteCache)) { return $null }
    $path = ZapConfigPath
    $obj = [ordered]@{}
    foreach ($k in $global:Zap.Config.Keys) { $obj[$k] = $global:Zap.Config[$k] }
    $obj['_meta'] = [ordered]@{ version = $global:ZapVersion; updated = (Get-Date).ToString('s'); engine = $global:Zap.Root }
    $tmp = "$path.tmp"
    try {
        Set-Content -Path $tmp -Value (ZapJson $obj 10) -Encoding UTF8 -ErrorAction Stop
        Move-Item -Path $tmp -Destination $path -Force -ErrorAction Stop
        ZapLog info "config saved: $path" 'config'
    } catch { ZapLog error "config save failed: $($_.Exception.Message)" 'config' }
    return $path
}
