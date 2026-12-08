# 六道闸门状态机：上一关没过，下一关锁死
# 用法:
#   gate.ps1 -Job <任务名> -Stage preflight -PromptFile p.txt [-Duration 15]
#   gate.ps1 -Job <任务名> -Stage generate  -Video a.mp4
#   gate.ps1 -Job <任务名> -Stage frames    -Video a.mp4 [-Confirm]
#   gate.ps1 -Job <任务名> -Stage post      -Confirm
#   gate.ps1 -Job <任务名> -Stage package   -Confirm
#   gate.ps1 -Job <任务名> -Stage qc        -Video final.mp4
#   gate.ps1 -Job <任务名> -Stage status
param(
  [Parameter(Mandatory=$true)][string]$Job,
  [Parameter(Mandatory=$true)][ValidateSet('preflight','generate','frames','post','package','qc','status','doctor')][string]$Stage,
  [string]$PromptFile,
  [string]$Video,
  [int]$Duration = 15,
  [switch]$Confirm,
  [string]$Ffmpeg = ""
)

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$state = Join-Path $env:TEMP "video-gate"
New-Item -ItemType Directory -Force -Path $state | Out-Null
$frames = Join-Path $state "$Job.frames"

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

$order = @('preflight','generate','frames','post','package','qc')
$names = @('1 写稿预检','2 生成成片','3 三帧验收','4 后期合成','5 剪映包装','6 交付质检')

function OkPath([int]$i) { Join-Path $state ("{0}.{1}.ok" -f $Job, $i) }
function Show([string]$s) { Write-Output $s }

if ($Stage -eq 'doctor') {
  Show "=== 环境自检 ==="
  $bad = 0
  # PowerShell
  $psv = $PSVersionTable.PSVersion.ToString()
  if ($PSVersionTable.PSVersion.Major -ge 5) { Show "OK    PowerShell $psv" } else { Show "FAIL  PowerShell $psv 过低（需 5.1+）"; $bad++ }
  # ffmpeg
  $ff = Resolve-Ffmpeg $Ffmpeg
  if ($ff) {
    $v = (& $ff -version 2>&1 | Select-Object -First 1)
    Show "OK    ffmpeg: $ff"
    Show "      $v"
  } else { Show "FAIL  找不到 ffmpeg（装一个，或设环境变量 CHENGXIAOBANG_FFMPEG 指到 ffmpeg.exe）"; $bad++ }
  # 临时目录可写
  try {
    $probe = Join-Path $env:TEMP ("gate-probe-{0}.tmp" -f (Get-Random))
    "ok" | Set-Content $probe -Encoding UTF8
    Remove-Item $probe -Force
    Show "OK    临时目录可写: $env:TEMP"
  } catch { Show "FAIL  临时目录不可写: $env:TEMP"; $bad++ }
  # 中文字体（字幕烧录用）
  $font = "C:\Windows\Fonts\msyh.ttc"
  if (Test-Path $font) { Show "OK    中文字体: $font" } else { Show "WARN  未找到 $font，烧字幕时需改用其它字体" }
  # 脚本完整性
  foreach ($f in @('preflight.ps1','video-qc.ps1')) {
    if (Test-Path (Join-Path $scriptDir $f)) { Show "OK    $f" } else { Show "FAIL  缺少 $f"; $bad++ }
  }
  Show ""
  if ($bad -eq 0) { Show "环境就绪，可以按六道闸门开工"; exit 0 }
  Show "有 $bad 项必须修复后再开工"; exit 1
}

if ($Stage -eq 'status') {
  Show "=== 任务 $Job 闸门状态（$state）==="
  for ($i=1; $i -le 6; $i++) {
    $done = Test-Path (OkPath $i)
    Show ("{0} {1}" -f $(if($done){"[PASS]"}else{"[ -- ]"}), $names[$i-1])
  }
  exit 0
}

$idx = [array]::IndexOf($order, $Stage)
if ($idx -gt 0) {
  $prevFile = OkPath $idx
  if (-not (Test-Path $prevFile)) {
    Show "BLOCKED  前一道闸门未通过（缺 $([IO.Path]::GetFileName($prevFile))）"
    Show "先完成：$($names[$idx-1])"
    exit 3
  }
}

switch ($Stage) {

  'preflight' {
    if (-not $PromptFile) { Show "BLOCKED  需要 -PromptFile"; exit 2 }
    & powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir 'preflight.ps1') -PromptFile $PromptFile -Duration $Duration -Label $Job
    if ($LASTEXITCODE -eq 0) {
      "passed $(Get-Date -Format s)" | Set-Content (OkPath 1) -Encoding UTF8
      Show "GATE 1 PASS  已解锁第 2 关（生成）"
      exit 0
    } else {
      Show "GATE 1 FAIL  改完 prompt 重新过闸，第 2 关保持锁定"
      exit 1
    }
  }

  'generate' {
    if (-not $Video -or -not (Test-Path $Video)) {
      Show "GATE 2 待完成  生成后用 -Video <mp4> 复跑本关"
      Show "锁定参数：--ratio 9:16 --resolution 720p --duration $Duration --audio false"
      Show "静音生成：台词、字幕、活动页一律后期做"
      exit 1
    }
    "passed $Video $(Get-Date -Format s)" | Set-Content (OkPath 2) -Encoding UTF8
    Show "GATE 2 PASS  成片已登记，解锁第 3 关（三帧验收）"
    exit 0
  }

  'frames' {
    if (-not $Video -or -not (Test-Path $Video)) { Show "BLOCKED  需要 -Video"; exit 2 }
    $ff = Resolve-Ffmpeg $Ffmpeg
    if (-not $ff) { Show "BLOCKED  找不到 ffmpeg（传 -Ffmpeg）"; exit 2 }
    New-Item -ItemType Directory -Force -Path $frames | Out-Null
    $info = (& $ff -i $Video 2>&1) -join "`n"
    $dur = 0
    if ($info -match 'Duration:\s*(\d+):(\d+):(\d+\.\d+)') {
      $dur = [double]$matches[1]*3600 + [double]$matches[2]*60 + [double]$matches[3]
    }
    $pts = @(0.5, [math]::Round($dur/2,2), [math]::Max(0.5, [math]::Round($dur-0.2,2)))
    $i = 0
    foreach ($t in $pts) {
      $i++
      & $ff -y -ss $t -i $Video -frames:v 1 -q:v 2 (Join-Path $frames "f$i.png") 2>&1 | Out-Null
    }
    Show "已抽三帧（$($pts -join ' / ')s）: $frames"
    if (-not $Confirm) {
      Show "看完三帧（乱码字 / 人物漂移 / 结尾演完）后加 -Confirm 复跑"
      exit 1
    }
    "passed $(Get-Date -Format s)" | Set-Content (OkPath 3) -Encoding UTF8
    Show "GATE 3 PASS  解锁第 4 关（后期合成）"
    exit 0
  }

  'post' {
    if (-not $Confirm) {
      Show "第 4 关人工确认：先配音定轴 → 再切画面 → 最后字幕（顺序不可逆）"
      Show "活动页用真实截图贴入，不经 AI。做完加 -Confirm"
      exit 1
    }
    "passed $(Get-Date -Format s)" | Set-Content (OkPath 4) -Encoding UTF8
    Show "GATE 4 PASS  解锁第 5 关（剪映包装）"
    exit 0
  }

  'package' {
    Show "第 5 关 · 包装层验收清单："
    Show "  [ ] 片头/片尾统一，时长不超过 2 秒"
    Show "  [ ] 转场只用一种风格，全片不超过 3 处花哨转场"
    Show "  [ ] 调色统一，同一批片子色调一致"
    Show "  [ ] 音效只在信息点出现，不盖人声"
    Show "  [ ] 字幕样式统一（字号/描边/位置），单行 ≤12 字"
    Show "  [ ] 活动页/券面为原截图，未被重绘、未被压缩变形"
    if (-not $Video -or -not (Test-Path $Video)) {
      Show "包装完成后用 -Video <包装版.mp4> -Confirm 复跑本关"
      exit 1
    }
    if (-not $Confirm) {
      Show "文件已提供：$Video"
      Show "人工核对上面 6 条后加 -Confirm"
      exit 1
    }
    # 包装后仍必须满足交付规格，防止剪映导出把画质/响度弄坏
    if ($Ffmpeg) {
      & powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir 'video-qc.ps1') -Video $Video -Ffmpeg $Ffmpeg
    } else {
      & powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir 'video-qc.ps1') -Video $Video
    }
    if ($LASTEXITCODE -ne 0) {
      Show "GATE 5 FAIL  包装后规格不达标（分辨率/响度被压坏了），回剪映重导"
      exit 1
    }
    "passed $Video $(Get-Date -Format s)" | Set-Content (OkPath 5) -Encoding UTF8
    Show "GATE 5 PASS  包装后规格仍合规，解锁第 6 关（交付质检）"
    exit 0
  }

  'qc' {
    if (-not $Video -or -not (Test-Path $Video)) { Show "BLOCKED  需要 -Video"; exit 2 }
    if ($Ffmpeg) {
      & powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir 'video-qc.ps1') -Video $Video -Ffmpeg $Ffmpeg
    } else {
      & powershell -ExecutionPolicy Bypass -File (Join-Path $scriptDir 'video-qc.ps1') -Video $Video
    }
    if ($LASTEXITCODE -eq 0) {
      "passed $Video $(Get-Date -Format s)" | Set-Content (OkPath 6) -Encoding UTF8
      Show "GATE 6 PASS  允许发布，记得记一行 run-log"
      exit 0
    }
    Show "GATE 6 FAIL  修完再跑，发布队列锁定"
    exit 1
  }
}

