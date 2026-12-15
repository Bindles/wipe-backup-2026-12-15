# ZapShell :: completion.ps1
# One completion pipeline. Plugins register a provider per command; the engine dispatches and
# caches the boring parts (directory listings, git refs, alias names) so Tab stays instant even
# on huge trees. Works through PSReadLine's ArgumentCompleters on PS7 and the legacy
# TabExpansion2 function on 5.1, so the same providers serve both.

function ZapFileCache {
    param([string]$Dir, [int]$TTL = 30)

    $key = 'files/' + (ZapHashKey $Dir)
    $cached = ZapCacheGet $key -Disk
    if ($cached) { return $cached }

    $items = New-Object System.Collections.ArrayList
    try {
        foreach ($e in Get-ChildItem -Path $Dir -Force -ErrorAction SilentlyContinue) {
            [void]$items.Add([pscustomobject]@{ name = $_.Name; dir = [bool]($_.PSIsContainer) })
        }
    } catch { }

    ZapCacheSet $key $items $TTL
    return $items
}

function ZapHashKey {
    param([string]$Text)
    # Cheap, stable key for cache namespacing; collisions are acceptable for a cache key.
    $h = 0
    foreach ($ch in $Text.ToCharArray()) { $h = (($h * 31) + [int]$ch) -band 0x7FFFFFFF }
    return ('{0:x8}' -f $h)
}

function ZapCompleteFiles {
    param([string]$Word)

    $dir = if ($Word -match '[\\/][^\\/]*$') { Split-Path -Path (Resolve-ZapPath ($Word -replace '[^\\/]*$')) } else { (Get-Location).Path }
    if (-not $dir) { $dir = (Get-Location).Path }

    $prefix = if ($Word -match '[\\/]') { ($Word -split '[\\/][^\\/]*$')[0] + '\' } else { '' }
    $needle = ($Word -split '[\\/][^\\/]*$')[-1]

    $items = ZapFileCache $dir
    $matches = $items | Where-Object { -not $needle -or $_.name -like "$needle*" }

    return $matches | ForEach-Object {
        $name = $prefix + $_.name
        $meta = if ($_.dir) { '<dir>' } else { '<file>' }
        [System.Management.Automation.CompletionResult]::new($name, $name, 'Text', $meta)
    }
}

function ZapResolvePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return (Get-Location).Path }
    try { return (Resolve-Path -Path $Path -ErrorAction SilentlyContinue).Path } catch { return $Path }
}

function ZapCompleteGitRefs {
    param([string]$Word)
    $dir = (Get-Location).Path
    if (-not (ZapHasFeature has_git)) { return @() }

    $refs = ZapCacheCached 'gitfast/refs' (ZapGet git.cache_ttl) {
        $flags = @('branch', '--no-color', '--format=%(refname:short)')
        $out = ZapRun 'git' $flags 2000
        if ($out.code -ne 0) { return @() }
        return ($out.out -split "`n" | Where-Object { $_ })
    }

    return $refs | Where-Object { -not $Word -or $_ -like "$Word*" } |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'Text', '<branch>') }
}

function ZapCompleteCommand {
    param([string]$Word)

    $cache = ZapCacheCached 'completion/commands' 120 {
        Get-Command -CommandType Alias, Function, Application, ExternalScript |
            ForEach-Object { $_.Name }
    }

    if (-not $Word) { return @() }
    return ($cache | Where-Object { $_ -like "$Word*" } | Select-Object -First 40) |
        ForEach-Object { [System.Management.Automation.CompletionResult]::new($_, $_, 'Text', 'CommandName') }
}

# Single dispatch point: figure out which command the word belongs to, then ask its provider.
function ZapComplete {
    param([string]$Word, [string]$Line)

    $cmd = ($Line -split '\s')[0]
    if ($cmd) {
        $provider = $global:Zap.Completions[$cmd]
        if ($provider) {
            try { return (& $provider.block $Word $Line) } catch { ZapLog error "completer $cmd: $($_.Exception.Message)" 'completion' }
        }
    }

    if ($Word -match '^\$env:([^=]*)$') {
        $needle = $matches[1]
        return (Get-ChildItem Env: | Where-Object { -not $needle -or $_.Name -like "$needle*" }) |
            ForEach-Object { [System.Management.Automation.CompletionResult]::new('$env:' + $_.Name, $_.Name, 'Variable', $_.Value) }
    }

    if ($Word -match '^[A-Za-z0-9_.-]+$' -and -not (ZapGet completion.files_only)) {
        $c = ZapCompleteCommand $Word
        if ($c) { return $c }
    }

    return ZapCompleteFiles $Word
}

function TabExpansion2 {
    param([string]$line, [int]$cursorIndex)
    $word = ($line -split '\s')[-1]
    $results = ZapComplete $word $line
    if (-not $results) { return $null }
    $start = $line.LastIndexOf($word)
    if ($start -lt 0) { $start = $cursorIndex }
    return [pscustomobject]@{
        replacementText = ($results | ForEach-Object { $_ }.ToString())
        replacementIndex = $start
        replacementLength = $word.Length
        selectedIndices = @(0)
    }
}
