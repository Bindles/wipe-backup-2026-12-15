$ErrorActionPreference = 'SilentlyContinue'

"=== DISKS ==="
Get-Disk | Select-Object Number, FriendlyName, BusType, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, PartitionStyle, OperationalStatus | Format-Table -AutoSize

"=== VOLUMES ==="
Get-Volume | Select-Object DriveLetter, FileSystemLabel, FileSystem, DriveType, @{n='SizeGB';e={[math]::Round($_.Size/1GB,1)}}, @{n='FreeGB';e={[math]::Round($_.SizeRemaining/1GB,1)}} | Format-Table -AutoSize

"=== INSTALLED PROGRAMS (64-bit) ==="
$paths = @(
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
Get-ItemProperty $paths | Where-Object { $_.DisplayName } |
  Sort-Object DisplayName -Unique |
  ForEach-Object {
    $sz = if ($_.EstimatedSize) { "{0,6} MB" -f [math]::Round($_.EstimatedSize / 1024, 0) } else { "         " }
    "{0}  {1}" -f $sz, $_.DisplayName
  }

"=== DONE ==="
