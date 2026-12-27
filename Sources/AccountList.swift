import Foundation

enum AccountList {
    static func parse(_ output: String) -> (aliases: [String], current: String?, error: String?) {
        let pattern = #"^\s*(\*)?\s*\d+\s+([A-Za-z0-9._-]+)\s*\("#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ([], nil, "无法解析账号列表。")
        }
        var aliases: [String] = []
        var current: String?
        for line in output.components(separatedBy: .newlines) {
            let row = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: row.length)) else { continue }
            let alias = row.substring(with: match.range(at: 2))
            guard !alias.hasPrefix("-"), !aliases.contains(where: { $0.caseInsensitiveCompare(alias) == .orderedSame }) else {
                return ([], nil, "别名无效或重复，无法可靠识别账号。")
            }
            aliases.append(alias)
            if match.range(at: 1).location != NSNotFound {
                guard current == nil else { return ([], nil, "存在多个当前账号标记，已停止操作。") }
                current = alias
            }
        }
        if aliases.isEmpty {
            return ([], nil, "未识别到账号，请检查列表是否为空或格式是否变化。")
        }
        return (aliases, current, nil)
    }
}
