import Foundation

struct Job: Identifiable, Codable {
    var id = UUID()
    var alias: String
    var next: Date
    var daily = false
    var enabled = true
    var once: Bool? = nil
    var mode: Int {
        get { once == true ? 2 : (daily ? 1 : 0) }
        set { once = newValue == 2; daily = newValue == 1 }
    }

    func latest(at now: Date) -> Date {
        if once == true { return next }
        if !daily {
            return next.addingTimeInterval(floor(now.timeIntervalSince(next) / 18000) * 18000)
        }
        let cal = Calendar.current
        let time = cal.dateComponents([.hour, .minute], from: next)
        return cal.nextDate(after: now.addingTimeInterval(1), matching: time,
                            matchingPolicy: .nextTime, direction: .backward) ?? next
    }

    mutating func advance(_ now: Date) {
        guard next <= now else { return }
        if once == true { enabled = false; return }
        if daily {
            let cal = Calendar.current
            let time = cal.dateComponents([.hour, .minute], from: next)
            next = cal.nextDate(after: now, matching: time, matchingPolicy: .nextTime) ?? now.addingTimeInterval(86400)
        } else {
            next = latest(at: now).addingTimeInterval(18000)
        }
    }
}

struct Plan: Codable {
    var active = false
    var jobs: [Job] = []
    var last = ""
    var upcoming: Job? { jobs.filter(\.enabled).min { $0.next < $1.next } }

    mutating func resume(_ now: Date) {
        for i in jobs.indices { jobs[i].advance(now) }
        active = true
    }

    // Consume every overdue slot before dispatch. First saved wins an exact tie.
    mutating func consume(_ now: Date) -> Job? {
        guard active else { return nil }
        var winner: Job?
        for i in jobs.indices where jobs[i].enabled && jobs[i].next <= now {
            var candidate = jobs[i]
            if candidate.once == true && !Calendar.current.isDate(candidate.next, inSameDayAs: now) {
                jobs[i].enabled = false
                continue
            }
            candidate.next = candidate.latest(at: now)
            if winner == nil || candidate.next > winner!.next { winner = candidate }
            jobs[i].advance(now)
        }
        return winner
    }

    static func check(_ alias: String, aliases: [String], current: String?) -> String? {
        guard !alias.hasPrefix("-"), aliases.contains(alias) else { return "未找到可用的目标账号" }
        guard let current else { return "无法确认当前账号" }
        return current.caseInsensitiveCompare(alias) == .orderedSame ? "已在使用目标账号，跳过" : nil
    }
}
