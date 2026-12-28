#Requires -Version 7.3

<#
.SYNOPSIS
  Claude + Qwen4: Claude Code plans and reviews, the local model writes the code.
    .\start-claude-qwen.ps1                       # asks which project folder
    .\start-claude-qwen.ps1 D:\code\myproject     # or drop a folder on the desktop shortcut

.DESCRIPTION
  Starts the local model in a minimised "Qwen4 worker" window (port 9931, API only) and then Claude
  Code in this window, with one extra tool server (claude-qwen\qwen-worker.py) and planning
  instructions (claude-qwen\planner.md). Your Claude settings, permissions and sign-in apply as
  usual. The model stops when this window ends.

  Model settings such as -Ctx belong to start-qwen4.ps1. To use them, run it first in its own window
  and wait until the model has loaded; this launcher then uses the running model.

  Claude itself runs in the cloud: this mode is not offline. What Claude reads, and the reports and
  diffs of the local model, are sent to Anthropic like in any Claude Code session.
#>
param(
    # project folder; asked for when left out
    [Parameter(Position = 0)] [string]$Project,
    # let Claude use ANTHROPIC_API_KEY (pay per use) instead of your claude.ai sign-in
    [switch]$UseApiKey,
    # more arguments for claude, for example '--model','opus' or '--continue'
    [string[]]$ClaudeArgs = @(),
    # ask nothing and do not wait for Enter at the end (for scripted use)
    [switch]$NoPause,
    # run the checks and show what would start
    [switch]$DryRun,
    # catches extra arguments, such as a second folder, so that they are refused
    [Parameter(ValueFromRemainingArguments)] [string[]]$Rest
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandArgumentPassing = 'Standard'
$dir = "$PSScriptRoot\claude-qwen"; $port = 9931
. "$PSScriptRoot\tools\paths.ps1"
$recentFile = "$dir\recent-projects.txt"
$session = $null; $pause = -not $NoPause; $saved = @{}

function Resolve-Project([string]$Path) {
    $Path = $Path.Trim().Trim('"')
    if (-not $Path -or $Path -match '["\r\n*?<>|]' -or $Path -match '^[\\/]{2}') { throw "'$Path' is not a folder on a local drive." }
    $prov = $null; $drv = $null
    try { $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref]$prov, [ref]$drv).TrimEnd('\') } catch { throw "'$Path' is not a usable folder path (does the drive exist?)." }
    if ($prov.Name -ne 'FileSystem' -or $full -match '^[\\/]{2}') { throw "'$Path' is not a folder on a local drive." }
    if ($full -match '^[A-Za-z]:$') { throw 'Choose a project folder, not a whole drive.' }
    $busy = @($HOME, (Split-Path $HOME), $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:APPDATA, $env:LOCALAPPDATA, $PSScriptRoot, $dir | Where-Object { $_ })
    if ($full -in $busy -or $full -like "$env:SystemRoot\*" -or $full -like "$dir\*") { throw "$full is not a project folder. Choose the folder of one project." }
    if (Test-Path -LiteralPath $full -PathType Leaf) { throw "$full is a file, not a folder." }
    $full
}

function Read-Project {
    $recent = @(if (Test-Path -LiteralPath $recentFile) { Get-Content -LiteralPath $recentFile | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -First 9 })
    while ($true) {
        Write-Host "`nWhich project should Claude and Qwen4 work on?"
        for ($i = 0; $i -lt $recent.Count; $i++) { Write-Host "  $($i + 1)  $($recent[$i])" }
        Write-Host '  B  browse for a folder'
        Write-Host '  or type or paste a folder path (a new one is created)'
        $in = (Read-Host "Choice$(if ($recent) { ' [1]' })").Trim()
        if (-not $in) { if ($recent) { return $recent[0] } else { continue } }
        if ($in -match '^\d$' -and [int]$in -ge 1 -and [int]$in -le $recent.Count) { return $recent[[int]$in - 1] }
        if ($in -match '^[bB]$') {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = [System.Windows.Forms.FolderBrowserDialog]::new(); $dlg.Description = 'Project folder for Claude + Qwen4'; $dlg.UseDescriptionForTitle = $true
            $top = [System.Windows.Forms.Form]@{ TopMost = $true }
            $ok = $dlg.ShowDialog($top) -eq 'OK'; $top.Dispose()
            if (-not $ok) { continue }
            $in = $dlg.SelectedPath
        }
        elseif ($in -notmatch '[\\/~]') { Write-Host 'Give a full path such as D:\code\myproject.' -ForegroundColor Yellow; continue }
        try { return Resolve-Project $in } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
    }
}

function Test-Model { try { (Invoke-RestMethod "http://127.0.0.1:$port/health" -NoProxy -MaximumRedirection 0 -TimeoutSec 2).status -eq 'ok' } catch { $false } }

# Worker windows that have a model, or were opened a moment ago and are about to load one. A window that only
# shows the feed, or whose model has stopped, does not count.
function Get-ModelWindow {
    @(Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" | Where-Object {
        $_.CommandLine -like '*claude-qwen\worker-window.ps1*' -and $_.CommandLine -notlike '*-FeedOnly*' -and
        ((Test-Path -LiteralPath "$dir\run\$($_.ProcessId).model") -or ((Get-Date) - $_.CreationDate).TotalSeconds -lt 4) })
}

try {
    $Host.UI.RawUI.WindowTitle = 'Claude + Qwen4'
    Write-Host '== Claude + Qwen4 ==' -ForegroundColor DarkYellow
    Write-Host 'Claude plans and reviews in this window. Qwen4 writes the code on this PC.'
    if ($Rest) { throw "Unexpected: $($Rest -join ' '). Give (or drop) one project folder at a time." }
    $claude = (Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $claude) { throw 'Claude Code (claude) was not found on this PC.' }
    foreach ($f in "$dir\qwen-worker.py", "$dir\planner.md", "$dir\worker-window.ps1", "$PSScriptRoot\start-qwen4.ps1") { if (-not (Test-Path -LiteralPath $f)) { throw "Missing file: $f" } }
    $python = Resolve-QwenPython
    $exe = Resolve-QwenServer
    try { $null = Resolve-QwenModel }     # this launcher takes no -Quant or -ModelPath, so do not suggest them
    catch { throw ($_.Exception.Message -replace 'Choose with -Quant or -ModelPath, or set QWEN4_MODEL', 'Set QWEN4_MODEL to the full path of the one to use') }

    if ($Project) { $Project = Resolve-Project $Project } elseif ($NoPause) { throw 'Give a project folder.' } else { $Project = Resolve-Project (Read-Project) }
    if (-not (Test-Path -LiteralPath $Project)) {
        if ($DryRun) { Write-Host "Would create $Project" }
        else {
            if (-not $NoPause -and ($null -eq ($answer = Read-Host "$Project does not exist. Create it? [Y/n]") -or $answer -match '^\s*n')) { $pause = $false; return }
            $null = New-Item -ItemType Directory -Path $Project
        }
    }
    Write-Host "Project: $Project" -ForegroundColor Green

    # Claude's own variables: keep the ones you saved in Windows, drop leftovers of a surrounding Claude session.
    $set = @{}
    foreach ($scope in 'Machine', 'User') { $vars = [Environment]::GetEnvironmentVariables($scope); foreach ($k in $vars.Keys) { if ($k -match '^(CLAUDE|ANTHROPIC)') { $set[$k] = $vars[$k] } } }
    # an API key set only in this session counts too, and wins over a saved one
    if ($env:ANTHROPIC_API_KEY) { $set['ANTHROPIC_API_KEY'] = $env:ANTHROPIC_API_KEY }
    if (-not $UseApiKey) { foreach ($k in 'ANTHROPIC_API_KEY', 'ANTHROPIC_AUTH_TOKEN') { if ($set.ContainsKey($k) -or (Test-Path "Env:$k")) { Write-Host "$k is set on this PC but not used here, so this runs on your claude.ai plan$(if ($set.ContainsKey($k)) { ' (-UseApiKey changes that)' })." -ForegroundColor DarkGray }; $set.Remove($k) } }

    # --allowedTools and --mcp-config take several values, so an option with exactly one value comes last.
    $mcpFile = "$dir\run\mcp-$PID.json"
    $a = @('--mcp-config', $mcpFile, '--allowedTools', 'mcp__qwen__status,mcp__qwen__order_diff', '--append-system-prompt-file', "$dir\planner.md") + $ClaudeArgs
    if ($DryRun) { Write-Host "claude $($a -join ' ')"; Write-Host 'Dry run: nothing was started.'; $pause = $false; return }

    # Tell the worker window that this window needs the model, then make sure that it runs.
    $null = New-Item -ItemType Directory -Force "$dir\run"
    $session = "$dir\run\$PID.session"
    Set-Content -LiteralPath $session -Value (Get-Process -Id $PID).StartTime.Ticks
    Get-ChildItem -LiteralPath "$dir\run" -Filter mcp-*.json | Where-Object { -not (Get-Process -Id ([int]($_.BaseName -replace '\D')) -ErrorAction SilentlyContinue) } | Remove-Item -ErrorAction SilentlyContinue
    # how Claude Code starts the worker; ${QWEN_WORKER_PROJECT} is filled in by Claude Code itself
    @{ mcpServers = @{ qwen = @{ command = $python; args = @('-I', '-B', '-X', 'utf8', "$dir\qwen-worker.py"); env = @{ QWEN_WORKER_PROJECT = '${QWEN_WORKER_PROJECT}' }; timeout = 3900000 } } } |
        ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $mcpFile -Encoding utf8
    $up = Test-Model
    $all = @(Get-Process llama-server -ErrorAction SilentlyContinue)
    $unknown = @($all | Where-Object { -not $_.Path })            # started as administrator or by another account
    $foreign = @($all | Where-Object { $_.Path -and $_.Path -ne $exe })     # for example another clone with its own llama.cpp
    # whoever listens on the model's port and is not this setup's llama-server
    $holder = @(Get-QwenPortHolder $port | Where-Object { $_.Path -ne $exe } | ForEach-Object { if ($_.Path) { $_.Path } else { "$($_.ProcessName) (pid $($_.Id))" } }) -join ', '
    $blocked = $false
    if (-not $up -and $holder) {
        Write-Host "Port $port is in use by $holder, so Qwen4 cannot start. If that is a model that is still loading, wait for it; otherwise close it. Then start this again." -ForegroundColor Yellow
        $blocked = $true
    }
    elseif (-not $up -and $unknown) {
        Write-Host "A llama-server started as administrator or by another account is running (pid $($unknown.Id -join ', ')). It may be this setup's model, and two do not fit in memory. Close it in the window that started it." -ForegroundColor Yellow
        $blocked = $NoPause -or "$(Read-Host 'Load Qwen4 anyway? [y/N]')" -notmatch '^\s*y'     # quoted: end of input counts as no
    }
    elseif (-not $up -and $foreign -and -not (Get-ModelWindow)) {
        Write-Host "Another llama-server is running (pid $($foreign.Id -join ', ')), perhaps from qwen4-offline or qwen4-tools-web. Two models of this size do not fit in memory." -ForegroundColor Yellow
        $blocked = $NoPause -or "$(Read-Host 'Load Qwen4 anyway? [y/N]')" -notmatch '^\s*y'
    }
    if ($blocked) { Write-Warning 'Claude starts without its helper.' }
    if (-not $up -and -not $blocked) {
        $window = Get-ModelWindow
        $other = @($all | Where-Object { $_.Path -eq $exe } | Where-Object { (Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)").ParentProcessId -notin $window.ProcessId })
        # a model that a worker window is just shutting down goes away by itself
        foreach ($i in 1..16) { if (-not $other) { break }; if ($other | Where-Object { $p = (Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)").ParentProcessId; $p -and (Get-CimInstance Win32_Process -Filter "ProcessId=$p").CommandLine -notlike '*worker-window.ps1*' }) { break }
            Start-Sleep -Milliseconds 500; $other = @($other | Where-Object { -not $_.HasExited }) }
        if ($other) {
            Write-Host "The model is already running in another mode (Tools + Web, or still loading). Only one fits in this PC's memory." -ForegroundColor Yellow
            if (-not $NoPause -and ($null -eq ($answer = Read-Host 'Stop it and go on? [Y/n]') -or $answer -match '^\s*n')) { $pause = $false; return }
            $other | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 3                 # let Windows hand the memory back
        }
        if (-not $window) {
            Start-Process pwsh -WindowStyle Minimized -ArgumentList '-NoLogo', '-NoProfile', '-File', "`"$dir\worker-window.ps1`""
        }
        Write-Host 'Loading Qwen4 (usually under 20 seconds)...'
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (-not $up -and $clock.Elapsed.TotalMinutes -lt 5) {
            Start-Sleep -Milliseconds 500; $up = Test-Model
            if (-not $up -and $clock.Elapsed.TotalSeconds -gt 8 -and -not (Get-ModelWindow)) { break }
        }
        if ($up) { Write-Host 'Qwen4 is ready. Its window, "Qwen4 worker", is in the taskbar: open it to watch the work.' -ForegroundColor Green }
        else { Write-Warning 'Qwen4 did not start; the "Qwen4 worker" window in the taskbar shows why. Claude starts anyway, without its helper.' }
    }
    elseif ($up) {
        Write-Host 'Qwen4 is already running.' -ForegroundColor Green
        if ($holder) { Write-Host "Port $port is served by $holder, which is not this folder's llama-server. Work orders go to it." -ForegroundColor Yellow }
        if (-not (Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" | Where-Object { $_.CommandLine -like '*claude-qwen\worker-window.ps1*' })) { Start-Process pwsh -WindowStyle Minimized -ArgumentList '-NoLogo', '-NoProfile', '-File', "`"$dir\worker-window.ps1`"", '-FeedOnly' }
    }

    $old = @(if (Test-Path -LiteralPath $recentFile) { Get-Content -LiteralPath $recentFile })
    @($Project) + @($old | Where-Object { $_ -and $_ -ne $Project }) | Select-Object -First 9 | Set-Content -LiteralPath $recentFile -Encoding utf8

    foreach ($v in @(Get-ChildItem Env: | Where-Object { $_.Name -match '^(CLAUDE|ANTHROPIC)|^QWEN_WORKER_' })) { $saved[$v.Name] = $v.Value; Remove-Item -LiteralPath "Env:$($v.Name)" }
    foreach ($k in $set.Keys) { Set-Item -LiteralPath "Env:$k" -Value $set[$k] }
    $env:QWEN_WORKER_PROJECT = $Project
    Push-Location -LiteralPath $Project
    try { & $claude @a; $code = $LASTEXITCODE }
    finally {
        Remove-Item Env:QWEN_WORKER_PROJECT -ErrorAction SilentlyContinue
        foreach ($k in $set.Keys) { Remove-Item -LiteralPath "Env:$k" -ErrorAction SilentlyContinue }
        foreach ($k in $saved.Keys) { Set-Item -LiteralPath "Env:$k" -Value $saved[$k] }
        Pop-Location -ErrorAction SilentlyContinue
    }
    if ($code -eq 0) { $pause = $false } else { Write-Host "Claude ended with code $code." -ForegroundColor Yellow }
}
catch { Write-Host "`nCould not start: $($_.Exception.Message)" -ForegroundColor Red }
finally {
    if ($session) { Remove-Item -LiteralPath $session, "$dir\run\mcp-$PID.json" -ErrorAction SilentlyContinue }     # the worker window sees this and stops the model
    if ($pause) { $null = Read-Host 'Press Enter to close this window' }
}
