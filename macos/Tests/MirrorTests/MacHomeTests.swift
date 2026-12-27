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
        #expect(phone.columns == 4 && phone.iconSize == 61 && phone.rows >= 5)
        let tablet = HomeLayout.forSize(width: 720, gridHeight: 800, fontScale: 1)
        #expect(tablet.columns == 6 && tablet.iconSize == 64)
        #expect(HomeLayout.pageAfterScroll(startPage: 0, position: 0.15, pageCount: 3) == 1)
        #expect(HomeLayout.pageAfterScroll(startPage: 0, position: 0.05, pageCount: 3) == 0)

        let a = HomeItem.app(Self.app("a")), b = HomeItem.app(Self.app("b"))
        #expect(homeDockTarget(shown: [a, b], dragged: a, index: 1, across: 0.5) == .onto(b.key))
        #expect(homeDockTarget(shown: [a, b], dragged: a, index: 1, across: 0.9) == .insert(HomeSpot(area: .dock, index: 1)))
    }

    @Test("Places: what gives way, other shapes of the page, and pages without icons")
    func places() {
        let page = HomeShape(columns: 4, rows: 2), items = "abcdef".map { HomeItem.app(Self.app(String($0))) }
        let order = HomeOrder(grid: Array(items.prefix(5)))
        #expect(order.places(in: page) == [0, 1, 2, 3, 4])
        func seen(_ order: HomeOrder, _ shape: HomeShape = page) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: zip(order.grid.map { String($0.apps[0].packageName.last!) }, order.places(in: shape)))
        }
        // From b's place to d's: c and d close up.
        let base = order.fixed(in: page).without(items[1].key)
        #expect(seen(base.putting(items[1], at: 3, from: 1, in: page)) == ["a": 0, "c": 1, "d": 2, "b": 3, "e": 4])
        // A new one between them goes to the nearest gap, and a free place moves nobody.
        #expect(seen(order.putting(items[5], at: 3, in: page)) == ["a": 0, "b": 1, "c": 2, "f": 3, "d": 4, "e": 5])
        let far = order.putting(items[5], at: 13, in: page)
        #expect(seen(far) == ["a": 0, "b": 1, "c": 2, "d": 3, "e": 4, "f": 13] && far.pageCount(in: page) == 2)
        // More rows: the lower half of a page stays at the dock. More columns: the icons stay together, in the middle.
        #expect(seen(far, HomeShape(columns: 4, rows: 3)) == ["a": 0, "b": 1, "c": 2, "d": 3, "e": 8, "f": 21])
        #expect(seen(far, HomeShape(columns: 6, rows: 2)) == ["a": 1, "b": 2, "c": 3, "d": 4, "e": 7, "f": 20])
        // Too few rows: only the order.
        #expect(seen(far, HomeShape(columns: 4, rows: 1)) == ["a": 0, "b": 1, "c": 2, "d": 3, "f": 5, "e": 4])
        // A full page gives its last icon to the next one.
        var full = HomeOrder(grid: (0..<8).map { .app(Self.app("x\($0)")) }).fixed(in: page)
        full = full.putting(items[0], at: 7, in: page)
        #expect(full.item(at: 7, in: page) == items[0] && full.item(at: 8, in: page) == .app(Self.app("x7")))
        let lonely = HomeOrder(grid: [items[0]]).putting(items[1], at: 21, in: page)
        #expect(lonely.withoutEmptyPages(in: page).place(of: items[1].key, in: page) == 13)
        // A folder takes the place of its app, and gives it back.
        let folder = far.combine(draggedKey: items[0].key, ontoKey: items[5].key)
        #expect(folder.place(of: "folder:1", in: page) == 13)
        #expect(folder.removeFolder(folderId: 1).place(of: items[5].key, in: page) == 13)
    }

    @Test("Icons above the dock stay there when a phone becomes a desktop, and come back to their places")
    func placesAtTheDock() {
        let phone = HomeShape(columns: 4, rows: 7), desktop = HomeShape(columns: 8, rows: 4)
        // A folder over the last column, and a full row under it.
        let slots = [23, 24, 25, 26, 27]
        #expect(HomeOrder.moved(slots, from: phone, to: desktop) == [21, 26, 27, 28, 29])
        #expect(HomeOrder.moved([21, 26, 27, 28, 29], from: desktop, to: phone) == slots)
        #expect(HomeOrder.moved([0, 27], from: phone, to: desktop) == [2, 29])
        // Rows that would meet go next to each other.
        #expect(HomeOrder.moved([0, 4, 8, 24], from: phone, to: desktop) == [2, 10, 18, 26])
        // A full phone page has more rows than the desktop: it is filled from the top.
        #expect(HomeOrder.moved(Array(0..<28), from: phone, to: desktop) == Array(0..<28))
        // A wide row at the dock takes two rows on the phone, at the dock too.
        #expect(HomeOrder.moved(Array(24..<30), from: desktop, to: phone) == [20, 21, 22, 23, 24, 25])
        // What finds no room goes on to the next free place.
        #expect(HomeOrder.moved([0, 1, 2], from: HomeShape(columns: 3, rows: 1), to: HomeShape(columns: 1, rows: 2)) == [0, 1, nil])
    }

    @Test("The file with the places: bad numbers do no harm, and one without places still works")
    func placesInFile() {
        let text = "mirror-home 2\ndock\ngrid 4 6\nat 9\napp 0 com.a/.M\nat -4\napp 0 com.b/.M\nat 99999999999999999999\napp 0 com.c/.M\nat 9\napp 0 com.d/.M\n"
        let order = HomeOrderFormat.read(text)
        #expect(order?.places(in: HomeShape(columns: 4, rows: 6)) == [9, 0, 1, 2])
        #expect(HomeOrderFormat.read(text.replacingOccurrences(of: "grid 4 6", with: "grid 0 6"))?.shape == nil)
        #expect(HomeOrderFormat.read("mirror-home 2\ngrid\napp 0 com.a/.M\n")?.places(in: HomeShape(columns: 4, rows: 6)) == [0])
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
        catalog.received(.list(AppList(request: listReq.request, outcome: .done, count: 2, detail: "", iconCorner: 500)))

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
        #expect(await mainEventually { catalog.info(for: dialerId)?.startColor == 0xFF224488 })
        #expect(catalog.icon(for: dialerId) != nil)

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
