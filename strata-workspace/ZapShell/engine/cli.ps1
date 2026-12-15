# ZapShell :: cli.ps1
# `zap` — the single control point. Everything the engine can do is reachable from this one
# verb: list/inspect plugins, turn them on and off, edit config, rewire keybindings, switch
# themes, benchmark, diagnose, reload, install. The CLI writes the one config file the engine
# reads, so there is exactly one source of truth.

function zap {
    param(
        [Parameter(Position = 0)][string]$Verb = 'status',
        [Parameter(Position = 1)][string]$Arg1,
        [Parameter(Position = 2)][string]$Arg2,
        [switch]$Json
    )

    if (-not $global:Zap.Config) { ZapConfigLoad }

    switch ($Verb) {
        'status'   { ZapCliStatus; break }
        'list'     { ZapCliList $Arg1; break }
        'info'     { ZapCliInfo $Arg1; break }
        'on'       { ZapCliEnable $Arg1; break }
        'off'      { ZapCliDisable $Arg1; break }
        'use'      { ZapCliUse $Arg1; break }
        'get'      { ZapCliGet $Arg1; break }
        'set'      { ZapCliSet $Arg1 $Arg2; break }
        'keys'     { ZapCliKeys; break }
        'theme'    { ZapCliTheme $Arg1; break }
        'segments' { ZapCliSegments; break }
        'bench'    { ZapCliBench; break }
        'doctor'   { ZapCliDoctor; break }
        'reload'   { ZapCliReload; break }
        'cache'    { ZapCliCache $Arg1; break }
        'history'  { ZapCliHistory $Arg1; break }
        'stats'    { ZapCliStats; break }
        'config'   { ZapCliConfigPath; break }
        'edit'     { ZapCliEdit; break }
        'install'  { ZapCliInstall $Arg1; break }
        'test'     { ZapCliTest $Arg1; break }
        'help'     { ZapCliHelp; break }
        default    { ZapLog error "unknown verb: $Verb" 'cli'; ZapCliHelp }
    }
}

function ZapCliStatus {
    $mode = ZapGet mode
    $loaded = @(ZapLoadedPlugins)
    $manifest = ZapBuildManifest

    $hookCount = 0
    foreach ($h in $global:Zap.Hooks.Values) { $hookCount += @($h).Count }

    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add((ZapRow 'engine' ("{0}  ({1} mode)" -f $global:ZapVersion, $mode)))
    [void]$lines.Add((ZapRow 'root' $global:Zap.Root))
    [void]$lines.Add((ZapRow 'config' (ZapConfigPath)))
    [void]$lines.Add((ZapRow 'plugins' ("{0} known / {1} active / {2} lazy stubs" -f $manifest.Count, $loaded.Count, @($global:Zap.Stubs).Count)))
    [void]$lines.Add((ZapRow 'theme' (ZapGet theme)))
    [void]$lines.Add((ZapRow 'startup' ("{0} ms (budget {1} ms)" -f $global:Zap.Stats.phases.total_ms, (ZapGet startup_budget_ms))))
    [void]$lines.Add((ZapRow 'hooks' ("{0} hooks, {1} calls" -f $hookCount, $global:Zap.Stats.hook_calls)))
    [void]$lines.Add((ZapRow 'completions' $global:Zap.Completions.Count))
    [void]$lines.Add((ZapRow 'keys' $global:Zap.Keys.Count))
    [void]$lines.Add((ZapRow 'cache' ("hits {0} / misses {1}" -f $global:Zap.Stats.cache_hits, $global:Zap.Stats.cache_misses)))
    $on = @($global:Zap.Features.Keys | Where-Object { $global:Zap.Features[$_] })
    [void]$lines.Add((ZapRow 'features' ($on -join ', ')))

    Write-Host (ZapPanel 'zap status' $lines)
}

function ZapCliList {
    param([string]$Filter)

    $rows = New-Object System.Collections.ArrayList
    foreach ($p in ZapBuildManifest) {
        if ($Filter -and $p.name -notlike "*$Filter*" -and (($p.tags -join ' ') -notlike "*$Filter*")) { continue }

        $state = 'lazy'
        $rec = $global:Zap.State[$p.name]
        if ($rec -and $rec.active) { $state = 'active' }
        elseif (-not (ZapPluginEnabled $p)) { $state = 'disabled' }

        [void]$rows.Add([pscustomobject]@{
            name     = $p.name
            tier     = $p.tier
            state    = $state
            ms       = $p.budget
            commands = ($p.commands -join ' ')
            summary  = $p.summary
        })
    }
    Write-Host (ZapTable ($rows | Sort-Object -Property tier, name) @('name', 'tier', 'state', 'ms', 'commands', 'summary'))
}

function ZapCliInfo {
    param([string]$Name)

    $p = ZapPluginInfo $Name
    if (-not $p) { Write-Host "no plugin named $Name"; return }

    $rec = $global:Zap.State[$p.name]
    $state = if ($rec -and $rec.active) { 'active' } else { 'idle' }

    $lines = New-Object System.Collections.ArrayList
    [void]$lines.Add((ZapRow 'name' ("{0} [{1}]" -f $p.name, $p.tier)))
    [void]$lines.Add((ZapRow 'summary' $p.summary))
    [void]$lines.Add((ZapRow 'tags' ($p.tags -join ', ')))
    [void]$lines.Add((ZapRow 'commands' ($p.commands -join ', ')))
    [void]$lines.Add((ZapRow 'triggers' ($p.triggers -join ', ')))
    [void]$lines.Add((ZapRow 'hooks' ($p.hooks -join ', ')))
    [void]$lines.Add((ZapRow 'needs' ($p.needs -join ', ')))
    [void]$lines.Add((ZapRow 'budget' ("{0} ms declared / {1} ms measured" -f $p.budget, $global:Zap.Stats.per_plugin[$p.name])))
    [void]$lines.Add((ZapRow 'state' $state))
    [void]$lines.Add((ZapRow 'file' $p.file))
    Write-Host (ZapPanel ("plugin: " + $p.name) $lines)
}

function ZapCliEnable {
    param([string]$Name)
    if (-not $Name) { Write-Host 'usage: zap on <plugin>'; return }

    $disabled = @((ZapGet disabled) | Where-Object { $_ -ne $Name })
    ZapSet 'disabled' $disabled -Save

    if (Activate-ZapPlugin $Name 'cli') { Write-Host ("enabled and activated: {0}" -f $Name) }
    else { Write-Host ("enabled, activation blocked (tier/mode/needs): {0}" -f $Name) }
}

function ZapCliDisable {
    param([string]$Name)
    if (-not $Name) { Write-Host 'usage: zap off <plugin>'; return }

    Deactivate-ZapPlugin $Name | Out-Null
    ZapSet 'disabled' (@((ZapGet disabled)) + $Name) -Save
    Write-Host ("disabled: {0}" -f $Name)
}

function ZapCliUse {
    param([string]$Name)
    if (-not $Name) { Write-Host 'usage: zap use <plugin|command>'; return }

    $p = ZapPluginInfo $Name
    if (-not $p) { $p = ZapBuildManifest | Where-Object { $_.commands -contains $Name } | Select-Object -First 1 }
    if (-not $p) { Write-Host "no plugin or command named $Name"; return }

    if (Activate-ZapPlugin $p.name 'manual') { Write-Host ("activated: {0}" -f $p.name) }
    else { Write-Host ("could not activate: {0}" -f $p.name) }
}

function ZapCliGet {
    param([string]$Path)
    if (-not $Path) { Write-Host (ZapJson $global:Zap.Config 10); return }
    Write-Host ([string](ZapGet $Path))
}

function ZapCliSet {
    param([string]$Path, [string]$Value)
    if (-not $Path) { Write-Host 'usage: zap set <path> <value>'; return }

    $typed = $Value
    if ($Value -eq '$true') { $typed = $true }
    elseif ($Value -eq '$false') { $typed = $false }
    elseif ($Value -match '^\d+$') { $typed = [int]$Value }
    elseif ($Value -match '^\d+\.\d+$') { $typed = [double]$Value }
    elseif ($Value -match '^@(.+)$') { $typed = ($matches[1] -split ',') | ForEach-Object { $_.Trim() } }

    ZapSet $Path $typed -Save | Out-Null
    Write-Host ("{0} = {1}" -f $Path, ((($typed | Out-String).Trim())))
}

function ZapCliKeys {
    Write-Host (ZapTable (ZapKeyMap) @('chord', 'kind', 'owner', 'desc'))
    $conflicts = ZapKeyConflictCheck
    if ($conflicts) {
        Write-Host 'conflicts:'
        foreach ($c in $conflicts) { Write-Host ("  {0} : {1} vs {2}" -f $c.chord, $c.first, $c.second) }
    }
}

function ZapCliSegments {
    Write-Host (ZapTable ($global:Zap.Segments | Sort-Object -Property order) @('order', 'name', 'owner'))
}

function ZapCliTheme {
    param([string]$Name)

    if (-not $Name) {
        $themes = @(Get-ChildItem -Path $global:Zap.ThemeDir -Filter '*.theme.ps1' -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName })
        $rows = $themes | ForEach-Object { [pscustomobject]@{ theme = $_; active = [bool]($_ -eq (ZapGet theme)) } }
        Write-Host (ZapTable $rows @('theme', 'active'))
        return
    }

    $meta = ZapApplyTheme $Name
    if ($meta) { Write-Host ("theme applied: {0}" -f $Name) }
}

function ZapCliBench {
    Write-Host (ZapTable (ZapBench) @('op', 'iterations', 'total_ms', 'per_call_ms'))
    Write-Host ''
    Write-Host 'startup:'
    Write-Host (ZapTable (ZapStartupReport) @('phase', 'plugin', 'ms'))
}

function ZapCliDoctor {
    $issues = New-Object System.Collections.ArrayList

    if (-not (ZapHasFeature CanWriteCache)) { [void]$issues.Add('cache directory is not writable') }
    if (-not (ZapHasFeature PSReadLine)) { [void]$issues.Add('PSReadLine unavailable: keybindings and completions disabled') }

    foreach ($p in ZapBuildManifest) {
        if (-not $p.name) { [void]$issues.Add('plugin missing metadata: ' + $p.file) }
        if (-not $p.tier) { [void]$issues.Add('plugin missing tier: ' + $p.file) }
        if ($p.tier -eq 'lite' -and [int]$p.budget -gt 3) { [void]$issues.Add("lite plugin over budget: $($p.name) ($($p.budget)ms)") }
        foreach ($need in $p.needs) {
            if (-not (ZapHasFeature $need)) { [void]$issues.Add("missing feature for $($p.name): $need") }
        }
    }

    foreach ($c in ZapKeyConflictCheck) { [void]$issues.Add("key conflict: $($c.chord) ($($c.first) vs $($c.second))") }

    foreach ($s in $global:Zap.Stats.per_plugin.GetEnumerator()) {
        if ($s.Value -gt 25) { [void]$issues.Add("slow plugin: $($s.Key) ($($s.Value) ms)") }
    }

    if (-not $issues) { Write-Host 'doctor: clean'; return }
    Write-Host (ZapPanel 'doctor' ($issues | ForEach-Object { $_ }))
}

function ZapCliReload {
    $names = @($global:Zap.State.Values | Where-Object { $_.active } | ForEach-Object { $_.name })
    foreach ($n in $names) { Deactivate-ZapPlugin $n | Out-Null }

    ZapConfigLoad
    ZapBuildManifest -Force | Out-Null
    ZapBootPlugins 'reload'
    Write-Host ("reloaded: {0} plugins" -f @(ZapLoadedPlugins).Count)
}

function ZapCliCache {
    param([string]$Action)
    switch ($Action) {
        'clear' { Write-Host ("cleared: {0} entries" -f (ZapCacheClear -Pattern '*' -Disk)) }
        'stats' { Write-Host (ZapJson (ZapCacheStats) 6) }
        default { Write-Host (ZapTable @(ZapCacheStats) @('memory_entries', 'disk_files', 'disk_bytes', 'hits', 'misses')) }
    }
}

function ZapCliHistory {
    param([string]$Query)
    $rows = ZapHistorySearch $Query 25
    if (-not $rows) { Write-Host 'no history entries'; return }
    Write-Host (ZapTable $rows @('score', 'cmd', 'cwd', 't'))
}

function ZapCliStats {
    $s = $global:Zap.Stats
    $lines = New-Object System.Collections.ArrayList
    foreach ($k in $s.Keys) {
        if ($s[$k] -is [System.Collections.IDictionary]) { continue }
        [void]$lines.Add((ZapRow $k $s[$k]))
    }
    Write-Host (ZapPanel 'stats' $lines)
}

function ZapCliConfigPath { Write-Host (ZapConfigPath) }

function ZapCliEdit {
    $path = ZapConfigPath
    if (-not (Test-Path -Path $path)) {
        $obj = [ordered]@{ mode = (ZapGet mode); plugins = (ZapGet plugins); theme = (ZapGet theme) }
        Set-Content -Path $path -Value (ZapJson $obj 6) -Encoding UTF8
    }
    $editor = if ($env:ZAP_EDITOR) { $env:ZAP_EDITOR } elseif ($env:EDITOR) { $env:EDITOR } else { $null }
    if ($editor) { Start-Process $editor $path } else { Write-Host ("config: {0}" -f $path) }
}

function ZapCliInstall {
    param([string]$Target)
    $installer = Join-Path $global:Zap.Root 'install.ps1'
    if (-not (Test-Path -Path $installer)) { Write-Host 'installer not found'; return }
    & $installer -TargetPath $Target
}

function ZapCliTest {
    param([string]$Filter)
    $harness = Join-Path $global:Zap.Root 'tests\harness.ps1'
    if (-not (Test-Path -Path $harness)) { Write-Host 'test harness not found'; return }
    . $harness
    Invoke-ZapTests -Filter $Filter
}

function ZapCliHelp {
    $verbs = @(
        'status          one-screen overview',
        'list [filter]   all plugins: tier, state, declared cost',
        'info <plugin>   metadata + measured cost',
        'on|off <plugin> enable / disable (writes the one config file)',
        'use <plugin>    activate now, even a lazy plugin',
        'get|set <path>  read / write config from one location',
        'keys            keymap with owners and conflicts',
        'theme [name]    list or switch themes',
        'segments        prompt segment order',
        'bench           measured cost per operation',
        'doctor          contract violations and conflicts',
        'reload          reload plugins from the config',
        'cache           clear / inspect the cache',
        'history [q]     frecency history search',
        'stats           engine counters',
        'config|edit     where the one config lives',
        'install [path]  install to a target location',
        'test [filter]   run the test harness',
        'help            this list'
    )
    Write-Host (ZapPanel 'zap <verb>' $verbs)
}
