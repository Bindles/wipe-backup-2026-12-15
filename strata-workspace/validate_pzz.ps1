$errors = @()
$code = Get-Content 'C:\Users\B1NDL\Documents\Strata\Workspace\pzz.ps1' -Raw
[System.Management.Automation.PSParser]::Tokenize($code, [ref]$errors) | Out-Null

if ($errors.Count) {
    Write-Host "Found $($errors.Count) parse error(s):" -ForegroundColor Red
    foreach ($err in $errors) {
        Write-Host "Line $($err.ErrorPosition.Line): $($err.Message)" -ForegroundColor Yellow
        # Print the actual error string
        $str = $err.ToString()
        if ($str) { Write-Host "  -> $str" }
    }
    exit 1
} else {
    Write-Host 'Syntax OK'
}
