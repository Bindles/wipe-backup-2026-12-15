$ErrorActionPreference = 'SilentlyContinue'
$GB = 1GB
function Fmt($b) { "{0,8:N1} GB" -f ($b / $GB) }

"=== C:\Strata (top folders + files) ==="
Get-ChildItem 'C:\Strata' -Force | ForEach-Object {
    if ($_.PSIsContainer) {
        $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
        "{0}  {1}  last write {2}" -f (Fmt $s), $_.FullName, $_.LastWriteTime.ToString('yyyy-MM-dd')
    } else {
        "{0}  {1}  last write {2}" -f (Fmt $_.Length), $_.FullName, $_.LastWriteTime.ToString('yyyy-MM-dd')
    }
}

"=== C:\Strata\Models ==="
Get-ChildItem 'C:\Strata\Models' -Directory -Force | ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
    "{0}  {1}" -f (Fmt $s), $_.FullName
}

"=== C:\Users\B1NDL\Documents\Strata ==="
Get-ChildItem 'C:\Users\B1NDL\Documents\Strata' -Force | ForEach-Object {
    if ($_.PSIsContainer) {
        $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
        "{0}  {1}  last write {2}" -f (Fmt $s), $_.FullName, $_.LastWriteTime.ToString('yyyy-MM-dd')
    } else {
        "{0}  {1}  last write {2}" -f (Fmt $_.Length), $_.FullName, $_.LastWriteTime.ToString('yyyy-MM-dd')
    }
}

"=== Documents\Strata\Models tree ==="
Get-ChildItem 'C:\Users\B1NDL\Documents\Strata\Models' -Directory -Force | ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
    "{0}  {1}" -f (Fmt $s), $_.FullName
}

"=== AppData\Local\Strata + hermes ==="
foreach ($p in @('C:\Users\B1NDL\AppData\Local\Strata','C:\Users\B1NDL\AppData\Local\hermes')) {
    "--- $p ---"
    Get-ChildItem $p -Directory -Force | ForEach-Object {
        $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
        "{0}  {1}" -f (Fmt $s), $_.FullName
    }
}

"=== Temp biggest files ==="
Get-ChildItem 'C:\Users\B1NDL\AppData\Local\Temp' -Recurse -File -Force |
    Sort-Object Length -Descending | Select-Object -First 10 |
    ForEach-Object { "{0}  {1}" -f (Fmt $_.Length), $_.FullName }

"=== Downloads (all, over 50 MB) ==="
Get-ChildItem 'C:\Users\B1NDL\Downloads' -File -Force |
    Where-Object { $_.Length -gt 50MB } | Sort-Object Length -Descending |
    ForEach-Object { "{0}  {1}  {2}" -f (Fmt $_.Length), $_.LastWriteTime.ToString('yyyy-MM-dd'), $_.Name }

"=== C:\Drivers ==="
Get-ChildItem 'C:\Drivers' -Force | ForEach-Object {
    if ($_.PSIsContainer) {
        $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
        "{0}  {1}" -f (Fmt $s), $_.FullName
    }
}

"=== Pagefile setting ==="
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management').PagingFiles
"=== Steam libraries / games ==="
Get-ChildItem 'C:\Program Files (x86)\Steam\steamapps' -Directory -Force | ForEach-Object {
    $s = (Get-ChildItem $_.FullName -Recurse -File -Force | Measure-Object Length -Sum).Sum
    "{0}  {1}" -f (Fmt $s), $_.FullName
}
"=== DONE ==="
