$ErrorActionPreference = "SilentlyContinue"

$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$EnvFile = Join-Path $RootDir ".env"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line -match "^([^=]+)=(.*)$") {
            [Environment]::SetEnvironmentVariable($matches[1].Trim(), $matches[2].Trim(), "Process")
        }
    }
}

# Stop existing instances
Get-CimInstance Win32_Process | Where-Object {
    $_.CommandLine -like "*godot*--path*$RootDir*" -or
    $_.CommandLine -like "*piper_daemon.py*" -or
    $_.CommandLine -like "*sysd.exe*daemon*" -or
    $_.CommandLine -like "*discord-voice*bot.mjs*"
} | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

Start-Sleep -Milliseconds 300

$GodotExe = Join-Path $env:USERPROFILE ".local\bin\godot.exe"
$SysdExe = Join-Path $RootDir "godot\scripts\system\sysd.exe"
$PiperPy = Join-Path $env:USERPROFILE ".local\share\pipx\venvs\piper-tts\Scripts\python.exe"
if (-not (Test-Path $PiperPy)) { $PiperPy = "python" }

# Rebuild sysd.exe if Go is available and binary is missing
if ((Get-Command go -ErrorAction SilentlyContinue) -and (-not (Test-Path $SysdExe))) {
    Push-Location (Join-Path $RootDir "godot\scripts\sysd")
    go build -o $SysdExe ./cmd/sysd
    Pop-Location
}

# Start TTS daemon
$PiperScript = Join-Path $RootDir "godot\scripts\audio\piper_daemon.py"
Start-Process -FilePath $PiperPy -ArgumentList "`"$PiperScript`"" -WindowStyle Hidden

# Start sysd daemon
if (Test-Path $SysdExe) {
    Start-Process -FilePath $SysdExe -ArgumentList "daemon" -WindowStyle Hidden
}

# Start Discord bot if token is set
$BotScript = Join-Path $RootDir "discord-voice\bot.mjs"
if ($env:DISCORD_BOT_TOKEN -and (Get-Command node -ErrorAction SilentlyContinue) -and (Test-Path $BotScript)) {
    Start-Process -FilePath "node" -ArgumentList "`"$BotScript`"" -WindowStyle Hidden
}

# Import Godot project if class cache or imported dir is missing, then launch
$GodotDir = Join-Path $RootDir "godot"
if (-not (Test-Path (Join-Path $GodotDir ".godot\global_script_class_cache.cfg"))) {
    & $GodotExe --headless --import --quit --path $GodotDir | Out-Null
}
Start-Process -FilePath $GodotExe -ArgumentList "--path `"$GodotDir`""
