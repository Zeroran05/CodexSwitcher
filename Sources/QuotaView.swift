import SwiftUI

struct QuotaView: View {
    let quota: Quota?
    let now: Date
    let loading: Bool

    var body: some View {
        if let quota {
            VStack(alignment: .leading, spacing: 6) {
                meter("5 小时", quota.short)
                meter("每周", quota.week)
            }
        } else {
            Text(loading ? "正在查询额度…" : "暂无额度数据，请刷新重试")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder func meter(_ name: String, _ window: QuotaWindow?) -> some View {
        let expired = (window?.reset ?? .distantFuture) <= now
        let value = expired ? nil : window?.remaining
        let amount = value ?? 0
        let stale = quota?.cached == true || (quota?.updated.map { now.timeIntervalSince($0) > 300 } ?? true)
        let color: Color = stale ? .secondary : amount <= 10 ? .red : amount <= 25 ? .orange : .teal
        HStack(spacing: 7) {
            Text(name).frame(width: 43, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.18)).frame(width: 94)
                        Capsule().fill(color).frame(width: 94 * amount / 100)
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                    Text(value.map { $0.formatted(.number.precision(.fractionLength(0...1))) + "%" } ?? "—")
                        .fontWeight(.semibold)
                    Spacer(minLength: 0)
                    if let window {
                        Text(window.countdown(at: now)).foregroundStyle(.secondary)
                    }
                }
                if let reset = window?.reset, !expired {
                    Text(reset.formatted(.dateTime.month(.defaultDigits).day().hour().minute()) + " 重置")
                        .foregroundStyle(.secondary)
                }
            }
        }.font(.caption).monospacedDigit()
    }
}

struct QuotaStamp: View {
    let quota: Quota?
    let now: Date
    let demo: Bool
    var body: some View {
        if let quota {
            let old = (quota.updated.map { now.timeIntervalSince($0) > 300 } ?? true)
            let cached = quota.cached || old
            let label = demo ? "模拟" : cached ? "缓存" : "在线"
            let stamp = quota.updated.map { $0.formatted(date: Calendar.current.isDate($0, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened) } ?? "时间未知"
            Text(label + " · " + stamp).font(.caption).foregroundStyle(cached && !demo ? Color.orange : Color.secondary)
        }
    }
}
