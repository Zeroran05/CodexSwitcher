import Foundation

struct QuotaWindow {
    let remaining: Double
    let reset: Date?

    func countdown(at now: Date) -> String {
        guard let reset else { return "重置时间未知" }
        let seconds = reset.timeIntervalSince(now)
        guard seconds > 0 else { return "已到期，待刷新" }
        let minutes = Int(ceil(seconds / 60))
        if minutes >= 1440 { return "还剩 \(minutes / 1440)天\(minutes / 60 % 24)小时" }
        if minutes >= 60 { return "还剩 \(minutes / 60)小时\(minutes % 60)分" }
        return "还剩 \(minutes)分钟"
    }
}

struct Quota {
    let short: QuotaWindow?
    let week: QuotaWindow?
    let updated: Date?
    var cached: Bool

    static func parse(_ json: String) -> [String: Quota] {
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let rows = root["accounts"] as? [[String: Any]] else { return [:] }
        var results = [String: Quota]()
        var seen = Set<String>()
        func number(_ raw: Any?) -> Double? {
            guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            return n.doubleValue
        }
        func date(_ raw: Any?) -> Date? {
            guard let n = number(raw), (1e9..<1e10).contains(n) else { return nil }
            return Date(timeIntervalSince1970: n)
        }
        for row in rows {
            guard let name = row["alias"] as? String, !name.isEmpty else { continue }
            let key = name.lowercased()
            guard seen.insert(key).inserted else { results[key] = nil; continue }
            guard let usage = row["usage"] as? [String: Any] else { continue }
            var windows = [Int: QuotaWindow]()
            for field in ["primary", "secondary"] {
                guard let raw = usage[field] as? [String: Any],
                      let minutes = number(raw["window_minutes"]), minutes == 300 || minutes == 10080,
                      let used = number(raw["used_percent"]), (0...100).contains(used) else { continue }
                windows[Int(minutes)] = QuotaWindow(remaining: 100 - used, reset: date(raw["resets_at"]))
            }
            guard !windows.isEmpty else { continue }
            let refresh = usage["refresh"] as? [String: Any]
            let online = usage["source"] as? String == "api" && refresh?["status"] as? String == "ok"
            results[key] = Quota(short: windows[300], week: windows[10080],
                                 updated: date(usage["updated_at"]), cached: !online)
        }
        return results
    }

    static func merge(_ incoming: [String: Quota], previous: [String: Quota], aliases: [String]) -> [String: Quota] {
        var merged = [String: Quota]()
        for key in aliases.map({ $0.lowercased() }) {
            if let fresh = incoming[key], !fresh.cached { merged[key] = fresh }
            else if var sample = previous[key] ?? incoming[key] {
                sample.cached = true
                merged[key] = sample
            }
        }
        return merged
    }
}
