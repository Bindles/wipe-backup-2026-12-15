# Minimal offline npm installer: fetch tarballs from the registry and lay them
# out as node_modules. Only what Shiki's JS-engine path needs, no dev tooling.
$ErrorActionPreference = 'Stop'
$nm = 'C:\Users\B1NDL\Documents\Strata\Workspace\syntax-maps\node_modules'
$seen = @{}

function Install($pkg) {
  if ($seen.ContainsKey($pkg)) { return }
  $seen[$pkg] = $true
  $dest = Join-Path $nm $pkg
  if (Test-Path (Join-Path $dest 'package.json')) { return }
  $doc = Invoke-RestMethod -Uri ('https://registry.npmjs.org/' + $pkg) -TimeoutSec 30
  $version = $doc.'dist-tags'.latest
  if ($doc.versions.'1.29.2') { $version = '1.29.2' }   # keep Shiki's own packages on one line
  $info = Invoke-RestMethod -Uri ('https://registry.npmjs.org/' + $pkg + '/' + $version) -TimeoutSec 30
  $tmp = Join-Path $nm '.tmp.tgz'
  Invoke-WebRequest -Uri $info.dist.tarball -OutFile $tmp -TimeoutSec 60
  New-Item -ItemType Directory -Force -Path $dest | Out-Null
  tar -xzf $tmp -C $dest --strip-components 1
  Remove-Item $tmp
  Write-Output ($pkg + ' @ ' + $version)
  $deps = (Get-Content (Join-Path $dest 'package.json') -Raw | ConvertFrom-Json).dependencies
  if ($deps) { foreach ($d in $deps.PSObject.Properties.Name) { Install $d } }
}

foreach ($pkg in @('@shikijs/engine-oniguruma', 'hast-util-to-html', 'oniguruma-to-es')) { Install $pkg }
