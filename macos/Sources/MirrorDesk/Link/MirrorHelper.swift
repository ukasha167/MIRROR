import Foundation
import MirrorLink

/// Our helper for the phone, `mirror-helper.jar`, as `scripts/build-helper.sh` made it.
public struct MirrorHelper: Equatable, Sendable {
    public var path: String

    public init(path: String) { self.path = path }

    /// Looks where `ScrcpyServer.locate` looks. `MIRROR_HELPER` names another file.
    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleResources: String? = Bundle.main.resourcePath,
        repoRoot: String = ScrcpyServer.repoRoot
    ) -> MirrorHelper? {
        ScrcpyServer.findPhoneFile("mirror-helper.jar", override: environment["MIRROR_HELPER"],
                                   bundleResources: bundleResources, repoRoot: repoRoot)
            .map { MirrorHelper(path: $0) }
    }

    /// Reads both programs for the phone.
    public func files(with server: ScrcpyServer, runner: any CommandRunning = ProcessCommandRunner()) async throws -> HelperFiles {
        // Only this file knows its version: the build puts a hash of the sources into the code.
        let code = try await runner.run("/usr/bin/unzip", ["-p", path, "classes.dex"])
        guard code.exitCode == 0, let version = Self.version(inCode: code.stdout) else {
            throw CommandError.failed(command: "reading the version in \(path)", exitCode: code.exitCode,
                                      stderr: "\(code.stderr) Expected a version such as 1.0-3f9a0c1b2d4e. Run make helper.")
        }
        return HelperFiles(helper: try Data(contentsOf: URL(fileURLWithPath: path)),
                           scrcpyServer: try Data(contentsOf: URL(fileURLWithPath: server.path)), version: version)
    }

    /// The protocol version and 12 hex digits, as the helper itself reports them.
    static func version(inCode code: String) -> String? {
        code.range(of: #"\d+\.\d+-[0-9a-f]{12}(?![0-9a-f])"#, options: .regularExpression).map { String(code[$0]) }
    }
}
