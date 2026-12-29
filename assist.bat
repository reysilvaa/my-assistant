@echo off
if /i "%~1"=="mic" (
    type nul > "%TEMP%\waifu_ptt_trigger"
    exit /b 0
)
if /i "%~1"=="show" (
    type nul > "%TEMP%\chelsea_show_trigger"
    exit /b 0
)
set "ASSIST_ROOT=%~dp0"
set "ASSIST_CMD=%~1"
powershell -NoProfile -ExecutionPolicy Bypass -Command "& { $lines = Get-Content -LiteralPath '%~f0'; $idx = [Array]::IndexOf($lines, '#__PS__'); Invoke-Expression (($lines[($idx+1)..($lines.Length-1)]) -join [Environment]::NewLine) }"
exit /b %ERRORLEVEL%
#__PS__
$RootDir = $env:ASSIST_ROOT.TrimEnd('\')
$Cmd = if ($env:ASSIST_CMD) { $env:ASSIST_CMD.ToLower() } else { "run" }

if ($Cmd -eq "install") {
    $ErrorActionPreference = "Stop"
    $BinDir = Join-Path $env:USERPROFILE ".local\bin"
    $PiperDir = Join-Path $env:USERPROFILE ".local\share\piper-voices"
    $WhisperDir = Join-Path $env:USERPROFILE ".local\share\whisper.cpp"
    $GodotVer = "4.4.1-stable"

    New-Item -ItemType Directory -Force -Path $BinDir, $PiperDir, (Join-Path $WhisperDir "models") | Out-Null
    $env:PATH = "$BinDir;$env:PATH"

    Write-Host "==> [1/5] Install Godot $GodotVer (Windows x64)"
    $GodotExe = Join-Path $BinDir "godot.exe"
    if (-not (Test-Path $GodotExe)) {
        $TmpZip = Join-Path $env:TEMP "godot_$GodotVer.zip"
        Invoke-WebRequest -Uri "https://github.com/godotengine/godot/releases/download/$GodotVer/Godot_v${GodotVer}_win64.exe.zip" -OutFile $TmpZip -UseBasicParsing
        Expand-Archive -Path $TmpZip -DestinationPath $BinDir -Force
        $Extracted = Join-Path $BinDir "Godot_v${GodotVer}_win64.exe"
        if (Test-Path $Extracted) { Move-Item -Force $Extracted $GodotExe }
        Remove-Item -Force $TmpZip -ErrorAction SilentlyContinue
    } else { Write-Host "    godot already installed: $GodotExe" }

    Write-Host "==> [2/5] Install piper-tts & voice model"
    $PiperVenv = Join-Path $env:USERPROFILE ".local\share\pipx\venvs\piper-tts"
    $PiperPy = Join-Path $PiperVenv "Scripts\python.exe"
    if (-not (Test-Path $PiperPy)) {
        if (Get-Command python -ErrorAction SilentlyContinue) {
            python -m venv $PiperVenv
            & $PiperPy -m pip install --upgrade pip
            & $PiperPy -m pip install piper-tts
            & $PiperPy -m pip install --only-binary=:all: pyopenjtalk
            if ($LASTEXITCODE -ne 0) { Write-Warning "pyopenjtalk prebuilt wheel not available; continuing without it." }
        } else { Write-Warning "python not found in PATH! Install Python 3.10+ first." }
    } else { Write-Host "    piper-tts venv already exists" }

    $PiperBase = "https://huggingface.co/rhasspy/piper-voices/resolve/main/ja/ja_JP/hi_fi_captain/medium"
    foreach ($f in @("ja_JP-hi_fi_captain-medium.onnx", "ja_JP-hi_fi_captain-medium.onnx.json")) {
        $p = Join-Path $PiperDir $f
        if (-not (Test-Path $p)) { Invoke-WebRequest -Uri "$PiperBase/$f" -OutFile $p -UseBasicParsing }
    }

    Write-Host "==> [3/5] Install faster-whisper, sounddevice, edge-tts & VOICEVOX"
    if (Test-Path $PiperPy) {
        & $PiperPy -m pip install --quiet faster-whisper sounddevice edge-tts
        & $PiperPy -m pip install --quiet "https://github.com/VOICEVOX/voicevox_core/releases/download/0.17.1/voicevox_core-0.17.1-cp310-abi3-win_amd64.whl"
    }
    $VvAssets = Join-Path $env:USERPROFILE ".local\share\voicevox_core\assets"
    if (-not (Test-Path (Join-Path $VvAssets "models\vvms\0.vvm"))) {
        New-Item -ItemType Directory -Force -Path $VvAssets | Out-Null
        $VvDl = Join-Path $env:TEMP "vv_dl.exe"
        Invoke-WebRequest -Uri "https://github.com/VOICEVOX/voicevox_core/releases/download/0.17.1/download-windows-x64.exe" -OutFile $VvDl -UseBasicParsing
        "y" | & $VvDl --output $VvAssets --only onnxruntime --only dict --only models --models-pattern "0.vvm" --devices cpu
        Remove-Item -Force $VvDl -ErrorAction SilentlyContinue
    } else { Write-Host "    VOICEVOX assets already installed" }

    Write-Host "==> [4/5] Build sysd.exe & fetch default MCP (feat/default-mcp)"
    if (Get-Command go -ErrorAction SilentlyContinue) {
        Push-Location (Join-Path $RootDir "godot\scripts\sysd")
        go build -ldflags="-s -w" -o (Join-Path $RootDir "godot\scripts\system\sysd.exe") ./cmd/sysd
        Pop-Location
        $McpDir = Join-Path $env:LOCALAPPDATA "anime-assist"
        $McpSrc = Join-Path $McpDir "mcp-src"
        $McpBin = Join-Path $McpDir "default-mcp.exe"
        $McpFile = Join-Path $McpDir "mcp.json"
        $RepoUrl = (git -C $RootDir remote get-url origin 2>$null)
        if (-not $RepoUrl) { $RepoUrl = "https://github.com/reysilvaa/my-assistant.git" }
        New-Item -ItemType Directory -Force -Path $McpDir | Out-Null
        if (Test-Path (Join-Path $McpSrc ".git")) {
            git -C $McpSrc fetch --depth 1 origin feat/default-mcp
            git -C $McpSrc reset --hard FETCH_HEAD
        } else {
            git clone --branch feat/default-mcp --depth 1 $RepoUrl $McpSrc
        }
        Push-Location (Join-Path $McpSrc "godot\scripts\sysd")
        go build -ldflags="-s -w" -o $McpBin ./cmd/sysd
        Pop-Location
        if (-not (Test-Path $McpFile)) {
            @{ mcpServers = @{
                browser = @{ command = $McpBin; args = @("mcp", "browser") }
                desktop = @{ command = $McpBin; args = @("mcp", "desktop") }
                shell   = @{ command = $McpBin; args = @("mcp", "shell") }
            } } | ConvertTo-Json -Depth 4 | Set-Content -Path $McpFile -Encoding UTF8
            Write-Host "    Installed default MCP config: $McpFile"
        }
    } else { Write-Warning "go not found in PATH! Install Go to build sysd.exe." }

    Write-Host "==> [5/5] Setup .env"
    $EnvFile = Join-Path $RootDir ".env"
    if (-not (Test-Path $EnvFile)) {
        Copy-Item (Join-Path $RootDir ".env.example") $EnvFile
        Write-Host "    Created $EnvFile - isi RDHX_API_KEY sebelum run!"
    } else { Write-Host "    .env already exists" }

    Write-Host "`nSelesai! Jalankan: .\assist.bat"
    exit 0
}

if ($Cmd -ne "run") {
    Write-Error "Usage: assist.bat [run|install|mic|show]"
    exit 1
}

$ErrorActionPreference = "SilentlyContinue"
$EnvFile = Join-Path $RootDir ".env"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line -match "^([^=]+)=(.*)$") {
            [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim(), "Process")
        }
    }
}
if (-not $env:SYSD_TOKEN) { $env:SYSD_TOKEN = [guid]::NewGuid().ToString("N") }

Get-CimInstance Win32_Process | Where-Object {
    $_.CommandLine -like "*godot*--path*$RootDir*" -or
    $_.CommandLine -like "*piper_daemon.py*" -or
    $_.CommandLine -like "*sysd.exe*daemon*" -or
    $_.CommandLine -like "*discord-voice*bot.mjs*"
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Milliseconds 300

$BundledExe = Join-Path $RootDir "chelsea.exe"
if (Test-Path $BundledExe) {
    $SysdExe = Join-Path $RootDir "godot\scripts\system\sysd.exe"
    if (Test-Path $SysdExe) { Start-Process -FilePath $SysdExe -ArgumentList "daemon" -WindowStyle Hidden }
    Start-Process -FilePath $BundledExe
    exit 0
}
$GodotExe = Join-Path $env:USERPROFILE ".local\bin\godot.exe"
if (-not (Test-Path $GodotExe)) {
    $Found = Get-Command godot -ErrorAction SilentlyContinue
    if ($Found) { $GodotExe = $Found.Source }
}
if (-not (Test-Path $GodotExe)) {
    Write-Host "Godot belum terinstall, menjalankan install otomatis..."
    & (Join-Path $RootDir "assist.bat") install
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $GodotExe)) {
        Write-Host "Gagal install Godot. Cek koneksi internet lalu coba lagi."
        exit 1
    }
}
$SysdExe = Join-Path $RootDir "godot\scripts\system\sysd.exe"
$PiperPy = Join-Path $env:USERPROFILE ".local\share\pipx\venvs\piper-tts\Scripts\python.exe"
if (-not (Test-Path $PiperPy)) {
    $PyCmd = Get-Command python -ErrorAction SilentlyContinue
    $PiperPy = if ($PyCmd) { $PyCmd.Source } else { "" }
}

if ((Get-Command go -ErrorAction SilentlyContinue) -and (-not (Test-Path $SysdExe))) {
    Push-Location (Join-Path $RootDir "godot\scripts\sysd")
    go build -ldflags="-s -w" -o $SysdExe ./cmd/sysd
    Pop-Location
}

if ($PiperPy -and (Test-Path (Join-Path $RootDir 'godot\scripts\audio\piper_daemon.py'))) {
    Start-Process -FilePath $PiperPy -ArgumentList "`"$(Join-Path $RootDir 'godot\scripts\audio\piper_daemon.py')`"" -WindowStyle Hidden
}
if (Test-Path $SysdExe) { Start-Process -FilePath $SysdExe -ArgumentList "daemon" -WindowStyle Hidden }

$BotScript = Join-Path $RootDir "discord-voice\bot.mjs"
if ($env:DISCORD_BOT_TOKEN -and (Get-Command node -ErrorAction SilentlyContinue) -and (Test-Path $BotScript)) {
    Start-Process -FilePath "node" -ArgumentList "`"$BotScript`"" -WindowStyle Hidden
}

$GodotDir = Join-Path $RootDir "godot"
if (-not (Test-Path (Join-Path $GodotDir ".godot\global_script_class_cache.cfg"))) {
    & $GodotExe --headless --import --quit --path $GodotDir | Out-Null
}
Start-Process -FilePath $GodotExe -ArgumentList "--path `"$GodotDir`""
