"=== Shadow copies / restore points ==="
vssadmin list shadowstorage
"=== Restore point count ==="
(Get-ComputerRestorePoint | Measure-Object).Count
"=== System Volume Information size ==="
$p = 'C:\System Volume Information'
$s = (Get-ChildItem $p -Recurse -File -Force | Measure-Object Length -Sum).Sum
"{0:N1} GB" -f ($s / 1GB)
"=== Hibernation file setting ==="
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power').HibernateEnabled
(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power').HiberFileSizePercent
"=== Largest files on C: (over 1 GB) ==="
Get-ChildItem 'C:\' -Recurse -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.Length -gt 1GB } |
    Sort-Object Length -Descending | Select-Object -First 25 |
    ForEach-Object { "{0,8:N1} GB  {1}" -f ($_.Length / 1GB), $_.FullName }
"=== DONE ==="
