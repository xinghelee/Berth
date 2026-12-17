import SwiftTerm
import SwiftUI
import UIKit

/// 终端页:SwiftTerm 视图(主题化)+ 连接状态覆盖层 + 主机密钥确认 + 片段/信息入口。
struct TerminalScreen: View {
    let spec: HostSpec
    let transientPassword: String?

    @State private var session: IOSTerminalSession?
    @State private var theme = ThemeStore.shared
    @State private var showSnippets = false
    @State private var showServerInfo = false
    @State private var showSFTP = false
    @State private var passwordEntry = ""
    @State private var savePassword = true
    @FocusState private var passwordFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            theme.current.chromeBackground.ignoresSafeArea()
            if let session {
                TerminalHostingView(session: session, keyboardActive: keyboardActive(for: session))
                    .ignoresSafeArea(.container, edges: .bottom)
                overlay(for: session)
            }
        }
        .navigationTitle(spec.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(theme.current.elevatedBackground, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if spec.isProduction {
                    Text(String(localized: "生产环境"))
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.red.opacity(0.2), in: Capsule())
                        .foregroundStyle(.red)
                }
                Button { showSnippets = true } label: { Image(systemName: "curlybraces") }
                Button { showSFTP = true } label: { Image(systemName: "folder") }
                    .disabled(!isConnected)
                Button { showServerInfo = true } label: { Image(systemName: "info.circle") }
            }
        }
        .sheet(isPresented: $showSnippets) {
            SnippetsViewIOS { command in
                session?.sendText(command + "\n")
            }
        }
        .sheet(isPresented: $showSFTP) {
            if let session {
                SFTPSheetIOS(session: session)
            }
        }
        .sheet(isPresented: $showServerInfo) {
            if let session {
                ServerInfoSheetIOS(session: session)
            }
        }
        .task {
            if session == nil {
                let created = IOSTerminalSession(spec: spec)
                created.transientPassword = transientPassword
                session = created
                #if DEBUG
                IOSAcceptanceTest.onSession?(created)
                #endif
            }
        }
        .onDisappear {
            session?.close()
        }
    }

    private var isConnected: Bool {
        if case .connected = session?.state { return true }
        return false
    }

    /// 终端键盘仅在已连接且无弹窗时显示;连接中/失败/指纹/补录密码期间收起,避免顶着模态框。
    /// (补录密码卡片有自己的输入框,用独立的 FocusState 弹键盘。)
    private func keyboardActive(for session: IOSTerminalSession) -> Bool {
        guard session.hostKeyPrompt == nil else { return false }
        if case .connected = session.state { return true }
        return false
    }

    /// 连接态覆盖层:指纹确认优先;否则按会话状态显示进度/失败卡片。
    /// 全部包在同一个居中容器里,由 modalScrim 铺满屏幕并压暗终端,避免弹窗浮在文字上错位。
    @ViewBuilder
    private func overlay(for session: IOSTerminalSession) -> some View {
        if let prompt = session.hostKeyPrompt {
            modalScrim { hostKeySheet(prompt, session: session) }
        } else {
            switch session.state {
            case .needsPassword:
                modalScrim { passwordSheet(session: session) }

            case .connecting(let detail):
                modalScrim {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(theme.current.secondaryText)
                    }
                    .padding(20)
                    .frame(maxWidth: 340)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }

            case .failed(let message):
                modalScrim {
                    VStack(spacing: 12) {
                        Image(systemName: "bolt.horizontal.circle")
                            .font(.largeTitle)
                            .foregroundStyle(theme.current.secondaryText)
                        Text(message)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(theme.current.secondaryText)
                        if session.isAutoReconnectScheduled {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(String(localized: "将自动重连(第 \(session.reconnectAttempt) 次)…"))
                                    .font(.caption)
                                    .foregroundStyle(theme.current.secondaryText)
                            }
                        }
                        HStack(spacing: 10) {
                            Button(String(localized: "立即重连")) { session.reconnectNow() }
                                .buttonStyle(.borderedProminent)
                            Button(String(localized: "关闭")) { dismiss() }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 340)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }

            case .idle, .connected, .closed:
                EmptyView()
            }
        }
    }

    /// 全屏压暗遮罩 + 居中卡片,兜住键盘/安全区,让弹窗永远稳居屏幕中央
    private func modalScrim<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            content()
                .padding(24)
        }
    }

    private func hostKeyTitle(_ prompt: HostKeyPrompt) -> String {
        switch prompt.kind {
        case .firstConnection: return String(localized: "首次连接此主机")
        case .keyChanged: return String(localized: "主机密钥已变更!")
        case .newKeyType: return String(localized: "主机出示了新类型的密钥!")
        }
    }

    private func hostKeySheet(_ prompt: HostKeyPrompt, session: IOSTerminalSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(hostKeyTitle(prompt))
                .font(.headline)
                .foregroundStyle(prompt.isKeyChange ? .red : .primary)
            Text("\(prompt.hostname):\(String(prompt.port)) · \(prompt.keyType)")
                .font(.caption)
                .monospaced()
            Text(prompt.fingerprint)
                .font(.caption2)
                .monospaced()
                .foregroundStyle(theme.current.secondaryText)
                .textSelection(.enabled)
            if prompt.isKeyChange {
                Text(prompt.kind == .newKeyType
                     ? String(localized: "已记录的其它类型指纹")
                     : String(localized: "原记录指纹"))
                    .font(.caption2)
                    .foregroundStyle(.red)
                ForEach(prompt.knownFingerprints, id: \.self) { fingerprint in
                    Text(fingerprint)
                        .font(.caption2)
                        .monospaced()
                        .foregroundStyle(theme.current.secondaryText)
                }
            }
            VStack(spacing: 10) {
                Button {
                    session.resolveHostKey(trusted: true)
                } label: {
                    Text(prompt.isKeyChange ? String(localized: "我已核实,更新并连接") : String(localized: "信任并连接"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(role: .cancel) {
                    session.resolveHostKey(trusted: false)
                } label: {
                    Text(String(localized: "取消连接"))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    /// 同步过来但本机没存密码的主机:当场补录并重连(可选存入可同步钥匙串)
    private func passwordSheet(session: IOSTerminalSession) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "输入密码"))
                .font(.headline)
            Text("\(session.spec.username)@\(session.spec.hostname)")
                .font(.caption)
                .monospaced()
                .foregroundStyle(theme.current.secondaryText)

            SecureField(String(localized: "密码"), text: $passwordEntry)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .focused($passwordFocused)
                .submitLabel(.go)
                .onSubmit(submitPassword)

            Toggle(String(localized: "保存密码(经 iCloud 钥匙串同步)"), isOn: $savePassword)
                .font(.caption)

            VStack(spacing: 10) {
                Button(action: submitPassword) {
                    Text(String(localized: "连接"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(passwordEntry.isEmpty)

                Button(role: .cancel) { dismiss() } label: {
                    Text(String(localized: "取消"))
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(maxWidth: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .onAppear { passwordFocused = true }
    }

    private func submitPassword() {
        guard let session, !passwordEntry.isEmpty else { return }
        passwordFocused = false
        session.providePassword(passwordEntry, save: savePassword)
        passwordEntry = ""
    }
}

/// 服务器信息面板(⌘I 的 iOS 对应)
struct ServerInfoSheetIOS: View {
    let session: IOSTerminalSession

    @Environment(\.dismiss) private var dismiss
    @State private var theme = ThemeStore.shared
    @State private var info: ServerInfo?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "连接")) {
                    LabeledContent(String(localized: "主机"), value: session.spec.hostname)
                    LabeledContent(String(localized: "端口"), value: String(session.spec.port))
                    LabeledContent(String(localized: "用户"), value: session.spec.username)
                    if let connectedAt = session.connectedAt {
                        LabeledContent(String(localized: "已连接"), value: connectedAt.formatted(date: .omitted, time: .standard))
                    }
                }
                .listRowBackground(theme.current.panelBackground)

                if !session.forwardStates.isEmpty {
                    Section(String(localized: "端口转发")) {
                        ForEach(session.spec.forwards, id: \.id) { forward in
                            LabeledContent(forward.summary, value: forwardStateLabel(forward.id))
                                .font(.caption)
                                .monospaced()
                        }
                    }
                    .listRowBackground(theme.current.panelBackground)
                }

                Section(String(localized: "服务器")) {
                    if let info {
                        ForEach(info.textRows, id: \.0) { row in
                            LabeledContent(row.0, value: row.1)
                        }
                        if !info.load.isEmpty { LabeledContent(String(localized: "负载"), value: info.load) }
                        if !info.memory.isEmpty { LabeledContent(String(localized: "内存"), value: info.memory) }
                        if !info.disk.isEmpty { LabeledContent(String(localized: "磁盘 /"), value: info.disk) }
                    } else if loaded {
                        Text(String(localized: "无法读取服务器信息"))
                            .foregroundStyle(theme.current.secondaryText)
                    } else {
                        HStack {
                            ProgressView()
                            Text(String(localized: "读取中…"))
                                .foregroundStyle(theme.current.secondaryText)
                        }
                    }
                }
                .listRowBackground(theme.current.panelBackground)
            }
            .scrollContentBackground(.hidden)
            .background(theme.current.sidebarBackground)
            .navigationTitle(String(localized: "信息"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "完成")) { dismiss() }
                }
            }
            .task {
                info = await session.fetchServerInfo()
                loaded = true
            }
        }
        .tint(theme.current.accentColor)
        .preferredColorScheme(theme.current.isDark ? .dark : .light)
    }

    private func forwardStateLabel(_ id: UUID) -> String {
        switch session.forwardStates[id] {
        case .active(let port): return String(localized: "运行中 · 端口 \(String(port))")
        case .starting: return String(localized: "启动中…")
        case .failed(let reason): return String(localized: "失败:\(reason)")
        case .none: return String(localized: "未启动")
        }
    }
}

/// SwiftTerm 的 UIKit TerminalView 封装:主题配色、输出 feed、按键回传、尺寸同步。
private struct TerminalHostingView: UIViewRepresentable {
    let session: IOSTerminalSession
    /// 是否让终端持有键盘;弹窗/连接中为 false,连上后为 true
    let keyboardActive: Bool

    func makeUIView(context: Context) -> SwiftTerm.TerminalView {
        let view = SwiftTerm.TerminalView(frame: .zero)
        view.terminalDelegate = context.coordinator
        ThemeStore.shared.apply(to: view)
        ScrollbackPrefs.apply(to: view)
        view.backgroundColor = ThemeStore.shared.current.backgroundNSColor

        #if DEBUG
        IOSAcceptanceTest.terminalView = view
        #endif
        session.onOutput = { [weak view] bytes in
            view?.feed(byteArray: bytes[...])
        }
        let term = view.terminalDimensions
        session.start(cols: term.cols, rows: term.rows)
        return view
    }

    func updateUIView(_ uiView: SwiftTerm.TerminalView, context: Context) {
        // 连上且无弹窗才抬键盘;否则收起,让模态框独占屏幕
        if keyboardActive {
            if !uiView.isFirstResponder { _ = uiView.becomeFirstResponder() }
        } else {
            if uiView.isFirstResponder { _ = uiView.resignFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        private let session: IOSTerminalSession

        init(session: IOSTerminalSession) {
            self.session = session
        }

        func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
            Task { @MainActor in self.session.send(data) }
        }

        func sizeChanged(source: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
            Task { @MainActor in self.session.resize(cols: newCols, rows: newRows) }
        }

        func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
        func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
        func requestOpenLink(source: SwiftTerm.TerminalView, request: TerminalLinkRequest) {
            requestOpenLink(source: source, link: request.link, params: request.params)
        }
        func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {
            // 链接文本来自远端(OSC 8 / 自动识别):只放行网页与邮件,
            // 不让服务器借 tel:/sms:/shortcuts: 等 scheme 拉起其它 app
            guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
                  ["http", "https", "mailto"].contains(scheme) else { return }
            UIApplication.shared.open(url)
        }
        func bell(source: SwiftTerm.TerminalView) {}
        func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {
            if let text = String(data: content, encoding: .utf8) {
                UIPasteboard.general.string = text
            }
        }
        func clipboardRead(source: SwiftTerm.TerminalView) -> Data? {
            // OSC 52 读查询任何服务器(或 cat 出来的文件)都能发,回应就等于把剪贴板里的
            // 密码/验证码交给远端。与 Mac 端一致,一律拒绝;写入(复制到剪贴板)仍保留。
            nil
        }
        func iTermContent(source: SwiftTerm.TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {}
    }
}
