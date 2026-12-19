import AVFAudio
import SwiftUI

struct TaskView: View {
    @Environment(TaskSession.self) private var session
    @Environment(ModelSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var dictation = Dictation()
    @State private var input = ""
    @State private var showSettings = false
    @State private var showSkills = false
    @AppStorage("systemPlanner") private var systemPlanner = false
    @State private var showScreenAssistant = false
    @State private var showBrowserAssistant = false
    @Environment(LocalWorkspace.self) private var workspace
    @FocusState private var typing: Bool

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header.id("top")
                    if let draft = IntentInbox.shared.draft {
                        shortcutDraft(draft)
                    }
                    composer
                    if session.phase == .idle {
                        assistantTools
                        examples(reader)
                    } else {
                        RunJournal()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .onChange(of: session.approval?.id) { _, id in
                if id != nil { reader.scrollTo("top", anchor: .top) }
            }
            .onChange(of: input) { _, _ in session.clear() }
            .onChange(of: IntentInbox.shared.draft) { _, draft in
                if draft != nil { reader.scrollTo("top", anchor: .top) }
            }
            .onChange(of: session.phase) { _, phase in
                if phase == .planning { reader.scrollTo("top", anchor: .top) }
            }
            .onDisappear { dictation.cancel() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background || (phase == .inactive && dictation.phase == .listening) {
                    dictation.cancel()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
                if dictation.active { dictation.cancel("听写已中断，请核对文字。") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showSkills) {
                SkillLibraryView(instruction: input) { text in
                    input = text
                    session.clear()
                    reader.scrollTo("top", anchor: .top)
                }
            }
            .sheet(isPresented: $showBrowserAssistant) { BrowserAgentView() }
            .sheet(isPresented: $showScreenAssistant) {
                ScreenAssistantView().environment(workspace)
            }
        }
    }

    private func shortcutDraft(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("来自快捷指令 · 尚未执行", systemImage: "square.and.arrow.down")
                .font(.headline)
            Text(verbatim: text).font(.callout)
            HStack {
                Button(input.isEmpty ? "填入指令" : "替换当前输入") {
                    guard IntentInbox.shared.draft == text else { return }
                    input = text
                    IntentInbox.shared.draft = nil
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.busy || dictation.active)
                Button("忽略") { IntentInbox.shared.draft = nil }
                    .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }

    private var header: some View {
        HStack {
            Image(systemName: "sparkle")
                .font(.title3.bold())
                .foregroundStyle(Palette.orange)
                .frame(width: 34, height: 34)
                .background(Palette.ink, in: .rect(cornerRadius: 11))
                .accessibilityHidden(true)
            Text("OpenPocket").font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Spacer(minLength: 2)
            Button {
                typing = false
                showSkills = true
            } label: {
                ViewThatFits {
                    Label("技能", systemImage: "square.stack.3d.up.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 12)
                        .fixedSize()
                    Image(systemName: "square.stack.3d.up.fill")
                }
                .frame(minWidth: 44, minHeight: 44)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            }
            .disabled(session.busy || dictation.active)
            .accessibilityLabel("我的技能")
            .accessibilityIdentifier("skills.open")
            Button {
                typing = false
                showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(session.busy || dictation.active)
            .accessibilityLabel("设置与隐私")
            .accessibilityIdentifier("settings.open")
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(systemPlanner ? "本机智能" : (settings.model == nil ? "本机运行" : "本机优先 · 模型需确认"),
                      systemImage: "lock.shield.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.mint)
                Spacer()
                if !input.isEmpty && !session.busy && !dictation.active {
                    Button {
                        input = ""
                        typing = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3)
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .accessibilityLabel("清空指令与结果")
                    .accessibilityIdentifier("task.clear")
                }
            }
            .frame(minHeight: 32)

            TextField(
                "任务指令", text: $input,
                prompt: Text("想让我做什么？").foregroundStyle(.white.opacity(0.7)), axis: .vertical
            )
            .focused($typing)
            .lineLimit(3...6)
            .font(.title3.weight(.medium))
            .foregroundStyle(.white)
            .tint(Palette.mint)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .disabled(session.busy || dictation.active)
            .accessibilityIdentifier("task.input")

            if let feedback = dictation.feedback {
                Text(feedback)
                    .font(.subheadline)
                    .foregroundStyle(Palette.orange)
                    .accessibilityIdentifier("task.voice.status")
            }
            HStack {
                if !session.busy { voice }
                Text(input.count > 2000 ? "最多 2,000 字" : "多步用分号隔开")
                    .font(.footnote)
                    .foregroundStyle(input.count > 2000 ? Palette.orange : .white.opacity(0.75))
                Spacer(minLength: 4)
                if !dictation.active { control }
            }
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.26, blue: 0.27), Palette.ink],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: .rect(cornerRadius: 26)
        )
    }

    private var voice: some View {
        Button {
            typing = false
            if dictation.active {
                dictation.finish()
            } else {
                session.clear()
                let prefix = input.isEmpty || input.hasSuffix(" ") ? input : input + " "
                dictation.begin { text in input = prefix + text }
            }
        } label: {
            if dictation.active {
                Label(dictation.phase == .listening ? "结束听写" : "取消", systemImage: "stop.fill")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12)
                    .frame(minHeight: 46)
                    .foregroundStyle(Palette.ink)
                    .background(Palette.orange, in: Capsule())
            } else {
                Image(systemName: "mic.fill").font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.14), in: Circle())
                    .accessibilityLabel("本机语音输入")
            }
        }
        .accessibilityIdentifier("task.voice")
    }

    @ViewBuilder private var control: some View {
        if session.busy {
            Button(action: session.stop) {
                Label("停止", systemImage: "stop.fill")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 46)
                    .foregroundStyle(Palette.ink)
                    .background(Palette.orange, in: Capsule())
            }
            .accessibilityIdentifier("task.stop")
        } else {
            let valid = !PocketPlanner.trim(input).isEmpty && input.count <= 2_000
            Button {
                typing = false
                dictation.cancel()
                session.start(input, model: settings.model, systemModel: systemPlanner)
            } label: {
                Label("运行", systemImage: "play.fill")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 46)
                    .foregroundStyle(Palette.ink)
                    .background(Palette.mint, in: Capsule())
            }
            .disabled(!valid)
            .opacity(valid ? 1 : 0.6)
            .accessibilityIdentifier("task.start")
        }
    }

    private var assistantTools: some View {
        HStack(spacing: 12) {
            Button {
                typing = false
                showScreenAssistant = true
            } label: {
                Label("画面助手", systemImage: "text.viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .accessibilityIdentifier("screen.open")
            Button {
                typing = false
                showBrowserAssistant = true
            } label: {
                Label("网页助手", systemImage: "globe")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .accessibilityIdentifier("browser.open")
        }
        .font(.subheadline.bold())
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 15))
        .disabled(dictation.active)
    }

    private func examples(_ reader: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("试试这些指令").font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(Example.all.enumerated()), id: \.element.id) { index, example in
                    if index != 0 { Divider().padding(.leading, 62) }
                    Button {
                        dictation.cancel()
                        input = example.prompt
                        typing = false
                        withAnimation { reader.scrollTo("top", anchor: .top) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: example.icon)
                                .foregroundStyle(.tint)
                                .frame(width: 36, height: 36)
                                .background(.tint.opacity(0.12), in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(example.title).font(.subheadline.bold()).foregroundStyle(.primary)
                                Text(example.prompt).font(.footnote).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 3)
                            Image(systemName: "arrow.up.left").font(.footnote.bold()).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(dictation.active)
                    .accessibilityHint("填入输入框，不立即运行")
                    .accessibilityIdentifier("sample." + example.id)
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            Text("轻点填入，编辑后点运行。打开其他应用或快捷指令时，系统接手最后一步，OpenPocket 不会代为点击。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct Example {
    let id: String
    let icon: String
    let title: String
    let prompt: String

    static var all: [Example] { [
        .init(id: "workspace", icon: "list.bullet.clipboard", title: "记笔记和待办", prompt: "记笔记 周五开会；添加待办 准备演示"),
        .init(id: "calculate", icon: "plus.forwardslash.minus", title: "算一算", prompt: "计算 (12+3)*4"),
        .init(id: "remind", icon: "bell", title: "设置提醒", prompt: "5分钟后提醒我 喝水"),
        .init(id: "maps", icon: "map", title: "在地图中查找", prompt: "在地图搜索 上海博物馆"),
        .init(id: "search", icon: "magnifyingglass", title: "搜索本机记录", prompt: "搜索 开会"),
        .init(id: "calendar", icon: "calendar.badge.plus", title: "起草日程", prompt: "新建日程 \(nextDay) 14:00 讨论方案"),
        .init(id: "shortcut", icon: "square.stack.3d.up", title: "运行已有快捷指令", prompt: "运行快捷指令 晚安"),
        .init(id: "calculator", icon: "number.square", title: "在计算器里手动粘贴", prompt: "复制算式 12+34")
    ] }

    private static var nextDay: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)
    }
}

enum Palette {
    static let ink = Color(red: 0.04, green: 0.16, blue: 0.19)
    static let mint = Color(red: 0.47, green: 0.90, blue: 0.75)
    static let orange = Color(red: 1, green: 0.70, blue: 0.36)
    static let accent = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.47, green: 0.90, blue: 0.75, alpha: 1)
            : UIColor(red: 0.02, green: 0.41, blue: 0.35, alpha: 1)
    })
}
