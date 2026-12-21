import SwiftUI
@MainActor func runAcceptance(_ s: Store, _ window: NSWindow) async {
    func idle() async {
        for _ in 0 ..< 1800 {
            if !s.busy { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        exit(3)
    }
    let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
    s.config = Config()
    s.config.automatic = true
    s.importFile(fixture)
    await idle()
    guard let m = s.current, m.lines.count == 2, Set(m.lines.map(\.speaker)).count == 2, m.summary.contains("周"), m.duration > 15 else { print(s.alert, s.current?.error ?? ""); exit(1) }
    print(m.transcript, m.summary)
    let again = Store()
    guard again.current?.summary == m.summary, again.current?.duration == m.duration else { exit(2) }
    try? await Task.sleep(nanoseconds: 500_000_000)
    if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
    s.config.base = "http://127.0.0.1:1/v1"
    s.summarize(m)
    await idle()
    guard let failed = Store().current,!failed.error.isEmpty, failed.summary == m.summary, failed.transcript == m.transcript else { exit(4) }
    print("PASS import / speakers / summary / reload / failed retry retained data")
    try? FileManager.default.removeItem(at: home)
    exit(0)
}
