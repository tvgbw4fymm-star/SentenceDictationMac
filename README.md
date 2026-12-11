# 逐句听写（ZhuJuTingXie）

独立原生 macOS SwiftUI 听写 App。当前开发构建为 `v1.1`；`v1.0` 已冻结保存在 `releases/v1.0/`。它把一段西语音频拆成句子，让你逐句播放、听写、提交校对，并在本机恢复当前音频、句子、草稿和提交记录。

## 运行

当前开发构建：

```bash
open "/Users/kda/Documents/逐句听写/dist/逐句听写.app"
```

v1.0 冻结产物：

```bash
open "/Users/kda/Documents/逐句听写/releases/v1.0/逐句听写-v1.0.app"
```

两者使用相同的独立 Bundle ID 与本地数据目录，数据互通。App 不安装到 `/Applications`，不做发布或签名分发。

本地数据目录：

```text
~/Library/Application Support/com.kda.ZhuJuTingXie/
```

Bundle ID：`com.kda.ZhuJuTingXie`。

## 主要能力

- 只读载入既有句级素材：`~/Documents/Codex/2026-12-10/new-chat/a08c0fe0_sentences_v2`。应用不会在该目录写入任何文件。
- 导入 MP3 / M4A / WAV；复制到 App 数据目录后，在本机使用 `/opt/anaconda3/bin/python` + OpenAI Whisper `small` 做词级时间戳转写，再用西语断句 v2 生成句子缓存。
- 主内容分为「概览」「听写」「历史」三个选项卡：概览是默认首屏，显示累计/今日听写句数、提交次数、整体与今日正确率，以及近 14 天每日句数和正确率；听写页专注当前音频；历史页按音频展示全部记录。
- 历史页每条音频右侧的「⋯」支持重命名和删除。重命名只改 App 内显示名称；删除会清理 App 内副本、转写缓存、草稿与提交记录，不删除用户原始文件和既有只读素材。
- 播放/暂停、上一句、下一句、句内快退/快进 3 秒；播放窗口严格限制在当前句。点击「下一句」会切换到下一句并自动播放。
- 输入框为空时不显示占位提示词。
- 默认隐藏原文；提交才写入提交记录并计算进度，单独显示原文不计入提交。
- 每个音频独立保存当前句、逐句草稿和全部提交记录；重启后恢复，已完成的音频不重新转写。
- 可选 DeepSeek 文本校对：默认关闭，用户明确同意后才开启；只发送转写文本与本地词/片段 ID，不发送原音频、音频片段或时间戳；模型建议必须通过本地 ID 校验，本机原始转写保留。
- Key 仅由用户在设置中填写，保存在本 App 专属的 macOS Keychain 服务；不读取其他项目 Key，不写日志，不进入命令行参数。
- 无 Key、关闭云端或接口失败时，本地导入、播放、提交与保存仍可完整使用。

## 本地处理链

App 内打包：

- `Scripts/audio_sentence_splitter.py`（复制的原脚本）
- `Scripts/audio_sentence_splitter_v2.py`（复制的西语断句 v2）
- `Scripts/dictation_pipeline.py`（新增 GUI 包装器，输出逐行 JSON 阶段事件和最终转写缓存）

转写缓存写入对应项目的 `transcription.json`，重启/重试会复用；原音频只在本机处理。DeepSeek 客户端只接收文本。

## 构建与测试

要求 macOS 26+、Xcode/Swift 6、FFmpeg、含 `openai-whisper` 的 `/opt/anaconda3/bin/python`。

```bash
cd "/Users/kda/Documents/逐句听写"
swift test
./build_app.sh
```

`build_app.sh` 构建 release、组装 `dist/逐句听写.app`、复制脚本和图标，并做本机 ad-hoc 签名。

## 代码结构

- `Sources/DictationCore`：模型、持久化、旧素材只读导入、播放边界、答案比对、云端建议校验、转写缓存解码。
- `Sources/ZhuJuTingXie`：SwiftUI 界面、AppModel、播放器、本地进程运行器、Keychain、DeepSeek 文本客户端。
- `Tests/DictationCoreTests`：32 个核心、统计与缓存解码测试，包含概览统计、历史记录重命名/删除/选中回退及云端建议 ID 校验 mock。
- `build-support`：构建产物、测试日志、手测截图与证据。

v1.0 验收证据见 `VALIDATION.md`；v1.1 功能与界面调整证据见 `VALIDATION-v1.1.md`。
