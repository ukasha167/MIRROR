import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Sendable metadata for one phone app to publish in macOS Spotlight.
public struct SpotlightAppEntry: Equatable, Sendable {
    public let uniqueIdentifier: String
    public let title: String
    public let contentDescription: String
    public let keywords: [String]
    public let thumbnailData: Data?

    public func makeSearchableItem() -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .application)
        attributes.title = title
        attributes.displayName = title
        attributes.contentDescription = contentDescription
        attributes.keywords = keywords
        attributes.thumbnailData = thumbnailData
        return CSSearchableItem(
            uniqueIdentifier: uniqueIdentifier,
            domainIdentifier: SpotlightIndexer.domain,
            attributeSet: attributes
        )
    }
}

/// Abstracts `CSSearchableIndex` so Spotlight indexing is verified cleanly in unit tests.
public protocol SpotlightIndex: Sendable {
    func index(_ entries: [SpotlightAppEntry]) async
    func deleteDomain(_ domain: String) async
}

/// Real CoreSpotlight index (no-op when indexing is unavailable, such as in test runners).
public struct SystemSpotlightIndex: SpotlightIndex {
    public init() {}

    public func index(_ entries: [SpotlightAppEntry]) async {
        guard Bundle.main.bundleURL.pathExtension == "app",
              CSSearchableIndex.isIndexingAvailable(),
              !entries.isEmpty else { return }
        let items = entries.map { $0.makeSearchableItem() }
        try? await CSSearchableIndex.default().indexSearchableItems(items)
    }

    public func deleteDomain(_ domain: String) async {
        guard Bundle.main.bundleURL.pathExtension == "app", CSSearchableIndex.isIndexingAvailable() else { return }
        try? await CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain])
    }
}

/// Publishes the paired phone's apps to macOS Spotlight with icons and resolves clicks back to `HomeAppId`.
@MainActor
final class SpotlightIndexer {
    nonisolated static let domain = "dev.mirror.phone-apps"
    nonisolated private static let idPrefix = "dev.mirror.app."

    private let index: any SpotlightIndex

    init(index: any SpotlightIndex = SystemSpotlightIndex()) {
        self.index = index
    }

    func update(apps: [HomeAppInfo], phoneName: String, iconData: (HomeAppId) -> Data?) {
        let entries = Self.makeEntries(apps: apps, phoneName: phoneName, iconData: iconData)
        let target = index
        Task {
            await target.deleteDomain(Self.domain)
            if !entries.isEmpty { await target.index(entries) }
        }
    }

    func clear() {
        let target = index
        Task { await target.deleteDomain(Self.domain) }
    }

    static func makeEntries(apps: [HomeAppInfo], phoneName: String, iconData: (HomeAppId) -> Data?) -> [SpotlightAppEntry] {
        let owner = phoneName.isEmpty ? "Mirror" : phoneName
        return apps.map { app in
            SpotlightAppEntry(
                uniqueIdentifier: identifier(for: app.id),
                title: app.label,
                contentDescription: words("Phone app on \(owner)"),
                keywords: [app.label, app.id.packageName, owner, "Android", "Mirror"],
                thumbnailData: iconData(app.id)
            )
        }
    }

    nonisolated static func identifier(for id: HomeAppId) -> String {
        "\(idPrefix)\(id.profile).\(id.component)"
    }

    /// Parses a Spotlight search result activity back into a validated `HomeAppId`.
    static func appId(from userActivity: NSUserActivity) -> HomeAppId? {
        guard userActivity.activityType == CSSearchableItemActionType,
              let identifier = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String else {
            return nil
        }
        return appId(fromIdentifier: identifier)
    }

    static func appId(fromIdentifier identifier: String) -> HomeAppId? {
        guard identifier.hasPrefix(idPrefix) else { return nil }
        let rest = identifier.dropFirst(idPrefix.count)
        guard let dot = rest.firstIndex(of: "."),
              let profile = UInt32(rest[..<dot]),
              profile <= 10_000 else { return nil }
        let component = String(rest[rest.index(after: dot)...])
        guard component.count <= 512,
              let slash = component.firstIndex(of: "/"),
              slash != component.startIndex,
              slash == component.lastIndex(of: "/"),
              component.index(after: slash) < component.endIndex,
              component.unicodeScalars.allSatisfy({ !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) }) else {
            return nil
        }
        return HomeAppId(component: component, profile: profile)
    }
}
