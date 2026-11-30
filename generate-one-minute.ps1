param(
  [string]$Prompt,
  [int]$Seed = 482731
)

$ErrorActionPreference = "Stop"
$serverBase = "http://127.0.0.1:1234"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$engineRoot = Join-Path $root ".local-engine"
$ffmpegExecutable = Get-ChildItem -LiteralPath (Join-Path $engineRoot "ffmpeg") -Filter "ffmpeg.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
$ffprobeExecutable = Get-ChildItem -LiteralPath (Join-Path $engineRoot "ffmpeg") -Filter "ffprobe.exe" -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1

if (-not $ffmpegExecutable -or -not $ffprobeExecutable) {
  throw "FFmpeg is missing. Run .\setup-local-video.ps1 first."
}
if ($Seed -lt 0 -or $Seed -gt 999999999) {
  throw "Seed must be between 0 and 999,999,999."
}
if (-not $Prompt) {
  $Prompt = Read-Host "Describe the scene for your one-minute video"
}
$Prompt = $Prompt.Trim()
if (-not $Prompt -or $Prompt.Length -gt 500) {
  throw "Enter a prompt from 1 to 500 characters."
}

$driveLetter = [System.IO.Path]::GetPathRoot($root).Substring(0, 1)
$freeSpaceBytes = (Get-PSDrive -Name $driveLetter).Free
if ($freeSpaceBytes -lt 3GB) {
  throw "At least 3 GB of free space is recommended for the clips and final export."
}

$modelStatus = Invoke-RestMethod -Uri "$serverBase/sdcpp/v1/models/status" -TimeoutSec 30
if ($modelStatus.configured -ne "configured") {
  throw "The local video server does not have a model configured. Start it with .\start-local-video.ps1."
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$runId = [Guid]::NewGuid().ToString("N").Substring(0, 8)
$runDirectory = Join-Path $engineRoot ("renders\one-minute-" + $timestamp + "-" + $runId)
New-Item -ItemType Directory -Path $runDirectory | Out-Null
$clipCount = 15
$clips = @()

for ($clipIndex = 0; $clipIndex -lt $clipCount; $clipIndex += 1) {
  $clipNumber = $clipIndex + 1
  $clipFileName = "clip-{0:D2}.webm" -f $clipNumber
  $clipPath = Join-Path $runDirectory $clipFileName
  $segmentPrompt = "$Prompt. Part $clipNumber of $clipCount in one longer sequence; preserve the same subject, setting, and visual style."
  $clipSeed = ($Seed + $clipIndex) % 1000000000
  $request = @{
    prompt = $segmentPrompt
    negative_prompt = "text, subtitles, logos, flicker, duplicate subjects"
    clip_skip = -1
    width = 832
    height = 480
    seed = $clipSeed
    video_frames = 33
    fps = 8
    sample_params = @{
      scheduler = "discrete"
      sample_method = "euler"
      sample_steps = 20
      flow_shift = 3
      guidance = @{ txt_cfg = 6 }
    }
    vae_tiling_params = @{
      enabled = $true
      temporal_tiling = $true
      tile_size_w = 0
      tile_size_h = 0
      target_overlap = 0.5
      rel_size_w = 0
      rel_size_h = 0
      extra_tiling_args = ""
    }
    output_format = "webm"
    output_compression = 100
  }

  Write-Host "Submitting clip $clipNumber of $clipCount..."
  $requestJson = $request | ConvertTo-Json -Depth 10 -Compress
  $submitted = Invoke-RestMethod -Uri "$serverBase/sdcpp/v1/vid_gen" -Method Post -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($requestJson)) -TimeoutSec 60
  if (-not $submitted.id -or -not $submitted.poll_url) {
    throw "The local video server did not return a job ID and polling URL."
  }

  $jobUri = [System.Uri]::new([System.Uri]$serverBase, [string]$submitted.poll_url)
  if ($jobUri.Host -ne "127.0.0.1" -or $jobUri.Port -ne 1234 -or -not $jobUri.AbsolutePath.StartsWith("/sdcpp/v1/jobs/")) {
    throw "The local video server returned an invalid job URL."
  }

  $deadline = [DateTime]::UtcNow.AddHours(2)
  while ($true) {
    Start-Sleep -Seconds 5
    $job = Invoke-RestMethod -Uri $jobUri.AbsoluteUri -TimeoutSec 60
    if ($job.status -eq "completed") {
      break
    }
    if ($job.status -eq "failed" -or $job.status -eq "cancelled") {
      $jobError = if ($job.error -and $job.error.message) { $job.error.message } else { "The local model did not complete clip $clipNumber." }
      throw $jobError
    }
    if ($job.status -ne "queued" -and $job.status -ne "generating") {
      throw "The local video server returned an unsupported job status: $($job.status)."
    }
    if ([DateTime]::UtcNow -gt $deadline) {
      throw "Clip $clipNumber exceeded the two-hour time limit. Its output folder is $runDirectory."
    }
    Write-Progress -Activity "Generating one-minute video" -Status "Clip $clipNumber of $clipCount - $($job.status)"
  }

  if (-not $job.result -or $job.result.mime_type -ne "video/webm" -or -not $job.result.b64_json) {
    throw "The local server completed clip $clipNumber without a WebM result."
  }
  [System.IO.File]::WriteAllBytes($clipPath, [Convert]::FromBase64String($job.result.b64_json))
  $clips += $clipFileName
  Write-Progress -Activity "Generating one-minute video" -Status "Saved clip $clipNumber of $clipCount" -PercentComplete ([int](100 * $clipNumber / $clipCount))
}
Write-Progress -Activity "Generating one-minute video" -Completed

$concatListPath = Join-Path $runDirectory "clips.txt"
$clips | ForEach-Object { "file '$_'" } | Set-Content -LiteralPath $concatListPath -Encoding Ascii
$joinedPath = Join-Path $runDirectory "joined-8fps.mp4"
$finalPath = Join-Path $runDirectory "one-minute-60fps.mp4"

Write-Host "Joining clips and normalizing their timestamps..."
Push-Location -LiteralPath $runDirectory
try {
  & $ffmpegExecutable.FullName -hide_banner -loglevel warning -y -f concat -safe 0 -i $concatListPath -vf "fps=8" -an -c:v libx264 -preset veryfast -crf 26 -pix_fmt yuv420p -r 8 $joinedPath
  if ($LASTEXITCODE -ne 0) {
    throw "FFmpeg could not join the generated clips. Intermediate files remain in $runDirectory."
  }

  Write-Host "Interpolating to 60fps and trimming to exactly 3,600 frames. This step may take a long time."
  $interpolationFilter = "tpad=stop_mode=clone:stop_duration=2,minterpolate=fps=60:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1,trim=end_frame=3600,setpts=N/(60*TB)"
  & $ffmpegExecutable.FullName -hide_banner -loglevel warning -y -i $joinedPath -vf $interpolationFilter -an -frames:v 3600 -c:v libx264 -preset ultrafast -crf 26 -pix_fmt yuv420p -r 60 -movflags +faststart $finalPath
  if ($LASTEXITCODE -ne 0) {
    throw "FFmpeg could not render the 60fps output. Intermediate files remain in $runDirectory."
  }

  $probeOutput = & $ffprobeExecutable.FullName -v error -select_streams v:0 -count_frames -show_entries stream=avg_frame_rate,nb_read_frames -show_entries format=duration -of json $finalPath
  if ($LASTEXITCODE -ne 0) {
    throw "FFprobe could not verify the output file."
  }
  $probe = ($probeOutput -join [Environment]::NewLine) | ConvertFrom-Json
  $videoStream = $probe.streams | Select-Object -First 1
  if (-not $videoStream -or $videoStream.avg_frame_rate -ne "60/1" -or [int]$videoStream.nb_read_frames -ne 3600 -or [Math]::Abs([double]$probe.format.duration - 60) -gt 0.1) {
    throw "The rendered file did not verify as exactly 60 seconds, 60fps, and 3,600 frames."
  }
} finally {
  Pop-Location
}

Write-Host ""
Write-Host "Verified 60-second, 60fps video: $finalPath"
Write-Host "Note: the 15 generated scenes are stitched together; motion interpolation does not guarantee seamless continuity."
