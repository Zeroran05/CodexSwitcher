import Foundation
let anchor = Date(timeIntervalSince1970: 1800000000)
let a = Job(alias:"alpha", next:anchor)
let b = Job(alias:"bravo", next:anchor.addingTimeInterval(9000))
var p = Plan(jobs:[a,b])
assert(p.consume(anchor) == nil)
p.active = true
assert(p.consume(anchor.addingTimeInterval(-1)) == nil)
assert(p.consume(anchor)?.alias == "alpha")
assert(p.consume(anchor) == nil)
assert(p.upcoming?.alias == "bravo")
assert(p.consume(anchor.addingTimeInterval(9000))?.alias == "bravo")
let late = anchor.addingTimeInterval(28*3600)
p = try JSONDecoder().decode(Plan.self,from: JSONEncoder().encode(p))
assert(p.consume(late)?.alias == "bravo")
assert(p.consume(late) == nil)
assert(p.upcoming?.next == anchor.addingTimeInterval(30*3600))
p.jobs[0].enabled = false
assert(p.upcoming?.alias == "bravo")
p.resume(anchor.addingTimeInterval(72*3600))
assert(p.consume(anchor.addingTimeInterval(72*3600)) == nil)
var d = Plan(active:true,jobs:[Job(alias:"one",next:anchor,daily:true),a])
assert(d.consume(anchor)?.alias == "one")
assert(d.jobs[0].next == Calendar.current.date(byAdding:.day,value:1,to:anchor))
assert(d.consume(anchor.addingTimeInterval(24*3600+120))?.alias == "one")
assert(Plan.check("alpha",aliases:["alpha"],current:"alpha") != nil)
assert(Plan.check("bravo",aliases:["alpha"],current:"alpha") != nil)
assert(Plan.check("bravo",aliases:["alpha","bravo"],current:nil) != nil)
assert(Plan.check("bravo",aliases:["alpha","bravo"],current:"alpha") == nil)
print("PASS 5h, daily, resume, pause, missed slots, ties, persistence, account guards")
let single = Job(alias: "bravo", next: anchor, once: true)
var singlePlan = Plan(active:true, jobs:[single])
assert(singlePlan.consume(anchor.addingTimeInterval(-1)) == nil)
assert(singlePlan.consume(anchor)?.alias == "bravo")
assert(singlePlan.upcoming == nil)
assert(singlePlan.consume(anchor.addingTimeInterval(18000)) == nil)
var missed = Plan(active:true, jobs:[single])
assert(missed.consume(anchor.addingTimeInterval(86400)) == nil)
print("PASS once")

let parsed = AccountList.parse("ACCOUNT PLAN\n  1 alpha(dummy)\n* 2 bravo(dummy)")
assert(parsed.aliases == ["alpha","bravo"] && parsed.current == "bravo")
assert(AccountList.parse("* 1 alpha(dummy)\n* 2 bravo(dummy)").error != nil)
assert(AccountList.parse("1 alpha(dummy)\n2 ALPHA(dummy)").error != nil)
assert(AccountList.parse("* 1 --invalid(dummy)").error != nil)
assert(AccountList.parse("ACCOUNT PLAN").error != nil)
let unknown = AccountList.parse("1 alpha(dummy)")
assert(Plan.check("alpha", aliases: unknown.aliases, current: unknown.current) != nil)
print("PASS account table, duplicate aliases, multiple markers, invalid and missing accounts")

assert(AccountList.unnamedCurrentRow("* 01 sample@example.invalid Plus") == "01")
assert(AccountList.unnamedCurrentRow("* 1 alpha(sample@example.invalid)") == nil)
assert(AccountList.unnamedCurrentRow("* 1 a@example.invalid\n* 2 b@example.invalid") == nil)
assert(AccountList.unnamedCurrentRow("1 a@example.invalid") == nil)
print("PASS synthetic alias selection")

// Exercise the production command path with an in-memory executor only.
func verifyChange(before: String?, after: String?, code: Int32, calls: Int, confirmed: Bool) {
    var invocations = [[String]]()
    let outcome = AccountChange.perform(target: "bravo", list: {
        (["alpha","bravo"], invocations.isEmpty ? before : after, nil)
    }, execute: { args in
        invocations.append(args)
        return (code, "private diagnostic")
    })
    assert(invocations.count == calls)
    if calls > 0 { assert(invocations == [["switch", "bravo"]]) }
    switch outcome {
    case .confirmed: assert(confirmed)
    case .stop(let status, _): assert(!confirmed && !status.contains("private diagnostic"))
    }
}
verifyChange(before:"alpha", after:"bravo", code:0, calls:1, confirmed:true)
verifyChange(before:"alpha", after:"alpha", code:0, calls:1, confirmed:false)
verifyChange(before:"alpha", after:nil, code:0, calls:1, confirmed:false)
verifyChange(before:"alpha", after:"alpha", code:1, calls:1, confirmed:false)
verifyChange(before:"alpha", after:"bravo", code:1, calls:1, confirmed:false)
verifyChange(before:"bravo", after:nil, code:0, calls:0, confirmed:false)
verifyChange(before:nil, after:nil, code:0, calls:0, confirmed:false)
print("PASS explicit switch arguments, skip rules, failure redaction, restart verification")

let quotaSample = #"""
{"accounts":[
 {"alias":"Alpha","usage":{"source":"api","updated_at":1800000000,"refresh":{"status":"ok"},
 "secondary":{"window_minutes":300,"used_percent":12.5,"resets_at":1800003600},
 "primary":{"window_minutes":10080,"used_percent":100,"resets_at":1800172800}}},
 {"alias":"Bravo","usage":{"source":"cache","refresh":{"status":"error"},
 "primary":{"window_minutes":300,"used_percent":0,"resets_at":null}}},
 {"alias":"Empty","usage":null},
 {"alias":"Bad","usage":{"primary":{"window_minutes":300,"used_percent":-1},
 "secondary":{"window_minutes":60,"used_percent":30}}}
]}
"""#
let samples = Quota.parse(quotaSample)
assert(samples.count == 2)
assert(samples["alpha"]?.short?.remaining == 87.5)
assert(samples["alpha"]?.week?.remaining == 0)
assert(samples["alpha"]?.cached == false)
assert(samples["bravo"]?.short?.remaining == 100 && samples["bravo"]?.cached == true)
assert(samples["bravo"]?.week == nil)
assert(samples["alpha"]?.short?.countdown(at: anchor) == "还剩 1小时0分")
assert(samples["alpha"]?.week?.countdown(at: anchor) == "还剩 2天0小时")
assert(samples["alpha"]?.short?.countdown(at: anchor.addingTimeInterval(3600)) == "已到期，待刷新")
assert(Quota.parse("invalid").isEmpty)
let offline = Quota.merge([:], previous: samples, aliases: ["Alpha"])
assert(offline.count == 1 && offline["alpha"]?.cached == true)
assert(offline["alpha"]?.short?.remaining == 87.5)
print("PASS quota windows, percentages, expiry, unknown fields and offline fallback")
