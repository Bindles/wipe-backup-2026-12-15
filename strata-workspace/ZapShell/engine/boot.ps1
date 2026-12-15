# ZapShell :: boot.ps1
# Startup sequence, in the order that keeps it cheap:
#   paths -> feature probe -> config -> cache warm -> lite plugins (budget-checked)
#   -> lazy stubs for full plugins -> theme -> keybindings -> readline options
# Nothing here shells out. The only expensive work happens through the cache.

function ZapApplyReadlineOptions {
    if (-not (ZapHasFeature PSReadLine)) { return $false }

    try {
        $opts = @{}
        $opts['HistorySize'] = [int](ZapGet readline.historysize)
        $opts['MaxHistoryPredictionCount'] = [int](ZapGet readline.max_predictive)

        if (ZapGet readline.predictive) {
            if (ZapHasFeature HasPredictiveIntellisense) {
                $opts['PredictionSource'] = ZapGet readline.predictive_view
            }
        } else {
            if (ZapHasFeature HasPredictiveIntellisense) { $opts['PredictionSource'] = 'None' }
        }

        if (ZapGet readline.bell) { $opts['BellStyle'] = 'Audible' } else { $opts['BellStyle'] = 'None' }
        if (ZapGet readline.cursorstyle) { $opts['CursorStyle'] = ZapGet readline.cursorstyle }
        if (ZapGet readline.continuation) { $opts['ContinuationColor'] = 'DarkGray' }

        foreach ($k in $opts.Keys) {
            try { Set-PSReadLineOption -Name $k -Value $opts[$k] } catch { ZapLog debug "readline option skipped: $k" 'readline' }
        }
        return $true
    } catch {
        ZapLog warn "readline options failed: $($_.Exception.Message)" 'readline'
        return $false
    }
}

function ZapBootPlugins {
    param([string]$Reason = 'startup')

    $manifest = ZapBuildManifest
    $deferred = ZapGet deferred

    foreach ($p in $manifest) {
        if (-not (ZapPluginEnabled $p)) { continue }

        if ($p.tier -eq 'lite') {
            if ($deferred -contains $p.name) {
                # Autotune parked this plugin; keep it as a stub instead of paying for it at boot.
                foreach ($c in $p.commands) { New-ZapStub $c $p.name | Out-Null }
                continue
            }
            Activate-ZapPlugin $p.name $Reason | Out-Null
        }
        else {
            # Lazy: define stubs so the first call pays the activation cost once.
            foreach ($c in $p.commands) { New-ZapStub $c $p.name | Out-Null }
        }
    }

    return $manifest
}

function ZapBoot {
    param([string]$Root)

    $total = [System.Diagnostics.Stopwatch]::StartNew()

    Init-ZapPaths $Root
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    Probe-ZapFeatures | Out-Null
    ZapPerfMark 'probe' $sw.Elapsed.TotalMilliseconds
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    ZapConfigLoad | Out-Null
    ZapPerfMark 'config' $sw.Elapsed.TotalMilliseconds
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    $manifest = ZapBuildManifest
    ZapPerfMark 'manifest' $sw.Elapsed.TotalMilliseconds
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    ZapInitDefaultSegments
    ZapBootPlugins 'startup' | Out-Null
    ZapPerfMark 'plugins' $sw.Elapsed.TotalMilliseconds

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    ZapApplyTheme (ZapGet theme) | Out-Null
    ZapPerfMark 'theme' $sw.Elapsed.TotalMilliseconds

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    ZapApplyKeys | Out-Null
    ZapApplyKeyPresets | Out-Null
    ZapPerfMark 'keys' $sw.Elapsed.TotalMilliseconds

    ZapApplyReadlineOptions | Out-Null
    ZapAutotune | Out-Null

    $total.Stop()
    ZapPerfMark 'total' $total.Elapsed.TotalMilliseconds

    ZapRunHooks 'boot'

    if (ZapGet perf.report_on_startup) { ZapCliStatus }
    return $manifest
}
