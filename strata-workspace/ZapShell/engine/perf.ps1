# ZapShell :: perf.ps1
# Startup accounting and autotune. Every plugin install is timed, so `zap bench` can show the
# real cost per plugin, `zap doctor` can flag anything above its declared budget, and autotune
# can defer a plugin that costs more than the startup budget allows.

function ZapPerfMark {
    param([string]$Phase, [double]$Ms)
    if (-not $global:Zap.Stats.phases) { $global:Zap.Stats.phases = @{} }
    $global:Zap.Stats.phases[$Phase] = [math]::Round($Ms, 2)
}

function ZapMeasure {
    param([scriptblock]$Block)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $result = & $Block
    $sw.Stop()
    return [pscustomobject]@{ value = $result, ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 3) }
}

function ZapStartupReport {
    $phases = $global:Zap.Stats.phases
    $rows = New-Object System.Collections.ArrayList

    foreach ($p in $phases.Keys) {
        [void]$rows.Add([pscustomobject]@{ phase = $p; ms = $phases[$p]; plugin = '' })
    }
    foreach ($name in $global:Zap.Stats.per_plugin.Keys) {
        [void]$rows.Add([pscustomobject]@{ phase = 'plugin'; ms = $global:Zap.Stats.per_plugin[$name]; plugin = $name })
    }

    return $rows | Sort-Object -Property ms -Descending
}

function ZapAutotune {
    if (-not (ZapGet perf.autotune)) { return @() }

    $budget = [int](ZapGet startup_budget_ms)
    $total = 0.0
    $deferred = @()

    foreach ($plugin in ZapBuildManifest) {
        if (-not (ZapPluginEnabled $plugin)) { continue }
        if ($plugin.tier -ne 'lite') { continue }

        $total += $plugin.budget
        if ($total -gt $budget) {
            # Move the most expensive remaining lite plugin to lazy activation and record why.
            $worst = ZapBuildManifest | Where-Object { $_.tier -eq 'lite' -and (ZapPluginEnabled $_) } |
                Sort-Object -Property budget -Descending | Select-Object -First 1
            if ($worst) {
                $deferred += [pscustomobject]@{ plugin = $worst.name; budget = $worst.budget; reason = 'startup budget' }
                ZapSet 'deferred' (@((ZapGet deferred)) + $worst.name)
                break
            }
        }
    }

    return $deferred
}

function ZapBench {
    param([int]$Iterations = 50)

    $targets = @{
        'prompt'     = { ZapBuildPrompt }
        'fuzzy'      = { ZapFuzzy 'xyz' @('alphabet soup', 'exit code', 'parse json') }
        'cache_hit'  = { ZapCacheGet 'bench/probe' -Disk }
        'git_probe'  = { ZapGitInfo (Get-Location).Path }
        'hook_run'   = { ZapRunHooks 'prompt' }
    }

    $rows = New-Object System.Collections.ArrayList
    ZapCacheSet 'bench/probe' 'seed' 60

    foreach ($name in $targets.Keys) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        for ($i = 0; $i -lt $Iterations; $i++) { & $targets[$name] | Out-Null }
        $sw.Stop()
        [void]$rows.Add([pscustomobject]@{
            op        = $name
            iterations = $Iterations
            total_ms  = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
            per_call_ms = [math]::Round(($sw.Elapsed.TotalMilliseconds / $Iterations), 3)
        })
    }

    return $rows | Sort-Object -Property per_call_ms
}
