#Requires -Version 7.3
# Checks that need no model and no GPU:  pwsh -NoProfile -File tests\Test-Launchers.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script:bad = 0
function Check($name, $ok, $detail) { if ($ok) { Write-Host "PASS  $name" } else { Write-Host "FAIL  $name  $detail" -ForegroundColor Red; $script:bad++ } }

foreach ($f in Get-ChildItem $root -Recurse -Filter *.ps1) {
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$errors)
    Check "parses: $($f.Name)" (-not $errors) ($errors | Select-Object -First 1)
}

. "$root\tools\offline-common.ps1"
Check 'tuning flag accepted' ((Get-OfflineFlagKind '--temp').Kind -eq 'number')
Check 'underscore spelling is the same flag' ((Get-OfflineFlagKind '--top_k').Kind -eq 'number')
foreach ($flag in '--tools', '--mcp-servers-config', '-hf', '--model-url', '--rpc') { Check "not allowed through -Extra: $flag" (-not (Get-OfflineFlagKind $flag).Kind) }
Check '--host is for the launcher only' ((Get-OfflineFlagKind '--host').Kind -eq 'launcher-value')
Check 'number check' ($null -eq (Test-OfflineValue 'number' '0.7') -and (Test-OfflineValue 'number' '1; calc'))
Check 'word check refuses paths' ([bool](Test-OfflineValue 'word' 'C:\x'))
Check 'json check refuses links' ([bool](Test-OfflineValue 'json' '{"a":"http://x"}'))

# A stand-in server and model, so the launcher checks can run without the real ones.
$tmp = Join-Path ([IO.Path]::GetTempPath()) "qwen4-test-$PID"
$null = New-Item -ItemType Directory -Force "$tmp\b1"
Set-Content "$tmp\b1\llama-server.exe" 'stand-in'; Set-Content "$tmp\test-IQ4_XS.gguf" 'stand-in'
$oldServer, $oldModel = $env:QWEN4_LLAMA_SERVER, $env:QWEN4_MODEL      # put back afterwards
$env:QWEN4_LLAMA_SERVER = "$tmp\b1\llama-server.exe"; $env:QWEN4_MODEL = "$tmp\test-IQ4_XS.gguf"
try {
    $out = & "$root\start-qwen4.ps1" -DryRun *>&1 | Out-String
    Check 'model server dry run passes' ($out -match 'Dry run: launcher checks passed') $out
    Check 'API only, bound to this PC' ($out -match '--host 127\.0\.0\.1' -and $out -match '--no-ui') $out
    foreach ($folder in 'C:\', $HOME, $root) {
        $out = & (Get-Process -Id $PID).Path -NoProfile -File "$root\start-claude-qwen.ps1" $folder -DryRun -NoPause *>&1 | Out-String
        # without Claude Code installed the launcher stops earlier, which is fine here
        Check "not a project folder: $folder" ($out -match 'Could not start') $out
    }
    if (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue) {
        $out = & (Get-Process -Id $PID).Path -NoProfile -File "$root\start-claude-qwen.ps1" "$tmp\my project" -DryRun -NoPause *>&1 | Out-String
        Check 'a project folder with a space is accepted' ($out -match 'Dry run: nothing was started') $out
    }

    # Ports: a stand-in that answers /health like a loaded model, and one that only holds its port.
    $ready = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $ready.Start()
    $silent = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0); $silent.Start()
    $answer = Start-ThreadJob -ArgumentList $ready -ScriptBlock {
        param($listener)
        $reply = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: 15`r`nConnection: close`r`n`r`n{`"status`":`"ok`"}")
        while ($true) {
            $client = $listener.AcceptTcpClient(); $stream = $client.GetStream()
            $null = $stream.Read([byte[]]::new(4096), 0, 4096); $stream.Write($reply, 0, $reply.Length); $client.Close()
        }
    }
    $held = $silent.LocalEndpoint.Port
    $out = try { & "$root\start-qwen4.ps1" -Port $held *>&1 | Out-String } catch { $_.Exception.Message }
    Check 'model server refuses a port that is in use' ($out -match "Port $held is already in use") $out

    # The whole launcher, in a copy with a stand-in claude and a worker window that only leaves a mark.
    $copy = "$tmp\copy"
    $null = New-Item -ItemType Directory -Force "$copy\claude-qwen", "$copy\models", "$tmp\bin", "$tmp\other"
    Copy-Item "$root\start-qwen4.ps1" $copy; Copy-Item "$root\tools" $copy -Recurse
    Copy-Item "$root\claude-qwen\qwen-worker.py", "$root\claude-qwen\planner.md" "$copy\claude-qwen"
    Set-Content "$copy\claude-qwen\worker-window.ps1" 'param([switch]$FeedOnly) if (-not $FeedOnly) { Set-Content "$PSScriptRoot\model-window" 1 }'
    Set-Content "$tmp\bin\claude.cmd" '@if "%ANTHROPIC_API_KEY%"=="stand-in-key" (echo claude got the session key) else (echo claude did not get the session key)'
    # -Ask leaves -NoPause out; the empty input makes every question meet the end of input
    function Start-Copy([int]$Port, [switch]$UseApiKey, [switch]$Ask) {
        (Get-Content "$root\start-claude-qwen.ps1" -Raw).Replace('$port = 9931', "`$port = $Port") | Set-Content "$copy\start-claude-qwen.ps1"
        $more = @(if ($UseApiKey) { '-UseApiKey' }; if (-not $Ask) { '-NoPause' })
        @() | & (Get-Process -Id $PID).Path -NoProfile -File "$copy\start-claude-qwen.ps1" "$tmp\project" @more *>&1 | Out-String
    }
    $oldPath, $oldKey = $env:PATH, $env:ANTHROPIC_API_KEY
    $env:PATH = "$tmp\bin;$env:PATH"; $env:ANTHROPIC_API_KEY = 'stand-in-key'

    $out = Start-Copy $ready.LocalEndpoint.Port -UseApiKey
    Check '-UseApiKey passes a key set only in this session' ($out -match 'claude got the session key') $out
    Check 'another program on the model port is named' ($out -match 'which is not this folder') $out
    $out = Start-Copy $ready.LocalEndpoint.Port
    Check 'without -UseApiKey the key is not passed' ($out -match 'claude did not get the session key') $out

    $out = Start-Copy $held
    Check 'no model is loaded onto a port in use' ($out -match "Port $held is in use" -and $out -match 'without its helper' -and -not (Test-Path "$copy\claude-qwen\model-window")) $out

    Copy-Item "$env:SystemRoot\System32\PING.EXE" "$tmp\other\llama-server.exe"
    $other = Start-Process "$tmp\other\llama-server.exe" -ArgumentList '-n', '120', '127.0.0.1' -WindowStyle Hidden -PassThru
    $silent.Stop()                                 # its port is free again
    $out = Start-Copy $held
    Check 'a llama-server from another folder stops a second model' ($out -match 'Another llama-server is running' -and $out -match 'without its helper' -and -not (Test-Path "$copy\claude-qwen\model-window")) $out
    $out = Start-Copy $held -Ask
    Check 'no answer to "Load Qwen4 anyway?" counts as no' ($out -match 'without its helper' -and -not (Test-Path "$copy\claude-qwen\model-window")) $out

    Set-Content "$copy\models\one.gguf" 'stand-in'; Set-Content "$copy\models\two.gguf" 'stand-in'
    $env:QWEN4_MODEL = $null
    $out = Start-Copy $held
    Check 'several models: only advice this launcher can follow' ($out -match 'Set QWEN4_MODEL' -and $out -notmatch '-Quant') $out
}
finally {
    if ($other) { Stop-Process -InputObject $other -Force -ErrorAction SilentlyContinue; $null = $other.WaitForExit(5000) }
    if ($ready) { $ready.Stop(); $silent.Stop() }
    if ($answer) { Remove-Job $answer -Force }
    if ($oldPath) { $env:PATH = $oldPath; $env:ANTHROPIC_API_KEY = $oldKey }
    $env:QWEN4_LLAMA_SERVER = $oldServer; $env:QWEN4_MODEL = $oldModel
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
if ($script:bad) { Write-Host "`n$($script:bad) check(s) failed." -ForegroundColor Red; exit 1 }
Write-Host "`nAll checks passed."
