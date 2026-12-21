# 听记桌面版 0.2.0

## 试用

- macOS 14+ Apple Silicon 打开 DMG，把听记拖入应用程序。旧版也叫听记，如需并存，可直接运行 dist/0.2.0/听记.app 或先给旧版改名。测试包仅有本机临时签名，未公证。
- Windows 10/11 x64 将 ZIP 完整解压到普通可写目录，运行 TingJi.exe，保留旁边的 DLL、模型和语音引擎。依赖 WebView2 Runtime，尚未数字签名。
- Linux amd64 推荐 Debian 12 及兼容桌面，执行 sudo apt install ./TingJi-0.2.0-amd64.deb 后启动 tingji。也可解压 tar.gz，在目录内运行 ./tingji。需要 glibc 2.36+、GTK3、WebKitGTK 4.1、ALSA、会话 D-Bus、文件选择门户和中文字体。用 PulseAudio 或 PipeWire 时确保 ALSA 默认设备可用。保存密钥需要已解锁的 Secret Service。

首次打开点「体验双人会议示例」，本地转写约 20 秒的合成普通话录音。预期是两位发言人，第二位约在 00:11。可点击发言人改名，点时间跳转。实际录音只采集麦克风，开始前请先征得同意。用更多菜单调整发言人数并重跑，成功会重置该场姓名及纪要。

默认总结服务为本机 Magpie 的 http://127.0.0.1:3425/v1，使用 devin/swe-2-1。换电脑后 127.0.0.1 指向新电脑。请在设置中配置能访问的 OpenAI 兼容接口，支持本机 HTTP 或 HTTPS。API Key 可留空，填写后存入系统凭据库。首次总结默认询问，选择「以后自动总结」会保存授权。Magpie 可能将逐字稿转发给上游。保密会议请取消发送。服务限流时原录音、文字和已保存的纪要仍可用，稍后点重新总结即可。

## 存储与兼容

新数据位于系统数据目录的 TingJi2，含 records.sqlite、每场会议的 WAV。Mac 使用 ~/Library/Application Support，Windows 使用 %APPDATA%，Linux 默认 ~/.local/share。文件未额外加密。Mac 首次自动复制旧版中有 meeting.json 以及 audio.wav 的完整记录，保留原件。旧版未完成的 CAF、设置、密钥及自动发送授权不迁移。新旧版后续修改各自独立。录音每秒更新 WAV 头，异常退出可对仍能读取的录音重新转写。没有系统声音采集或跨会身份识别。

## 构建

原 mac/ 和 package.sh 保留为 0.1.0。新版使用 Tauri 2、Vue 3、Rust、CPAL、Rodio、Symphonia、SQLite、系统凭据库。根目录的 Rust 语音子进程与 C 桥接共享三端，使用相同的 SenseVoice、pyannote 和 3D-Speaker 权重。模型权重及分发许可需在公开发布前另行核对。

复现本机交叉构建需要 Apple Silicon Mac、Command Line Tools、FFmpeg、两个简体中文系统语音、Homebrew LLVM 和 lld、pkg-config、Rust、cargo-xwin、Node、Docker Desktop，Docker 开启 amd64 模拟。以下命令在项目根目录执行，准备步骤会下载较大依赖并创建两个隔离测试容器。

```sh
rustup target add x86_64-pc-windows-msvc x86_64-unknown-linux-gnu
bash desktop/prepare.sh
bash desktop/containers.sh
bash desktop/build-all.sh
bash desktop/stage.sh
bash desktop/verify.sh
bash desktop/archive.sh
```

每个应用主程序都支持 --verify，用临时目录和随包样例跑本地测试。默认请求程序内部启动的回环模拟接口，不会发送给外部模型。只有显式设置 TINGJI_VERIFY_MAGPIE=1 才会为该验证调用默认 Magpie 服务。测试以进程退出码 0 表示通过。Windows 的 Wine 验证只运行此模式，未覆盖原生 WebView2 窗口。
