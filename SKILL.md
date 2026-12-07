---
name: short-video-gate
display-name: 短视频闸门
description: 做投放类短视频（AI 生成 + 后期合成）时使用：六道闸门强制拦截乱码字幕、结尾截断、人物漂移等返工点，含预检/质检脚本与成本口径。用户要生成 AI 视频、做短视频 SOP、排查返工时触发。
---

# 短视频 · 闸门生产流程

文档解决“知不知道”，闸门解决“做不做”。**上一关没过，下一关的命令必须直接拒绝执行**——这是治 AI 惰性的唯一有效手段。

## 何时使用

用户要做投放类短视频、生成 AI 视频、复盘返工、或问“怎么保证不返工”时，按本技能执行，不要凭经验直接开跑。

## 五条铁律（不满足不出片）

1. **静音生成**：`--audio false`，prompt 里不写 `{台词}`。模型自带 TTS 是电子音、口型对不上，还会烧乱码字幕（实测：中文口令会被写成乱码数字）。
2. **页面类画面只用真实截图**：券面、价格、活动页一律后期贴，禁止让模型画——模型画中文必乱码。
3. **单主体、单动作、≤3 个节拍、≤15 秒**。30 秒单条必被压缩截断。
4. **后期顺序不可逆**：先配音定时间轴 → 再切画面 → 最后加字幕。
5. **拆段生成**：15 秒一段。整条返工的成本是拆段重拍的近 6 倍。

## 六道闸门

每关通过后写一个 `%TEMP%\video-gate\<Job>.n.ok`，下一关先校验它，缺了就 `BLOCKED`。

| # | 关卡 | 命令 |
|---|---|---|
| 1 | 写稿预检 | `scripts/gate.ps1 -Job <名> -Stage preflight -PromptFile <p.txt> -Duration 15` |
| 2 | 生成成片 | `scripts/gate.ps1 -Job <名> -Stage generate -Video <a.mp4>` |
| 3 | 三帧验收 | `scripts/gate.ps1 -Job <名> -Stage frames -Video <a.mp4> [-Confirm]` |
| 4 | 后期合成 | `scripts/gate.ps1 -Job <名> -Stage post -Confirm` |
| 5 | 包装层 | `scripts/gate.ps1 -Job <名> -Stage package -Video <packed.mp4> -Confirm` |
| 6 | 交付质检 | `scripts/gate.ps1 -Job <名> -Stage qc -Video <final.mp4>` |

```powershell
powershell -ExecutionPolicy Bypass -File <skill>/scripts/gate.ps1 -Job x1 -Stage preflight -PromptFile .\p.txt -Duration 15
```

查看进度：`-Stage status`
**首次使用先自检**：`scripts/gate.ps1 -Job doctor -Stage doctor`（检查 PowerShell 版本、ffmpeg、临时目录、中文字体）

### 各关要点

**闸 1 预检**：`E01`（台词进 {}）、`E03`（露屏幕未规避）、`E08`（让模型画页面）是硬伤，必须改稿重跑。`E04` 节拍过多、`E06` 时长超 15s 属成本风险。
**闸 2 生成**：参数锁死 9:16 / 720p / 15s / 静音；生成前把模型、时长、分辨率、静音、预估费用报给需求方。
**闸 3 三帧**：抽 0.5s / 中段 / 末帧，只看三件事——乱码字、人物漂移、结尾是否演完；只重拍坏的那段。
**闸 4 后期**：配音用剪映文本朗读（禁模型 TTS），页面截图在这一步贴入。
字幕可读性用 `assets/shade.png`（720×1280 底部渐变遮罩）overlay 到画面上，不要用半透明黑块压字；字幕建议粗描边 `borderw=5`、`bordercolor=black@0.95`、字号 36–40、单行 ≤12 字。
**闸 5 包装**：只做包装（片头片尾、转场、调色、音效、字幕样式），提升质感；**不得重绘页面截图**。包装后仍要过规格检查，防止导出把画质/响度弄坏。
**闸 6 质检**：`video-qc.ps1` 出 PASS 才放行（≥720×1280、时长偏差 <0.4s、有音轨、响度 -16~-12 LUFS）。

## 成本口径（相对倍数）

| 做法 | 相对成本 |
|---|---|
| 15s · 快速模型 · 720p · 静音 | 1×（基准） |
| 30s · 高质量模型 · 720p | ≈ 5.7× |
| 本地素材拼接 / 剪辑软件数字人 | 0 |

判据：**能拆段就拆段，错误才便宜**。

## 错误码（记账用）

E01 乱码字幕 · E02 结尾截断 · E03 人物漂移 · E04 音画不同步 · E05 画质虚 · E06 素材造假 · E08 模型画页面

每条片子记一行：`日期,类型,时长,相对成本,是否返工,错误码,备注`。每周只看 top3，只给 top3 加规则。

## 需要更细的规则

读 `references/cost-and-errors.md`（成本口径、平台规格、分工红线、常见故障修法）。
