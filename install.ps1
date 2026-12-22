$ErrorActionPreference = "Stop"

$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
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
    $Url = "https://github.com/godotengine/godot/releases/download/$GodotVer/Godot_v${GodotVer}_win64.exe.zip"
    Invoke-WebRequest -Uri $Url -OutFile $TmpZip -UseBasicParsing
    Expand-Archive -Path $TmpZip -DestinationPath $BinDir -Force
    $Extracted = Join-Path $BinDir "Godot_v${GodotVer}_win64.exe"
    if (Test-Path $Extracted) { Move-Item -Force $Extracted $GodotExe }
    Remove-Item -Force $TmpZip -ErrorAction SilentlyContinue
} else {
    Write-Host "    godot already installed: $GodotExe"
}

Write-Host "==> [2/5] Install piper-tts & voice model"
$PiperVenv = Join-Path $env:USERPROFILE ".local\share\pipx\venvs\piper-tts"
$PiperPy = Join-Path $PiperVenv "Scripts\python.exe"
if (-not (Test-Path $PiperPy)) {
    if (Get-Command python -ErrorAction SilentlyContinue) {
        python -m venv $PiperVenv
        & $PiperPy -m pip install --upgrade pip
        & $PiperPy -m pip install piper-tts
        & $PiperPy -m pip install --only-binary=:all: pyopenjtalk
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "pyopenjtalk prebuilt wheel not available; continuing without it (install Visual Studio Build Tools if needed)."
        }
    } else {
        Write-Warning "python not found in PATH! Install Python 3.10+ first."
    }
} else {
    Write-Host "    piper-tts venv already exists"
}

$PiperBase = "https://huggingface.co/rhasspy/piper-voices/resolve/main/ja/ja_JP/hi_fi_captain/medium"
$OnnxPath = Join-Path $PiperDir "ja_JP-hi_fi_captain-medium.onnx"
$JsonPath = Join-Path $PiperDir "ja_JP-hi_fi_captain-medium.onnx.json"
if (-not (Test-Path $OnnxPath)) {
    Invoke-WebRequest -Uri "$PiperBase/ja_JP-hi_fi_captain-medium.onnx" -OutFile $OnnxPath -UseBasicParsing
}
if (-not (Test-Path $JsonPath)) {
    Invoke-WebRequest -Uri "$PiperBase/ja_JP-hi_fi_captain-medium.onnx.json" -OutFile $JsonPath -UseBasicParsing
}

Write-Host "==> [3/5] Install faster-whisper (STT)"
if (Test-Path $PiperPy) {
    & $PiperPy -m pip install --quiet faster-whisper
}

Write-Host "==> [4/5] Install VOICEVOX, sounddevice (mic) & build sysd.exe"
if (Test-Path $PiperPy) {
    & $PiperPy -m pip install --quiet sounddevice edge-tts
    & $PiperPy -m pip install --quiet "https://github.com/VOICEVOX/voicevox_core/releases/download/0.17.1/voicevox_core-0.17.1-cp310-abi3-win_amd64.whl"
}
$VvAssets = Join-Path $env:USERPROFILE ".local\share\voicevox_core\assets"
if (-not (Test-Path (Join-Path $VvAssets "models\vvms\0.vvm"))) {
    New-Item -ItemType Directory -Force -Path $VvAssets | Out-Null
    $VvDl = Join-Path $env:TEMP "vv_dl.exe"
    Invoke-WebRequest -Uri "https://github.com/VOICEVOX/voicevox_core/releases/download/0.17.1/download-windows-x64.exe" -OutFile $VvDl -UseBasicParsing
    "y" | & $VvDl --output $VvAssets --only onnxruntime --only dict --only models --models-pattern "0.vvm" --devices cpu
    Remove-Item -Force $VvDl -ErrorAction SilentlyContinue
} else {
    Write-Host "    VOICEVOX assets already installed"
}
if (Get-Command go -ErrorAction SilentlyContinue) {
    Push-Location (Join-Path $RootDir "godot\scripts\sysd")
    go build -o (Join-Path $RootDir "godot\scripts\system\sysd.exe") ./cmd/sysd
    Pop-Location
} else {
    Write-Warning "go not found in PATH! Install Go to build sysd.exe."
}

Write-Host "==> [5/5] Setup .env"
$EnvFile = Join-Path $RootDir ".env"
if (-not (Test-Path $EnvFile)) {
    Copy-Item (Join-Path $RootDir ".env.example") $EnvFile
    Write-Host "    Created $EnvFile - isi HOWTOCODE_API_KEY sebelum run!"
} else {
    Write-Host "    .env already exists"
}

Write-Host ""
Write-Host "Selesai! Langkah terakhir:"
Write-Host "  1. Edit $EnvFile dan isi HOWTOCODE_API_KEY"
Write-Host "  2. Jalankan: .\launch-assist.bat (atau .\launch-assist.ps1)"
