$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineDirectory = Join-Path $root ".local-engine\engine"
$modelsDirectory = Join-Path $root ".local-engine\models"
$modelPath = Join-Path $modelsDirectory "Wan2.1-T2V-1.3B-calibrated-Q4_K_S.gguf"
$textEncoderPath = Join-Path $modelsDirectory "umt5-xxl-encoder-Q4_K_M.gguf"
$vaePath = Join-Path $modelsDirectory "wan_2.1_vae.safetensors"

$serverExecutable = Get-ChildItem -LiteralPath $engineDirectory -Filter "sd-server.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $serverExecutable -or -not (Test-Path -LiteralPath $modelPath -PathType Leaf) -or -not (Test-Path -LiteralPath $textEncoderPath -PathType Leaf) -or -not (Test-Path -LiteralPath $vaePath -PathType Leaf)) {
  throw "Local engine files are missing. Run .\setup-local-video.ps1 first."
}

Set-Location -LiteralPath $root
Write-Host "Starting the local Wan2.1 server at http://127.0.0.1:1234/"
Write-Host "Keep this PowerShell window open while generating. Press Ctrl+C to stop the server."
Write-Host "The model loads on the first request and may take several minutes to render."

& $serverExecutable.FullName `
  --diffusion-model $modelPath `
  --t5xxl $textEncoderPath `
  --vae $vaePath `
  --serve-html-path (Join-Path $root "studio.html") `
  --listen-ip 127.0.0.1 `
  --listen-port 1234 `
  --offload-to-cpu `
  --fa `
  --vae-conv-direct `
  --vae-tiling `
  --max-pending-jobs 1

if ($LASTEXITCODE -ne 0) {
  throw "The local video server exited with code $LASTEXITCODE. Check the messages above."
}
