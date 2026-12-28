#Requires -Version 7.3

<#
.SYNOPSIS
  The "Qwen4 worker" window. Runs the local model (start-qwen4.ps1, port 9931) and shows
  live what it is doing for Claude. Started by start-claude-qwen.ps1; closing it stops the model.
  It closes by itself when the last Claude + Qwen4 window has ended.
#>
param(
    # the model already runs in another window: only show the feed
    [switch]$FeedOnly
)
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot; $root = Split-Path -Parent $dir
$feed = "$dir\live.log"; $serverLog = "$root\logs\server-claude-qwen.log"
$Host.UI.RawUI.WindowTitle = 'Qwen4 worker'
$null = New-Item -ItemType Directory -Force "$dir\run", "$root\logs"
try { Set-Content -LiteralPath $feed -Value '' -NoNewline } catch { }
Get-ChildItem -LiteralPath "$dir\run" -Filter *.model | Where-Object { -not (Get-Process -Id ([int]$_.BaseName) -ErrorAction SilentlyContinue) } | Remove-Item -ErrorAction SilentlyContinue
Write-Host '== Qwen4 worker ==' -ForegroundColor Cyan
Write-Host "What the local model does for Claude shows up here. $(if ($FeedOnly) { 'The model runs in its own window.' } else { 'Closing this window stops the model.' })"

$show = {
    param($feed)
    Get-Content -LiteralPath $feed -Wait -Encoding utf8 | ForEach-Object {
        $c = switch -Regex ($_) { '^WORK ORDER' { 'Cyan'; break } '^(DONE|\s+PASSED)' { 'Green'; break } '^\s+(FAILED|STOPPED|refused)' { 'Yellow'; break }
            '^(BLOCKED|CHECKS_FAIL|ERROR|STUCK|OUT_OF|CONTEXT_FULL|CANCELLED|UNDONE)' { 'Red'; break } '^\s+\[\d+\]' { 'White'; break } default { 'DarkGray' } }
        Write-Host $_ -ForegroundColor $c
    }
}
# Ends the model once no Claude + Qwen4 window is left, also when that window was simply closed.
$watch = {
    param($run, $owner, $feedOnly)
    $empty = 0
    while ($empty -lt 3) {
        Start-Sleep -Seconds 2
        $alive = @(Get-ChildItem -LiteralPath $run -Filter *.session -ErrorAction SilentlyContinue | Where-Object {
            $p = Get-Process -Id ([int]$_.BaseName) -ErrorAction SilentlyContinue
            $same = $p -and "$($p.StartTime.Ticks)" -eq "$(Get-Content -LiteralPath $_.FullName -TotalCount 1 -ErrorAction SilentlyContinue)"
            if (-not $same) { Remove-Item -LiteralPath $_.FullName -ErrorAction SilentlyContinue }
            $same })
        $empty = if ($alive) { 0 } else { $empty + 1 }
    }
    Remove-Item -LiteralPath "$run\$owner.model" -ErrorAction SilentlyContinue      # from now on a new launcher starts its own window
    if (-not $feedOnly) {
        Get-CimInstance Win32_Process -Filter "Name='llama-server.exe' AND ParentProcessId=$owner" | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    }
}
$jobs = @((Start-ThreadJob -StreamingHost $Host -ScriptBlock $show -ArgumentList $feed), (Start-ThreadJob -ScriptBlock $watch -ArgumentList "$dir\run", $PID, $FeedOnly.IsPresent))
$failed = $false
try {
    if ($FeedOnly) { $null = Wait-Job $jobs[1] }
    else {
        # This marker tells the launcher that this window has a model (running or loading).
        Set-Content -LiteralPath "$dir\run\$PID.model" -Value ''
        try { & "$root\start-qwen4.ps1" *> $serverLog } finally { Remove-Item -LiteralPath "$dir\run\$PID.model" -ErrorAction SilentlyContinue }
        # still wanted? then the model stopped by itself, and the reason is in its log
        $failed = [bool](Get-ChildItem -LiteralPath "$dir\run" -Filter *.session -ErrorAction SilentlyContinue)
    }
}
catch { $failed = $true; Write-Host "`n$($_.Exception.Message)" -ForegroundColor Red; "$($_.Exception.Message)" >> $serverLog }
finally {
    if ($failed) {
        Write-Host "`nThe model stopped. Start the 'Claude + Qwen4' shortcut again to bring it back. The end of its log ($serverLog):" -ForegroundColor Red
        Get-Content -LiteralPath $serverLog -Tail 12 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
        $null = Wait-Job $jobs[1]                  # keep the message readable until Claude is closed
    }
    [Environment]::Exit(0)                         # Get-Content -Wait cannot be stopped politely
}
