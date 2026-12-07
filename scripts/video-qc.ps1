# 闸 6：成片机器质检（分辨率/时长/音轨/响度）
# 用法: video-qc.ps1 -Video x.mp4 [-ExpectDuration 25] [-MinLufs -16] [-MaxLufs -12] [-Ffmpeg path]
param(
  [Parameter(Mandatory=$true)][string]$Video,
  [double]$ExpectDuration = 0,
  [double]$MinLufs = -16,
  [double]$MaxLufs = -12,
  [string]$Ffmpeg = ""
)

function Resolve-Ffmpeg([string]$Hint) {
  if ($Hint -and (Test-Path $Hint)) { return $Hint }
  if ($env:CHENGXIAOBANG_FFMPEG -and (Test-Path $env:CHENGXIAOBANG_FFMPEG)) { return $env:CHENGXIAOBANG_FFMPEG }
  $c = Get-Command ffmpeg -ErrorAction SilentlyContinue
  if ($c) { return $c.Source }
  foreach ($p in @(".\node_modules\ffmpeg-static\ffmpeg.exe", "..\node_modules\ffmpeg-static\ffmpeg.exe")) {
    if (Test-Path $p) { return (Resolve-Path $p).Path }
  }
  return $null
}

if (-not (Test-Path $Video)) { Write-Output "FAIL: 视频不存在 $Video"; exit 2 }
$ff = Resolve-Ffmpeg $Ffmpeg
if (-not $ff) { Write-Output "FAIL: 找不到 ffmpeg（传 -Ffmpeg 或设置 CHENGXIAOBANG_FFMPEG）"; exit 2 }

$info = (& $ff -i $Video 2>&1) -join "`n"
$dur = if ($info -match 'Duration:\s*(\d+):(\d+):(\d+\.\d+)') {
  [double]$matches[1]*3600 + [double]$matches[2]*60 + [double]$matches[3]
} else { 0 }
$res = if ($info -match 'Video:.*?(\d{2,4})x(\d{2,4})') { "$($matches[1])x$($matches[2])" } else { "?" }
$hasAudio = $info -match 'Audio:'
$fps = if ($info -match '(\d+(\.\d+)?)\s*fps') { $matches[1] } else { "?" }

$issues = @()
if ($res -eq "?") { $issues += "无法识别分辨率" }
else {
  $w, $h = $res -split 'x' | ForEach-Object { [int]$_ }
  if ($h -lt $w) { $issues += "E10 横屏素材: $res（短视频应为竖屏）" }
  if ($w -lt 720 -or $h -lt 1280) { $issues += "E11 清晰度不足: $res（建议 >=720x1280）" }
}
if ($ExpectDuration -gt 0 -and [math]::Abs($dur - $ExpectDuration) -gt 0.4) {
  $issues += ("E12 时长偏差: 实际 {0}s / 预期 {1}s" -f [math]::Round($dur,2), $ExpectDuration)
}
if (-not $hasAudio) { $issues += "E13 无音轨（发布版通常需要 BGM/口播）" }

$lufs = $null
if ($hasAudio) {
  $l = (& $ff -i $Video -af "loudnorm=print_format=json" -f null - 2>&1) -join "`n"
  if ($l -match '"input_i"\s*:\s*"(-?\d+(\.\d+)?)"') {
    $lufs = [double]$matches[1]
    if ($lufs -lt $MinLufs -or $lufs -gt $MaxLufs) {
      $issues += ("E14 响度 {0} LUFS 超出 {1} ~ {2}（平台建议 -14）" -f $lufs, $MinLufs, $MaxLufs)
    }
  }
}

Write-Output "=== 质检 $([IO.Path]::GetFileName($Video)) ==="
Write-Output ("时长 {0}s | 分辨率 {1} | {2}fps | 音轨 {3} | 响度 {4}" -f [math]::Round($dur,2), $res, $fps, $(if($hasAudio){"有"}else{"无"}), $(if($lufs){"$lufs LUFS"}else{"-"}))
if ($issues.Count -eq 0) { Write-Output "PASS  规格合规"; exit 0 }
foreach ($i in $issues) { Write-Output "FAIL  $i" }
exit 1

