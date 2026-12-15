# Write the Omarchy ISO to the USB stick (raw disk write). v2
# Run as Administrator. ERASES the chosen USB disk completely.
# Safety: refuses unless the target is a USB disk, not the boot/system disk, 8 GB or larger.

param(
  [int]$DiskNumber = 1,
  [string]$IsoPath = "$env:USERPROFILE\Downloads\omarchy-4.6.1-x86.iso",
  [string]$ExpectedSha256 = "9421056d1963885737e2748ccd8e4c64776a04c335588c8dd70c97b621d4a594"
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $PSScriptRoot 'usb-write.log'
Set-Content -Path $log -Value '' -Encoding ASCII
function Log([string]$msg) {
  $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg
  Write-Host $line
  Add-Content -Path $log -Value $line -Encoding ASCII
}

try {
  # --- 1. Safety checks on the target disk ---
  $disk = Get-Disk -Number $DiskNumber
  Log ("Target disk {0}: '{1}' {2} GB, bus {3}, boot={4}, system={5}, readOnly={6}" -f $disk.Number, $disk.FriendlyName, [math]::Round($disk.Size / 1GB, 2), $disk.BusType, $disk.IsBoot, $disk.IsSystem, $disk.IsReadOnly)
  if ($disk.BusType -ne 'USB') { throw "Disk $DiskNumber is not USB. Stop." }
  if ($disk.IsBoot -or $disk.IsSystem) { throw "Disk $DiskNumber is the boot/system disk. Stop." }
  if ($disk.IsReadOnly) { throw "Disk $DiskNumber is read-only. Stop." }
  if ($disk.Size -lt 8GB) { throw "Disk $DiskNumber is smaller than 8 GB. Stop." }
  if ($DiskNumber -eq 0) { throw "Refusing to write disk 0 (internal disk). Stop." }

  # --- 2. Check the ISO ---
  if (-not (Test-Path -LiteralPath $IsoPath)) { throw "ISO not found: $IsoPath" }
  $isoLen = (Get-Item -LiteralPath $IsoPath).Length
  Log ("ISO: {0} ({1} bytes)" -f $IsoPath, $isoLen)
  if ($isoLen -gt $disk.Size) { throw "ISO is larger than the USB disk. Stop." }
  Log "Hashing ISO (SHA-256)..."
  $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $IsoPath).Hash.ToLower()
  Log "ISO SHA-256: $hash"
  if ($hash -ne $ExpectedSha256.ToLower()) { throw "ISO hash does not match the official checksum. Stop." }
  Log "ISO hash OK."

  # --- 3. Dismount any volume on the USB disk so it can be cleaned ---
  foreach ($p in @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue)) {
    if ($p.DriveLetter) {
      $dl = $p.DriveLetter
      Log "Dismounting volume ${dl}: ..."
      $mo = & mountvol "${dl}:" /D 2>&1 | Out-String
      if ($mo.Trim()) { Add-Content -Path $log -Value $mo.Trim() -Encoding ASCII }
    }
  }
  Start-Sleep -Seconds 1

  # --- 4. Clean the disk: diskpart (up to 3 tries), then Clear-Disk fallback ---
  $cleanOk = $false
  for ($try = 1; $try -le 3 -and -not $cleanOk; $try++) {
    Log "diskpart clean, try $try ..."
    $dp = "select disk $DiskNumber`r`nclean`r`n"
    $out = ($dp | diskpart | Out-String)
    Add-Content -Path $log -Value $out.Trim() -Encoding ASCII
    if ($out -notmatch 'error') { $cleanOk = $true } else { Start-Sleep -Seconds 3 }
  }
  if (-not $cleanOk) {
    Log "diskpart clean failed. Trying Clear-Disk ..."
    try {
      Clear-Disk -Number $DiskNumber -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop
      $cleanOk = $true
    } catch { Log ("Clear-Disk error: " + $_.Exception.Message) }
  }
  if (-not $cleanOk) { throw "Could not clean the USB disk. Close every Explorer/app window that shows D: (or unplug and re-plug the stick), then try again." }
  Start-Sleep -Seconds 2
  try { Update-HostStorageCache } catch {}
  $left = @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue | Where-Object { $_.Size -gt 0 })
  if ($left.Count -gt 0) { throw "The USB disk still has partitions after clean. Stop." }
  Log "Disk cleaned."

  # --- 5. Raw write ISO to the physical drive (write-through, no OS cache) ---
  $dev = '\\.\PhysicalDrive' + $DiskNumber
  $chunk = 4MB
  Log "Writing ISO to $dev ..."
  $src = [System.IO.File]::Open($IsoPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
  $dst = New-Object System.IO.FileStream($dev, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite, $chunk, [System.IO.FileOptions]::WriteThrough)
  try {
    $buf = New-Object byte[] $chunk
    [long]$total = 0
    [long]$nextReport = 256MB
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($true) {
      $n = $src.Read($buf, 0, $chunk)
      if ($n -le 0) { break }
      $dst.Write($buf, 0, $n)
      $total += $n
      if ($total -ge $nextReport) {
        $mbps = ($total / 1MB) / [math]::Max(0.001, $sw.Elapsed.TotalSeconds)
        Log ("  {0:N1} / {1:N1} MB  ({2:N1} MB/s)" -f ($total / 1MB), ($isoLen / 1MB), $mbps)
        $nextReport += 256MB
      }
    }
    $dst.Flush($true)
    Log ("Wrote {0} bytes in {1:N0} s." -f $total, $sw.Elapsed.TotalSeconds)
    if ($total -ne $isoLen) { throw "Bytes written ($total) do not match ISO size ($isoLen)." }
  }
  finally {
    $src.Dispose()
    $dst.Dispose()
  }

  # --- 6. Clear the old trailing data (old FAT32 backup boot sector at disk end) ---
  $zeros = New-Object byte[] 1MB
  $clean = New-Object System.IO.FileStream($dev, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite, 1MB, [System.IO.FileOptions]::WriteThrough)
  try {
    [void]$clean.Seek($disk.Size - 1MB, [System.IO.SeekOrigin]::Begin)
    $clean.Write($zeros, 0, 1MB)
    $clean.Flush($true)
  }
  finally { $clean.Dispose() }
  Log "Cleared last 1 MB of the disk."

  # --- 7. Verify: compare first and last 1 MB of the ISO with the disk ---
  $iso = [System.IO.File]::Open($IsoPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
  $rd = New-Object System.IO.FileStream($dev, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 1MB, [System.IO.FileOptions]::SequenceScan)
  try {
    $a = New-Object byte[] 1MB; $b = New-Object byte[] 1MB
    [void]$iso.Read($a, 0, 1MB); [void]$rd.Read($b, 0, 1MB)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $h1 = [System.BitConverter]::ToString($sha.ComputeHash($a))
    $h2 = [System.BitConverter]::ToString($sha.ComputeHash($b))
    if ($h1 -ne $h2) { throw "Verify failed: first 1 MB does not match." }
    Log "Verify OK: first 1 MB matches."
    [void]$iso.Seek($isoLen - 1MB, [System.IO.SeekOrigin]::Begin)
    [void]$rd.Seek($isoLen - 1MB, [System.IO.SeekOrigin]::Begin)
    [void]$iso.Read($a, 0, 1MB); [void]$rd.Read($b, 0, 1MB)
    $h1 = [System.BitConverter]::ToString($sha.ComputeHash($a))
    $h2 = [System.BitConverter]::ToString($sha.ComputeHash($b))
    if ($h1 -ne $h2) { throw "Verify failed: last 1 MB does not match." }
    Log "Verify OK: last 1 MB matches."
  }
  finally { $iso.Dispose(); $rd.Dispose() }

  Start-Sleep -Seconds 2
  try { Update-HostStorageCache } catch {}
  $d2 = Get-Disk -Number $DiskNumber
  Log ("Done. Disk {0} is now partition style {1}." -f $DiskNumber, $d2.PartitionStyle)
  Log "USB WRITE SUCCESS"
  exit 0
}
catch {
  Log ("ERROR: " + $_.Exception.Message)
  Log "USB WRITE FAILED"
  exit 1
}
