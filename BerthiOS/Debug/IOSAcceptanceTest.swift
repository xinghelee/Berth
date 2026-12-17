#if DEBUG
import SwiftTerm
import SwiftUI

/// iOS 自动化验收:`BERTH_IOS_AUTOTEST=1` 时根视图换成直连测试主机的终端页,
/// 自动信任主机密钥 → 连上后在真实 PTY 里求值一条命令 → 读终端缓冲区比对 → 写日志。
/// 模拟器上用 `SIMCTL_CHILD_` 前缀传环境变量:
///   SIMCTL_CHILD_BERTH_IOS_AUTOTEST=1 SIMCTL_CHILD_BERTH_TEST_HOST=127.0.0.1 SIMCTL_CHILD_BERTH_TEST_PORT=2222
///   SIMCTL_CHILD_BERTH_TEST_USER=dev SIMCTL_CHILD_BERTH_TEST_PASSWORD=berth-spike
///   SIMCTL_CHILD_BERTH_TEST_DUMP=/tmp/ios  xcrun simctl launch <sim> com.berthssh.ios
/// 结果看 <dump>.log(写不到宿主路径时退回 App 的 Documents)与 <dump>.normal 缓冲区 dump。
enum IOSAcceptanceTest {
    static var isEnabled: Bool { ProcessInfo.processInfo.environment["BERTH_IOS_AUTOTEST"] == "1" }

    /// 终端页创建会话时回调(只在验收模式下挂)
    @MainActor static var onSession: ((IOSTerminalSession) -> Void)?
    /// 最近创建的终端视图
    @MainActor static weak var terminalView: SwiftTerm.TerminalView?

    @MainActor
    static func rootView() -> some View {
        let env = ProcessInfo.processInfo.environment
        let spec = HostSpec(
            hostID: UUID(), label: "iOS 验收",
            hostname: env["BERTH_TEST_HOST"] ?? "127.0.0.1",
            port: Int(env["BERTH_TEST_PORT"] ?? "2222") ?? 2222,
            username: env["BERTH_TEST_USER"] ?? "dev",
            authMethod: .password, privateKeyPath: nil)
        let dumpBase = env["BERTH_TEST_DUMP"] ?? "/tmp/berth-ios"
        onSession = { session in
            Task { @MainActor in await run(session, dumpBase: dumpBase) }
        }
        return NavigationStack {
            TerminalScreen(spec: spec, transientPassword: env["BERTH_TEST_PASSWORD"])
        }
    }

    @MainActor
    private static func run(_ session: IOSTerminalSession, dumpBase: String) async {
        var log: [String] = []
        func mark(_ step: String) {
            log.append(step)
            write(log.joined(separator: "\n"), to: dumpBase + ".log")
        }
        mark("SESSION_CREATED")

        // 主机密钥首连确认 + 等连上
        var connected = false
        for _ in 0..<150 {
            if session.hostKeyPrompt != nil {
                session.resolveHostKey(trusted: true)
                mark("HOSTKEY_TRUSTED")
            }
            if case .connected = session.state { connected = true; break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard connected else { mark("CONNECT_TIMEOUT state=\(session.state)"); return }
        mark("CONNECTED")

        guard let view = terminalView else { mark("NO_TERMINAL_VIEW"); return }
        let dims = view.terminalDimensions
        mark("DIMENSIONS cols=\(dims.cols) rows=\(dims.rows)")

        // 求值后的结果只可能来自 shell(命令行里是 $((40+2)))
        try? await Task.sleep(for: .seconds(1))
        session.sendText("printf '\\033[32mBERTH_IOS_%s\\033[0m 中文宽字符\\n' $((40+2)); stty size\n")
        try? await Task.sleep(for: .seconds(2))
        let text = String(decoding: view.getBufferAsData(kind: .normal), as: UTF8.self)
        write(text, to: dumpBase + ".normal")
        mark(text.contains("BERTH_IOS_42") ? "ECHO_EVAL_OK" : "ECHO_EVAL_MISSING")
        // 远端 PTY 尺寸应与视图一致(stty size 输出「行 列」)。连上后软键盘弹起会让视图变矮,
        // 所以拿 stty 之后的视图尺寸比
        let now = view.terminalDimensions
        mark(text.contains("\(now.rows) \(now.cols)") ? "WINSIZE_OK \(now.rows)x\(now.cols)" : "WINSIZE_MISMATCH view=\(now.rows) \(now.cols)")

        // 进出备用屏幕(vi)后主屏内容还在
        session.sendText("vi /tmp/berth-ios-acceptance.txt\n")
        try? await Task.sleep(for: .seconds(1.5))
        // ESC 单独发:和后续字符连在一起会被 vi 当成 Alt 组合键
        session.sendText("\u{1b}")
        try? await Task.sleep(for: .milliseconds(500))
        session.sendText(":q!\n")
        try? await Task.sleep(for: .seconds(1.5))
        session.sendText("echo BERTH_IOS_BACK\n")
        try? await Task.sleep(for: .seconds(1))
        let after = String(decoding: view.getBufferAsData(kind: .normal), as: UTF8.self)
        write(after, to: dumpBase + ".normal")
        mark(after.contains("BERTH_IOS_42") && after.contains("BERTH_IOS_BACK")
             ? "ALT_SCREEN_ROUNDTRIP_OK" : "ALT_SCREEN_ROUNDTRIP_LOST")
        mark("ALL_DONE")
    }

    private static func write(_ text: String, to path: String) {
        if (try? text.write(toFile: path, atomically: true, encoding: .utf8)) != nil { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? text.write(to: docs.appendingPathComponent((path as NSString).lastPathComponent), atomically: true, encoding: .utf8)
    }
}
#endif
