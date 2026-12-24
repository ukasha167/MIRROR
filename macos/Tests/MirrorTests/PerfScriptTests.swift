import Foundation
import Testing

/// Runs a copy of `scripts/perf.sh` with scripts in place of adb, the app and the Mac's tools.
@Suite("perf.sh leaves the owner's apps alone", .timeLimit(.minutes(1)))
struct PerfScriptTests {
    /// `fronts` are the apps in front at each look of the scrolling loop. The last one stays.
    private func run(_ part: String, owner: String = "", fronts: [String] = ["com.android.settings"]) throws -> (status: Int32, output: String, calls: [String]) {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("mirror-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        func script(_ path: String, _ text: String) throws {
            let file = root.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../..").standardizedFileURL
        try script("scripts/perf.sh", String(contentsOf: repository.appendingPathComponent("scripts/perf.sh"), encoding: .utf8))
        let app = "build/release/arm64/Mirror.app/Contents"
        try script("\(app)/MacOS/Mirror", "#!/bin/sh\n")
        for (index, front) in fronts.enumerated() { try script("fronts/\(index)", front) }
        // Settings is task 71 on the display 57 of the script, from its start until its end.
        try script("\(app)/Helpers/adb", """
            #!/bin/sh
            cd '\(root.path)'
            echo "$*" >> calls
            task() { printf '  * Task{a%s #%s type=standard A=1000:%s.root U=0}\\n    topResumedActivity=ActivityRecord{b u0 %s/.Main t%s}\\n' $1 $1 $2 $2 $1; }
            tasks() {
              echo "Display #57 (activities from top to bottom):"; [ -f settings ] && task 71 com.android.settings
              echo "Display #0 (activities from top to bottom):"; [ -n "\(owner)" ] && task 3 "\(owner)"
              return 0
            }
            case "$*" in
              devices) echo "SER1 device" ;;
              *"dumpsys display") echo "displayId 0"; [ -f window ] && echo "displayId 57" ;;
              *"dumpsys activity activities") tasks ;;
              *"am start "*) touch settings ;;
              *"am stack remove 71") rm settings ;;
              *"front() "*)
                dumpsys() {
                  n=$(cat looks 2>/dev/null || echo 0); echo $((n + 1)) > looks
                  while [ ! -f "fronts/$n" ]; do n=$((n - 1)); done
                  echo "Display #57 (activities from top to bottom):"; task 1 "$(cat "fronts/$n")"
                }
                input() { echo "input $*" >> calls; /bin/sleep 0.02; }
                eval "$4" ;;
            esac
            exit 0
            """)
        try script("bin/mirror-window", "#!/bin/sh\ntouch '\(root.path)/window'\nexec /bin/sleep 20\n")
        try script("bin/swift", "#!/bin/sh\necho '\(root.path)/bin'\n")
        try script("bin/sleep", "#!/bin/sh\nexec /bin/sleep 0.2\n")
        try script("bin/pmset", "#!/bin/sh\n")
        try script("bin/ps", "#!/bin/sh\necho 0:00.01\n")
        try script("bin/footprint", "#!/bin/sh\necho 'phys_footprint: 1048576 B'\n")

        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", root.appendingPathComponent("scripts/perf.sh").path, part]
        process.environment = ["PATH": "\(root.path)/bin:/usr/bin:/bin", "TMPDIR": root.path, "HOME": root.path, "USER": "test"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let calls = try String(contentsOf: root.appendingPathComponent("calls"), encoding: .utf8)
        return (process.terminationStatus, String(decoding: data, as: UTF8.self), calls.split(separator: "\n").map(String.init))
    }

    private let down = "input -d 57 swipe 500 300 500 900 180"
    private let up = "input -d 57 swipe 500 900 500 300 180"

    @Test("It refuses while Settings is open on the phone, and has only looked by then", arguments: ["app", "desk"])
    func refuses(_ part: String) throws {
        let (status, output, calls) = try run(part, owner: "com.android.settings")
        #expect(status == 1 && output.contains("Close that app on the phone"), "\(output)")
        #expect(calls == ["devices", "-s SER1 shell ps -A -o ARGS", "-s SER1 shell dumpsys activity activities"])
    }

    @Test("It scrolls in its own Settings and ends that task at the end", arguments: ["app", "desk"])
    func measures(_ part: String) throws {
        let (status, output, calls) = try run(part, owner: "com.example.mail")
        #expect(status == 0 && output.contains("scrolling"), "\(output)")
        #expect(calls.contains(down) && calls.contains(up))
        #expect(calls.filter { $0.contains("stack") } == ["-s SER1 shell am stack remove 71"])
    }

    @Test("It looks before each swipe, and the first one goes down")
    func call() throws {
        let own = "com.android.settings", call = "com.example.phone"
        for (fronts, swipes) in [([call], []), ([own, call], [down]), ([own, own, call], [down, up])] as [([String], [String])] {
            let (status, output, calls) = try run("desk", fronts: fronts)
            #expect(status == 1 && output.contains("another app came to the front"), "\(output)")
            #expect(calls.filter { $0.hasPrefix("input") } == swipes)
            #expect(calls.contains("-s SER1 shell am stack remove 71"))
        }
    }
}
