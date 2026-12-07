# 闸 1：生成前预检 prompt，命中历史返工点就拦截
# 用法: preflight.ps1 -PromptFile p.txt [-Duration 15] [-Label 类型]
param(
  [Parameter(Mandatory=$true)][string]$PromptFile,
  [int]$Duration = 15,
  [string]$Label = ""
)

if (-not (Test-Path $PromptFile)) { Write-Output "FAIL: prompt 文件不存在 $PromptFile"; exit 2 }
$p = Get-Content $PromptFile -Raw -Encoding UTF8
$issues = @()

# E01 台词写进 {}
if ($p -match '\{[^}]{2,}\}') {
  $issues += "E01 台词写在 {} 里 -> 模型自带 TTS 会烧乱码字幕。改：静音生成(--audio false)，配音放剪映"
}
# E02 没写禁文字
if ($p -notmatch '不出现任何文字|无字幕|不出现文字|不出现任何可读文字') {
  $issues += "E02 Constraints 未明确禁止画面文字 -> 模型会自己加字"
}
# E03 屏幕/文字道具没规避
if ($p -match '手机|屏幕|电脑|报表|机票|登机牌|文件|牌子') {
  if ($p -notmatch '朝下|不露|模糊|不可读|不可辨认|背面|虚化') {
    $issues += "E03 出现屏幕/文字道具但没写规避 -> 中文必乱码。改：屏幕朝下、只拍背面、或虚化"
  }
}
# E04 节拍过多
$cuts = ([regex]::Matches($p, 'Cut\s*\d')).Count
if ($cuts -gt 3) {
  $issues += "E04 节拍 $cuts 个 > 3 -> 结尾容易被砍。改：拆成多条 15s，每条 1-2 拍"
}
# E05 双人对白（负向词豁免）
$dual = $p -match '两人|二人|对话|对白|互相对视'
$dualNeg = $p -match '无对白|不对白|无需对白|避免对白|避免对话|无对话|没有对白'
if ($dual -and -not $dualNeg) {
  $issues += "E05 双人/对白镜头 -> 人物漂移和口型错位高发。改：单人 + 画外音"
}
# E06 时长
if ($Duration -gt 15) {
  $issues += ("E06 时长 {0}s > 15s -> Fast 最长 15s；走 2.5 每秒贵 2.9 倍（30s 约为 15s 的 5.7 倍）" -f $Duration)
}
# E07 单主体
if ($p -notmatch '单主体|一个人|独自|单人') {
  $issues += "E07 未声明单主体 -> 加「单人、单动作、固定机位」降低漂移"
}
# E08 活动页交给 AI 画
if ($p -match '活动页|活动界面|优惠券页面|截图|页面截图|会场页|领券页') {
  $issues += "E08 提到活动页/截图 -> 活动页必须用真实截图后期贴，禁止模型画（必乱码）"
}
# E09 低分辨率
if ($p -match '480p') {
  $issues += "E09 指定 480p -> 竖屏裁切后更糊，除非只是占位测试"
}

Write-Output "=== 预检 $Label : $([IO.Path]::GetFileName($PromptFile)) ==="
if ($issues.Count -eq 0) {
  Write-Output "PASS  未命中已知返工点，可提交生成"
  exit 0
}
foreach ($i in $issues) { Write-Output "WARN  $i" }
Write-Output ""
Write-Output "共 $($issues.Count) 项。E01/E03/E08 属硬伤，必须改。"
exit 1

