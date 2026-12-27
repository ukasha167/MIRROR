import AppKit
import MirrorLink
import UniformTypeIdentifiers

/// One place in the shelf: a recent file of the phone, a file that moves now, or both.
struct ShelfEntry: Identifiable, Equatable {
    var file: RecentFile?
    var job: TransferCenter.Job?

    /// A recent file keeps its place while it comes to the Mac.
    var id: UUID { file?.file ?? job?.id ?? UUID() }
    var name: String { file.map { PhoneFile($0).name } ?? job?.name ?? "" }
    var type: UTType {
        if let file { return FilePromise.type(of: PhoneFile(file)) }
        return UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
    }

    /// What moves and is no recent file comes first.
    static func list(_ files: [RecentFile], _ jobs: [TransferCenter.Job]) -> [ShelfEntry] {
        let known = Set(files.map(\.file))
        let coming = Dictionary(jobs.compactMap { job in job.file.map { ($0, job) } }, uniquingKeysWith: { first, _ in first })
        return jobs.filter { job in job.file.map { !known.contains($0) } ?? true }.map { ShelfEntry(job: $0) }
            + files.map { ShelfEntry(file: $0, job: coming[$0.file]) }
    }
}

/// One file: its picture or the Mac's icon for its kind, and its name. While it moves it is grey, under a ring.
final class RecentCell: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("recent")
    var onOpen: () -> Void = {}
    private let picture = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let ring = ProgressRing(side: 42, line: 4, color: .labelColor)
    private(set) var progress: Double?
    /// The number in the ring.
    var percent: Int? { ring.isHidden ? nil : ring.percent }

    override func loadView() {
        let view = CellView()
        view.onOpen = { [weak self] in self?.onOpen() }
        view.wantsLayer = true
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        view.layer?.cornerRadius = 14
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.layer?.cornerRadius = 10
        picture.layer?.cornerCurve = .continuous
        picture.layer?.masksToBounds = true
        // The collection view drags, not the image view.
        picture.unregisterDraggedTypes()
        name.font = .systemFont(ofSize: 11)
        name.alignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        ring.isHidden = true
        for part in [picture, name, ring] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: view.topAnchor, constant: 5), picture.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            picture.widthAnchor.constraint(equalToConstant: 84), picture.heightAnchor.constraint(equalToConstant: 84),
            ring.centerXAnchor.constraint(equalTo: picture.centerXAnchor), ring.centerYAnchor.constraint(equalTo: picture.centerYAnchor),
            name.topAnchor.constraint(equalTo: picture.bottomAnchor, constant: 5),
            name.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3), name.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
        ])
        self.view = view
    }

    override var isSelected: Bool {
        didSet {
            view.layer?.backgroundColor = isSelected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.35).cgColor : nil
            view.layer?.borderWidth = isSelected && Contrast.isIncreased() ? 2 : 0
            view.layer?.borderColor = NSColor.labelColor.cgColor
        }
    }

    func show(_ entry: ShelfEntry, _ image: NSImage?) {
        loadViewIfNeeded()
        progress = entry.job?.fraction
        picture.image = image ?? NSWorkspace.shared.icon(for: entry.type)
        picture.alphaValue = progress == nil ? 1 : 0.3
        picture.contentFilters = progress == nil ? [] : Self.grey
        name.stringValue = entry.name
        name.textColor = progress == nil ? .labelColor : .secondaryLabelColor
        ring.isHidden = progress == nil
        (ring.fraction, ring.percent, ring.waits) = (progress ?? 0, entry.job?.percent ?? 0, entry.job?.waits ?? false)
        view.toolTip = entry.name
        view.setAccessibilityHelp(entry.job == nil ? words("Saves the file in Downloads") : nil)
        view.setAccessibilityLabel(entry.job.map { "\(entry.name), \($0.percent)%" } ?? entry.name)
    }

    private static let grey = [CIFilter(name: "CIColorControls", parameters: [kCIInputSaturationKey: 0])].compactMap(\.self)

    private final class CellView: NSView {
        var onOpen: () -> Void = {}
        override func accessibilityPerformPress() -> Bool {
            onOpen()
            return true
        }
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { onOpen() } else { super.mouseDown(with: event) }
        }
    }
}
