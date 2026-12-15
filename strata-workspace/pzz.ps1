<#
.SYNOPSIS
    pzz - frecency-based directory jumping for PowerShell, ported from agkozak/zsh-z.

.DESCRIPTION
    pzz remembers where you go and jumps you back to the best match for a
    short query, scored by frequency + recency ("frecency").

    Database format is tab-separated and byte-compatible with zsh-z:
        score <TAB> unix-seconds <TAB> path

    Beyond upstream zsh-z this port adds: JSON config, configurable frecency
    decay (half-life), pins, tags, visit history + jump-back, match modes
    (fuzzy / substring / exact / prefix / regex), tab completion, colour,
    JSON output for scripting, import/export, maintenance commands, multiple
    named databases, git-aware weighting and an installer.

.NOTES
    Load:  . .\pzz.ps1   (or Import-Module pzz)
    Use:   pzz src        z src    zz    pzz -l   pzz --help
#>
[CmdletBinding()]
param()

# ============================================================================
# 0. Constants
# ============================================================================
$script:PzzVersion = '2.0.0'
$script:PzzEpoch    = (Get-Date '1970-01-01T00:00:00Z').ToUniversalTime()
$script:PzzEsc      = [char]0x1B
$script:PzzLock     = $null
$script:PzzSession  = "$PID-$(Get-Random)"
$script:PzzSessionHits = @{}
$script:PzzSavedPrompt = $null
$script:PzzTrackingOn  = $false

$script:PzzDefaults = [ordered]@{
    DataFile         = $null
    ConfigFile       = $null
    StateDir         = $null
    CmdName          = 'pzz'
    CaseMode         = 'auto'        # auto | sensitive | insensitive
    MaxScore         = 20000
    KeepDays         = 0
    VisitWeight      = 10
    HalfLife         = 0             # hours; 0 = pure rank (zsh-z behaviour)
    PinBonus         = 1000
    GitBonus         = 0
    SessionBonus     = 0
    Limit            = 0
    SortBy           = 'score'       # score | time | path | quality
    ExcludeDirs      = @()
    Tilde            = $true
    Echo             = $false
    Color            = 'auto'        # auto | always | never
    NoResolveSymlinks = $false
    LockTimeoutMs    = 1000
    SyncZ            = $false
    TrackPrompt      = $false
    QualityWeight    = 0
    Quiet            = $false
    Json             = $false
}

# ============================================================================
# 1. Small helpers
# ============================================================================
function Test-PzzBool {
    param($Value)
    if ($Value -is [bool]) { return [bool]$Value }
    if ($null -eq $Value)  { return $false }
    $s = "$Value".Trim().ToLowerInvariant()
    return ($s -eq 'true' -or $s -eq '1' -or $s -eq 'yes' -or $s -eq 'on')
}

function ConvertTo-PzzNumber {
    param($Value, [string]$Kind = 'int', [double]$Default = 0)
    if ($null -eq $Value -or "$Value" -eq '') { return $Default }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [double]) { return $Value }
    $s = "$Value".Trim()
    if ($s -match '^-?\d+(\.\d+)?$') {
        if ($Kind -eq 'int')  { return [int]$s }
        if ($Kind -eq 'long') { return [long]$s }
        return [double]$s
    }
    Write-PzzWarn "invalid number '$s' (using $Default)"
    return $Default
}

function Write-PzzWarn {
    param([string]$Message)
    if ($script:PzzQuiet) { return }
    Write-Warning "pzz: $Message"
}

function Write-PzzOut {
    param([string]$Text, [string]$Color = '', [hashtable]$Config)

    if (-not $Config) { $Config = Get-PzzConfig }
    if ($Config.Quiet) { return }

    $useAnsi = ($Config.Color -eq 'always') -or ($Config.Color -eq 'auto' -and (Test-PzzAnsi))
    if ($Color -and $useAnsi) {
        Write-Output ($script:PzzEsc + '[1;' + $Color + 'm' + $Text + $script:PzzEsc + '[0m')
    }
    elseif ($Color) {
        Write-Host -ForegroundColor $Color $Text
    }
    else {
        Write-Output $Text
    }
}

function Test-PzzAnsi {
    if ($env:NO_COLOR) { return $false }
    if ($PSVersionTable.PSVersion.Major -ge 6) { return $true }
    if ($env:WT_SESSION -or $env:ANSICON -or $env:TERM_PROGRAM -or $env:ConEmuANSI) { return $true }
    try {
        if ($Host.UI.SupportsAnsiEscapeSequences) { return $true }
    } catch { }
    return $false
}

function Get-PzzNowUnix {
    return [long]((Get-Date).ToUniversalTime() - $script:PzzEpoch).TotalSeconds
}

function ConvertFrom-PzzUnix {
    param([long]$Seconds)
    return $script:PzzEpoch.AddSeconds($Seconds).ToLocalTime()
}

# ============================================================================
# 2. Config resolution (defaults < JSON < env < CLI override)
# ============================================================================
function Get-PzzConfig {
    param([hashtable]$Override, [string]$DbName = '')

    $cfg = @{}
    foreach ($k in $script:PzzDefaults.Keys) { $cfg[$k] = $script:PzzDefaults[$k] }

    $homeDir = if ($env:HOME) { $env:HOME } else { $env:USERPROFILE }

    # ---- JSON config ----------------------------------------------------
    $cfgFile = $env:PUZZ_CONFIG
    if (-not $cfgFile) { $cfgFile = Join-Path $homeDir '.pzz.json' }
    $cfg['ConfigFile'] = $cfgFile

    $keyMap = @{
        datafile = 'DataFile'; configfile = 'ConfigFile'; statedir = 'StateDir'
        cmdname = 'CmdName'; case = 'CaseMode'; casesensitive = 'CaseMode'
        maxscore = 'MaxScore'; keepdays = 'KeepDays'; visitweight = 'VisitWeight'
        halflife = 'HalfLife'; pinbonus = 'PinBonus'; gitbonus = 'GitBonus'
        sessionbonus = 'SessionBonus'; limit = 'Limit'; sortby = 'SortBy'
        excludedirs = 'ExcludeDirs'; exclude = 'ExcludeDirs'; tilde = 'Tilde'
        echo = 'Echo'; color = 'Color'; noresolvesymlinks = 'NoResolveSymlinks'
        locktimeoutms = 'LockTimeoutMs'; syncz = 'SyncZ'; trackprompt = 'TrackPrompt'
        qualityweight = 'QualityWeight'; quiet = 'Quiet'; json = 'Json'
    }

    if (Test-Path -LiteralPath $cfgFile) {
        try {
            $json = Get-Content -LiteralPath $cfgFile -Raw | ConvertFrom-Json
            foreach ($prop in $json.PSObject.Properties) {
                $name = "$($prop.Name)".ToLowerInvariant()
                if (-not $keyMap.ContainsKey($name)) { continue }
                $target = $keyMap[$name]
                $val = $prop.Value
                if ($target -eq 'CaseMode') {
                    if ($val -is [bool]) { $cfg[$target] = $(if ($val) { 'sensitive' } else { 'auto' }) }
                    else { $cfg[$target] = "$val" }
                }
                elseif ($target -eq 'ExcludeDirs') {
                    if ($val -is [array]) { $cfg[$target] = @($val) }
                    else { $cfg[$target] = @("$val") }
                }
                elseif ($target -eq 'Color' -or $target -eq 'SortBy') { $cfg[$target] = "$val" }
                elseif ($target -eq 'HalfLife' -or $target -eq 'QualityWeight' -or $target -eq 'SessionBonus') {
                    $cfg[$target] = ConvertTo-PzzNumber -Value $val -Kind 'double'
                }
                elseif ($target -eq 'VisitWeight' -or $target -eq 'PinBonus' -or $target -eq 'GitBonus' -or
                        $target -eq 'MaxScore' -or $target -eq 'KeepDays' -or $target -eq 'Limit' -or
                        $target -eq 'LockTimeoutMs') {
                    $cfg[$target] = ConvertTo-PzzNumber -Value $val -Kind 'int'
                }
                else { $cfg[$target] = Test-PzzBool $val }
            }
        }
        catch { Write-PzzWarn "could not read config '$cfgFile': $_" }
    }

    # ---- Environment variables (override JSON) --------------------------
    $envMap = @{
        PUZZ_DATA = 'DataFile'; PUZZ_CONFIG = 'ConfigFile'; PUZZ_STATE_DIR = 'StateDir'
        PUZZ_CMD = 'CmdName'; PUZZ_CASE = 'CaseMode'; PUZZ_MAX_SCORE = 'MaxScore'
        PUZZ_KEEP_DAYS = 'KeepDays'; PUZZ_VISIT_WEIGHT = 'VisitWeight'; PUZZ_HALF_LIFE = 'HalfLife'
        PUZZ_PIN_BONUS = 'PinBonus'; PUZZ_GIT_BONUS = 'GitBonus'; PUZZ_SESSION_BONUS = 'SessionBonus'
        PUZZ_LIMIT = 'Limit'; PUZZ_SORT = 'SortBy'; PUZZ_EXCLUDE_DIRS = 'ExcludeDirs'
        PUZZ_TILDE = 'Tilde'; PUZZ_ECHO = 'Echo'; PUZZ_COLOR = 'Color'
        PUZZ_NO_RESOLVE_SYMLINKS = 'NoResolveSymlinks'; PUZZ_LOCK_TIMEOUT = 'LockTimeoutMs'
        PUZZ_SYNC_Z = 'SyncZ'; PUZZ_TRACK_PROMPT = 'TrackPrompt'; PUZZ_QUALITY_WEIGHT = 'QualityWeight'
        PUZZ_QUIET = 'Quiet'; PUZZ_JSON = 'Json'
    }

    foreach ($name in $envMap.Keys) {
        $val = (Get-Variable -Name "env:$name" -ValueOnly -ErrorAction SilentlyContinue)
        if ($null -eq $val -or "$val" -eq '') { continue }
        $target = $envMap[$name]
        if ($target -eq 'ExcludeDirs') {
            $cfg[$target] = @("$val" -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        }
        elseif ($target -eq 'CaseMode' -or $target -eq 'Color' -or $target -eq 'SortBy') { $cfg[$target] = "$val" }
        elseif ($target -in @('HalfLife','QualityWeight','SessionBonus')) {
            $cfg[$target] = ConvertTo-PzzNumber -Value $val -Kind 'double'
        }
        elseif ($target -in @('MaxScore','KeepDays','VisitWeight','PinBonus','GitBonus','Limit','LockTimeoutMs')) {
            $cfg[$target] = ConvertTo-PzzNumber -Value $val -Kind 'int'
        }
        else { $cfg[$target] = Test-PzzBool $val }
    }

    if ($env:NO_COLOR) { $cfg['Color'] = 'never' }

    # ---- Paths -----------------------------------------------------------
    if (-not $cfg.DataFile) { $cfg['DataFile'] = Join-Path $homeDir '.z' }
    if (-not $cfg.StateDir) { $cfg['StateDir'] = Join-Path $homeDir '.pzz' }

    if ($DbName) {
        $dir = $cfg.StateDir
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
        $cfg['DataFile'] = Join-Path $dir "$DbName.z"
    }

    # ---- CLI overrides (highest precedence) -----------------------------
    if ($Override) {
        foreach ($k in $Override.Keys) { $cfg[$k] = $Override[$k] }
    }

    $script:PzzQuiet = Test-PzzBool $cfg.Quiet

    return $cfg
}

# ============================================================================
# 3. Locking
# ============================================================================
function Lock-PzzDatabase {
    param([hashtable]$Config, [string]$LockName = 'db')

    if (-not $Config) { $Config = Get-PzzConfig }
    $state = $Config.StateDir
    if (-not (Test-Path -LiteralPath $state)) { New-Item -ItemType Directory -Force -Path $state | Out-Null }

    $lockPath = Join-Path $state "$LockName.lock"
    $deadline = (Get-Date).AddMilliseconds($Config.LockTimeoutMs)

    while ($true) {
        try {
            $fs = [System.IO.File]::Open($lockPath, 'Create', 'ReadWrite', 'None')
            $script:PzzLock = @{ Fs = $fs; Path = $lockPath }
            return $true
        }
        catch {
            # ConstrainedLanguage blocks .IO static calls -> fall back to lock-file mutex.
            try {
                New-Item -LiteralPath $lockPath -ItemType File -ErrorAction Stop | Out-Null
                $script:PzzLock = @{ Fs = $null; Path = $lockPath }
                return $true
            }
            catch {
                if (Test-Path -LiteralPath $lockPath) {
                    $item = Get-Item -LiteralPath $lockPath -ErrorAction SilentlyContinue
                    $age  = 0
                    if ($item) { $age = ((Get-Date) - $item.LastWriteTime).TotalSeconds }
                    if ($age -gt ($Config.LockTimeoutMs / 1000) + 5) {
                        Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
                        continue
                    }
                }
                if ((Get-Date) -gt $deadline) {
                    Write-PzzWarn "lock timeout on '$lockPath' (skipping write)"
                    return $false
                }
                Start-Sleep -Milliseconds 60
            }
        }
    }
}

function Unlock-PzzDatabase {
    if (-not $script:PzzLock) { return }
    $h = $script:PzzLock
    $script:PzzLock = $null
    if ($h.Fs) {
        try { $h.Fs.Close() } catch { }
    }
    else {
        try { Remove-Item -LiteralPath $h.Path -Force -ErrorAction SilentlyContinue } catch { }
    }
}

# ============================================================================
# 4. Database I/O
# ============================================================================
function Read-PzzDatabase {
    param([hashtable]$Config, [string]$DataFile)

    if (-not $Config) { $Config = Get-PzzConfig }
    if (-not $DataFile) { $DataFile = $Config.DataFile }
    if (-not (Test-Path -LiteralPath $DataFile)) { return @() }

    $records = @()
    foreach ($line in (Get-Content -LiteralPath $DataFile -ErrorAction SilentlyContinue)) {
        if (-not $line) { continue }
        if ($line.Length -gt 0 -and [int][char]$line[0] -eq 0xFEFF) { $line = $line.Substring(1) }
        $parts = $line -split '\t', 3
        if ($parts.Count -ne 3) { continue }
        $score = 0.0
        if (-not ($parts[0] -match '^-?\d+(\.\d+)?$')) { continue }
        $score = [double]$parts[0]
        $unix  = ConvertTo-PzzNumber -Value $parts[1] -Kind 'long'
        $records += [PSCustomObject]@{
            Score  = $score
            Unix   = $unix
            Path   = $parts[2]
        }
    }
    return $records
}

function Save-PzzDatabase {
    param([Parameter(Mandatory)]$Records, [hashtable]$Config, [string]$DataFile)

    if (-not $Config) { $Config = Get-PzzConfig }
    if (-not $DataFile) { $DataFile = $Config.DataFile }

    $dir = Split-Path -Path $DataFile -Parent
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

    $lines = @($Records | ForEach-Object { '{0}`t{1}`t{2}' -f $_.Score, $_.Unix, $_.Path })
    $tmp = "$DataFile.tmp.$PID"
    try {
        $text = ($lines -join [char]10) + [char]10
        if ($text -match '[^\x00-\x7F]') { Set-Content -LiteralPath $tmp -Value $text -Encoding UTF8 }
        else { Set-Content -LiteralPath $tmp -Value $text -Encoding ASCII }
        Move-Item -LiteralPath $tmp -Destination $DataFile -Force
    }
    catch {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        throw
    }

    if ($Config.SyncZ) {
        $zshFile = Join-Path $env:USERPROFILE '.z'
        if ($zshFile -ne $DataFile) {
            try {
                $text2 = ($lines -join [char]10) + [char]10
                Set-Content -LiteralPath $zshFile -Value $text2 -Encoding ASCII
            }
            catch { Write-PzzWarn "sync to '$zshFile' failed: $_" }
        }
    }
}

# ============================================================================
# 5. Path helpers
# ============================================================================
function Resolve-PzzPath {
    param([string]$Path, [hashtable]$Config)

    if (-not $Config) { $Config = Get-PzzConfig }
    if (-not $Path) { return $null }

    if ($Config.NoResolveSymlinks) {
        try { return [System.IO.Path]::GetFullPath($Path) } catch { return $null }
    }
    $resolved = Resolve-Path -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($resolved) {
        try { return [System.IO.Path]::GetFullPath($resolved.ProviderPath) } catch { return "$resolved" }
    }
    try { return [System.IO.Path]::GetFullPath($Path) } catch { return $null }
}

function Get-PzzHomeRoot {
    $h = $env:HOME
    if (-not $h) { $h = $env:USERPROFILE }
    return "$h".TrimEnd('\', '/')
}

function Get-PzzDisplayPath {
    param([string]$Path, [hashtable]$Config)
    if (-not $Config) { $Config = Get-PzzConfig }
    if (-not $Config.Tilde) { return $Path }

    $root = Get-PzzHomeRoot
    if ($Path -like "$root*") {
        $tail = $Path.Substring($root.Length)
        if ($tail -eq '') { return '~' }
        return '~' + $tail
    }
    return $Path
}

function Test-PzzExcluded {
    param([string]$Path, [hashtable]$Config)
    if (-not $Config.ExcludeDirs -or $Config.ExcludeDirs.Count -eq 0) { return $false }
    $leaf = Split-Path -Path $Path -Leaf
    foreach ($pat in $Config.ExcludeDirs) {
        if ($Path -like $pat) { return $true }
        if ($leaf -like $pat)  { return $true }
    }
    return $false
}

function Get-PzzCommonRoot {
    param([string[]]$Paths)

    $paths = @($Paths | Where-Object { $_ })
    if ($paths.Count -lt 2) { return $null }

    $split = @()
    foreach ($p in $paths) { $split += ,($p.TrimEnd('\','/').Split([char[]]@('\','/'))) }

    $minLen = 9999
    foreach ($s in $split) { if ($s.Count -lt $minLen) { $minLen = $s.Count } }

    $common = @()
    for ($i = 0; $i -lt $minLen; $i++) {
        $seg = $split[0][$i]
        $ok = $true
        foreach ($s in $split) {
            if ("$s[$i]" -ine $seg) { $ok = $false; break }
        }
        if ($ok) { $common += $seg } else { break }
    }

    if ($common.Count -eq 0) { return $null }
    if ($common.Count -eq $split[0].Count) { return $null }

    $root = ($common -join '\')
    if ($root -eq '') { return $null }
    return $root
}

# ============================================================================
# 6. State files (pins, tags, history)
# ============================================================================
function Get-PzzState {
    param([hashtable]$Config, [string]$Name, [string]$Ext = 'json')

    $file = Join-Path $Config.StateDir "$Name.$Ext"
    if (-not (Test-Path -LiteralPath $file)) { return @{} }
    try {
        $raw = Get-Content -LiteralPath $file -Raw
        if (-not $raw) { return @{} }
        if ($Ext -eq 'jsonl') {
            $out = @()
            foreach ($line in ($raw -split [char]10)) {
                if (-not $line) { continue }
                try { $out += ,($line | ConvertFrom-Json) } catch { }
            }
            return $out
        }
        $obj = $raw | ConvertFrom-Json
        $h = @{}
        foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = $p.Value }
        return $h
    }
    catch { return @{} }
}

function Set-PzzState {
    param([hashtable]$Config, [string]$Name, $Data)

    if (-not (Test-Path -LiteralPath $Config.StateDir)) {
        New-Item -ItemType Directory -Force -Path $Config.StateDir | Out-Null
    }
    $file = Join-Path $Config.StateDir "$Name.$(if ($Data -is [array]) { 'jsonl' } else { 'json' })"
    $json = ConvertTo-Json -InputObject $Data -Depth 5 -Compress
    Set-Content -LiteralPath $file -Value $json -Encoding ASCII
}

function Add-PzzHistory {
    param([hashtable]$Config, [string]$Path)

    if (-not $Config) { $Config = Get-PzzConfig }
    $file = Join-Path $Config.StateDir 'history.jsonl'
    $line = '{"path":%22%22}'
    $entry = '{"ts":' + (Get-PzzNowUnix) + ',"path":' + ('"' + $Path.Replace('\','\\').Replace('"','\"') + '")' + '}'
    try {
        Add-Content -LiteralPath $file -Value ('{0}' -f $entry -replace 'REPLACEME', $entry) -ErrorAction Stop
    }
    catch { }
}

function Get-PzzHistoryEntry {
    param([hashtable]$Config, [int]$Index = 0)
    $items = Get-PzzState -Config $Config -Name 'history' -Ext 'jsonl'
    if (-not $items -or $items.Count -eq 0) { return $null }
    $reversed = @($items | ForEach-Object { $_ })
    [array]::Reverse($reversed)
    if ($Index -lt 0 -or $Index -ge $reversed.Count) { return $null }
    return $reversed[$Index]
}

# ============================================================================
# 7. Frecency scoring + matching
# ============================================================================
function Get-PzzFrecency {
    param($Record, [hashtable]$Config, [hashtable]$Pins)

    $raw = [double]$Record.Score
    if ($Pins -and $Pins.ContainsKey($Record.Path)) { $raw += [double]$Config.PinBonus }

    $factor = 1.0
    if ($Config.HalfLife -gt 0) {
        $ageHours = ((Get-PzzNowUnix) - [double]$Record.Unix) / 3600.0
        if ($ageHours -lt 0) { $ageHours = 0 }
        $factor = [double]$Config.HalfLife / ([double]$Config.HalfLife + $ageHours)
    }

    $eff = $raw * $factor
    if ($Config.SessionBonus -and $script:PzzSessionHits.ContainsKey($Record.Path)) {
        $eff = $eff * (1.0 + [double]$Config.SessionBonus)
    }
    return [double]$eff
}

function Get-PzzMatchQuality {
    param([string]$Path, [string]$Query)

    if (-not $Query) { return 0.0 }
    $q = $Query.ToLowerInvariant()
    $p = $Path.ToLowerInvariant()
    $idx = $p.IndexOf($q)
    $quality = 0.0
    if ($idx -ge 0) {
        $quality += 100.0 / (1.0 + $idx)
        $leaf = $p.Split([char[]]@('\','/'))
        if ($leaf[-1] -eq $q) { $quality += 50.0 }
    }
    $depth = ($p.Split([char[]]@('\','/')).Count)
    $quality += (10.0 / ($depth + 1))
    return $quality
}

function ConvertTo-PzzRegex {
    param([string]$Pattern, [switch]$AcrossSeparators)

    $chars = $Pattern.ToCharArray()
    $parts = @()
    foreach ($c in $chars) {
        if ("$c" -match '\s') { continue }
        $parts += [regex]::Escape("$c")
    }
    if ($parts.Count -eq 0) { return '' }

    $gap = '.*?'
    if (-not $AcrossSeparators) { $gap = '[^\\/]*?' }

    return (($parts -join $gap) + '$')
}

function Test-PzzMatch {
    param([string]$Path, [string]$Query, [hashtable]$Config, $Regex)

    if (-not $Query) { return $true }

    switch ($Config.SortBy) { }

    $mode = $Config.MatchMode
    if (-not $mode) { $mode = 'fuzzy' }

    switch ($mode) {
        'exact'     { return ($Path -eq $Query) -or ((Split-Path -Path $Path -Leaf) -eq $Query) }
        'prefix'    { return $Path.StartsWith($Query) }
        'substring' { return $Path -like "*$Query*" }
        'regex'     { if ($Regex) { return $Regex.IsMatch($Path) } return $false }
        default     {
            if ($Regex) { return $Regex.IsMatch($Path) }
            return $Path -like "*$Query*"
        }
    }
}

function Get-PzzCaseFlag {
    param([string]$Query, [hashtable]$Config)
    switch ($Config.CaseMode) {
        'sensitive'    { return $false }
        'insensitive'  { return $true }
        default        { return ($Query -cmatch '[A-Z]') }
    }
}

function Search-PzzDatabase {
    param(
        [string]$Query = '',
        [hashtable]$Config,
        [string]$RestrictRoot = '',
        [switch]$ChildrenOnly,
        [switch]$GitAware
    )

    if (-not $Config) { $Config = Get-PzzConfig }
    $records = Read-PzzDatabase -Config $Config
    if (-not $records) { return @() }

    $pins  = Get-PzzState -Config $Config -Name 'pins'
    $tags  = Get-PzzState -Config $Config -Name 'tags'
    $caseInsensitive = Get-PzzCaseFlag -Query $Query -Config $Config

    $regex = $null
    if ($Query -and ($Config.MatchMode -eq 'fuzzy' -or $Config.MatchMode -eq 'regex')) {
        try {
            $pattern = if ($Config.MatchMode -eq 'regex') { $Query } else { ConvertTo-PzzRegex -Pattern $Query }
            $rx = [regex]::new($pattern)
            if ($caseInsensitive) { $rx = [regex]::new($pattern, 'IgnoreCase') }
            $regex = $rx
        }
        catch { Write-PzzWarn "bad pattern '$Query'" }
    }

    $results = @()
    foreach ($r in $records) {
        if (Test-PzzExcluded -Path $r.Path -Config $Config) { continue }

        if ($RestrictRoot) {
            $root = $RestrictRoot.TrimEnd('\', '/')
            if ($r.Path -ne $root -and $r.Path -notlike "$root\*") { continue }
        }

        if ($ChildrenOnly) {
            $root2 = $RestrictRoot.TrimEnd('\', '/')
            $rel = $r.Path
            if ($rel.StartsWith($root2)) { $rel = $rel.Substring($root2.Length).TrimStart('\','/') }
            if ($rel -eq '') { continue }
            if ($rel.Split([char[]]@('\','/')).Count -gt 1) { continue }
        }

        if (-not (Test-PzzMatch -Path $r.Path -Query $Query -Config $Config -Regex $regex)) { continue }

        $eff = Get-PzzFrecency -Record $r -Config $Config -Pins $pins
        $quality = Get-PzzMatchQuality -Path $r.Path -Query $Query
        $git = $false
        if ($GitAware -and $Config.GitBonus) {
            if (Test-Path -LiteralPath (Join-Path $r.Path '.git')) {
                $git = $true
                $eff += [double]$Config.GitBonus
            }
        }

        $results += [PSCustomObject]@{
            Path    = $r.Path
            Score   = [double]$r.Score
            Unix    = [long]$r.Unix
            Frecency = [double]$eff
            Quality = [double]$quality
            Pin     = $pins.ContainsKey($r.Path)
            Tag     = $(if ($tags.ContainsKey($r.Path)) { $tags[$r.Path] } else { '' })
            Git     = $git
        }
    }

    $sorted = switch ($Config.SortBy) {
        'time'    { $results | Sort-Object -Property @{Expression = 'Unix'; Descending = $true} }
        'path'    { $results | Sort-Object -Property Path }
        'quality' { $results | Sort-Object -Property @{Expression = 'Quality'; Descending = $true}, @{Expression = 'Frecency'; Descending = $true} }
        default   { $results | Sort-Object -Property @{Expression = 'Frecency'; Descending = $true}, @{Expression = 'Unix'; Descending = $true} }
    }

    if ($Config.Limit -gt 0) { $sorted = @($sorted | Select-Object -First $Config.Limit) }
    return @($sorted)
}

# ============================================================================
# 8. Mutation: add / remove / decay / clean / purge
# ============================================================================
function Add-PzzEntry {
    param([string]$Dir, [hashtable]$Config, [hashtable]$Override)

    if (-not $Config) { $Config = Get-PzzConfig }
    $path = Resolve-PzzPath -Path $Dir -Config $Config
    if (-not $path) { Write-PzzWarn "cannot resolve '$Dir'"; return 1 }

    if (Test-PzzExcluded -Path $path -Config $Config) { return 0 }

    if (-not (Lock-PzzDatabase -Config $Config)) { return 1 }
    try {
        $records = Read-PzzDatabase -Config $Config
        $now = Get-PzzNowUnix

        $found = $null
        foreach ($r in $records) { if ($r.Path -eq $path) { $found = $r; break } }

        if ($found) {
            $found.Score = [double]$found.Score + [double]$Config.VisitWeight
            if ($found.Score -gt [double]$Config.MaxScore) { $found.Score = [double]$Config.MaxScore }
            $found.Unix = $now
        }
        else {
            $records += [PSCustomObject]@{ Score = [double]$Config.VisitWeight; Unix = $now; Path = $path }
        }

        if ($Config.KeepDays -gt 0) {
            $cutoff = (Get-PzzNowUnix) - ([int]$Config.KeepDays * 86400)
            $records = @($records | Where-Object { $_.Unix -gt $cutoff })
        }

        Save-PzzDatabase -Records $records -Config $Config
    }
    finally { Unlock-PzzDatabase }

    $script:PzzSessionHits[$path] = $true
    Add-PzzHistory -Config $Config -Path $path
    return 0
}

function Remove-PzzEntry {
    param([string]$Path, [switch]$Recursive, [hashtable]$Config)

    if (-not $Config) { $Config = Get-PzzConfig }
    $canonical = Resolve-PzzPath -Path $Path -Config $Config
    if (-not $canonical) { $canonical = $Path }

    if (-not (Lock-PzzDatabase -Config $Config)) { return 1 }
    try {
        $records = Read-PzzDatabase -Config $Config
        if (-not $records) { Write-PzzWarn 'database is empty'; return 1 }

        $prefix = $canonical.TrimEnd('\','/') + '\'
        $kept = @()
        foreach ($r in $records) {
            if ($r.Path -eq $canonical) { continue }
            if ($Recursive -and ($r.Path -like "$prefix*" -or $r.Path -like "$canonical/*")) { continue }
            $kept += $r
        }

        $removed = $records.Count - $kept.Count
        if ($removed -eq 0) { Write-PzzWarn "no entry for '$Path'"; return 1 }

        Save-PzzDatabase -Records $kept -Config $Config
        Write-PzzOut "removed $removed entr$(if ($removed -eq 1) {'y'} else {'ies'})" -Color 'Yellow' -Config $Config
    }
    finally { Unlock-PzzDatabase }
    return 0
}

function Clear-PzzDeadEntries {
    param([hashtable]$Config)

    if (-not (Lock-PzzDatabase -Config $Config)) { return 1 }
    try {
        $records = Read-PzzDatabase -Config $Config
        $kept = @($records | Where-Object { Test-Path -LiteralPath $_.Path -PathType Container })
        $gone = $records.Count - $kept.Count
        if ($gone -eq 0) { Write-PzzOut 'nothing to clean' -Config $Config; return 0 }
        Save-PzzDatabase -Records $kept -Config $Config
        Write-PzzOut "dropped $gone missing path$(if ($gone -gt 1) {'s'} else {''})" -Color 'Yellow' -Config $Config
    }
    finally { Unlock-PzzDatabase }
    return 0
}

function Write-PzzDecayedDatabase {
    param([hashtable]$Config)

    if ($Config.HalfLife -le 0) { Write-PzzWarn 'half-life must be > 0 to decay in place'; return 1 }
    if (-not (Lock-PzzDatabase -Config $Config)) { return 1 }
    try {
        $records = Read-PzzDatabase -Config $Config
        $now = Get-PzzNowUnix
        $out = @()
        foreach ($r in $records) {
            $ageHours = ($now - [double]$r.Unix) / 3600.0
            if ($ageHours -lt 0) { $ageHours = 0 }
            $factor = [double]$Config.HalfLife / ([double]$Config.HalfLife + $ageHours)
            $newScore = [double]$r.Score * $factor
            if ($newScore -gt [double]$Config.MaxScore) { $newScore = [double]$Config.MaxScore }
            $out += [PSCustomObject]@{ Score = [math]::Round($newScore, 3); Unix = $r.Unix; Path = $r.Path }
        }
        Save-PzzDatabase -Records $out -Config $Config
        Write-PzzOut "decayed $($out.Count) entries (half-life $([double]$Config.HalfLife) h)" -Color 'Green' -Config $Config
    }
    finally { Unlock-PzzDatabase }
    return 0
}

# ============================================================================
# 9. Pins, tags
# ============================================================================
function Set-PzzPin {
    param([string]$Path, [hashtable]$Config, [switch]$Unpin)

    if (-not $Config) { $Config = Get-PzzConfig }
    $canonical = Resolve-PzzPath -Path $Path -Config $Config
    if (-not $canonical) { Write-PzzWarn "cannot resolve '$Path'"; return 1 }

    $pins = Get-PzzState -Config $Config -Name 'pins'
    if ($Unpin) {
        if (-not $pins.ContainsKey($canonical)) { Write-PzzWarn "not pinned: $canonical"; return 1 }
        $pins.Remove($canonical)
        Write-PzzOut "unpinned $canonical" -Color 'Yellow' -Config $Config
    }
    else {
        $pins[$canonical] = Get-PzzNowUnix
        Write-PzzOut "pinned $canonical" -Color 'Green' -Config $Config
    }
    Set-PzzState -Config $Config -Name 'pins' -Data $pins
    return 0
}

function Set-PzzTag {
    param([string]$Path, [string]$Tag, [hashtable]$Config, [switch]$Untag)

    if (-not $Config) { $Config = Get-PzzConfig }
    $canonical = Resolve-PzzPath -Path $Path -Config $Config
    if (-not $canonical) { Write-PzzWarn "cannot resolve '$Path'"; return 1 }

    $tags = Get-PzzState -Config $Config -Name 'tags'
    if ($Untag) {
        if (-not $tags.ContainsKey($canonical)) { Write-PzzWarn "no tag on $canonical"; return 1 }
        $tags.Remove($canonical)
        Write-PzzOut "untagged $canonical" -Color 'Yellow' -Config $Config
    }
    else {
        if (-not $Tag) { Write-PzzWarn '--tag needs a value'; return 1 }
        $tags[$canonical] = $Tag
        Write-PzzOut "tagged $canonical as '$Tag'" -Color 'Green' -Config $Config
    }
    Set-PzzState -Config $Config -Name 'tags' -Data $tags
    return 0
}

# ============================================================================
# 10. Navigation
# ============================================================================
function Invoke-PzzJump {
    param([string]$Target, [hashtable]$Config, [switch]$Echo)

    if (-not $Config) { $Config = Get-PzzConfig }
    if (-not $Target) { return 1 }

    if ($Echo) {
        Write-PzzOut (Get-PzzDisplayPath -Path $Target -Config $Config) -Config $Config
        return 0
    }

    if (-not (Test-Path -LiteralPath $Target -PathType Container)) {
        Write-PzzWarn "'$Target' is not a directory"
        return 1
    }

    Set-Location -LiteralPath $Target
    Add-PzzEntry -Dir $Target -Config $Config | Out-Null
    if ($Config.Echo) { Write-PzzOut (Get-PzzDisplayPath -Path (Get-Location).Path -Config $Config) -Config $Config }
    return 0
}

function Invoke-PzzBack {
    param([hashtable]$Config, [int]$Steps = 1)

    if (-not $Config) { $Config = Get-PzzConfig }
    $hist = Get-PzzHistoryEntry -Config $Config -Index 0
    if (-not $hist) { Write-PzzWarn 'no history yet'; return 1 }

    $current = (Get-Location).Path
    $items = Get-PzzState -Config $Config -Name 'history' -Ext 'jsonl'
    $reversed = @($items)
    [array]::Reverse($reversed)

    $target = $null
    $seenCurrent = $false
    $count = 0
    foreach ($h in $reversed) {
        if (-not $seenCurrent) {
            if ($h.path -eq $current) { $seenCurrent = $true; continue }
            continue
        }
        $target = $h.path
        $count++
        if ($count -ge $Steps) { break }
    }

    if (-not $target) { Write-PzzWarn 'nothing to jump back to'; return 1 }
    return Invoke-PzzJump -Target $target -Config $Config
}

# ============================================================================
# 11. Display
# ============================================================================
function ColorForScore {
    param([hashtable]$Config, [double]$Score)
    if ($Score -ge 100)  { return '32' }
    if ($Score -ge 30)   { return '33' }
    if ($Score -ge 10)   { return '36' }
    return '31'
}

function Show-PzzList {
    param([array]$Items, [hashtable]$Config)

    if (-not $Items -or $Items.Count -eq 0) { Write-PzzWarn 'no matches'; return 1 }

    if ($Config.Json) {
        Write-Output ($Items | ConvertTo-Json -Depth 4 -Compress)
        return 0
    }

    $width = 0
    foreach ($i in $Items) { if ("$([math]::Round($i.Frecency,1))".Length -gt $width) { $width = "$([math]::Round($i.Frecency,1))".Length } }
    if ($width -lt 6) { $width = 6 }

    $root = Get-PzzCommonRoot -Paths @($Items | ForEach-Object { $_.Path })
    if ($root) {
        Write-PzzOut ('common: ' + (Get-PzzDisplayPath -Path $root -Config $Config)) -Color '34' -Config $Config
    }

    foreach ($i in $Items) {
        $scoreStr = "$([math]::Round($i.Frecency,1))"
        while ($scoreStr.Length -lt $width) { $scoreStr = ' ' + $scoreStr }

        $flag = ''
        if ($i.Pin)  { $flag += 'p' }
        if ($i.Git)  { $flag += 'g' }
        if ($i.Tag)  { $flag += "[$($i.Tag)]" }
        if ($flag)   { $flag = ' ' + $flag }

        $display = Get-PzzDisplayPath -Path $i.Path -Config $Config
        $line = "$scoreStr  $display$flag"

        if ($Config.Color -ne 'never' -and $Config.Color -ne 'auto') {
            Write-PzzOut $line -Color (ColorForScore -Config $Config -Score $i.Score) -Config $Config
        }
        elseif ($Config.Color -eq 'auto' -and (Test-PzzAnsi)) {
            Write-PzzOut $line -Color (ColorForScore -Config $Config -Score $i.Score) -Config $Config
        }
        else {
            $plain = $line
            if ($Config.Color -ne 'never') {
                $c = 'Gray'
                if ($i.Score -ge 100) { $c = 'Green' } elseif ($i.Score -ge 30) { $c = 'Yellow' } elseif ($i.Score -ge 10) { $c = 'Cyan' } else { $c = 'Red' }
                Write-Host -ForegroundColor $c $plain
            }
            else { Write-Output $plain }
        }
    }
    return 0
}

function Show-PzzStats {
    param([hashtable]$Config)

    $records = Read-PzzDatabase -Config $Config
    Write-PzzOut 'pzz statistics' -Color '1;34' -Config $Config
    Write-PzzOut "  database : $($Config.DataFile)" -Config $Config
    Write-PzzOut "  entries  : $($records.Count)" -Config $Config
    Write-PzzOut "  pins     : $((Get-PzzState -Config $Config -Name 'pins').Count)" -Config $Config
    Write-PzzOut "  tags     : $((Get-PzzState -Config $Config -Name 'tags').Count)" -Config $Config
    Write-PzzOut "  half-life: $([double]$Config.HalfLife) h   weight: $([int]$Config.VisitWeight)   max: $([int]$Config.MaxScore)" -Config $Config

    if ($records.Count -eq 0) { return 0 }

    $top = @($records | Sort-Object -Property @{Expression = 'Frecency'; Descending = $true}, @{Expression='Score';Descending=$true} | Select-Object -First 10)
    Write-PzzOut '  top 10:' -Config $Config
    foreach ($r in $records) {
        $r | Add-Member -NotePropertyName Frecency -NotePropertyValue (Get-PzzFrecency -Record $r -Config $Config -Pins (Get-PzzState -Config $Config -Name 'pins')) -ErrorAction SilentlyContinue
    }
    $top = @($records | Sort-Object -Property @{Expression = 'Frecency'; Descending = $true} | Select-Object -First 10)
    foreach ($r in $top) {
        Write-PzzOut ('    ' + ('{0,8:N1}  {1}' -f $r.Frecency, (Get-PzzDisplayPath -Path $r.Path -Config $Config))) -Config $Config
    }
    return 0
}

# ============================================================================
# 12. Import / export
# ============================================================================
function Export-PzzDatabase {
    param([hashtable]$Config, [string]$OutFile)

    $records = Read-PzzDatabase -Config $Config
    $payload = [PSCustomObject]@{
        version  = $script:PzzVersion
        exported = (Get-Date).ToUniversalTime().ToString('o')
        database = $Config.DataFile
        records  = @($records | ForEach-Object { [PSCustomObject]@{ score = $_.Score; unix = $_.Unix; path = $_.Path } })
    }
    $json = ConvertTo-Json -InputObject $payload -Depth 4
    if ($OutFile) { Set-Content -LiteralPath $OutFile -Value $json -Encoding ASCII; Write-PzzOut "wrote $OutFile" -Color 'Green' -Config $Config }
    else { Write-Output $json }
    return 0
}

function Import-PzzDatabase {
    param([hashtable]$Config, [string]$InFile, [switch]$Merge)

    if (-not (Test-Path -LiteralPath $InFile)) { Write-PzzWarn "no such file: $InFile"; return 1 }
    $raw = Get-Content -LiteralPath $InFile -Raw

    $incoming = @()
    if ($raw -match '^\s*\{') {
        try {
            $obj = $raw | ConvertFrom-Json
            foreach ($r in $obj.records) { $incoming += [PSCustomObject]@{ Score=[double]$r.score; Unix=[long]$r.unix; Path=$r.path } }
        }
        catch { Write-PzzWarn 'invalid JSON import file'; return 1 }
    }
    else {
        foreach ($line in ($raw -split [char]10)) {
            if (-not $line) { continue }
            $parts = $line -split '\t', 3
            if ($parts.Count -ne 3) { continue }
            $incoming += [PSCustomObject]@{ Score=[double]$parts[0]; Unix=[long]$parts[1]; Path=$parts[2] }
        }
    }

    if (-not $incoming) { Write-PzzWarn 'nothing to import'; return 1 }

    if (-not (Lock-PzzDatabase -Config $Config)) { return 1 }
    try {
        $records = @()
        if ($Merge) { $records = Read-PzzDatabase -Config $Config }

        $index = @{}
        foreach ($r in $records) { $index[$r.Path] = $r }

        foreach ($r in $incoming) {
            if ($index.ContainsKey($r.Path)) {
                $cur = $index[$r.Path]
                if ($r.Score -gt $cur.Score) { $cur.Score = $r.Score }
                if ($r.Unix -gt $cur.Unix)   { $cur.Unix = $r.Unix }
            }
            else {
                $copy = [PSCustomObject]@{ Score = $r.Score; Unix = $r.Unix; Path = $r.Path }
                $records += $copy
                $index[$r.Path] = $copy
            }
        }
        Save-PzzDatabase -Records $records -Config $Config
        Write-PzzOut "imported $($incoming.Count) entries" -Color 'Green' -Config $Config
    }
    finally { Unlock-PzzDatabase }
    return 0
}

# ============================================================================
# 13. Argument parsing + main dispatcher
# ============================================================================
$script:PzzValueFlags = @('exclude','sort','limit','top','case','half-life','visit-weight',
                          'max-score','keep-days','pin-bonus','git-bonus','session-bonus',
                          'weight','db','tag','untag','export','import','import-z','color',
                          'steps','back','state-dir')

function Get-PzzHelp {
    @"
pzz $script:PzzVersion - frecency directory jumping (port of agkozak/zsh-z)

USAGE
    pzz [flags] [query]          jump to the best frecency match
    z  <query>                   same (alias)
    zz                           jump to the most recently visited directory

MATCHING
    -r            rank only (no fuzzy gaps between characters)
    -t            sort by time instead of frecency
    -i            force case-insensitive   --case auto|sensitive|insensitive
    --exact       exact path or leaf match      --prefix  path starts with query
    --substring   plain contains                --regex   raw regular expression
    -c            restrict to current directory subtree
    -j            direct children of current directory only
    --exclude GLOB  extra exclusion glob (repeatable)
    --sort score|time|path|quality
    --limit N     cap number of results
    --git-aware   add GitBonus to directories containing .git
    --session     boost paths visited in this session

OUTPUT
    -l            list matches (or all entries)
    -e            echo the target, do not change directory
    --json        machine-readable JSON for -l / --export
    --stats       statistics
    --no-color    disable colour        --color never|always|auto
    --quiet       suppress messages     --tilde / --no-tilde
    --pick N      choose the Nth match instead of the best

DATABASE
    -a            add current directory
    -x [path]     remove an entry (defaults to best match / current dir)
    -xR [path]    remove entry and everything under it
    --clean       drop entries whose path no longer exists
    --purge       drop entries older than --keep-days N
    --decay       rewrite scores with the current half-life applied
    --export [f]  write JSON (to file or stdout)
    --import f    read JSON or zsh-z TSV (--import-z)
    --db NAME     use a named database in the state directory
    --sync-z      also mirror writes to ~/.z

NAVIGATION
    -b [N] or -   jump back N steps through history
    --pin [q]     pin a path (extra weight); --unpin [q], --pins to list
    --tag TAG [q] tag a path; --untag [q], --tags to list

CONFIG
    --config      show the effective configuration
    --half-life H, --visit-weight N, --max-score N, --keep-days N, --pin-bonus N, --git-bonus N
    --state-dir DIR, --version, --help
    JSON file ~/.pzz.json, environment variables PUZZ_* (env wins over JSON,
    flags win over both).

EXAMPLES
    pzz src            jump to the best match for 'src'
    pzz xg             fuzzy: 'x...g' in path order
    pzz -l projects    list all matches for 'projects'
    pzz -r -t docs     rank, sorted by time
    pzz -c test        search only inside the current subtree
    pzz -e code        print the path, do not cd
    pzz --pin src      permanently boost src
    pzz -              go back where you came from
"@
}

function Invoke-PzzCommand {
    [CmdletBinding()]
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Tokens)

    if (-not $Tokens) { $Tokens = @() }

    $Opt   = @{}
    $Flags = @{}
    $QueryParts = @()

    for ($i = 0; $i -lt $Tokens.Count; $i++) {
        $t = $Tokens[$i]
        if ($null -eq $t) { continue }

        if ($t -eq '-') { $QueryParts += '-'; continue }
        if ($t -notmatch '^-') { $QueryParts += $t; continue }

        $name = $t.TrimStart('-')
        if ($name -eq 'xR' -or $name -eq 'x-r') { $name = 'xR' }
        if ($name -eq 'h' -or $name -eq 'help') { $name = 'help' }
        if ($name -eq 'e') { $name = 'echo' }
        if ($name -eq 'b') { $name = 'back' }
        if ($name -eq 'no-tilde') { $name = 'tilde'; $Flags['tildeOff'] = $true }

        if ($name -match '^(r|t|l|c|j|i|a|A|v|s|x|xR|e|b)$') {
            $Flags[$name] = $true
            continue
        }

        $key = $name
        if ($script:PzzValueFlags -contains $key) {
            if ($i + 1 -lt $Tokens.Count -and $Tokens[$i + 1] -notmatch '^-') {
                $Opt[$key] = $Tokens[$i + 1]
                $i++
            }
            else {
                $Opt[$key] = ''
            }
            $Flags[$key] = $true
            continue
        }

        if ($key -match '^(no-color|no-tilde|no-verify|json|quiet|stats|pick|pin|unpin|pins|tags|untag|tag|clean|purge|decay|export|import|import-z|config|version|help|git-aware|session|exact|prefix|substring|regex|sync-z|steps|back|dry-run|resolve|tilde|add|delete)$') {
            $Flags[$key] = $true
            continue
        }

        Write-PzzWarn "unknown flag '$t' (see --help)"
        return 1
    }

    $query = ($QueryParts -join ' ').Trim()
    if ($query -eq '-') { $Flags['back'] = $true; $query = '' }

    # Resolve config with CLI overrides
    $override = @{}
    if ($Opt.case)         { $override['CaseMode'] = $Opt.case }
    if ($Flags.i)          { $override['CaseMode'] = 'insensitive' }
    if ($Opt.sort)         { $override['SortBy'] = $Opt.sort }
    if ($Opt.limit)        { $override['Limit'] = ConvertTo-PzzNumber -Value $Opt.limit -Kind 'int' }
    if ($Opt.top)          { $override['Limit'] = ConvertTo-PzzNumber -Value $Opt.top -Kind 'int' }
    if ($Opt.'half-life')  { $override['HalfLife'] = ConvertTo-PzzNumber -Value $Opt.'half-life' -Kind 'double' }
    if ($Opt.'visit-weight') { $override['VisitWeight'] = ConvertTo-PzzNumber -Value $Opt.'visit-weight' -Kind 'int' }
    if ($Opt.'max-score')  { $override['MaxScore'] = ConvertTo-PzzNumber -Value $Opt.'max-score' -Kind 'int' }
    if ($Opt.'keep-days')  { $override['KeepDays'] = ConvertTo-PzzNumber -Value $Opt.'keep-days' -Kind 'int' }
    if ($Opt.'pin-bonus')  { $override['PinBonus'] = ConvertTo-PzzNumber -Value $Opt.'pin-bonus' -Kind 'int' }
    if ($Opt.'git-bonus')  { $override['GitBonus'] = ConvertTo-PzzNumber -Value $Opt.'git-bonus' -Kind 'int' }
    if ($Opt.'session-bonus') { $override['SessionBonus'] = ConvertTo-PzzNumber -Value $Opt.'session-bonus' -Kind 'double' }
    if ($Opt.'session-bonus' -or $Flags.session) { if (-not $Opt.'session-bonus') { $override['SessionBonus'] = 0.5 } }
    if ($Opt.color)        { $override['Color'] = $Opt.color }
    if ($Flags.'no-color') { $override['Color'] = 'never' }
    if ($Flags.quiet)      { $override['Quiet'] = $true }
    if ($Flags.json)       { $override['Json'] = $true }
    if ($Flags.'no-tilde' -or $Flags.tildeOff) { $override['Tilde'] = $false }
    if ($Flags.tilde)      { $override['Tilde'] = $true }
    if ($Opt.'state-dir')  { $override['StateDir'] = $Opt.'state-dir' }
    if ($Flags.resolve)    { $override['NoResolveSymlinks'] = $false }
    if ($Flags.echo)       { $override['Echo'] = $true }

    $mode = 'fuzzy'
    if ($Flags.r)   { $mode = 'rank' }
    if ($Flags.exact)    { $mode = 'exact' }
    if ($Flags.prefix)   { $mode = 'prefix' }
    if ($Flags.substring){ $mode = 'substring' }
    if ($Flags.regex)    { $mode = 'regex' }
    $override['MatchMode'] = $mode

    $config = Get-PzzConfig -Override $override -DbName ([string]$Opt.db)
    $config['MatchMode'] = $mode

    if ($Opt.exclude) {
        $extra = @("$($Opt.exclude)" -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $config['ExcludeDirs'] = @($config.ExcludeDirs) + $extra
    }

    if ($Flags.help)   { Write-PzzOut (Get-PzzHelp) -Config $config; return 0 }
    if ($Flags.version){ Write-PzzOut "pzz $script:PzzVersion" -Config $config; return 0 }
    if ($Flags.config) {
        $show = [PSCustomObject]@{
            DataFile = $config.DataFile; ConfigFile = $config.ConfigFile; StateDir = $config.StateDir
            CaseMode = $config.CaseMode; MaxScore = $config.MaxScore; KeepDays = $config.KeepDays
            VisitWeight = $config.VisitWeight; HalfLife = $config.HalfLife; PinBonus = $config.PinBonus
            GitBonus = $config.GitBonus; SessionBonus = $config.SessionBonus; SortBy = $config.SortBy
            Limit = $config.Limit; Tilde = $config.Tilde; Echo = $config.Echo; Color = $config.Color
            MatchMode = $config.MatchMode; SyncZ = $config.SyncZ; TrackPrompt = $config.TrackPrompt
        }
        Write-Output ($show | ConvertTo-Json -Depth 3)
        return 0
    }

    # ---- Maintenance ------------------------------------------------
    if ($Flags.clean)  { return Clear-PzzDeadEntries -Config $config }
    if ($Flags.purge)  {
        if (-not $config.KeepDays) { Write-PzzWarn '--purge needs --keep-days N'; return 1 }
        $records = Read-PzzDatabase -Config $config
        $cutoff = (Get-PzzNowUnix) - ([int]$config.KeepDays * 86400)
        $kept = @($records | Where-Object { $_.Unix -gt $cutoff })
        $dropped = $records.Count - $kept.Count
        if ($dropped -eq 0) { Write-PzzOut 'nothing to purge' -Config $config; return 0 }
        if (-not (Lock-PzzDatabase -Config $config)) { return 1 }
        try { Save-PzzDatabase -Records $kept -Config $config } finally { Unlock-PzzDatabase }
        Write-PzzOut "purged $dropped entries older than $([int]$config.KeepDays) days" -Color 'Yellow' -Config $config
        return 0
    }
    if ($Flags.decay)  { return Write-PzzDecayedDatabase -Config $config }
    if ($Flags.export) { return Export-PzzDatabase -Config $config -OutFile ([string]$Opt.export) }
    if ($Flags.import) { return Import-PzzDatabase -Config $config -InFile ([string]$Opt.import) -Merge $true }
    if ($Flags.'import-z') { return Import-PzzDatabase -Config $config -InFile ([string]$Opt.'import-z') -Merge $true }

    # ---- Pins / tags ------------------------------------------------
    if ($Flags.pins) {
        $pins = Get-PzzState -Config $config -Name 'pins'
        if ($pins.Count -eq 0) { Write-PzzOut 'no pins' -Config $config; return 0 }
        foreach ($k in $pins.Keys) { Write-PzzOut "p  $(Get-PzzDisplayPath -Path $k -Config $config)" -Color 'Green' -Config $config }
        return 0
    }
    if ($Flags.tags) {
        $tags = Get-PzzState -Config $config -Name 'tags'
        if ($tags.Count -eq 0) { Write-PzzOut 'no tags' -Config $config; return 0 }
        foreach ($k in $tags.Keys) { Write-PzzOut "$(Get-PzzDisplayPath -Path $k -Config $config)  [$($tags[$k])]" -Color 'Green' -Config $config }
        return 0
    }
    if ($Flags.pin -or $Flags.unpin) {
        $target = $query
        if (-not $target) { $target = (Get-Location).Path }
        if (-not (Test-Path -LiteralPath $target -PathType Container)) {
            $m = Search-PzzDatabase -Query $query -Config $config
            if ($m.Count -gt 0) { $target = $m[0].Path }
        }
        return Set-PzzPin -Path $target -Config $config -Unpin:$Flags.unpin
    }
    if ($Flags.tag -or $Flags.untag) {
        $tagVal = [string]$Opt.tag
        if (-not $tagVal) { $tagVal = [string]$Opt.untag }
        $target = $query
        if (-not $target) { $target = (Get-Location).Path }
        return Set-PzzTag -Path $target -Tag $tagVal -Config $config -Untag:$Flags.untag
    }

    # ---- History ----------------------------------------------------
    if ($Flags.stats) { return Show-PzzStats -Config $config }

    if ($Flags.back) {
        $steps = 1
        if ($Opt.steps) { $steps = ConvertTo-PzzNumber -Value $Opt.steps -Kind 'int' -Default 1 }
        if ($Opt.back)  { $steps = ConvertTo-PzzNumber -Value $Opt.back -Kind 'int' -Default 1 }
        return Invoke-PzzBack -Config $config -Steps $steps
    }

    # ---- Add ----------------------------------------------------------
    if ($Flags.a -or $Flags.add) {
        $dir = (Get-Location).Path
        if ($Flags.add) { $dir = $query }
        $rc = Add-PzzEntry -Dir $dir -Config $config
        if ($Flags.A -and $rc -eq 0) { Invoke-PzzJump -Target $dir -Config $config | Out-Null }
        return $rc
    }

    # ---- Remove -------------------------------------------------------
    if ($Flags.x -or $Flags.xR -or $Flags.delete) {
        $target = $query
        if (-not $target) { $target = (Get-Location).Path }
        if (-not (Test-Path -LiteralPath $target)) {
            $m = Search-PzzDatabase -Query $query -Config $config
            if ($m.Count -gt 0) { $target = $m[0].Path }
        }
        return Remove-PzzEntry -Path $target -Recursive:($Flags.xR) -Config $config
    }

    # ---- Search -------------------------------------------------------
    $restrict = ''
    if ($Flags.c -or $Flags.j) { $restrict = (Get-Location).Path }

    $results = Search-PzzDatabase -Query $query -Config $config -RestrictRoot $restrict -ChildrenOnly:$Flags.j -GitAware:$Flags.'git-aware'

    if (-not $results -or $results.Count -eq 0) {
        Write-PzzWarn "no match for '$query'"
        return 1
    }

    $index = 0
    if ($Opt.pick) {
        $pick = ConvertTo-PzzNumber -Value $Opt.pick -Kind 'int' -Default 1
        $index = $pick - 1
        if ($index -lt 0 -or $index -ge $results.Count) { Write-PzzWarn "--pick out of range"; return 1 }
    }
    $best = $results[$index]

    if ($Flags.l) { return Show-PzzList -Items $results -Config $config }

    $echoMode = $config.Echo -or $Flags.echo
    return Invoke-PzzJump -Target $best.Path -Config $config -Echo:$echoMode
}

# ============================================================================
# 14. Session tracking + tab completion
# ============================================================================
function Enable-PzzSessionTracking {
    param([hashtable]$Config)

    if (-not $Config) { $Config = Get-PzzConfig }
    if ($script:PzzTrackingOn) { return }

    $script:PzzSavedPrompt = (Get-Command -Name prompt -ErrorAction SilentlyContinue)
    $script:PzzTrackConfig = $Config

    Set-Variable -Name PzzTrackConfig -Value $Config -Scope Script -Force
    $script:PzzTrackingOn = $true

    function global:prompt {
        try {
            $cfg = $script:PzzTrackConfig
            if ($cfg) {
                $pwd = (Get-Location).Path
                if ($script:PzzLastPromptPath -ne $pwd) {
                    Add-PzzEntry -Dir $pwd -Config $cfg | Out-Null
                    Set-Variable -Name PzzLastPromptPath -Value $pwd -Scope Script -Force
                }
            }
        }
        catch { }

        $orig = $script:PzzSavedPrompt
        if ($orig) { return & $orig }
        return "PS $($LASTEXITCODE)> "
    }
}

function Disable-PzzSessionTracking {
    if (-not $script:PzzTrackingOn) { return }
    $orig = $script:PzzSavedPrompt
    if ($orig -and $orig.CommandType -eq 'Function') {
        Set-Item -Path Function:\prompt -Value $orig.Definition
    }
    $script:PzzTrackingOn = $false
}

function Register-PzzCompletion {
    param([string[]]$Names = @('pzz', 'z', 'zz'))

    $block = {
        param($wordToComplete, $commandAst, $cursorPosition)
        try {
            $cfg = Get-PzzConfig
            $records = Read-PzzDatabase -Config $cfg
            if (-not $records) { return }
            $word = "$wordToComplete".ToLowerInvariant()
            $hits = @()
            foreach ($r in $records) {
                if (-not $word -or $r.Path.ToLowerInvariant().Contains($word)) { $hits += $r }
            }
            $hits = @($hits | Sort-Object -Property @{Expression='Score';Descending=$true} | Select-Object -First 20)
            foreach ($h in $hits) {
                $value = "'" + $h.Path.Replace("'", "''") + "'"
                try {
                    [System.Management.Automation.CompletionResult]::new($value, $h.Path, 'ParameterValue', "score $([math]::Round($h.Score,1))")
                }
                catch { Write-Output $value }
            }
        }
        catch { }
    }

    foreach ($n in $Names) {
        try { Register-ArgumentCompleter -CommandName $n -ParameterName Tokens -ScriptBlock $block } catch { }
    }
}

# ============================================================================
# 15. Installer
# ============================================================================
function Install-Pzz {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Destination = (Join-Path $env:LOCALAPPDATA 'pzz\pzz.ps1'),
        [switch]$NoProfile,
        [switch]$WriteConfig
    )

    $source = $PSScriptRoot
    if (-not $source -and $MyInvocation.MyCommand.Path) { $source = Split-Path -Path $MyInvocation.MyCommand.Path -Parent }

    if ($PSCmdlet.ShouldProcess($Destination, 'install pzz')) {
        $dir = Split-Path -Path $Destination -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

        Copy-Item -LiteralPath (Join-Path $source 'pzz.ps1') -Destination $Destination -Force
        Write-PzzOut "installed module to $Destination" -Color 'Green'

        if ($WriteConfig) {
            $cfgPath = Join-Path $env:USERPROFILE '.pzz.json'
            if (-not (Test-Path -LiteralPath $cfgPath)) {
                $defaults = [PSCustomObject]@{ halfLife = 72; visitWeight = 10; maxScore = 20000; gitBonus = 50; sortby = 'score' }
                Set-Content -LiteralPath $cfgPath -Value (ConvertTo-Json $defaults -Depth 3) -Encoding ASCII
                Write-PzzOut "wrote default config $cfgPath" -Color 'Green'
            }
        }

        if (-not $NoProfile) {
            $profilePath = $PROFILE.CurrentUserAllHosts
            if (-not $profilePath) { $profilePath = $PROFILE }
            $line = "`$PZZ_HOME = '$(Split-Path -Path $Destination -Parent)'; . '$Destination'; Register-PzzCompletion; Enable-PzzSessionTracking"
            if ((Test-Path -LiteralPath $profilePath) -and ((Get-Content -LiteralPath $profilePath -Raw) -match 'pzz')) {
                Write-PzzOut 'profile already bootstraps pzz - skipped' -Color 'Yellow'
            }
            else {
                if (-not (Test-Path -LiteralPath $profilePath)) {
                    $pdir = Split-Path -Path $profilePath -Parent
                    if ($pdir -and -not (Test-Path -LiteralPath $pdir)) { New-Item -ItemType Directory -Force -Path $pdir | Out-Null }
                }
                Add-Content -LiteralPath $profilePath -Value $line
                Write-PzzOut "appended bootstrap to $profilePath" -Color 'Green'
            }
        }
    }
    return 0
}

# ============================================================================
# 16. Aliases
# ============================================================================
if ($MyInvocation.MyCommand.Path -or $PSScriptRoot) {
    $script:PzzCfg = Get-PzzConfig
    if ($script:PzzCfg.CmdName) { Set-Alias -Name $script:PzzCfg.CmdName -Value Invoke-PzzCommand -Scope Global -Force }
    Set-Alias -Name z  -Value Invoke-PzzCommand -Scope Global -Force
    Set-Alias -Name zz -Value { Invoke-PzzCommand -t } -Scope Global -Force
    if ($script:PzzCfg.TrackPrompt) { Enable-PzzSessionTracking -Config $script:PzzCfg }
    Register-PzzCompletion
}
