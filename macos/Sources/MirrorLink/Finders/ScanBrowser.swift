import Foundation
import Network

/// Sees which QR codes phones in this network have read. Mirror's Android app announces the name of the code for a short
/// time (`ScanBoard.kt`). The name stands in the code itself and is no secret.
public enum ScanBrowser {
    /// `ScanBoard.kt` and `NSBonjourServices` in scripts/package-macos.sh have the same name.
    public static let service = "_mirror-scan._tcp"

    public static func names() -> AsyncStream<Set<String>> {
        AsyncStream { feed in
            let browser = NWBrowser(for: .bonjour(type: service, domain: nil), using: NWParameters())
            browser.browseResultsChangedHandler = { results, _ in
                feed.yield(Set(results.compactMap { if case .service(let name, _, _, _) = $0.endpoint { name } else { nil } }))
            }
            browser.stateUpdateHandler = { if case .failed = $0 { feed.finish() } }
            feed.onTermination = { _ in browser.cancel() }
            browser.start(queue: DispatchQueue(label: "dev.mirror.link.scans"))
        }
    }
}
