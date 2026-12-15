# ZapShell :: keybindings.ps1
# Declarative keymap. Plugins and config both describe chords; the engine resolves conflicts,
# records ownership, and applies everything in one pass. A chord is a string like 'ctrl+r' or
# 'alt+,'; a handler is either a built-in PSReadLine function name or a plugin scriptblock.

$global:ZapKeyPresets = @{
    'standard' = @{
        'ctrl+r'     = 'HistorySearch'
        'ctrl+space' = 'MenuComplete'
        'alt+.'      = 'InsertLastArg'     # last argument of the previous command
        'alt+e'      = 'Reparse'           # expand a history line into the buffer
        'ctrl+/'     = 'Undo'
        'alt+enter'  = 'AcceptLine'        # accept without inserting a newline mid-command
    }
    'efficient' = @{
        'ctrl+r'     = 'HistorySearch'
        'ctrl+space' = 'MenuComplete'
        'ctrl+t'     = 'SelectCommandByName'
        'ctrl+u'     = 'RemoveToEndOfLine'
        'ctrl+w'     = 'AbolishWord'
        'alt+/'      = 'Redo'
    }
    'safe' = @{}
}

function ZapApplyKeyPresets {
    $preset = ZapGet keys_preset
    if (-not $preset) { $preset = 'standard' }
    $map = $global:ZapKeyPresets[$preset]
    if (-not $map) { return 0 }

    $applied = 0
    foreach ($chord in $map.Keys) {
        # Plugin handlers win over preset functions; a preset never overwrites a plugin chord.
        if ($global:Zap.Keys[$chord]) { continue }
        try {
            Set-PSReadLineKeyHandler -Chord $chord -Function $map[$chord] -Description "zap preset: $preset"
            $applied++
        } catch { ZapLog debug "preset chord skipped: $chord ($($_.Exception.Message))" 'keys' }
    }
    return $applied
}

function ZapKeyMap {
    $rows = New-Object System.Collections.ArrayList
    foreach ($chord in $global:Zap.Keys.Keys) {
        $r = $global:Zap.Keys[$chord]
        [void]$rows.Add([pscustomobject]@{ chord = $chord; owner = $r.owner; desc = $r.desc; kind = 'plugin' })
    }

    $preset = ZapGet keys_preset
    if ($preset -and $global:ZapKeyPresets[$preset]) {
        foreach ($chord in $global:ZapKeyPresets[$preset].Keys) {
            [void]$rows.Add([pscustomobject]@{ chord = $chord; owner = 'preset'; desc = $global:ZapKeyPresets[$preset][$chord]; kind = 'builtin' })
        }
    }

    $configKeys = ZapGet keys
    if ($configKeys) {
        foreach ($chord in $configKeys.PSObject.Properties.Name) {
            [void]$rows.Add([pscustomobject]@{ chord = $chord; owner = 'config'; desc = $configKeys.$chord; kind = 'config' })
        }
    }

    return $rows | Sort-Object -Property chord
}

function ZapKeyConflictCheck {
    $seen = @{}
    $conflicts = @()
    foreach ($row in ZapKeyMap) {
        if ($seen.ContainsKey($row.chord)) {
            $conflicts += [pscustomobject]@{ chord = $row.chord; first = $seen[$row.chord]; second = $row.owner }
        } else {
            $seen[$row.chord] = $row.owner
        }
    }
    return $conflicts
}
