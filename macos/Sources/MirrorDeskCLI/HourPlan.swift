import Foundation

/// What `hour-check networks` does next. The seed is printed, so a run that failed can be repeated.
struct HourPlan {
    enum Event: String, CaseIterable { case drop, toWifi = "to Wi-Fi", toCable = "to the cable", wifiOff = "Wi-Fi off", portReset = "cable out and in", reopen = "close and open the window" }

    private var state: UInt64
    private var last: Event?

    init(seed: UInt64) { state = seed }

    /// Never the same twice in a row: a move to where the session is already proves nothing.
    mutating func next() -> Event {
        let choice = Event.allCases.filter { $0 != last }
        let event = choice[Int(random() % UInt64(choice.count))]
        last = event
        return event
    }

    /// SplitMix64.
    private mutating func random() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// What an hour of the same steps gave, by the name of the step.
struct HourReport {
    private(set) var runs: [String: Int] = [:]
    private(set) var problems: [(step: String, reason: String)] = []
    /// Problems since the last step that worked.
    private(set) var inARow = 0

    mutating func passed(_ step: String) {
        runs[step, default: 0] += 1
        inARow = 0
    }

    mutating func failed(_ step: String, _ reason: String) {
        runs[step, default: 0] += 1
        problems.append((step, reason))
        inARow += 1
    }

    /// One line for each step, and under it each different reason with its number.
    var text: String {
        runs.keys.sorted().map { step in
            let own = problems.filter { $0.step == step }.map(\.reason)
            let reasons = Dictionary(grouping: own, by: { $0 }).sorted { $0.key < $1.key }.map { "\n    \($0.value.count) times: \($0.key)" }
            return "\(own.isEmpty ? "ok  " : "FAIL") \(step): \(runs[step, default: 0] - own.count) of \(runs[step, default: 0])\(reasons.joined())"
        }.joined(separator: "\n")
    }
}

/// Memory of this program in bytes, as Activity Monitor counts it.
func ownMemory() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return result == KERN_SUCCESS ? info.phys_footprint : 0
}
