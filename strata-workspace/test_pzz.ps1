$errors = @()
$tokens = [System.Management.Automation.PSParser]::Tokenize((Get-Content 'pzz.ps1' -Raw), [ref]$errors)
if ($errors.Count) {
    $errors | ForEach-Object { $_.ToString() }
    exit 1
} else {
    Write-Host 'Syntax OK'
}
