# Starts write-usb.ps1 detached (elevated), so the caller returns at once.
# Progress goes to usb-write.log in this folder.
$script = Join-Path $PSScriptRoot 'write-usb.ps1'
Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script) -WindowStyle Hidden
Write-Host "Started USB write. Log: $(Join-Path $PSScriptRoot 'usb-write.log')"
