import SwiftUI
import AVFoundation

let ink = Color(red: 0.09, green: 0.18, blue: 0.20)
let teal = Color(red: 0.015, green: 0.44, blue: 0.40)
let fog = Color(red: 0.95, green: 0.97, blue: 0.967)

struct ActionStyle: ButtonStyle {
    var fill: Color = teal
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .semibold)).padding(.horizontal, 18).frame(height: 39)
            .foregroundStyle(.white).background(fill.opacity(configuration.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 10))
    }
}
struct Wave: View {
    var level: Double = 0.75
    var body: some View {
        Canvas { ctx, size in
            for i in 0 ..< 81 {
                let p: Double = Double(i) / 80.0
                let x: CGFloat = size.width * CGFloat(p)
                let env: Double = pow(sin(p * Double.pi), 2.0)
                let amp: Double = 0.2 + abs(cos(p * 32.0) * sin(p * 97.0))
                let h: CGFloat = 3 + CGFloat(env * level * amp) * size.height
                ctx.fill(Path(roundedRect: CGRect(x: x - 1.6, y: (size.height - h) / 2, width: 3.2, height: h), cornerRadius: 2), with: .color(teal.opacity(0.22 + 0.78 * env)))
            }
        }.frame(width: 324, height: 100)
    }
}
struct SettingsPanel: View {
    @ObservedObject var s: Store
    @Environment(\.dismiss) var dismiss
    @State var c: Config
    @State var key = ""
    @State var status = ""
    @State var testing = false
    @State var clear = false
    func secret() throws -> String {
        if clear { return "" }
        if !key.isEmpty { return key }
        return try Vault.key(c.base)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("总结设置").font(.title2.bold()); Spacer(); Button("恢复 Magpie 默认值") { c = Config(); key = ""; clear = false }}
            Text("转写和分人在 Mac 上完成。总结只发送逐字稿，Magpie 可能将文字转发至上游模型。").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading) {
                Text("接口地址 · OpenAI 兼容")
                TextField("http://127.0.0.1:3425/v1", text: $c.base).onChange(of: c.base) { _, _ in key = ""; clear = false; c.automatic = false; status = "" }
                Text("模型 ID").padding(.top, 6)
                TextField("devin/swe-2-1", text: $c.model).onChange(of: c.model) { _, _ in c.automatic = false; status = "" }
                Text("API Key · 按地址保存在钥匙串").padding(.top, 6)
                SecureField("可选，留空保留已有密钥", text: $key).disabled(clear)
                Toggle("清除当前地址的密钥", isOn: $clear).font(.caption)
            }.textFieldStyle(.roundedBorder).controlSize(.large)
            Toggle("转写后自动发送逐字稿并生成纪要", isOn: $c.automatic)
            HStack {
                Button("测试连接") {
                    testing = true; status = "测试中…"
                    Task {
                        defer { testing = false }
                        do { _ = try await c.request("", key: secret(), test: true); status = "连接成功" }
                        catch { status = error.localizedDescription }
                    }
                }
                Text(status).font(.caption).lineLimit(3).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    guard c.url != nil,!c.model.isEmpty else { status = "请使用本机 HTTP 或 HTTPS 地址，并填写模型"; return }
                    do {
                        if clear || !key.isEmpty { _ = try Vault.key(c.base, write: clear ? "" : key) }
                        UserDefaults.standard.set(try JSONEncoder().encode(c), forKey: "config")
                        s.config = c; dismiss()
                    } catch { status = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }.disabled(testing)
        }.padding(28).frame(width: 496)
    }
}
struct MainView: View {
    @ObservedObject var s: Store
    @State var query = ""
    @State var settings = false
    @State var deleting = false

    @State var rerun = false
    @State var edit = false
    @State var person: Int?
    @State var draft = ""
    @State var askRecord = false
    @State var count = -1
    let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.system(size: 19, weight: .bold)).frame(width: 34, height: 34).background(teal, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white)
                Text("听记").font(.system(size: 21, weight: .bold))
                Spacer()
                Button { settings = true } label: { Image(systemName: "slider.horizontal.3").font(.title3) }.buttonStyle(.plain).help("总结设置").disabled(s.busy)
            }
            HStack {
                Button { askRecord = true } label: { Label("新建录音", systemImage: "mic.fill").frame(maxWidth: .infinity) }.buttonStyle(ActionStyle())
                Button { s.pick() } label: { Image(systemName: "square.and.arrow.down").font(.title3).frame(width: 39, height: 39).background(.white, in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain).help("导入音频")
            }.disabled(s.busy).opacity(s.busy ? 0.5 : 1)
            HStack { Image(systemName: "magnifyingglass"); TextField("搜索会议、原文或纪要", text: $query).textFieldStyle(.plain) }.foregroundStyle(.secondary).padding(9).background(.white, in: RoundedRectangle(cornerRadius: 8))
            HStack { Text("会议记录"); Spacer(); Text("\(s.list.count)") }.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 5) {
                    if s.list.isEmpty { Text("还没有会议").foregroundStyle(.secondary).padding(.top, 24) }
                    ForEach(s.list.filter { query.isEmpty || ($0.title + $0.summary + $0.transcript).localizedCaseInsensitiveContains(query) }) { m in
                        Button { s.select(m) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(m.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(m.summary.isEmpty ? (m.lines.first?.text ?? (m.error.isEmpty ? "等待处理" : m.error)) : m.summary.replacingOccurrences(of: "会议概览", with: "").trimmingCharacters(in: .whitespacesAndNewlines)).font(.system(size: 12)).lineLimit(2).foregroundStyle(.secondary)
                                HStack { Text(m.date.formatted(.dateTime.month().day().hour().minute())); Spacer(); Text(clock(m.duration)).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(s.selection == m.id ? .white : .clear, in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain).disabled(s.busy)
                    }
                }
            }
            Divider()
            Label(s.config.automatic ? s.config.model : "本地转写 · 手动总结", systemImage: "waveform.badge.mic").font(.caption).foregroundStyle(teal).lineLimit(1)
        }.padding(18).frame(width: 265).background(fog)
    }
    var empty: some View {
        VStack(spacing: 18) {
            Wave()
            Text("记录第一场会议").font(.system(size: 26, weight: .semibold))
            Text("用麦克风录音，或导入已有音频。\n听记会在这台 Mac 上识别发言人并整理逐字稿。").multilineTextAlignment(.center).lineSpacing(6).foregroundStyle(.secondary)
            HStack(spacing: 22) {
                Button { askRecord = true } label: { Label("开始录音", systemImage: "mic.fill") }.buttonStyle(ActionStyle())
                Button { s.pick() } label: { Label("导入音频", systemImage: "folder") }.buttonStyle(.plain).foregroundStyle(teal)
            }.padding(.top, 10).disabled(s.busy)
            Button("配置会议总结  ›") { settings = true }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(s.busy)
        }
    }
    var capture: some View {
        VStack(spacing: 22) {
            Text(s.paused ? "已暂停" : "正在录音").foregroundStyle(s.paused ? .gray : .red)
            Text(clock(s.elapsed)).font(.system(size: 52, weight: .light)).monospacedDigit()
            Wave(level: s.paused ? 0 : s.level)
            HStack(spacing: 20) {
                Button { s.pause() } label: { Label(s.paused ? "继续" : "暂停", systemImage: s.paused ? "play.fill" : "pause.fill") }.buttonStyle(.plain)
                Button { s.stop() } label: { Label("结束并转写", systemImage: "stop.fill") }.buttonStyle(ActionStyle())
            }
            Text("仅采集麦克风声音").foregroundStyle(.secondary)
        }
    }
    func player(_ m: Meeting) -> some View {
        HStack(spacing: 14) {
            Button { s.play() } label: { Image(systemName: s.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34)) }.buttonStyle(.plain).foregroundStyle(teal)
            Text(clock(s.elapsed))
            Slider(value: Binding(get: { s.elapsed }, set: { s.play($0) }), in: 0 ... max(1, m.duration))
            Text(clock(m.duration))
        }.font(.callout.monospacedDigit()).padding(14).background(fog, in: RoundedRectangle(cornerRadius: 14))
    }
    func notes(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.summary.isEmpty && !s.busy {
                Text("生成会议纪要").font(.title3.bold())
                Text("将逐字稿发送给 " + s.config.model + "，整理会议概览、关键结论和行动事项。").foregroundStyle(.secondary)
                Button("生成纪要") { s.askSummary = true }.buttonStyle(ActionStyle())
            }
            ForEach(Array(m.summary.components(separatedBy: "\n").enumerated()), id: \.offset) { _, row in
                if !row.isEmpty {
                    if ["会议概览", "关键结论", "行动事项"].contains(where: { row.contains($0) && row.count < 14 }) {
                        Text(row).font(.system(size: 17, weight: .bold)).foregroundStyle(teal).padding(.top, 6)
                    } else {
                        HStack(alignment: .top) {
                            Text(row).lineSpacing(5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            if let range = row.range(of: #"\[\d{1,2}:\d{2}(:\d{2})?\]"#, options: .regularExpression) {
                                let t = row[range].dropFirst().dropLast().split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
                                Button { s.play(t) } label: { Image(systemName: "play.circle") }.buttonStyle(.plain).foregroundStyle(teal).help("回听")
                            }
                        }
                    }
                }
            }
            if !m.summary.isEmpty { Text("由 " + m.model + " 生成 · 请回听核对").font(.caption).foregroundStyle(.secondary).padding(.top, 12) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func transcript(_ m: Meeting) -> some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(m.lines.indices, id: \.self) { i in
                let l = m.lines[i]
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Button { person = l.speaker; draft = m.name(l.speaker); edit = true } label: { Label(m.name(l.speaker), systemImage: "person.circle.fill").fontWeight(.semibold) }.disabled(s.busy || l.speaker == 0)
                        Button { s.play(l.start) } label: { Label(clock(l.start), systemImage: "play.fill").font(.caption.monospacedDigit()) }
                    }.buttonStyle(.plain).foregroundStyle(teal)
                    Text(l.text).lineSpacing(5).textSelection(.enabled)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    func detail(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                Text(m.title).font(.system(size: 23, weight: .semibold)).lineLimit(1)
                Button { person = nil; draft = m.title; edit = true } label: { Image(systemName: "pencil") }.buttonStyle(.plain).disabled(s.busy)
                Spacer()
                if !m.lines.isEmpty {
                    Button(m.summary.isEmpty ? "生成纪要" : "重新总结") { s.askSummary = true }.disabled(s.busy)
                }
                Menu {
                    Button("复制纪要") { copy(m.summary) }.disabled(m.summary.isEmpty)
                    Button("复制逐字稿") { copy(m.transcript) }.disabled(m.lines.isEmpty)
                    Button("重新转写…") { count = m.count; rerun = true }
                    Button("在访达中显示") { NSWorkspace.shared.open(m.dir) }
                    Button("移到废纸篓", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().disabled(s.busy)
            }
            HStack {
                Text(m.date.formatted(date: .abbreviated, time: .shortened))
                if !m.lines.isEmpty { Text("·   \(Set(m.lines.map(\.speaker)).subtracting([0]).count) 位发言人") }
                Spacer()
                if s.busy { ProgressView().controlSize(.small); Text(s.phase).foregroundStyle(teal) }
            }.foregroundStyle(.secondary)
            if m.duration > 0 { player(m) }
            if !m.error.isEmpty && !s.busy {
                HStack { Text(m.error).foregroundStyle(.orange); Spacer(); Button("重试") { if m.lines.isEmpty { s.process(m) } else { s.askSummary = true }}}
            }
            if !m.lines.isEmpty {
                HStack(spacing: 24) {
                    ForEach(0 ..< 2) { i in
                        Button(i == 0 ? "会议纪要" : "逐字稿") { s.tab = i }.buttonStyle(.plain).font(.headline).foregroundStyle(s.tab == i ? teal : .secondary).padding(.bottom, 10).overlay(alignment: .bottom) { if s.tab == i { Capsule().fill(teal).frame(height: 2) }}
                    }
                    Spacer()
                    Button { copy(s.tab == 0 ? m.summary : m.transcript) } label: { Label("复制", systemImage: "doc.on.doc") }.buttonStyle(.plain).disabled(s.tab == 0 && m.summary.isEmpty)
                }.overlay(alignment: .bottom) { Divider() }
                ScrollView { Group { if s.tab == 0 { notes(m) } else { transcript(m) }}.padding(.trailing, 8).padding(.bottom, 24).font(.system(size: 15)) }.id("\(m.id)-\(s.tab)")
            }
            Spacer(minLength: 0)
        }.padding(32)
    }
    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                if s.recording { capture }
                else if let m = s.current { detail(m) }
                else { empty }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.foregroundStyle(ink).background(.white).frame(minWidth: 900, minHeight: 600).tint(teal).preferredColorScheme(.light)
            .onReceive(tick) { _ in s.tick() }
            .sheet(isPresented: $settings) { SettingsPanel(s: s, c: s.config) }
            .alert("开始麦克风录音？", isPresented: $askRecord) {
                Button("取消", role: .cancel) {}
                Button("开始录音") { query = ""; Task { await s.start() }}
            } message: { Text("请先征得参会人员同意。不会直接采集其他应用的声音。") }
            .alert("发送逐字稿生成纪要？", isPresented: $s.askSummary) {
                Button("取消", role: .cancel) {}
                Button("仅此一次") { if let m = s.current { s.summarize(m) }}
                Button("以后自动总结") {
                    if let m = s.current {
                        s.config.automatic = true
                        UserDefaults.standard.set(try? JSONEncoder().encode(s.config), forKey: "config")
                        s.summarize(m)
                    }
                }
            } message: { Text("\(s.config.base) · \(s.config.model)\n仅发送文字，服务可能转发至上游。") }
            .alert("将这场会议和录音移到废纸篓？", isPresented: $deleting) {
                Button("取消", role: .cancel) {}
                Button("移到废纸篓", role: .destructive) { if let m = s.current { s.remove(m) }}
            }
            .alert(person == nil ? "编辑会议名称" : "批量修改发言人姓名", isPresented: $edit) {
                TextField("名称", text: $draft)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if var m = s.current,!value.isEmpty {
                        if let p = person { m.names[p] = value; if !m.summary.isEmpty { m.error = "发言人姓名已修改，请重新总结。" }} else { m.title = value }
                        s.persist(m)
                    }
                }
            }
            .sheet(isPresented: $rerun) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("重新转写").font(.headline)
                    Picker("发言人数", selection: $count) { Text("自动识别").tag(-1); ForEach(1 ... 12, id: \.self) { Text("\($0) 人").tag($0) }}
                    Text("成功后替换已有逐字稿、发言人姓名和纪要。")
                    HStack { Spacer(); Button("取消") { rerun = false }; Button("开始转写") { rerun = false; if var m = s.current { m.count = count; s.process(m) }}}
                }.padding(26)
            }
            .alert("听记", isPresented: Binding(get: { !s.alert.isEmpty }, set: { if !$0 { s.alert = "" }})) { Button("好") { s.alert = "" }} message: { Text(s.alert) }
    }
}
