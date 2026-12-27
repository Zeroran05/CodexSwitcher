import SwiftUI
import ServiceManagement

struct ScheduleHeader: View {
    @ObservedObject var model: SwitcherModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { model.plan.active }, set: model.setActive)) {
                Label("定时切换", systemImage: "clock.arrow.2.circlepath").font(.headline)
                Spacer()
            }.toggleStyle(.switch).controlSize(.small)
            if model.plan.active, let job = model.plan.upcoming {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let minutes = max(0, Int(ceil(job.next.timeIntervalSince(context.date) / 60)))
                    Text("下次 \(job.next.formatted(date: .abbreviated, time: .shortened)) → \(job.alias)")
                    Text("剩余 \(minutes / 60) 小时 \(minutes % 60) 分钟").foregroundStyle(.secondary)
                }.font(.caption)
            } else {
                Text(model.plan.active ? "暂无启用的任务" : "开启后到点直接切换并重启 Codex")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct ScheduleView: View {
    @ObservedObject var model: SwitcherModel
    @State private var draft: Job?
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScheduleHeader(model: model)
            Label(model.demo ? "演示模式仅使用虚拟账号，不会操作 Codex。退出后清空演示任务。" : "自动切换不询问，可能中断正在进行的工作。请按各账号的实际刷新时间设置。", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange)
            HStack {
                Text("任务列表 · \(model.plan.jobs.count)").font(.headline)
                Spacer()
                Button("同步账号") { model.refreshCurrent() }.disabled(model.isBusy)
                Button { draft = Job(alias: model.accounts.first?.alias ?? "", next: Date().addingTimeInterval(300)) }
                label: { Label("添加任务", systemImage: "plus") }
                .disabled(model.accounts.isEmpty).buttonStyle(.borderedProminent)
            }
            List {
                ForEach(model.plan.jobs) { job in
                    HStack(spacing: 12) {
                        Toggle("启用", isOn: Binding(get: { job.enabled }, set: { on in
                            guard let i = model.plan.jobs.firstIndex(where: { $0.id == job.id }) else { return }
                            var updated = job
                            updated.enabled = on
                            if on { updated.advance(Date()) }
                            model.plan.jobs[i] = updated
                        })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(job.alias).fontWeight(.semibold)
                            Text(job.once == true ? "仅一次" : job.daily ? "每天" : "每 5 小时").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(job.next.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
                        Button("编辑") { draft = job }
                        Button(role: .destructive) {
                            model.plan.jobs.removeAll { $0.id == job.id }
                        } label: { Image(systemName: "trash") }.help("删除任务")
                    }.padding(.vertical, 5)
                }
            }.listStyle(.inset).border(Color.secondary.opacity(0.2))
            .overlay {
                if model.plan.jobs.isEmpty {
                    Text(model.accounts.isEmpty ? "请先同步账号，再添加任务" : "为每个账号添加一条任务，分别设置首次切换时间")
                        .foregroundStyle(.secondary)
                }
            }
            if let editing = draft {
                editor(editing)
            }
            Text(model.status).font(.caption).foregroundStyle(.secondary)
            if !model.plan.last.isEmpty { Text("上次执行  " + model.plan.last).font(.caption) }
            Divider()
            Toggle("登录 Mac 时启动切换器", isOn: Binding(get: { login }, set: { on in
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    loginError = on && SMAppService.mainApp.status != .enabled
                } catch { loginError = true }
                login = SMAppService.mainApp.status == .enabled
            })).disabled(model.demo)
            if loginError { Text("请在系统设置的“登录项”中检查权限。").font(.caption) }
            Text("切换器需保持运行。唤醒或重新启动时只补最近一项，同一时刻按列表顺序执行第一项。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(width: 590, height: 610)
    }

    func editor(_ editing: Job) -> some View {
        let binding = Binding<Job>(get: { draft ?? editing }, set: { draft = $0 })
        return GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Picker("账号", selection: binding.alias) {
                        ForEach(model.accounts) { Text($0.alias).tag($0.alias) }
                    }
                    Picker("重复", selection: binding.mode) {
                        Text("每 5 小时").tag(0)
                        Text("每天").tag(1)
                        Text("仅一次").tag(2)
                    }.pickerStyle(.segmented)
                }
                DatePicker("首次切换", selection: binding.next, displayedComponents: [.date, .hourAndMinute])
                HStack {
                    Text(editing.once == true ? "请选择未来的时间，执行后自动停用。" : "已过的时间会顺延到下一个周期。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") { draft = nil }
                    Button("保存任务") {
                        var job = editing
                        job.next = Calendar.current.dateInterval(of: .minute, for: job.next)?.start ?? job.next
                        job.advance(Date())
                        if let i = model.plan.jobs.firstIndex(where: { $0.id == job.id }) {
                            job.enabled = job.once == true || model.plan.jobs[i].enabled
                            model.plan.jobs[i] = job
                        } else {
                            model.plan.jobs.append(job)
                        }
                        draft = nil
                    }.buttonStyle(.borderedProminent)
                    .disabled(!model.accounts.contains { $0.alias == editing.alias } || (editing.once == true && (Calendar.current.dateInterval(of: .minute, for: editing.next)?.start ?? editing.next) <= Date()))
                }
            }.padding(6)
        }
    }
}
