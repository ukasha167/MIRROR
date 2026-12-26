import AppKit
import MirrorLink

/// The phone's newest photos, screenshots and downloads, behind a button of the toolbar. Each can be dragged out, and a
/// double click saves it in Downloads. For apps that cannot drag.
@MainActor
final class RecentShelf: NSObject {
    static let size = CGSize(width: 340, height: 400)
    static let most = 48

    private let center: ShareCenter
    private let popover = NSPopover()
    private let grid = NSCollectionView()
    private let note = NSTextField(wrappingLabelWithString: "")
    private(set) var files: [RecentFile] = []
    /// By the file's id, which changes with the file.
    private var pictures: [UUID: NSImage] = [:]
    private var promises: [FilePromise] = []
    private var loading: Task<Void, Never>?
    var onShown: (Bool) -> Void = { _ in }

    init(_ center: ShareCenter) {
        self.center = center
        super.init()
        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 96, height: 118)
        layout.minimumInteritemSpacing = 6
        layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        grid.collectionViewLayout = layout
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.backgroundColors = [.clear]
        grid.register(RecentCell.self, forItemWithIdentifier: RecentCell.id)
        grid.dataSource = self
        grid.delegate = self
        grid.setDraggingSourceOperationMask(.copy, forLocal: false)
        grid.setAccessibilityLabel("Recent files on the phone")

        let scroll = NSScrollView()
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        note.alignment = .center
        note.textColor = .secondaryLabelColor
        let content = NSView(frame: CGRect(origin: .zero, size: Self.size))
        for view in [scroll, note] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: content.topAnchor), scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            note.centerXAnchor.constraint(equalTo: content.centerXAnchor), note.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            note.widthAnchor.constraint(equalToConstant: Self.size.width - 60),
            content.widthAnchor.constraint(equalToConstant: Self.size.width), content.heightAnchor.constraint(equalToConstant: Self.size.height),
        ])
        let controller = NSViewController()
        controller.view = content
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }
    var message: String { note.stringValue }

    func toggle(from button: NSView) {
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        onShown(true)
        load()
    }

    /// The last list stays until the new one is there.
    func load() {
        note.stringValue = files.isEmpty ? "Loading..." : ""
        loading?.cancel()
        loading = Task {
            let new = await center.recents(Self.most)
            guard !Task.isCancelled else { return }
            guard let new else {
                if files.isEmpty { note.stringValue = "The phone does not answer. Connect the cable once to update Mirror on the phone." }
                return
            }
            show(new)
            for file in new where pictures[file.file] == nil && (file.mime.hasPrefix("image/") || file.mime.hasPrefix("video/")) {
                guard let data = await center.thumbnail(file.file), !Task.isCancelled, let picture = NSImage(data: data) else {
                    if Task.isCancelled { return }
                    continue
                }
                pictures[file.file] = picture
                if let index = files.firstIndex(where: { $0.file == file.file }) {
                    (grid.item(at: IndexPath(item: index, section: 0)) as? RecentCell)?.show(file, picture)
                }
            }
        }
    }

    func show(_ new: [RecentFile]) {
        note.stringValue = new.isEmpty ? "The phone has no photos, videos or downloads." : ""
        guard new.map(\.file) != files.map(\.file) else { return }
        files = new
        pictures = pictures.filter { picture in new.contains { $0.file == picture.key } }
        grid.reloadData()
    }

    private func save(_ file: RecentFile) {
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        let phoneFile = PhoneFile(file)
        Task {
            do {
                let place = try await center.fetch(phoneFile, to: FreeName.url(phoneFile.name, in: folder))
                NSWorkspace.shared.activateFileViewerSelecting([place])
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }
}

/// A name that nothing in the folder has yet: "a.jpg", "a (1).jpg".
enum FreeName {
    static func url(_ name: String, in folder: URL) -> URL {
        let (stem, ending) = ((name as NSString).deletingPathExtension, (name as NSString).pathExtension)
        var place = folder.appendingPathComponent(name)
        var number = 1
        while FileManager.default.fileExists(atPath: place.path) {
            place = folder.appendingPathComponent("\(stem) (\(number))\(ending.isEmpty ? "" : ".\(ending)")")
            number += 1
        }
        return place
    }
}

extension RecentShelf: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        loading?.cancel()
        onShown(false)
    }
}

extension RecentShelf: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func collectionView(_ view: NSCollectionView, numberOfItemsInSection section: Int) -> Int { files.count }

    func collectionView(_ view: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let cell = view.makeItem(withIdentifier: RecentCell.id, for: path)
        if let cell = cell as? RecentCell, files.indices.contains(path.item) {
            let file = files[path.item]
            cell.show(file, pictures[file.file])
            cell.onOpen = { [weak self] in self?.save(file) }
        }
        return cell
    }

    func collectionView(_ view: NSCollectionView, canDragItemsAt paths: Set<IndexPath>, with event: NSEvent) -> Bool { true }

    func collectionView(_ view: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> (any NSPasteboardWriting)? {
        guard files.indices.contains(path.item) else { return nil }
        let promise = FilePromise(PhoneFile(files[path.item]), center)
        promises.append(promise)
        return promise.provider
    }
}

/// One file: its picture or the Mac's icon for its kind, and its name.
final class RecentCell: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("recent")
    var onOpen: () -> Void = {}
    private let picture = NSImageView()
    private let name = NSTextField(labelWithString: "")

    override func loadView() {
        let view = CellView()
        view.onOpen = { [weak self] in self?.onOpen() }
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 6
        picture.layer?.cornerCurve = .continuous
        picture.layer?.masksToBounds = true
        // The collection view drags, not the image view.
        picture.unregisterDraggedTypes()
        name.font = .systemFont(ofSize: 11)
        name.alignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        for part in [picture, name] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: view.topAnchor, constant: 5), picture.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            picture.widthAnchor.constraint(equalToConstant: 84), picture.heightAnchor.constraint(equalToConstant: 84),
            name.topAnchor.constraint(equalTo: picture.bottomAnchor, constant: 5),
            name.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3), name.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
        ])
        self.view = view
    }

    override var isSelected: Bool {
        didSet { view.layer?.backgroundColor = isSelected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.35).cgColor : nil }
    }

    func show(_ file: RecentFile, _ image: NSImage?) {
        let phoneFile = PhoneFile(file)
        picture.image = image ?? NSWorkspace.shared.icon(for: FilePromise.type(of: phoneFile))
        name.stringValue = phoneFile.name
        view.toolTip = phoneFile.name
        view.setAccessibilityLabel(phoneFile.name)
    }

    private final class CellView: NSView {
        var onOpen: () -> Void = {}
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { onOpen() } else { super.mouseDown(with: event) }
        }
    }
}
