import Foundation
import SwiftData

enum TagColor: String, Codable, CaseIterable, Identifiable {
    case none, red, orange, green, blue, purple
    var id: String { rawValue }
}

enum AuthMethodKind: String, Codable, CaseIterable, Identifiable {
    case password
    case privateKeyFile
    /// 密钥库中的密钥(SSHKeyRecord,私钥在 Keychain)
    case storedKey
    /// 系统 ssh-agent(读 SSH_AUTH_SOCK)
    case agent
    var id: String { rawValue }
}

enum HostSource: String, Codable {
    case manual
    case sshConfig // M2:~/.ssh/config 只读镜像
}

// CloudKit 兼容约束(全部模型同此):不用 @Attribute(.unique),非 optional 属性必须有默认值。
// id 唯一性由业务逻辑保证(创建即 UUID(),导入/恢复路径先查再插)。
@Model
final class Host {
    var id: UUID = UUID()
    var label: String = ""
    var hostname: String = ""
    var port: Int = 22
    var username: String = ""
    var authMethodRaw: String = AuthMethodKind.password.rawValue
    /// authMethod == .privateKeyFile 时的私钥文件路径(支持 ~ 展开)
    var privateKeyPath: String?
    /// authMethod == .storedKey 时引用的 SSHKeyRecord.id
    var keyID: UUID?
    var group: HostGroup?
    var tagColorRaw: String = TagColor.none.rawValue
    var note: String = ""
    var sortOrder: Int = 0
    var sourceRaw: String = HostSource.manual.rawValue
    var lastConnectedAt: Date?
    var createdAt: Date = Date()
    /// 跳板机:另一台 Host 的 id(等效 ProxyJump),支持链式
    var jumpHostID: UUID?
    /// 代理:拍平成基础字段存储(SwiftData 对嵌套枚举的复合 Codable 属性支持不稳,故不直接存 struct)
    var proxyKindRaw: String = ProxyKind.none.rawValue
    var proxyHost: String = ""
    var proxyPort: Int = 1080
    var proxyUsername: String = ""
    var proxyRequiresAuth: Bool = false
    /// 标记为生产环境:终端顶部红色警戒条 + 粘贴/危险命令强制确认
    var isProduction: Bool = false
    /// 连接建立后自动执行的命令(每行一条,自动补回车)
    var startupCommands: String = ""
    /// 连接后 su 切换到的用户(issue #35:禁止直登、只能 su 过去的账号);空 = 不切换。
    /// su 密码只进 Keychain(KeychainStore.switchUserPasswordAccount)
    var switchUser: String = ""
    /// AI 助手的按主机引导:这台机器的部署结构/服务名/禁区,注入 AI 对话的系统提示词
    var aiInstructions: String = ""
    /// 连接后探测到的系统名(/etc/os-release PRETTY_NAME),驱动侧栏系统徽章;空 = 未探测
    var osName: String = ""
    /// MAC 地址(用于 Wake-on-LAN,局域网唤醒);空 = 未设置
    var macAddress: String = ""
    /// 本地 Shell 书签(issue #41):不走 SSH,在本机 localDirectory 下起 shell。
    /// 地址/认证/跳板等 SSH 字段全部忽略;macOS 专用,iOS 不展示
    var isLocalShell: Bool = false
    /// 本地 Shell 的起始目录(支持 ~);空 = 家目录
    var localDirectory: String = ""
    // CloudKit 要求关系为 optional;读取端用 `?? []` 兜底
    @Relationship(deleteRule: .cascade, inverse: \PortForward.host) var portForwards: [PortForward]? = []

    init(
        id: UUID = UUID(),
        label: String,
        hostname: String,
        port: Int = 22,
        username: String,
        authMethod: AuthMethodKind = .password,
        privateKeyPath: String? = nil,
        keyID: UUID? = nil,
        group: HostGroup? = nil,
        tagColor: TagColor = .none,
        note: String = "",
        sortOrder: Int = 0,
        source: HostSource = .manual,
        jumpHostID: UUID? = nil,
        proxy: ProxyConfig = ProxyConfig(),
        isProduction: Bool = false,
        startupCommands: String = ""
    ) {
        self.id = id
        self.label = label
        self.hostname = hostname
        self.port = port
        self.username = username
        self.authMethodRaw = authMethod.rawValue
        self.privateKeyPath = privateKeyPath
        self.keyID = keyID
        self.group = group
        self.tagColorRaw = tagColor.rawValue
        self.note = note
        self.sortOrder = sortOrder
        self.sourceRaw = source.rawValue
        self.jumpHostID = jumpHostID
        self.proxyKindRaw = proxy.kind.rawValue
        self.proxyHost = proxy.host
        self.proxyPort = proxy.port
        self.proxyUsername = proxy.username
        self.proxyRequiresAuth = proxy.requiresAuth
        self.isProduction = isProduction
        self.startupCommands = startupCommands
        self.createdAt = Date()
    }

    /// 新建主机排到托管列表末尾(issue #53:拖排过之后 sortOrder 是 0…n,
    /// 新主机若还用默认 0 会插到最前)
    static func nextSortOrder(in context: ModelContext) -> Int {
        var descriptor = FetchDescriptor<Host>(sortBy: [SortDescriptor(\.sortOrder, order: .reverse)])
        descriptor.fetchLimit = 1
        return ((try? context.fetch(descriptor))?.first?.sortOrder ?? -1) + 1
    }

    /// 代理值的读写(桥接拍平字段 ↔ ProxyConfig)
    var proxy: ProxyConfig {
        get {
            ProxyConfig(
                kind: ProxyKind(rawValue: proxyKindRaw) ?? .none,
                host: proxyHost,
                port: proxyPort,
                username: proxyUsername,
                requiresAuth: proxyRequiresAuth
            )
        }
        set {
            proxyKindRaw = newValue.kind.rawValue
            proxyHost = newValue.host
            proxyPort = newValue.port
            proxyUsername = newValue.username
            proxyRequiresAuth = newValue.requiresAuth
        }
    }

    var authMethod: AuthMethodKind {
        get { AuthMethodKind(rawValue: authMethodRaw) ?? .password }
        set { authMethodRaw = newValue.rawValue }
    }

    var tagColor: TagColor {
        get { TagColor(rawValue: tagColorRaw) ?? .none }
        set { tagColorRaw = newValue.rawValue }
    }

    var source: HostSource {
        get { HostSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    /// 显示用 user@host[:port];本地 Shell 书签显示起始目录
    var address: String {
        if isLocalShell { return LocalPath.abbreviate(localDirectory.isEmpty ? "~" : localDirectory) }
        return port == 22 ? "\(username)@\(hostname)" : "\(username)@\(hostname):\(port)"
    }
}

@Model
final class HostGroup {
    var id: UUID = UUID()
    var name: String = ""
    var sortOrder: Int = 0
    @Relationship(deleteRule: .nullify, inverse: \Host.group) var hosts: [Host]? = []

    init(id: UUID = UUID(), name: String, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }
}
