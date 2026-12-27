import Foundation

enum AccountChange {
    typealias Response = (code: Int32, output: String)
    typealias Listing = (aliases: [String], current: String?, error: String?)
    enum Outcome {
        case confirmed
        case stop(String, String?)
    }

    static func perform(target: String, list: () -> Listing,
                        execute: ([String]) -> Response) -> Outcome {
        let before = list()
        if let reason = before.error ?? Plan.check(target, aliases: before.aliases, current: before.current) {
            return .stop(reason, before.current)
        }
        // codex-auth 0.4.1 rejects refresh flags when a selector is supplied.
        let result = execute(["switch", target])
        let after = list()
        guard result.code == 0 else {
            if after.current == target {
                return .stop("目标账号已生效，但命令返回异常，请手动重启 Codex。", target)
            }
            return .stop("切换命令失败（退出码 \(result.code)），未重启 Codex。请检查账号列表。", after.current)
        }
        guard after.error == nil, after.current == target else {
            return .stop("未确认目标账号已生效，未重启 Codex。请重新同步账号列表。", after.current)
        }
        return .confirmed
    }
}
