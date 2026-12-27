import SwiftUI
import AppKit

struct Account: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var alias: String
}

struct CommandRunner {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/codex-auth").path
    var available: Bool { FileManager.default.isExecutableFile(atPath: helper) }

    var cliDirectory: String? {
        let resources = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex")?
            .appendingPathComponent("Contents/Resources")
        var folders = [String]()
        if let resources {
            folders += [resources.appendingPathComponent("codex-cli/bin").path, resources.path]
        }
        folders += ["/opt/homebrew/bin", "/usr/local/bin",
                    home + "/.npm-global/lib/node_modules/@openai/codex/node_modules/@openai/codex-darwin-arm64/vendor/aarch64-apple-darwin/bin",
                    home + "/.npm-global/bin"]
        return folders.first { !$0.contains(":") && FileManager.default.isExecutableFile(atPath: $0 + "/codex") }
    }

    // Serialize helper requests so a quota refresh cannot race a login or switch.
    private static let helperLock = NSLock()
    func auth(_ arguments: [String]) -> (code: Int32, output: String) {
        guard available else { return (127, "") }
        Self.helperLock.lock()
        defer { Self.helperLock.unlock() }
        return run(helper, arguments)
    }

    func failure(_ code: Int32) -> String {
        if !available { return "内置 codex-auth 不可用，请重新构建应用。" }
        return "命令执行失败（退出码 \(code)），请检查安装和访问权限。"
    }

    func list() -> (aliases: [String], current: String?, error: String?) {
        let result = auth(["list", "--skip-api"])
        guard result.code == 0 else { return ([], nil, failure(result.code)) }
        return AccountList.parse(result.output)
    }

    func run(_ executable: String, _ arguments: [String]) -> (code: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        var environment = ["HOME": home, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "NO_COLOR": "1"]
        if executable == helper && arguments == ["login"] {
            guard let cliDirectory else { return (127, "") }
            environment["PATH"] = cliDirectory + ":/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"
        }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        let discard = arguments.first == "login"
        if discard { process.standardOutput = FileHandle.nullDevice }
        else { process.standardOutput = pipe }
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            if arguments == ["list", "--api", "--json"] {
                DispatchQueue.global().asyncAfter(deadline: .now() + 30) { [weak process] in
                    if let process, process.isRunning { process.terminate() }
                }
            }
            let data = discard ? Data() : pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (127, "")
        }
    }
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var currentAlias: String?
    @Published var pendingAlias: String?
    @Published var status = "就绪"
    @Published var isBusy = false

    @Published var quotas: [String: Quota] = [:]
    @Published var autoQuota = UserDefaults.standard.object(forKey: "autoQuota") as? Bool ?? true {
        didSet { if !demo { UserDefaults.standard.set(autoQuota, forKey: "autoQuota") } }
    }
    @Published var loadingQuota = false
    @Published var quotaWarning: String?
    private var lastAttempt = Date.distantPast

    func refreshQuota(force: Bool = false) {
        guard !demo, autoQuota || force, !isBusy, !loadingQuota, !accounts.isEmpty else { return }
        if plan.active, let next = plan.upcoming, next.next.timeIntervalSinceNow < 35 {
            quotaWarning = "定时切换即将执行，暂缓刷新额度。"
            return
        }
        let expired = quotas.values.contains { sample in
            [sample.short, sample.week].contains { ($0?.reset ?? .distantFuture) <= Date() }
        }
        guard force || Date().timeIntervalSince(lastAttempt) >= (expired || quotaWarning != nil ? 60 : 300) else { return }
        lastAttempt = Date()
        loadingQuota = true
        quotaWarning = nil
        DispatchQueue.global(qos: .utility).async {
            let response = CommandRunner().auth(["list", "--api", "--json"])
            let incoming = response.code == 0 ? Quota.parse(response.output) : [:]
            DispatchQueue.main.async {
                self.loadingQuota = false
                let aliases = self.accounts.map { $0.alias }
                self.quotas = Quota.merge(incoming, previous: self.quotas, aliases: aliases)
                let count = self.quotas.values.filter { !$0.cached }.count
                if count < aliases.count {
                    self.quotaWarning = count == 0 ? "在线查询未成功，请检查网络或稍后重试。" : "部分账号未更新，请留意缓存标记。"
                }
            }
        }
    }

    let demo = CommandLine.arguments.contains("--demo")
    private let codexBundleID = "com.openai.codex"
    private let defaultsKey = "CodexSwitcher.accounts"

    private let scheduleKey = "plan.v2"
    @Published var plan = Plan() {
        didSet {
            updateActivity()
            if !demo, let data = try? JSONEncoder().encode(plan) {
                UserDefaults.standard.set(data, forKey: scheduleKey)
            }
        }
    }
    private var activity: NSObjectProtocol?
    private func updateActivity() {
        let needed = plan.active && plan.upcoming != nil
        if needed && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "执行定时账号切换")
        } else if !needed, let token = activity {
            ProcessInfo.processInfo.endActivity(token)
            activity = nil
        }
    }
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var manager: NSWindow?

    func manage() {
        if manager == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ScheduleView(model: self)))
            window.title = demo ? "演示模式 · 仅使用虚拟账号" : "定时切换 · Codex Switcher V2.1 β"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            manager = window
        }
        NSApp.activate(ignoringOtherApps: true)
        manager?.makeKeyAndOrderFront(nil)
    }

    func setActive(_ on: Bool) {
        if on { plan.resume(Date()) } else { plan.active = false }
    }

    func tick() {
        guard !isBusy, plan.active, let next = plan.upcoming, next.next <= Date(),
              let job = plan.consume(Date()) else { return }
        performSwitch(job.alias, scheduled: true)
    }

    private func finish(_ message: String, scheduled: Bool) {
        if scheduled {
            plan.last = Date().formatted(date: .abbreviated, time: .shortened) + " · " + (pendingAlias ?? "") + " · " + message
        }
        status = message
        pendingAlias = nil
        isBusy = false
    }

    init() {
        if !demo, let data = UserDefaults.standard.data(forKey: scheduleKey),
           let restored = try? JSONDecoder().decode(Plan.self, from: data) {
            plan = restored
        }
        updateActivity()
        if CommandLine.arguments.contains("--show-schedule") {
            DispatchQueue.main.async { self.manage() }
        }
        let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(clock, forMode: .common)
        timer = clock
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in Task { @MainActor in self?.tick() } }

        if demo {
            accounts = [Account(alias: "alpha"), Account(alias: "bravo")]
            currentAlias = "alpha"
            let now = Date()
            for (alias, pct) in [("alpha", 73.0), ("bravo", 15.0)] {
                quotas[alias] = Quota(short: .init(remaining: pct, reset: now.addingTimeInterval(7800)),
                    week: .init(remaining: 58, reset: now.addingTimeInterval(243000)), updated: now, cached: false)
            }
            status = "演示模式 · 当前 alpha，10 秒后模拟切换到 bravo"
            plan = Plan(active: true, jobs: [Job(alias: "bravo", next: Date().addingTimeInterval(10), once: true)])
            return
        }
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode([Account].self, from: data),
           !saved.isEmpty {
            accounts = saved
        }
        if CommandLine.arguments.contains("--defer-sync") {
            status = "尚未读取账号，请点击“同步账号列表”。"
        } else {
            refreshCurrent()
        }
    }

    func save() {
        guard !demo else { return }
        if let data = try? JSONEncoder().encode(accounts) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func refreshCurrent(diagnose: Bool = false) {
        if demo {
            status = "演示模式 · 未访问本地账号，当前 " + (currentAlias ?? "—")
            return
        }
        guard !isBusy else { return }
        isBusy = true
        let previous = status
        status = diagnose ? "正在检查运行环境…" : "正在同步账号列表…"
        DispatchQueue.global(qos: .userInitiated).async {
            let runner = CommandRunner()
            let result = runner.list()
            DispatchQueue.main.async {
                self.isBusy = false
                if diagnose {
                    self.status = previous
                    let alert = NSAlert()
                    alert.messageText = "只读环境诊断 · V2.1 β"
                    let marker = result.current == nil ? "未找到当前标记" : "已识别当前账号"
                    let summary = result.error ?? "成功读取 \(result.aliases.count) 个账号，\(marker)"
                    alert.informativeText = """
                    内置 codex-auth 0.4.1
                    \(runner.available ? "可执行" : "缺失或无法执行")

                    Codex CLI（新增登录）
                    \(runner.cliDirectory == nil ? "未检测到" : "已检测到")

                    账号列表
                    \(summary)
                    """
                    alert.addButton(withTitle: "好")
                    alert.runModal()
                    return
                }
                if let error = result.error {
                    self.currentAlias = nil
                    self.status = "读取账号失败：" + error
                    return
                }
                let old = self.accounts
                self.accounts = result.aliases.map { alias in
                    old.first { $0.alias.caseInsensitiveCompare(alias) == .orderedSame } ?? Account(alias: alias)
                }
                self.save()
                self.currentAlias = result.current.flatMap { name in
                    self.accounts.first { $0.alias.caseInsensitiveCompare(name) == .orderedSame }?.alias
                }
                if self.autoQuota { self.refreshQuota(force: true) }
                self.status = "已同步 \(self.accounts.count) 个账号 · " + (self.currentAlias.map { "当前：\($0)" } ?? "未找到当前标记")
            }
        }
    }

    func requestSwitch(_ alias: String) {
        guard !alias.hasPrefix("-"), !isBusy, accounts.contains(where: { $0.alias == alias }) else { return }
        guard alias != currentAlias else {
            status = "这个账号已经是当前账号"
            return
        }

        // Use a native AppKit modal alert instead of SwiftUI .alert inside MenuBarExtra.
        // SwiftUI alerts hosted in a menu-bar popover can dismiss without reliably
        // delivering the first confirmation action on some macOS versions.
        let alert = NSAlert()
        alert.messageText = "确认切换账号？"
        alert.informativeText = "将切换到“\(alias)”，并退出后重新打开官方 Codex。请先保存工作；正在执行的任务可能中断。"
        if demo { alert.informativeText = "仅更改虚拟账号，不会重启 Codex。" }
        alert.alertStyle = .warning
        alert.addButton(withTitle: demo ? "模拟切换" : "确认切换并重启")
        alert.addButton(withTitle: "取消")

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            status = "已取消切换"
            return
        }
        performSwitch(alias)
    }

    private func performSwitch(_ alias: String, scheduled: Bool = false) {
        guard !isBusy else { return }
        isBusy = true
        pendingAlias = alias
        status = "正在切换到 \(alias)…"

        if demo {
            let reason = Plan.check(alias, aliases: accounts.map { $0.alias }, current: currentAlias)
            if reason == nil { currentAlias = alias }
            finish(reason ?? "演示模式 · 已模拟切换到 " + alias, scheduled: scheduled)
            if scheduled && CommandLine.arguments.contains("--demo-check") {
                print(currentAlias == "bravo" && plan.upcoming == nil && manager?.isVisible == true
                      ? "PASS demo window and scheduled transition" : "FAIL demo")
                fflush(stdout)
                NSApp.terminate(nil)
            }
            return
        }
        let runner = CommandRunner()
        let bundleID = codexBundleID

        // Run external commands away from the main thread so the menu-bar UI stays responsive.
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = AccountChange.perform(target: alias, list: runner.list, execute: runner.auth)
            if case let .stop(message, active) = outcome {
                DispatchQueue.main.async {
                    self.currentAlias = active
                    self.finish(message, scheduled: scheduled)
                }
                return
            }
            let running = { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { !$0.isTerminated } }
            if running() {
                _ = runner.run("/usr/bin/osascript", ["-e", "tell application id \"\(bundleID)\" to quit"])
                for _ in 0..<60 where running() { Thread.sleep(forTimeInterval: 0.25) }
            }
            let message: String
            if running() {
                message = "已切换，Codex 未退出，请检查自动化权限并手动重启。"
            } else if runner.run("/usr/bin/open", ["-b", bundleID]).code != 0 {
                message = "已切换，启动 Codex 失败，请手动打开。"
            } else {
                message = "已切换到 \(alias)，已请求打开 Codex"
            }
            DispatchQueue.main.async {
                self.currentAlias = alias
                self.finish(message, scheduled: scheduled)
                if self.autoQuota { self.refreshQuota(force: true) }
            }
        }
    }

    func addAccount() {
        guard !demo, !isBusy else { return }
        let runner = CommandRunner()
        let alert = NSAlert()
        alert.messageText = "添加账号"
        alert.informativeText = "通过浏览器完成官方授权，登录后可为新账号设置别名。登录会更新本机登录状态，请先保存工作。已有未命名的当前账号可直接设置别名。"
        alert.addButton(withTitle: "浏览器登录")
        alert.addButton(withTitle: "为当前账号命名")
        alert.addButton(withTitle: "取消")
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
        let login = response == .alertFirstButtonReturn
        if login && runner.cliDirectory == nil {
            notify("未找到 Codex CLI", "请安装包含 Codex CLI 的官方客户端或单独安装官方 CLI，再打开只读环境诊断进行检查。")
            return
        }
        isBusy = true
        status = login ? "请在浏览器中完成登录…" : "正在检查当前账号…"
        DispatchQueue.global(qos: .userInitiated).async {
            let success = !login || runner.auth(["login"]).code == 0
            let result = success ? runner.auth(["list", "--skip-api"]) : (code: Int32(1), output: "")
            let row = AccountList.unnamedCurrentRow(result.output)
            let active = AccountList.parse(result.output).current
            DispatchQueue.main.async {
                self.isBusy = false
                guard success, result.code == 0 else {
                    self.status = success ? "读取账号失败，请重新同步。" : "登录未完成，请检查浏览器和 Codex CLI。"
                    self.notify("添加账号", self.status)
                    return
                }
                if let active {
                    self.notify("当前账号已有别名", "已识别为“" + active + "”，将同步账号列表。")
                    self.refreshCurrent()
                } else if let row {
                    self.showAddAliasDialog(row: row)
                } else {
                    self.status = "无法确认未命名的当前账号，未更改别名。"
                    self.notify("添加账号", self.status)
                }
            }
        }
    }

    private func notify(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func showAddAliasDialog(row: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "添加账号别名"
        alert.informativeText = "为当前未命名账号设置唯一别名，将通过 codex-auth 保存。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")

        let field = NSTextField(string: "")
        field.placeholderString = "例如：work"
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else {
            status = "已取消添加"
            return
        }

        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("-"),
              value.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
              !accounts.contains(where: { $0.alias.caseInsensitiveCompare(value) == .orderedSame }) else {
            status = "添加失败：请输入唯一别名，只能使用英文字母、数字、点、下划线或短横线。"
            return
        }

        isBusy = true
        status = "正在保存别名…"
        DispatchQueue.global(qos: .userInitiated).async {
            let runner = CommandRunner()
            let check = runner.auth(["list", "--skip-api"])
            let saved = check.code == 0 && AccountList.unnamedCurrentRow(check.output) == row &&
                runner.auth(["alias", "set", row, value]).code == 0
            DispatchQueue.main.async {
                self.isBusy = false
                if saved { self.refreshCurrent() }
                else {
                    self.status = "当前账号已变化或别名不可用，请重新检查。"
                    self.notify("未保存别名", self.status)
                }
            }
        }
    }

    func remove(_ account: Account) {
        guard account.alias != currentAlias else {
            status = "请先切换到其他账号，再移除此菜单别名。"
            return
        }
        accounts.removeAll { $0.id == account.id }
        save()
        status = "已从菜单中移除别名；不会删除 codex-auth 中保存的账号。"
    }


}

@main
struct CodexSwitcherApp: App {
    @StateObject private var model = SwitcherModel()
    @State private var menuVisible = false

    private func accountRow(_ account: Account, now: Date) -> some View {
        let active = account.alias == model.currentAlias
        let quota = model.quotas[account.alias.lowercased()]
        let select = { model.requestSwitch(account.alias) }
        let card = VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(active ? Color.green : Color.secondary)
                Text(account.alias).fontWeight(.semibold).lineLimit(1)
                if active { Text("当前").foregroundStyle(.green).font(.caption) }
                Spacer(minLength: 0)
                QuotaStamp(quota: quota, now: now, demo: model.demo)
                if !active { Color.clear.frame(width: 44, height: 19) }
            }
            QuotaView(quota: quota, now: now, loading: model.loadingQuota)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .frame(maxWidth: .infinity, minHeight: 111, alignment: .topLeading)
        .background(active ? Color.green.opacity(0.075) : Color.secondary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        return ZStack(alignment: .topTrailing) {
            if active {
                card
            } else {
                Button(action: select) { card }
                    .buttonStyle(.plain)
                    .accessibilityHint("点击切换账号")
                Button("切换", action: select)
                    .controlSize(.small)
                    .frame(width: 44, height: 19)
                    .padding(10)
                    .accessibilityLabel("切换到" + account.alias)
            }
        }
        .disabled(model.isBusy)
        .contextMenu {
            Button("从菜单中移除此别名", role: .destructive) { model.remove(account) }
                .disabled(active || model.isBusy)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                    Text("Codex 账号切换器").font(.headline)
                    Text(model.demo ? "演示" : "V2.1 β").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        model.refreshCurrent()
                    } label: {
                        Label("同步账号列表", systemImage: "arrow.clockwise").font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help("同步 codex-auth 中的账号列表和当前账号")
                    .disabled(model.isBusy)
                }

                Divider()

                HStack {
                    Text("剩余额度").font(.subheadline.bold())
                    Toggle("自动刷新", isOn: $model.autoQuota)
                        .toggleStyle(.checkbox).controlSize(.small).disabled(model.demo)
                        .help("启动、同步和切换后在线查询，菜单打开时每 5 分钟刷新")
                        .onChange(of: model.autoQuota) { _, enabled in
                            if enabled { model.refreshQuota() }
                        }
                    Spacer()
                    if model.loadingQuota {
                        ProgressView().controlSize(.small)
                        Text("正在刷新…").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("刷新额度") { model.refreshQuota(force: true) }
                        .controlSize(.small)
                        .disabled(model.demo || model.isBusy || model.loadingQuota || model.accounts.isEmpty)
                        .help("通过内置 codex-auth 在线查询所有账号的额度")
                }
                if let warning = model.quotaWarning {
                    Text(warning).font(.caption).foregroundStyle(.orange)
                }
                if !model.accounts.isEmpty {
                    TimelineView(.periodic(from: .now, by: 15)) { clock in
                        ScrollView {
                            VStack(spacing: 8) {
                                ForEach(model.accounts) { account in
                                    accountRow(account, now: clock.date)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(CGFloat(model.accounts.count) * 119 - 8, 305))
                    }
                }

                Divider()

                ScheduleHeader(model: model)
                Button("管理定时任务…") { model.manage() }
                Divider()

                HStack(spacing: 10) {
                    Button {
                        model.refreshCurrent(diagnose: true)
                    } label: {
                        Label("只读环境诊断…", systemImage: "stethoscope")
                    }
                    .disabled(model.isBusy)

                    Button {
                        model.addAccount()
                    } label: {
                        Label("添加账号…", systemImage: "person.badge.plus")
                    }
                    .disabled(model.isBusy || model.demo)
                }

                if model.isBusy {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text(model.status)
                    }
                    .font(.caption)
                } else {
                    Text(model.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                HStack {
                    Button("打开 Codex") {
                        let process = Process()
                        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                        process.arguments = ["-b", "com.openai.codex"]
                        try? process.run()
                    }

                    .disabled(model.demo)

                    Spacer()
                    Button("退出账号切换器") {
                        NSApplication.shared.terminate(nil)
                    }
                }
            }
            .padding(12)
            .frame(width: 360)
            .onAppear { menuVisible = true; model.refreshQuota() }
            .onDisappear { menuVisible = false }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
                if menuVisible { model.refreshQuota() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.left.arrow.right.circle")
                Text((model.demo ? "演示 · " : "") + (model.currentAlias ?? "Codex"))
            }
        }
        .menuBarExtraStyle(.window)
    }
}

