# ZapShell :: tui.ps1
# Small, dependency-free rendering helpers for the CLI. Plain-text fallback is the default so
# output stays pipeable and diffable; ANSI is only used when the terminal supports it.

function ZapTable {
    param(
        $Rows,
        [string[]]$Columns,
        [int]$MaxWidth = 34
    )

    $rows = @($Rows)
    if (-not $rows) { return '' }
    if (-not $Columns) { $Columns = @($rows[0].PSObject.Properties.Name) }

    $widths = @{}
    foreach ($c in $Columns) { $widths[$c] = (ZapStrip ([string]$c)).Length }

    foreach ($r in $rows) {
        foreach ($c in $Columns) {
            $v = ZapStrip ([string]$r.$c)
            if ($v.Length -gt $MaxWidth) { $v = $v.Substring(0, $MaxWidth) + '…' }
            if ($v.Length -gt $widths[$c]) { $widths[$c] = $v.Length }
        }
    }

    $sep = ($Columns | ForEach-Object { ('-' * ($widths[$_] + 2)) }) -join '+'
    $out = New-Object System.Collections.ArrayList
    [void]$out.Add($sep)

    $header = ($Columns | ForEach-Object { ' ' + (ZapPad $_ $widths[$_]) }) -join '|'
    [void]$out.Add(ZapColor '1;35' $header)
    [void]$out.Add($sep)

    foreach ($r in $rows) {
        $cells = New-Object System.Collections.ArrayList
        foreach ($c in $Columns) {
            $v = [string]$r.$c
            $clean = ZapStrip $v
            if ($clean.Length -gt $MaxWidth) { $v = $v.Substring(0, $MaxWidth) + '…' }
            [void]$cells.Add(' ' + (ZapPad $v $widths[$c]))
        }
        [void]$out.Add(($cells -join '|'))
    }
    [void]$out.Add($sep)

    return ($out -join "`n")
}

function ZapPad {
    param([string]$Text, [int]$Width, [switch]$Right)
    $clean = ZapStrip $Text
    $pad = [math]::Max(0, $Width - $clean.Length)
    if ($Right) { return (' ' * $pad) + $Text }
    return $Text + (' ' * $pad)
}

function ZapPanel {
    param([string]$Title, [string[]]$Lines, [int]$Width = 68)

    $out = New-Object System.Collections.ArrayList
    [void]$out.Add(ZapColor '1;36' ('┌' + ('─' * $Width) + '┐'))
    if ($Title) { [void]$out.Add(ZapColor '1;36' ('│ ' + (ZapPad (ZapStrip $Title) $Width) + ' │')) }
    foreach ($l in $Lines) {
        $clean = ZapStrip ([string]$l)
        $text = if ($clean.Length -gt $Width - 2) { $clean.Substring(0, $Width - 2) } else { $l }
        [void]$out.Add(('│ ' + (ZapPad $text ($Width - 2)) + ' │'))
    }
    [void]$out.Add(ZapColor '1;36' ('└' + ('─' * $Width) + '┘'))
    return ($out -join "`n")
}

function ZapBar {
    param([double]$Ratio, [int]$Width = 20, [string]$Color = '1;32')
    $r = [math]::Max(0.0, [math]::Min(1.0, $Ratio))
    $filled = [int][math]::Round($r * $Width)
    return ZapColor $Color (('█' * $filled)) + ('░' * ($Width - $filled))
}

function ZapRow {
    param([string]$Label, $Value, [string]$Color = '1;33')
    return (ZapColor $Color (ZapPad $Label 22)) + ' ' + $Value
}
