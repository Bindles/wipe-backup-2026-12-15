$ErrorActionPreference = 'SilentlyContinue'

"=== ACTIVATION (non-admin view) ==="
Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationId='55c92734-d682-4d71-983e-d6ec3f16059f'" |
  ForEach-Object {
    "Name:           {0}" -f $_.Name
    "Description:    {0}" -f $_.Description
    "Partial key:    {0}" -f $_.PartialProductKey
    "License status: {0}" -f $_.LicenseStatus
  }

"=== EDITION ==="
(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').ProductName
(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuild

"=== FIRMWARE MSDM KEY (embedded licence) ==="
Get-CimInstance -Namespace root\cimv2 -ClassName SoftwareLicensingService |
  Select-Object OA3xOriginalProductKey, OA3xOriginalProductKeyDescription | Format-List

"=== DONE ==="
