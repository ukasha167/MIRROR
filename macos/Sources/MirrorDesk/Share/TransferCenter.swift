import Combine
import Foundation

/// Every file that moves between the Mac and the phone now. The Dock, the menu bar, Finder and the phone's notice all
/// read their numbers here, so they always agree.
@MainActor
public final class TransferCenter: ObservableObject {
    public struct Job: Identifiable, Equatable, Sendable {
        public let id: UUID
        public var name: String
        public var toPhone: Bool
        public var done: Int64
        /// 0 while nobody knows it.
        public var total: Int64
        /// The phone is out of reach.
        public var waits = false
        /// The file on the Mac that goes to the phone, for its picture.
        public var place: URL?
        /// The file of the phone that comes, as in `RecentFile.file`.
        public var file: UUID?

        public init(id: UUID = UUID(), name: String, toPhone: Bool, done: Int64 = 0, total: Int64, place: URL? = nil, file: UUID? = nil) {
            (self.id, self.name, self.toPhone, self.done, self.total) = (id, name, toPhone, done, total)
            (self.place, self.file) = (place, file)
        }

        public var fraction: Double { total > 0 ? (Double(done) / Double(total)).clamped(to: 0...1) : 0 }
        public var percent: Int { TransferCenter.percent(done, total) }
    }

    /// All jobs as one, with those that ended since nothing moved the last time. So the numbers do not go back when one
    /// of several files is there.
    public struct Whole: Equatable, Sendable {
        public var name: String
        public var files: Int
        /// True when any of them goes to the phone.
        public var toPhone: Bool
        public var done: Int64
        public var total: Int64
        public var waits: Bool

        public var fraction: Double { total > 0 ? (Double(done) / Double(total)).clamped(to: 0...1) : 0 }
        public var percent: Int { TransferCenter.percent(done, total) }
    }

    /// Rounded down: a film of 2 GB at 99.9% is not there yet.
    nonisolated static func percent(_ done: Int64, _ total: Int64) -> Int {
        total > 0 ? Int((Double(done) * 100 / Double(total)).clamped(to: 0...100)) : 0
    }

    /// Also the ones that wait for their turn.
    @Published public private(set) var jobs: [Job] = []
    /// Changes after `jobs`. Nil while nothing moves.
    @Published public private(set) var whole: Whole?
    private var ended = (files: 0, bytes: Int64(0))

    /// A file is there, or will not come. Also one that was so quick that it never was in `jobs`.
    struct End {
        /// Of a file that went to the phone: where it is on the Mac.
        let place: URL?
        let isThere: Bool
    }
    let ends = PassthroughSubject<End, Never>()

    public init() {}

    /// Adds jobs, or replaces what is known about them.
    func update(_ new: Job...) { update(new) }

    func update(_ new: [Job]) {
        var all = jobs
        for job in new {
            if let index = all.firstIndex(where: { $0.id == job.id }) { all[index] = job } else { all.append(job) }
        }
        set(all)
    }

    /// `isThere`: the whole file arrived.
    func end(_ id: UUID, isThere: Bool = false, place: URL? = nil) {
        let known = jobs.first { $0.id == id }
        defer { ends.send(End(place: place ?? known?.place, isThere: isThere)) }
        guard let job = known else { return }
        if isThere {
            ended.files += 1
            ended.bytes += max(job.total, 0)
        }
        set(jobs.filter { $0.id != id })
    }

    private func set(_ all: [Job]) {
        guard all != jobs else { return }
        jobs = all
        if all.isEmpty { ended = (0, 0) }
        whole = sum()
    }

    /// A job without a known size does not count into the bytes, unless there is no other.
    private func sum() -> Whole? {
        guard let first = jobs.first else { return nil }
        let files = jobs.count + ended.files
        let known = jobs.filter { $0.total > 0 }
        return Whole(
            name: files == 1 ? first.name : words("\(files) files"), files: files, toPhone: jobs.contains(where: \.toPhone),
            done: known.reduce(ended.bytes) { $0 + min($1.done, $1.total) }, total: known.reduce(ended.bytes) { $0 + $1.total },
            waits: jobs.contains(where: \.waits))
    }
}
