# 听记 · TingJi

用 Rust、Tauri 2 和 Vue 3 构建的桌面会议记录工具。麦克风录音、语音转写和说话人分离都在本机完成。需要纪要时，可以把逐字稿发给自己配置的 OpenAI 兼容服务。

![Linux 上的双人合成语音测试，点击时间戳回听](docs/playback.png)

## 从一段录音开始

1. 点击「新建录音」，或导入 WAV、MP3、M4A 等音频。录音前请先征得参会者同意。
2. 结束录音后，听记会按声音区分本场发言人。点击姓名可批量改名，点击时间戳可回听。分错人时可以指定人数重新转写。
3. 在设置中填写接口地址、模型 ID 和可选的 API Key。确认发送后，模型会生成会议概览、关键结论和行动事项。只想保留本地逐字稿时，取消发送即可。

**数据边界**　录音和 SQLite 数据库保存在本机，未额外加密。API Key 使用系统凭据库。自动总结默认关闭。即使接口地址是 localhost，代理也可能将文字发给上游。模型生成的任务归属和时间请回听核对。

## 从源码构建

目前提供源码。0.2.0 是测试版，目标平台为 Apple Silicon Mac、Windows x64 和 Linux x64。Windows 已在 Wine 中验证核心流程，原生界面及长时间真人会议仍需实测。只采集麦克风，不支持系统音频或跨会议身份识别。

在 macOS 14+ Apple Silicon 上准备 Xcode Command Line Tools、Rust 2024 edition 工具链、Node.js、npm、FFmpeg 和两个中文系统语音。首次构建会下载超过 1 GB 的资源并校验 SHA-256。

```sh
git clone https://github.com/powerman2026/tingji.git
cd tingji
bash desktop/mac.sh
open dist/0.2.0/听记.app
```

构建脚本会调用 macOS 的 say 在本地生成双人样例。用 `say -v '?'` 查看可用语音，必要时设置 `TINGJI_VOICE_A` 和 `TINGJI_VOICE_B`。应用的 `--verify` 使用临时目录和回环模拟接口，不需要真实模型服务密钥。请勿在测试样例路径放入私人会议录音。

[三端交叉构建、安装与数据迁移](desktop/README.md) · [第三方组件说明](mac/Notices.txt)

## 代码结构

| 目录 | 用途 |
| --- | --- |
| src | Rust 语音处理、时间分段和 sherpa-onnx C API 桥接 |
| desktop | 跨平台客户端、录音回放、SQLite、总结接口与打包脚本 |
| mac | 早期 SwiftUI 原型及共用的 macOS 打包资源 |
| tests | 样例生成、资源校验清单和旧版测试 |

## 许可

本项目自有源码使用 [MIT 许可证](LICENSE)。仓库不含模型权重、语音运行库、录音或预编译安装包。第三方软件、系统语音和模型分别适用各自条款。发布包含这些资源的安装包前，请核对相关授权。
