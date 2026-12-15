# ZapShell Plugin Contract (v1)

Every plugin is **one file**, no imports, no module manifest, no side effects at load.
A plugin that follows this contract can be enabled, disabled, reloaded, benchmarked and
uninstalled by the engine without the plugin knowing anything about the CLI.

```
plugins/{lite|full}/<name>.plugin.ps1
```

A plugin file may contain **only** these two top-level functions:

```powershell
function Get-ZapPluginMeta {
    [pscustomobject]@{
        Name     = 'nav-jump'
        Tier     = 'lite'          # lite = eager (always on at startup), full = lazy (on demand)
        Summary  = 'Frecency directory jump'
        Tags     = @('nav', 'fast')
        Commands = @('z', 'zz')    # user-facing commands this plugin owns
        Triggers = @('command:z')  # what activates it when lazy
        Hooks    = @('chpwd')      # hooks it registers, if any
        Needs    = @()             # features required, e.g. @('PSReadLine') or @('has_git')
        BudgetMs = 2               # load budget; engine refuses to load it above this in lite mode
    }
}

function Install-ZapPlugin {
    # Define commands here, then register hooks/completions/keys/segments through the API.
    function z { ... }

    ZapRegisterHook chpwd { param($dir) ... }
    ZapRegisterCompletion z { param($word, $line) ... }
}
```

## Hard rules

1. **No top-level code.** Only the two functions. Anything else runs at every startup.
2. **Never print during install.** Silence is a feature. `ZapLog` for diagnostics only.
3. **Anything expensive must be cached** through `ZapCacheGet` / `ZapCacheCached`. A plugin
   that recomputes a directory tree on every prompt is a bug.
4. **Guard optional features** with `ZapHasFeature` (PSReadLine, git, rg, fzf, ANSI).
   A plugin must degrade to a plain no-op when a feature is missing, never throw.
5. **Use `ZapRun` for external programs**, never string-interpolated command lines.
6. **Idempotent install.** Calling `Install-ZapPlugin` twice must be safe.
7. **Read config through `ZapGet`**, never read environment variables directly except
   inside `Install-ZapPlugin` defaults.
8. **No network access** unless `ZapGet network.enabled` is true and the plugin declares
   `Needs = @('network')`.

## The plugin API (engine-provided)

| Call | Purpose |
| --- | --- |
| `ZapGet <path>` | read config, e.g. `ZapGet cache.ttl` |
| `ZapSet <path> <value>` | write config (engine persists it in one location) |
| `ZapCacheGet <key>` / `ZapCacheSet <key> <value> [-TTL s]` | disk + memory cache |
| `ZapCacheCached <key> [-TTL s] { scriptblock }` | get-or-compute, the workhorse |
| `ZapRegisterHook <name> { block }` | `precmd`, `preexec`, `chpwd`, `prompt`, `exit` |
| `ZapRegisterCompletion <command> { block }` | completion provider for a command |
| `ZapRegisterKey <chord> { block }` | keybinding, engine checks conflicts |
| `ZapAlias <name> <target> [-Desc s]` | alias owned by the plugin |
| `ZapSegment <name> [-Order n] { block }` | prompt segment; returns a string or `$null` |
| `ZapStore <plugin>` | per-plugin private in-session store |
| `ZapRun <exe> <args>` | safe external program runner returning code/out/err/ms |
| `ZapFuzzy <needle> <items>` | fast memoised fuzzy matcher |
| `ZapTable <rows> <cols>` | aligned plain/ANSI table for CLI output |
| `ZapColor <code> <text>` | ANSI-safe colour helper (auto-no-op without ANSI) |
| `ZapHasFeature <name>` | runtime capability probe |
| `ZapLog <level> <message>` | structured diagnostics |

## Hook contract

- `precmd` — runs before every prompt. Args: none. Must be fast (<2 ms with cache).
- `preexec` — runs when a line is accepted. Args: the command line. Opt-in, see keybindings.
- `chpwd` — runs on directory change. Args: the new path.
- `exit` — runs at session end. Args: exit code.
- `prompt` — runs inside the prompt builder. Args: none, returns string or `$null`.

## Tier rules

- **lite** plugins: eager, tiny, no external process calls at install time, budget < 3 ms.
- **full** plugins: lazy, may be heavier, activated on first use of one of their commands
  or by an explicit trigger. The engine installs them on demand and reports their cost.

A lite plugin that needs a heavy dependency must degrade to a stub and let `full` do the work.
