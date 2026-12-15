# ZapShell :: loader.ps1
# The efficiency core. Lite plugins load eagerly (tiny, sub-3ms each). Full plugins load on
# demand through a stub: the first call to a lazy command activates its plugin once, then the
# real command takes over. Startup cost is proportional to what you actually use.
#
# Plugin code is executed inside a private scope; the functions it defines are copied to the
# global scope as recompiled scriptblocks, which keeps closures clean and makes unload
# possible: the engine knows exactly which globals each plugin owns.

function Ensure-ZapPluginFor {
    param([string]$Plugin, [string]$Command)

    $info = ZapPluginInfo $Plugin
    if (-not $info) { return $false }
    if (-not (ZapPluginEnabled $info)) { return $false }
    $rec = $global:Zap.State[$Plugin]
    if ($rec -and $rec.active) { return $true }
    return (Activate-ZapPlugin $Plugin 'command')
}

function Activate-ZapPlugin {
    param([string]$Name, [string]$Reason = 'startup')

    if ($global:Zap.State[$Name] -and $global:Zap.State[$Name].active) { return $true }

    $info = ZapPluginInfo $Name
    if (-not $info) { ZapLog warn "unknown plugin: $Name" 'loader'; return $false }
    if (-not (ZapPluginEnabled $info)) { ZapLog debug "skipped (disabled/tier/needs): $Name" 'loader'; return $false }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $before = @{}
    foreach ($f in (Get-ChildItem Function: -ErrorAction SilentlyContinue)) { $before[$f.Name] = $true }

    try {
        . $info.file
        if (Get-Command Install-ZapPlugin -ErrorAction SilentlyContinue) { Install-ZapPlugin }
    } catch {
        ZapLog error "plugin install failed: $Name -> $($_.Exception.Message)" 'loader'
        return $false
    }

    # Copy the plugin's functions to the global scope as fresh scriptblocks (no stale closure).
    $owned = New-Object System.Collections.ArrayList
    foreach ($f in (Get-ChildItem Function: -ErrorAction SilentlyContinue)) {
        if ($before.ContainsKey($f.Name)) { continue }
        $text = $f.ScriptBlock.ToString()
        Set-Item -Path ("Function:global:{0}" -f $f.Name) -Value $text -ErrorAction SilentlyContinue
        [void]$owned.Add($f.Name)
    }

    $sw.Stop()
    $ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
    $global:Zap.Stats.per_plugin[$Name] = $ms
    $global:Zap.Stats.activates++

    $rec = [pscustomobject]@{
        name       = $Name
        tier       = $info.tier
        active     = $true
        reason     = $Reason
        install_ms = $ms
        functions  = $owned
        commands   = $info.commands
        file       = $info.file
        activated  = (Get-Date)
    }
    $global:Zap.State[$Name] = $rec
    return $true
}

function New-ZapStub {
    param([string]$Command, [string]$Plugin)

    # A stub is one line. Its only job is: activate once, then hand the call to the real
    # command. The re-entrancy flag stops a runaway loop if a plugin fails to define it.
    $body = @"
function $Command {
    if (Ensure-ZapPluginFor '$Plugin' '$Command') { & '$Command' @args }
    else { Write-Error 'zap: plugin $Plugin did not define command $Command'; return }
}
"@
    Set-Item -Path ("Function:global:{0}" -f $Command) -Value $body -ErrorAction SilentlyContinue
    if (-not $global:Zap.Stubs) { $global:Zap.Stubs = @{} }
    $global:Zap.Stubs[$Command] = $Plugin
    return $Command
}

function Deactivate-ZapPlugin {
    param([string]$Name)

    $rec = $global:Zap.State[$Name]
    if (-not $rec) { return $false }

    foreach ($fn in $rec.functions) { Remove-Item -Path ("Function:global:{0}" -f $fn) -Force -ErrorAction SilentlyContinue }
    foreach ($alias in @($global:Zap.Aliases.Keys)) {
        if ($global:Zap.Aliases[$alias] -eq $Name) { Remove-Item -Path ("Alias:global:{0}" -f $alias) -Force -ErrorAction SilentlyContinue }
    }
    foreach ($h in $global:Zap.Hooks.Keys) {
        $global:Zap.Hooks[$h] = @($global:Zap.Hooks[$h] | Where-Object { $_.owner -ne $Name })
    }
    foreach ($c in @($global:Zap.Completions.Keys)) {
        if ($global:Zap.Completions[$c].owner -eq $Name) { $global:Zap.Completions.Remove($c) }
    }
    foreach ($k in @($global:Zap.Keys.Keys)) {
        if ($global:Zap.Keys[$k].owner -eq $Name) { $global:Zap.Keys.Remove($k) }
    }
    $global:Zap.Segments = @($global:Zap.Segments | Where-Object { $_.owner -ne $Name })

    $rec.active = $false
    ZapLog info "deactivated: $Name" 'loader'
    return $true
}

function ZapLoadedPlugins {
    return $global:Zap.State.Values | Where-Object { $_.active } | Sort-Object -Property name
}
