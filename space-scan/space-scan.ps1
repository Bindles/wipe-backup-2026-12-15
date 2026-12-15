$ErrorActionPreference = 'SilentlyContinue'
$GB = 1GB
$MB = 1MB
$big = New-Object System.Collections.Generic.List[object]
$bigThreshold = 700MB

function Fmt($bytes) {
    if ($bytes -ge $GB) { "{0,8:N1} GB" -f ($bytes / $GB) }
    else { "{0,8:N0} MB" -f ($bytes / $MB) }
}

function Get-Size([string]$path) {
    $total = [long]0
    if (-not (Test-Path -LiteralPath $path)) { return -1 }
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($path)
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        try {
            $di = New-Object System.IO.DirectoryInfo($d)
            foreach ($f in $di.EnumerateFiles()) {
                $total += $f.Length
                if ($f.Length -ge $bigThreshold) {
                    $big.Add([pscustomobject]@{ Size = $f.Length; Path = $f.FullName })
                }
            }
            foreach ($sd in $di.EnumerateDirectories()) {
                if (($sd.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                    $stack.Push($sd.FullName)
                }
            }
        } catch { }
    }
    return $total
}

function Report-Folders([string]$root) {
    if (-not (Test-Path -LiteralPath $root)) { return }
    $rows = @()
    foreach ($d in (Get-ChildItem -LiteralPath $root -Directory -Force)) {
        if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        $rows += [pscustomobject]@{ Path = $d.FullName; Bytes = (Get-Size $d.FullName) }
    }
    $rows | Sort-Object Bytes -Descending | ForEach-Object {
        "{0}  {1}" -f (Fmt $_.Bytes), $_.Path
    }
}

"=== VOLUME ==="
Get-Volume -DriveLetter C | Select-Object DriveLetter, FileSystem, @{n='SizeGB';e={[math]::Round($_.Size/$GB,1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining/$GB,1)}} | Format-Table -AutoSize

"=== ROOT LEVEL: C:\ ==="
$rootRows = @()
foreach ($d in (Get-ChildItem -LiteralPath 'C:\' -Directory -Force)) {
    if (($d.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
    $rootRows += [pscustomobject]@{ Path = $d.FullName; Bytes = (Get-Size $d.FullName) }
}
$rootRows | Sort-Object Bytes -Descending | ForEach-Object { "{0}  {1}" -f (Fmt $_.Bytes), $_.Path }

"=== ROOT LEVEL: C:\ FILES ==="
Get-ChildItem -LiteralPath 'C:\' -File -Force | Sort-Object Length -Descending |
    ForEach-Object { "{0}  {1}" -f (Fmt $_.Length), $_.FullName }

"=== SYSTEM FILES ==="
foreach ($p in @('C:\hiberfil.sys','C:\pagefile.sys','C:\swapfile.sys','C:\DumpStack.log.tmp')) {
    $f = Get-Item -LiteralPath $p -Force
    if ($f) { "{0}  {1}" -f (Fmt $f.Length), $p }
}

"=== USER PROFILE: C:\Users\B1NDL ==="
Report-Folders 'C:\Users\B1NDL'

"=== APPDATA LOCAL ==="
Report-Folders 'C:\Users\B1NDL\AppData\Local'

"=== APPDATA ROAMING ==="
Report-Folders 'C:\Users\B1NDL\AppData\Roaming'

"=== WINDOWS SUBFOLDERS ==="
Report-Folders 'C:\Windows'

"=== PROGRAMDATA ==="
Report-Folders 'C:\ProgramData'

"=== PROGRAM FILES ==="
Report-Folders 'C:\Program Files'

"=== PROGRAM FILES (x86) ==="
Report-Folders 'C:\Program Files (x86)'

"=== BIGGEST FILES (over 700 MB, top 40) ==="
$big | Sort-Object Size -Descending | Select-Object -First 40 |
    ForEach-Object { "{0}  {1}" -f (Fmt $_.Size), $_.Path }

"=== DONE ==="
