import Foundation
import MirrorLink

/// Drags, copies and files between the Mac and the phone's apps, for all windows together.
///
/// A file is offered by name first. It moves when somebody asks for it: an app on the phone (`WantFile`), or a drop or
/// paste on the Mac (`fetch`).
@MainActor
public final class ShareCenter {
    /// What an app dropped or copied.
    struct Items: Equatable {
        var text = ""
        var html = ""
        var files: [PhoneFile] = []
    }

    let transfers: TransferCenter
    /// Android keeps this many too.
    private static let mostOffers = 1_000

    var link: PhoneLink? { didSet { follow() } }
    /// The phone's helper and app know how.
    private(set) var isReady = false
    /// Called with each new connection.
    var onReady: () -> Void = {}
    var onLost: () -> Void = {}
    var onClipboard: (Items) -> Void = { _ in }
    /// The user sent it from the phone's app or share sheet.
    var onGift: (Items) -> Void = { _ in }
    /// The user ended the pairing on the phone.
    var onForgotten: () -> Void = {}
    var onContinuity: (LinkMessage) -> Void = { _ in }
    /// As the user calls it.
    var phoneName: () -> String? = { nil }

    private var offers: [UUID: ShareOffer] = [:]
    private var order: [UUID] = []
    private var sending: Set<UUID> = []
    /// Files that the phone named for the message that follows.
    private var named: [PhoneFile] = []
    private var follower: Task<Void, Never>?
    /// One task sends, so that messages keep their order.
    private var feed: AsyncStream<[any LinkPayload]>.Continuation?
    private var lastRequest: UInt32 = 0
    private var recentFiles: [RecentFile] = []
    private var lists: [UInt32: CheckedContinuation<[RecentFile]?, Never>] = [:]
    private var pictures: [UInt32: CheckedContinuation<Data?, Never>] = [:]
    private let windows = NSHashTable<WindowDrags>.weakObjects()

    init(transfers: TransferCenter) { self.transfers = transfers }

    func add(_ window: WindowDrags) { windows.add(window) }

    private func follow() {
        follower?.cancel()
        feed?.finish()
        feed = nil
        guard let link else { return }
        let (messages, feed) = AsyncStream<[any LinkPayload]>.makeStream()
        self.feed = feed
        follower = Task { [weak self] in
            async let sent: Void = {
                for await piece in messages { try? await link.share(piece) }
            }()
            for await event in link.shares { self?.received(event) }
            await sent
        }
    }

    /// Nothing reaches the phone any more, for now.
    func lost() {
        isReady = false
        lists.values.forEach { $0.resume(returning: nil) }
        pictures.values.forEach { $0.resume(returning: nil) }
        (lists, pictures) = ([:], [:])
        windows.allObjects.forEach { $0.phoneLost() }
        onLost()
    }

    /// In the order of the calls. Lost without a connection.
    func send(_ messages: [any LinkPayload]) { feed?.yield(messages) }

    /// Opens the phone's Download folder on a display. Throws, because a helper before 1.16 does not know how.
    func showDownloads(on display: UInt32) async throws {
        guard let link else { throw LinkFailure.notConnected }
        try await link.share([ShowDownloads(display: display)])
    }

    func nextRequest() -> UInt32 {
        lastRequest &+= 1
        return lastRequest
    }

    // MARK: - From the Mac to an app

    /// Send the result together with the message that uses the files.
    func offer(_ new: [ShareOffer]) -> [ShareFile] {
        for offer in new {
            offers[offer.id] = offer
            order.append(offer.id)
        }
        while order.count > Self.mostOffers { offers[order.removeFirst()] = nil }
        return new.map(\.message)
    }

    private func wanted(_ id: UUID) {
        windows.allObjects.forEach { $0.wanted(id) }
        guard !sending.contains(id) else { return }
        guard let offer = offers[id], let link else { return send([FileUnavailable(file: id)]) }
        sending.insert(id)
        var isThere = false
        var job = TransferCenter.Job(id: id, name: offer.name, toPhone: true, total: Int64(clamping: offer.size ?? 0))
        if case .file(let url) = offer.source { job.place = url }
        Task { [job] in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-offer-\(id.uuidString)")
            defer {
                sending.remove(id)
                transfers.end(id, isThere: isThere, place: job.place)
                try? FileManager.default.removeItem(at: folder)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = try await Task.detached { try offer.file(in: folder) }.value
                _ = try await FileTransfer(over: link, for: id).send(file, progress: report(job))
                isThere = true
            } catch {
                send([FileUnavailable(file: id)])
            }
        }
    }

    /// Tells the list about a job that moves for longer than a moment.
    private func report(_ job: TransferCenter.Job) -> @Sendable (FileTransfer.Progress) -> Void {
        let throttle = ProgressThrottle(interval: 0.05)
        return { [weak transfers] state in
            guard throttle.shouldFire(done: state.isWaiting) else { return }
            var job = job
            (job.done, job.total, job.waits) = (Int64(clamping: state.sent), Int64(clamping: state.total), state.isWaiting)
            Task { @MainActor [job] in if self.isMoving(job.id) { transfers?.update(job) } }
        }
    }

    /// News of a job may arrive after its end.
    private func isMoving(_ id: UUID) -> Bool { sending.contains(id) || fetching.contains(id) }
    private var fetching: Set<UUID> = []

    // MARK: - From an app to the Mac

    /// Writes the file to `place`, or beside it under a free name, and returns where it is.
    @discardableResult
    func fetch(_ file: PhoneFile, to place: URL) async throws -> URL {
        guard let link else { throw LinkFailure.notConnected }
        let job = job(for: file)
        var isThere = false
        defer { ended(job.id, isThere) }
        let finder = FinderProgress(size: file.size)
        defer { finder.end() }
        let show = report(job)
        try await PhoneFetch(over: link).fetch(file, to: place, onStart: { finder.begin($0) }) { state in
            finder.show(state)
            show(state)
        }
        isThere = true
        return place
    }

    /// The same for somebody on the main thread who waits. Nothing of the way there needs that thread.
    func fetchNow(_ file: PhoneFile, to place: URL) -> FetchWait {
        let wait = FetchWait()
        guard let link else {
            wait.end(nil)
            return wait
        }
        let job = job(for: file)
        let show = report(job)
        wait.follow(Task.detached {
            let isHere: Void? = try? await PhoneFetch(over: link).fetch(file, to: place, progress: { state in
                wait.show(state)
                show(state)
            })
            wait.end(isHere == nil ? nil : place)
            await self.ended(job.id, isHere != nil)
        })
        return wait
    }

    private func job(for file: PhoneFile) -> TransferCenter.Job {
        let job = TransferCenter.Job(name: file.name, toPhone: false, total: Int64(clamping: file.size ?? 0), file: file.id)
        fetching.insert(job.id)
        return job
    }

    private func ended(_ id: UUID, _ isThere: Bool) {
        fetching.remove(id)
        transfers.end(id, isThere: isThere)
    }

    // MARK: - Recent files

    /// Nil when the phone does not answer.
    func recents(_ most: Int = 24) async -> [RecentFile]? {
        guard isReady else { return nil }
        let request = nextRequest()
        return await withCheckedContinuation { done in
            lists[request] = done
            send([ListRecents(request: request, most: UInt8(clamping: most))])
            giveUp(after: 6) { $0.lists.removeValue(forKey: request)?.resume(returning: nil) }
        }
    }

    /// A small JPEG, or nil.
    func thumbnail(_ file: UUID) async -> Data? {
        guard isReady else { return nil }
        let request = nextRequest()
        return await withCheckedContinuation { done in
            pictures[request] = done
            send([GetThumbnail(request: request, file: file)])
            giveUp(after: 10) { $0.pictures.removeValue(forKey: request)?.resume(returning: nil) }
        }
    }

    private func giveUp(after seconds: Double, _ end: @escaping @MainActor (ShareCenter) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { if let self { end(self) } }
        }
    }

    // MARK: - News

    func received(_ event: ShareEvent) {
        guard case .message(let message) = event else {
            isReady = true
            return onReady()
        }
        switch message {
        case .wantFile(let want): wanted(want.file)
        case .dragState(let state): windows.allObjects.forEach { $0.phone(state) }
        case .phoneDrag(let drag): window(drag.display)?.phoneDrags(drag.active)
        case .phoneItem(let item): named.append(PhoneFile(item))
        case .phoneDragTaken(let taken):
            window(taken.display)?.taken(Items(text: Self.text(taken.text), files: takeNamed(Int(taken.files))))
        case .phoneClipboard(let clip):
            onClipboard(Items(text: Self.text(clip.text), html: Self.text(clip.html), files: takeNamed(Int(clip.files))))
        case .phoneGives(let gift): onGift(Items(text: Self.text(gift.text), files: takeNamed(Int(gift.files))))
        case .phoneForgets: onForgotten()
        case .recentFile(let file): recentFiles.append(file)
        case .recentList(let list):
            let files = recentFiles.filter { $0.request == list.request }
            recentFiles.removeAll { $0.request <= list.request }
            lists.removeValue(forKey: list.request)?.resume(returning: list.outcome == .done ? files : nil)
        case .thumbnail(let picture):
            pictures.removeValue(forKey: picture.request)?.resume(returning: picture.jpeg.isEmpty ? nil : picture.jpeg)
        case .phoneNotification, .notificationRemoved, .nowPlaying, .callState, .callerVoice:
            onContinuity(message)
        default: break
        }
    }

    private func window(_ display: UInt32) -> WindowDrags? { windows.allObjects.first { $0.display() == Int(display) } }

    private func takeNamed(_ count: Int) -> [PhoneFile] {
        defer { named = [] }
        return Array(named.suffix(count))
    }

    private static func text(_ utf8: Data) -> String { String(decoding: utf8, as: UTF8.self) }
}
