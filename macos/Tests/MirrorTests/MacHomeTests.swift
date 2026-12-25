import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MirrorDesk
@testable import MirrorLink

@Suite("Mac Home model, edits, layout, search, store, and catalog")
struct MacHomeTests {
    private static func app(_ name: String, profile: UInt32 = 0) -> HomeAppId {
        HomeAppId(component: "com.example.\(name)/.Main", profile: profile)
    }

    private static func info(_ name: String, label: String? = nil, profile: UInt32 = 0, hash: UInt32 = 1) -> HomeAppInfo {
        HomeAppInfo(id: app(name, profile: profile), label: label ?? name.capitalized, iconHash: hash, isWork: profile != 0)
    }

    private static func samplePng() -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let image = ctx.makeImage()!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    @Test("Normalization deduplicates apps, unwraps single-item folders, and enforces dock limit")
    func normalize() {
        let a = Self.app("a"), b = Self.app("b"), c = Self.app("c"), d = Self.app("d"), e = Self.app("e"), f = Self.app("f")
        let order = HomeOrder(
            dock: [.app(a), .app(b), .app(c), .app(d), .app(e), .app(f)],
            grid: [.app(a), .folder(HomeFolder(id: 1, name: "Solo", apps: [b, Self.app("g")]))]
        ).normalized()
        #expect(order.dock.count == HomeOrder.dockSize)
        #expect(order.grid == [.app(f), .app(Self.app("g"))])
    }

    @Test("Combine creates and grows folders, takeOut and removeFolder preserve apps")
    func folders() {
        let a = Self.app("a"), b = Self.app("b"), c = Self.app("c")
        var order = HomeOrder(dock: [], grid: [.app(a), .app(b), .app(c)])
        order = order.combine(draggedKey: b.key, ontoKey: a.key, folderName: "Tools\nExtra")
        #expect(order.grid.count == 2)
        guard case .folder(let folder) = order.grid[0] else {
            Issue.record("expected folder")
            return
        }
        #expect(folder.name == "Tools Extra")
        #expect(folder.apps == [a, b])

        order = order.combine(draggedKey: c.key, ontoKey: folder.key)
        #expect(order.folder(folder.id)?.apps == [a, b, c])

        order = order.moveInFolder(folderId: folder.id, app: c, to: 0)
        #expect(order.folder(folder.id)?.apps == [c, a, b])

        order = order.renameFolder(folderId: folder.id, name: String(repeating: "x", count: 60))
        #expect(order.folder(folder.id)?.name.count == HomeOrder.folderNameLimit)

        order = order.takeOut(folderId: folder.id, app: c)
        #expect(order.grid.count == 2)
        #expect(order.folder(folder.id)?.apps == [a, b])

        order = order.removeFolder(folderId: folder.id)
        #expect(order.grid == [.app(a), .app(b), .app(c)])
    }

    @Test("Reconcile drops uninstalled apps, follows renamed launcher activities, and keeps new apps in the app list")
    func reconcile() {
        let a = Self.app("a")
        let bOld = HomeAppId(component: "com.example.b/.OldMain", profile: 0)
        let bNew = HomeAppId(component: "com.example.b/.NewMain", profile: 0)
        let gone = Self.app("gone")
        let fresh = Self.app("fresh")

        let saved = HomeOrder(dock: [.app(a)], grid: [.app(bOld), .app(gone)])
        let installed = [
            HomeAppInfo(id: a, label: "A", iconHash: 1),
            HomeAppInfo(id: bNew, label: "B", iconHash: 2),
            HomeAppInfo(id: fresh, label: "Fresh", iconHash: 3),
        ]
        let reconciled = saved.reconcile(installed: installed)
        #expect(reconciled.dock == [.app(a)])
        #expect(reconciled.grid == [.app(bNew)])
    }

    @Test("Order format round-trips dock, grid, and folders and rejects malformed lines")
    func orderFormat() {
        let a = Self.app("a"), b = Self.app("b"), c = Self.app("c", profile: 10)
        let order = HomeOrder(dock: [.app(a)], grid: [.folder(HomeFolder(id: 3, name: "Work & Fun", apps: [b, c]))])
        let text = HomeOrderFormat.write(order)
        let parsed = HomeOrderFormat.read(text)
        #expect(parsed == order)
        #expect(HomeOrderFormat.read("unknown-header\n") == nil)

        let dirty = "mirror-home 2\ndock\napp -1 bad\napp 0 com.example.a/.Main\ngrid\nfolder 1 Bad%Name\nin 0 com.example.b/.Main\nin 10 com.example.c/.Main\n"
        let cleaned = HomeOrderFormat.read(dirty)
        #expect(cleaned?.dock == [.app(a)])
        #expect(cleaned?.folder(1)?.apps == [b, c])
    }

    @Test("Layout breakpoints, paging, and drop target rules match HomeLayout.kt and DropTarget.kt")
    func layoutAndDrops() {
        let phone = HomeLayout.forSize(width: 412, gridHeight: 620, fontScale: 1)
        #expect(phone.columns == 4 && phone.iconSize == 58 && phone.rows >= 5)
        let tablet = HomeLayout.forSize(width: 720, gridHeight: 800, fontScale: 1)
        #expect(tablet.columns == 6 && tablet.iconSize == 64)
        #expect(HomeLayout.pages(of: [Int](), pageSize: 20).count == 1)
        #expect(HomeLayout.pageAfterScroll(startPage: 0, position: 0.15, pageCount: 3) == 1)
        #expect(HomeLayout.pageAfterScroll(startPage: 0, position: 0.05, pageCount: 3) == 0)

        let a = HomeItem.app(Self.app("a")), b = HomeItem.app(Self.app("b"))
        #expect(homeDropTarget(area: .grid, shown: [a, b], dragged: a, index: 1, across: 0.5) == .onto(b.key))
        #expect(homeDropTarget(area: .grid, shown: [a, b], dragged: a, index: 1, across: 0.9) == .insert(HomeSpot(area: .grid, index: 1)))
    }

    @Test("Search ranks prefix, word prefix, initials, and substring, ignoring accents and case")
    func searchRanking() {
        let apps = [
            Self.info("a", label: "Café Notes"),
            Self.info("b", label: "My Camera"),
            Self.info("c", label: "Calendar"),
            Self.info("d", label: "Google Chrome Notes"),
            Self.info("e", label: "Podcast"),
        ]
        #expect(HomeSearch.find("ca", in: apps).map(\.label) == ["Café Notes", "Calendar", "My Camera", "Podcast"])
        #expect(HomeSearch.find("gcn", in: apps).map(\.label) == ["Google Chrome Notes"])
        #expect(HomeSearch.find("   ", in: apps).isEmpty)
    }

    @Test("Catalog syncs apps, downloads prioritized icons, caches to disk, and forgets cleanly")
    @MainActor
    func catalogSyncAndStore() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-home-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HomeStore(folder: dir)
        let catalog = HomeCatalog(store: store)

        var requests: [AppRequest] = []
        catalog.ask = { requests.append($0) }
        catalog.sync()
        guard case .list(let listReq) = requests.last else {
            Issue.record("expected ListApps")
            return
        }

        let dialer = AppEntry(request: listReq.request, component: "com.google.android.dialer/.Main", profile: 0, label: "Phone", iconHash: 11, paused: false, work: false)
        let notes = AppEntry(request: listReq.request, component: "com.example.notes/.Main", profile: 0, label: "Notes", iconHash: 22, paused: false, work: false)
        catalog.received(.entry(dialer))
        catalog.received(.entry(notes))
        catalog.received(.list(AppList(request: listReq.request, outcome: .done, count: 2, detail: "")))

        #expect(catalog.apps.count == 2)
        #expect(catalog.order.dock.count == 1)
        #expect(catalog.order.dock[0] == .app(HomeAppId(component: dialer.component, profile: 0)))

        // Dock icon should be requested first.
        guard case .icon(let firstIconReq) = requests.last else {
            Issue.record("expected GetAppIcon")
            return
        }
        #expect(firstIconReq.component == dialer.component)

        let png = Self.samplePng()
        catalog.received(.icon(MirrorLink.AppIcon(request: firstIconReq.request, component: dialer.component, profile: 0, png: png, startColor: 0xFF224488)))
        let dialerId = HomeAppId(component: dialer.component, profile: 0)
        try await Task.sleep(for: .milliseconds(80))
        #expect(catalog.icon(for: dialerId) != nil)
        #expect(catalog.info(for: dialerId)?.startColor == 0xFF224488)

        // Reloading from disk keeps apps, order, and icon before any phone connects.
        let reloaded = HomeCatalog(store: store)
        #expect(reloaded.apps.count == 2)
        #expect(reloaded.order.dock == catalog.order.dock)
        #expect(reloaded.icon(for: dialerId) != nil)

        reloaded.forget()
        #expect(reloaded.apps.isEmpty && reloaded.order.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }
}
