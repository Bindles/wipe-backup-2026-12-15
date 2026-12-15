# ZapShell :: api.ps1
# The plugin-facing API. Plugins never touch engine internals; they call these. Everything
# here is safe to call during install (no printing, no side effects beyond registries).

function ZapRegisterHook {
    param([string]$Name, [scriptblock]$Block, [string]$Owner = 'core', [int]$Order = 50)

    if (-not $global:Zap.Hooks[$Name]) { $global:Zap.Hooks[$Name] = New-Object System.Collections.ArrayList }
    [void]$global:Zap.Hooks[$Name].Add([pscustomobject]@{
        owner = $Owner; name = "$Owner/$Name"; order = $Order; block = $Block
    })
    $global:Zap.Hooks[$Name] = $global:Zap.Hooks[$Name] | Sort-Object -Property order
    return $global:Zap.Hooks[$Name].Count
}

function ZapRunHooks {
    param([string]$Name, $Arg = $null)

    $list = $global:Zap.Hooks[$Name]
    if (-not $list) { return }
    $limit = ZapGet perf.hook_budget_ms
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    foreach ($h in $list) {
        try {
            if ($h.block.Arity -eq 0) { & $h.block } else { & $h.block $Arg }
            $global:Zap.Stats.hook_calls++
        } catch {
            ZapLog error "hook $($h.name): $($_.Exception.Message)" 'hooks'
        }
        if ($sw.Elapsed.TotalMilliseconds -gt $limit) {
            ZapLog warn "hook budget exceeded by $($h.name): $([math]::Round($sw.Elapsed.TotalMilliseconds,1))ms" 'hooks'
            break
        }
    }
}

function ZapRegisterCompletion {
    param([string]$Command, [scriptblock]$Block, [string]$Owner = 'core')
    $global:Zap.Completions[$Command] = [pscustomobject]@{ owner = $Owner; block = $Block }

    if (ZapHasFeature PSReadLine) {
        try {
            Set-PSReadLineOption -ArgumentCompleters @{
                "$Command" = {
                    param($wordToComplete, $commandLine, $cursorIndex)
                    $r = $global:Zap.Completions[$Command]
                    if (-not $r) { return }
                    try { & $r.block $wordToComplete $commandLine $cursorIndex } catch { }
                }
            }
        } catch {
            # 5.1 does not have -ArgumentCompleters; fall back to TabExpansion function.
            ZapLog debug "completer for $Command deferred (PSReadLine option unavailable)" 'completion'
        }
    }
    return $Command
}

function ZapRegisterKey {
    param([string]$Chord, [scriptblock]$Block, [string]$Desc = '', [string]$Owner = 'core', [switch]$Force)

    $existing = $global:Zap.Keys[$Chord]
    if ($existing -and -not $Force) {
        ZapLog warn "key conflict: '$Chord' already owned by $($existing.owner)" 'keys'
        return $null
    }
    $global:Zap.Keys[$Chord] = [pscustomobject]@{ owner = $Owner; block = $Block; desc = $Desc }
    return $Chord
}

function ZapApplyKeys {
    if (-not (ZapHasFeature PSReadLine)) { return 0 }
    $applied = 0
    foreach ($chord in $global:Zap.Keys.Keys) {
        $rec = $global:Zap.Keys[$chord]
        try {
            # GetNewClosure binds the current chord so the handler does not read the loop
            # variable later, after the loop has moved on.
            $closure = {
                $c = $chord
                $r = $global:Zap.Keys[$c]
                if ($r) { try { & $r.block } catch { ZapLog error "key handler: $c -> $($_.Exception.Message)" 'keys' } }
            }.GetNewClosure()
            Set-PSReadLineKeyHandler -Chord $chord -ScriptBlock $closure -Description $rec.desc
            $applied++
        } catch { ZapLog warn "key handler failed: $chord ($($_.Exception.Message))" 'keys' }
    }
    foreach ($chord in (ZapGet keys).PSObject.Properties.Name) {
        # Declarative map from config: chord -> built-in PSReadLine function name.
        try { Set-PSReadLineKeyHandler -Chord $chord -Function (ZapGet "keys.$chord") } catch { }
    }
    return $applied
}

function ZapAlias {
    param([string]$Name, [string]$Target, [string]$Desc = '', [string]$Owner = 'core')
    try {
        Set-Alias -Name $Name -Value $Target -Scope Global -Description $Desc -ErrorAction SilentlyContinue
        $global:Zap.Aliases[$Name] = $Owner
    } catch { ZapLog warn "alias failed: $Name -> $Target" 'api' }
    return $Name
}

function ZapSegment {
    param([string]$Name, [scriptblock]$Block, [string]$Owner = 'core', [int]$Order = 50)
    $global:Zap.Segments += [pscustomobject]@{ name = $Name; owner = $Owner; order = $Order; block = $Block }
    $global:Zap.Segments = $global:Zap.Segments | Sort-Object -Property order
    return $Name
}

function ZapTrigger {
    # Register what activates a lazy plugin: command:<name>, keyword:<word>, path:<glob>,
    # feature:<feature>, hook:<hook>.
    param([string]$Trigger, [string]$Plugin)
    if (-not $global:Zap.Triggers) { $global:Zap.Triggers = @{} }
    if (-not $global:Zap.Triggers[$Trigger]) { $global:Zap.Triggers[$Trigger] = @() }
    $global:Zap.Triggers[$Trigger] += $Plugin
    return $Trigger
}
