import AppKit
import Combine
import MirrorLink
import QuickLookThumbnailing

/// The phone's newest photos, screenshots and downloads, behind a button of the toolbar. Each can be dragged out, and a
/// double click saves it in Downloads. For apps that cannot drag. What moves now is grey and has a ring.
@MainActor
final class RecentShelf: NSObject {
    static let size = CGSize(width: 340, height: 400)
    static let most = 48

    private let center: ShareCenter
    private let popover = NSPopover()
    private let grid = NSCollectionView()
    private let note = NSTextField(wrappingLabelWithString: "")
    private(set) var files: [RecentFile] = []
    /// What the grid shows.
    private(set) var entries: [ShelfEntry] = []
    private var following: AnyCancellable?
    /// By the file's id, which changes with the file, or by the job's.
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
        following = center.transfers.$jobs.sink { [weak self] jobs in MainActor.assumeIsolated { self?.follow(jobs) } }
    }

    var isShown: Bool { popover.isShown }
    var message: String { note.stringValue }

    func toggle(from button: NSView) {
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
        onShown(true)
        load()
    }

    // MARK: - What moves

    private func follow(_ jobs: [TransferCenter.Job]) {
        let sent = entries.contains { entry in entry.job.map { job in job.toPhone && !jobs.contains { $0.id == job.id } } ?? false }
        arrange(jobs)
        // What went to the phone is a recent file there now.
        if sent, isShown { load() }
    }

    /// Only what changed is drawn again, because the numbers change 20 times a second.
    private func arrange(_ jobs: [TransferCenter.Job]) {
        let old = entries
        entries = ShelfEntry.list(files, jobs)
        if !entries.isEmpty { note.stringValue = "" }
        guard old.map(\.id) == entries.map(\.id) else { return grid.reloadData() }
        for (index, entry) in entries.enumerated() where entry != old[index] { cell(at: index)?.show(entry, picture(of: entry)) }
    }

    private func cell(at index: Int) -> RecentCell? { grid.item(at: IndexPath(item: index, section: 0)) as? RecentCell }

    private func picture(of entry: ShelfEntry) -> NSImage? {
        if let known = pictures[entry.id] { return known }
        guard let place = entry.job?.place else { return nil }
        // Until the small picture is there.
        let icon = NSWorkspace.shared.icon(forFile: place.path)
        pictures[entry.id] = icon
        let request = QLThumbnailGenerator.Request(fileAt: place, size: CGSize(width: 84, height: 84), scale: 2, representationTypes: .thumbnail)
        Task {
            guard let small = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage else { return }
            drew(small, for: entry.id)
        }
        return icon
    }

    private func drew(_ picture: NSImage, for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        pictures[id] = picture
        cell(at: index)?.show(entries[index], picture)
    }

    // MARK: - The phone's list

    /// The last list stays until the new one is there.
    func load() {
        note.stringValue = entries.isEmpty ? "Loading..." : ""
        loading?.cancel()
        loading = Task {
            let new = await center.recents(Self.most)
            guard !Task.isCancelled else { return }
            guard let new else {
                if entries.isEmpty { note.stringValue = "The phone does not answer. Connect the cable once to update Mirror on the phone." }
                return
            }
            show(new)
            for file in new where pictures[file.file] == nil && (file.mime.hasPrefix("image/") || file.mime.hasPrefix("video/")) {
                guard let data = await center.thumbnail(file.file), !Task.isCancelled, let picture = NSImage(data: data) else {
                    if Task.isCancelled { return }
                    continue
                }
                drew(picture, for: file.file)
            }
        }
    }

    func show(_ new: [RecentFile]) {
        files = new
        arrange(center.transfers.jobs)
        note.stringValue = entries.isEmpty ? "The phone has no photos, videos or downloads." : ""
        pictures = pictures.filter { picture in entries.contains { $0.id == picture.key } }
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
    func collectionView(_ view: NSCollectionView, numberOfItemsInSection section: Int) -> Int { entries.count }

    func collectionView(_ view: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let cell = view.makeItem(withIdentifier: RecentCell.id, for: path)
        if let cell = cell as? RecentCell, entries.indices.contains(path.item) {
            let entry = entries[path.item]
            cell.show(entry, picture(of: entry))
            cell.onOpen = { [weak self] in
                // It may have started to move since.
                guard let self, let now = entries.first(where: { $0.id == entry.id }), now.job == nil, let file = now.file else { return }
                save(file)
            }
        }
        return cell
    }

    func collectionView(_ view: NSCollectionView, canDragItemsAt paths: Set<IndexPath>, with event: NSEvent) -> Bool {
        paths.allSatisfy { entries.indices.contains($0.item) && entries[$0.item].job == nil }
    }

    func collectionView(_ view: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> (any NSPasteboardWriting)? {
        guard entries.indices.contains(path.item), entries[path.item].job == nil, let file = entries[path.item].file else { return nil }
        let promise = FilePromise(PhoneFile(file), center)
        promises.append(promise)
        return promise.provider
    }
}
