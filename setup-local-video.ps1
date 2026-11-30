$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Join-Path $root ".local-engine"
$engineDirectory = Join-Path $engineRoot "engine"
$modelsDirectory = Join-Path $engineRoot "models"
$engineArchive = Join-Path $engineRoot "sd-engine.zip"
$stagingDirectory = Join-Path $engineRoot "engine-staging"
$engineVersionPath = Join-Path $engineRoot "engine-version.txt"
$engineVersion = "master-1158-b3319c0"
$ffmpegDirectory = Join-Path $engineRoot "ffmpeg"
$ffmpegArchive = Join-Path $engineRoot "ffmpeg.zip"
$ffmpegStagingDirectory = Join-Path $engineRoot "ffmpeg-staging"
$ffmpegVersionPath = Join-Path $engineRoot "ffmpeg-version.txt"
$ffmpegVersion = "latest-2026-11-29"

$downloads = @(
  @{
    Name = "stable-diffusion.cpp CUDA server"
    Url = "https://github.com/leejet/stable-diffusion.cpp/releases/download/master-1158-b3319c0/sd-master-b3319c0-bin-win-cuda12-x64.zip"
    Path = $engineArchive
    Sha256 = "46cb539d4539dcf8981f60a194853c8b7c547675b8808d1e69aab5787f9d81d1"
  },
  @{
    Name = "Calibrated Wan2.1 Q4 model"
    Url = "https://huggingface.co/off-grid-ai/Wan2.1-T2V-1.3B-GGUF/resolve/main/Wan2.1-T2V-1.3B-calibrated-Q4_K_S.gguf"
    Path = Join-Path $modelsDirectory "Wan2.1-T2V-1.3B-calibrated-Q4_K_S.gguf"
    Sha256 = "82788a4a3ce6e206edd3e8e5fe512b2a75344a3d272d80f07cd4e48b60b7aaf7"
  },
  @{
    Name = "UMT5 Q4 text encoder"
    Url = "https://huggingface.co/off-grid-ai/Video-Companions-GGUF/resolve/main/umt5-xxl-encoder-Q4_K_M.gguf"
    Path = Join-Path $modelsDirectory "umt5-xxl-encoder-Q4_K_M.gguf"
    Sha256 = "17cf97a5bbbc60a646d6105b832b6f657ce904a8a1ad970e4b59df0c67584a40"
  },
  @{
    Name = "Wan2.1 VAE"
    Url = "https://huggingface.co/off-grid-ai/Video-Companions-GGUF/resolve/main/wan_2.1_vae.safetensors"
    Path = Join-Path $modelsDirectory "wan_2.1_vae.safetensors"
    Sha256 = "2fc39d31359a4b0a64f55876d8ff7fa8d780956ae2cb13463b0223e15148976b"
  }
)

function Get-VerifiedDownload {
  param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][string]$Sha256
  )

  if (Test-Path -LiteralPath $Path -PathType Leaf) {
    $existingHash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($existingHash -eq $Sha256) {
      Write-Host "$Name already downloaded and verified."
      return
    }
    throw "$Path exists but its SHA-256 does not match the pinned download. Move it aside and run setup again."
  }

  $partialPath = "$Path.download"
  Write-Host "Downloading $Name..."
  try {
    Invoke-WebRequest -Uri $Url -OutFile $partialPath -UseBasicParsing
    $downloadHash = (Get-FileHash -LiteralPath $partialPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($downloadHash -ne $Sha256) {
      throw "$Name failed SHA-256 verification. Expected $Sha256, received $downloadHash."
    }
    Move-Item -LiteralPath $partialPath -Destination $Path
  } finally {
    if (Test-Path -LiteralPath $partialPath -PathType Leaf) {
      Remove-Item -LiteralPath $partialPath -Force
    }
  }
}

New-Item -ItemType Directory -Path $engineRoot -Force | Out-Null
New-Item -ItemType Directory -Path $modelsDirectory -Force | Out-Null

$serverExecutable = Get-ChildItem -LiteralPath $engineDirectory -Filter "sd-server.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $serverExecutable -or -not (Test-Path -LiteralPath $engineVersionPath -PathType Leaf) -or (Get-Content -LiteralPath $engineVersionPath -Raw).Trim() -ne $engineVersion) {
  Get-VerifiedDownload -Name $downloads[0].Name -Url $downloads[0].Url -Path $downloads[0].Path -Sha256 $downloads[0].Sha256
  if (Test-Path -LiteralPath $engineDirectory) {
    Remove-Item -LiteralPath $engineDirectory -Recurse -Force
  }
  if (Test-Path -LiteralPath $stagingDirectory) {
    Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
  }
  New-Item -ItemType Directory -Path $stagingDirectory | Out-Null
  try {
    Expand-Archive -LiteralPath $engineArchive -DestinationPath $stagingDirectory -Force
    $serverExecutable = Get-ChildItem -LiteralPath $stagingDirectory -Filter "sd-server.exe" -File -Recurse | Select-Object -First 1
    if (-not $serverExecutable) {
      throw "The verified engine archive did not contain sd-server.exe."
    }
    Move-Item -LiteralPath $stagingDirectory -Destination $engineDirectory
    Set-Content -LiteralPath $engineVersionPath -Value $engineVersion -NoNewline
  } catch {
    if (Test-Path -LiteralPath $stagingDirectory) {
      Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
    }
    throw
  } finally {
    if (Test-Path -LiteralPath $engineArchive -PathType Leaf) {
      Remove-Item -LiteralPath $engineArchive -Force
    }
  }
}

$ffmpegExecutable = Get-ChildItem -LiteralPath $ffmpegDirectory -Filter "ffmpeg.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
$ffprobeExecutable = Get-ChildItem -LiteralPath $ffmpegDirectory -Filter "ffprobe.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $ffmpegExecutable -or -not $ffprobeExecutable -or -not (Test-Path -LiteralPath $ffmpegVersionPath -PathType Leaf) -or (Get-Content -LiteralPath $ffmpegVersionPath -Raw).Trim() -ne $ffmpegVersion) {
  Get-VerifiedDownload -Name "FFmpeg GPL Windows build" -Url "https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip" -Path $ffmpegArchive -Sha256 "450d7d85d3ab1af9a90e8cbc7f85882b3fb0eade796d615857f203120592dd23"
  if (Test-Path -LiteralPath $ffmpegDirectory) {
    Remove-Item -LiteralPath $ffmpegDirectory -Recurse -Force
  }
  if (Test-Path -LiteralPath $ffmpegStagingDirectory) {
    Remove-Item -LiteralPath $ffmpegStagingDirectory -Recurse -Force
  }
  New-Item -ItemType Directory -Path $ffmpegStagingDirectory | Out-Null
  try {
    Expand-Archive -LiteralPath $ffmpegArchive -DestinationPath $ffmpegStagingDirectory -Force
    $ffmpegExecutable = Get-ChildItem -LiteralPath $ffmpegStagingDirectory -Filter "ffmpeg.exe" -File -Recurse | Select-Object -First 1
    $ffprobeExecutable = Get-ChildItem -LiteralPath $ffmpegStagingDirectory -Filter "ffprobe.exe" -File -Recurse | Select-Object -First 1
    if (-not $ffmpegExecutable -or -not $ffprobeExecutable) {
      throw "The verified FFmpeg archive did not contain ffmpeg.exe and ffprobe.exe."
    }
    Move-Item -LiteralPath $ffmpegStagingDirectory -Destination $ffmpegDirectory
    Set-Content -LiteralPath $ffmpegVersionPath -Value $ffmpegVersion -NoNewline
  } catch {
    if (Test-Path -LiteralPath $ffmpegStagingDirectory) {
      Remove-Item -LiteralPath $ffmpegStagingDirectory -Recurse -Force
    }
    throw
  } finally {
    if (Test-Path -LiteralPath $ffmpegArchive -PathType Leaf) {
      Remove-Item -LiteralPath $ffmpegArchive -Force
    }
  }
}

foreach ($download in $downloads | Select-Object -Skip 1) {
  Get-VerifiedDownload -Name $download.Name -Url $download.Url -Path $download.Path -Sha256 $download.Sha256
}

Write-Host ""
Write-Host "Local video engine, FFmpeg and model files are installed and checksum-verified."
Write-Host "Start it with: .\start-local-video.ps1"
