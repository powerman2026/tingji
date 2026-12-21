import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class Store: ObservableObject {
    @Published var list = [Meeting]()
    @Published var selection: UUID?
    @Published var phase = ""
    @Published var alert = ""
    @Published var tab = 0
    @Published var elapsed = 0.0
    @Published var playing = false
    @Published var paused = false
    @Published var level = 0.0
    @Published var askSummary = false
    @Published var config = Config.current
    var recorder: AVAudioRecorder?
    var player: AVAudioPlayer?
    var current: Meeting? { list.first { $0.id == selection } }
    var busy: Bool { !phase.isEmpty }
    var recording: Bool { recorder != nil }
    init() {
        let fm = FileManager.default
        for dir in (try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: nil)) ?? [] {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("meeting.json")),
                  var m = try? JSONDecoder().decode(Meeting.self, from: data), m.id.uuidString == dir.lastPathComponent else { continue }
            if m.lines.isEmpty && m.error.isEmpty { m.error = "上次处理未完成，请重新转写。" }
            list.append(m)
        }
        list.sort { $0.date > $1.date }
        selection = list.first?.id
    }
    func persist(_ m: Meeting) {
        do {
            try m.save()
            if let i = list.firstIndex(where: { $0.id == m.id }) { list[i] = m } else { list.insert(m, at: 0) }
        } catch { alert = "保存失败，\(error.localizedDescription)" }
    }
    func stopPlayer() { player?.stop(); player = nil; elapsed = 0; playing = false }
    func select(_ m: Meeting) { stopPlayer(); selection = m.id; tab = 0 }
    func play(_ at: Double? = nil) {
        guard let m = current,!recording else { return }
        do {
            if player == nil { player = try AVAudioPlayer(contentsOf: m.audio) }
            if let at = at { player?.currentTime = at }
            else if playing { player?.pause(); playing = false; return }
            playing = player?.play() ?? false
            if !playing { alert = "无法播放录音" }
        } catch { alert = error.localizedDescription }
    }
    func tick() {
        if let r = recorder {
            r.updateMeters()
            elapsed = r.currentTime
            level = Double(max(0, min(1, (r.averagePower(forChannel: 0) + 55) / 55)))
            if !paused && !r.isRecording { stop(); alert = "系统中断了录音，正在保存已有内容。" }
        } else if playing, let p = player {
            if !p.isPlaying { stopPlayer() } else { elapsed = p.currentTime }
        }
    }
    func start() async {
        guard !busy else { return }
        phase = "检查麦克风"; stopPlayer()
        guard await AVCaptureDevice.requestAccess(for: .audio) else { phase = ""; alert = "请在系统设置的隐私与安全性中允许听记使用麦克风。"; return }
        let m = Meeting(title: "会议 " + Date().formatted(.dateTime.month().day().hour().minute()))
        do {
            try m.save()
            let r = try AVAudioRecorder(url: m.source, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000.0, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false])
            r.isMeteringEnabled = true
            guard r.record() else { throw Failure("麦克风启动失败") }
            persist(m); select(m); recorder = r; paused = false; phase = "正在录音"
        } catch { phase = ""; alert = error.localizedDescription; try? FileManager.default.removeItem(at: m.dir) }
    }
    func pause() {
        guard let r = recorder else { return }
        if paused { guard r.record() else { alert = "无法继续录音"; return }} else { r.pause() }
        paused.toggle()
    }
    func stop() {
        guard let r = recorder, var m = current else { return }
        m.duration = r.currentTime; r.stop(); recorder = nil; elapsed = 0; paused = false; persist(m)
        process(m, file: m.source)
    }
    func pick() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url)
    }
    func importFile(_ url: URL) {
        let m = Meeting(title: url.deletingPathExtension().lastPathComponent)
        do { try m.save(); persist(m); select(m); process(m, file: url) }
        catch { alert = error.localizedDescription }
    }
    func process(_ original: Meeting, file: URL? = nil) {
        stopPlayer(); phase = "准备音频"; tab = 0
        Task {
            var m = original
            do {
                let audio = m.audio, n = m.count
                if !FileManager.default.fileExists(atPath: audio.path) {
                    let source = file ?? m.source
                    try await Task.detached { try convert(source, audio) }.value
                }
                m.duration = try AVAudioPlayer(contentsOf: audio).duration
                guard m.duration > 0 else { throw Failure("空录音") }
                if FileManager.default.fileExists(atPath: m.source.path) { try? FileManager.default.removeItem(at: m.source) }
                persist(m)
                phase = "本地分人 · 转写中"
                let result = try await Task.detached { try recognize(audio, n) }.value
                m.lines = result; m.error = ""; m.summary = ""; m.names = [:]; m.model = ""
                persist(m)
                phase = ""
                if config.automatic { summarize(m) } else { tab = 1; askSummary = true }
            } catch {
                if !FileManager.default.fileExists(atPath: m.audio.path) && !FileManager.default.fileExists(atPath: m.source.path) {
                    alert = error.localizedDescription
                    try? FileManager.default.removeItem(at: m.dir)
                    list.removeAll { $0.id == m.id }
                    selection = list.first?.id
                } else { m.error = error.localizedDescription; persist(m) }
                phase = ""
            }
        }
    }
    func summarize(_ original: Meeting) {
        guard !busy else { return }
        let c = config
        phase = "生成会议纪要"; tab = 0
        Task {
            var m = original
            do {
                m.summary = try await c.summarize(m.transcript); m.model = c.model; m.error = ""
            } catch { m.error = "总结失败 · " + error.localizedDescription }
            persist(m); phase = ""
        }
    }
    func remove(_ m: Meeting) {
        guard !busy else { return }
        do {
            stopPlayer()
            try FileManager.default.trashItem(at: m.dir, resultingItemURL: nil)
            list.removeAll { $0.id == m.id }; selection = list.first?.id; tab = 0
        } catch { alert = error.localizedDescription }
    }
}
