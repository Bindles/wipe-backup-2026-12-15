# ZapShell :: prompt.ps1
# Segment pipeline. Each segment is a registered block that returns a string or $null.
# Expensive segments (git, toolchain versions) read from cache, never recompute per prompt,
# which is the single biggest difference between this and a prompt framework that shells out
# on every Enter.

function ZapGitInfo {
    param([string]$Dir)

    if (-not (ZapHasFeature has_git)) { return $null }

    return ZapCacheCached ("gitfast/info/" + (ZapHashKey $Dir)) (ZapGet git.cache_ttl) {
        $probe = ZapRun 'git' @('--no-optional-locks', '-C', $Dir, 'rev-parse', '--is-inside-work-tree') 1500
        if ($probe.code -ne 0) { return $null }

        $b = ZapRun 'git' @('--no-optional-locks', '-C', $Dir, 'rev-parse', '--abbrev-ref', 'HEAD') 1500
        $s = ZapRun 'git' @('--no-optional-locks', '-C', $Dir, 'status', '--porcelain', '--untracked-files=no') 1500

        $dirty = ($s.out -split "`n" | Where-Object { $_ }).Count
        [pscustomobject]@{
            branch = ($b.out -replace '\s', '')
            dirty  = $dirty
            ahead  = 0
            stash  = 0
        }
    }
}

function ZapFormatRuntime {
    param([double]$Ms)
    if ($Ms -lt 1) { return '0ms' }
    if ($Ms -lt 1000) { return ('{0}ms' -f [math]::Round($Ms)) }
    if ($Ms -lt 60000) { return ('{0:0.0}s' -f ($Ms / 1000)) }
    return ('{0:0.0}m' -f ($Ms / 60000))
}

function ZapInitDefaultSegments {
    ZapSegment 'exit' {
        $code = $global:Zap.LastExit
        if ($code -eq 0) { return $null }
        $t = ZapFormatRuntime $global:Zap.LastRuntime
        return ZapColor '1;31' ("[{0}] {1}" -f $code, $t)
    } 'core' 10

    ZapSegment 'dir' {
        $max = ZapGet prompt.dir_max
        $path = (Get-Location).Path
        $short = $path
        $home = [Environment]::GetFolderPath('UserProfile')
        if ($path -eq $home) { $short = '~' }
        elseif ($path.StartsWith($home)) { $short = '~' + $path.Substring($home.Length) }

        $parts = $short -split '[\\/]'
        if ($max -and $parts.Count -gt $max) {
            $parts = ($parts[0], '..') + $parts[(-1 * $max)]
        }
        return ZapColor '1;36' (($parts -join '/'))
    } 'core' 20

    ZapSegment 'git' {
        if (-not (ZapGet git.status_in_prompt)) { return $null }
        $g = ZapGitInfo (Get-Location).Path
        if (-not $g) { return $null }
        $s = ZapColor '1;35' $g.branch
        if ($g.dirty) { $s += ' ' + ZapColor '1;33' ("±{0}" -f $g.dirty) }
        return $s
    } 'core' 30

    ZapSegment 'runtime' {
        if (-not (ZapGet prompt.show_runtime)) { return $null }
        $ms = $global:Zap.LastRuntime
        if ($ms -lt (ZapGet prompt.runtime_ms_warn)) { return $null }
        return ZapColor '1;32' (ZapFormatRuntime $ms)
    } 'core' 40

    ZapSegment 'jobs' {
        try {
            $jobs = @(Get-Job -ErrorAction SilentlyContinue)
            $running = @($jobs | Where-Object { $_.JobStateInfo.State -eq 'Running' })
            if ($running.Count) { return ZapColor '1;34' ("jobs:{0}" -f $running.Count) }
        } catch { }
        return $null
    } 'core' 50

    ZapSegment 'time' {
        if (-not (ZapGet prompt.show_time)) { return $null }
        return ZapColor '0;90' (Get-Date).ToString('HH:mm')
    } 'core' 60
}

function ZapBuildPrompt {
    $order = ZapGet segments
    $parts = New-Object System.Collections.ArrayList
    foreach ($name in $order) {
        $seg = $global:Zap.Segments | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if (-not $seg) { continue }
        try {
            $text = & $seg.block
            if ($text) { [void]$parts.Add($text) }
        } catch {
            ZapLog error "segment $name: $($_.Exception.Message)" 'prompt'
        }
    }

    ZapRunHooks 'prompt'

    $sep = ' '
    if (ZapGet prompt.max_width) {
        $raw = ($parts -join $sep)
        if ((ZapWidth $raw) -gt (ZapGet prompt.max_width)) {
            $parts = @($parts | Where-Object { ZapWidth $_ -lt 24 })
        }
    }

    $line = ($parts -join $sep)
    $nl = if (ZapGet prompt.newline) { "`n" } else { '' }
    return ($nl + $line + ' ' + (ZapColor '1;35' '›'))
}

# Theme file contract: Get-ZapThemeMeta + Register-ZapTheme. Themes are segment pipelines;
# a theme that wants a different look swaps segments, it does not build its own prompt.
function ZapApplyTheme {
    param([string]$Name)

    $file = Join-Path $global:Zap.ThemeDir ($Name + '.theme.ps1')
    $global:Zap.Theme = $Name

    if (-not (Test-Path -Path $file)) {
        ZapLog warn "theme not found: $Name" 'theme'
        return $null
    }

    $apply = {
        param($f)
        . $f
        if (Get-Command Get-ZapThemeMeta -ErrorAction SilentlyContinue) { $m = Get-ZapThemeMeta }
        if (Get-Command Register-ZapTheme -ErrorAction SilentlyContinue) { Register-ZapTheme }
        return $m
    }

    try {
        $meta = & $apply $file
        if ($meta -and $meta.Segments) { ZapSet 'segments' $meta.Segments }
        return $meta
    } catch {
        ZapLog error "theme failed: $($_.Exception.Message)" 'theme'
        return $null
    }
}

function prompt {
    if (-not (ZapGet prompt.enabled)) { return 'PS ' }

    # Record the accepted line for preexec hooks and for history, then measure runtime.
    $last = $global:Zap.LastCommandLine
    if ($last) { ZapRunHooks 'preexec' $last }

    return ZapBuildPrompt
}
