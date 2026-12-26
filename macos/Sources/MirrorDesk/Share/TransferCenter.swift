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
        /// Files that wait behind this one.
        public var more = 0

        public init(id: UUID = UUID(), name: String, toPhone: Bool, done: Int64 = 0, total: Int64) {
            (self.id, self.name, self.toPhone, self.done, self.total) = (id, name, toPhone, done, total)
        }
    }

    /// All jobs as one.
    public struct Whole: Equatable, Sendable {
        public var name: String
        public var files: Int
        /// True when any of them goes to the phone.
        public var toPhone: Bool
        public var done: Int64
        public var total: Int64
        public var waits: Bool

        public var fraction: Double { total > 0 ? (Double(done) / Double(total)).clamped(to: 0...1) : 0 }
        /// A film of 2 GB at 99.9% is not there yet.
        public var percent: Int { Int((fraction * 100).rounded(.down)) }
    }

    @Published public private(set) var jobs: [Job] = []

    public init() {}

    public var whole: Whole? {
        guard let first = jobs.first else { return nil }
        let files = jobs.reduce(0) { $0 + 1 + $1.more }
        return Whole(
            name: files == 1 ? first.name : "\(files) files", files: files, toPhone: jobs.contains(where: \.toPhone),
            done: jobs.reduce(0) { $0 + $1.done }, total: jobs.reduce(0) { $0 + max($1.total, $1.done) }, waits: jobs.allSatisfy(\.waits))
    }

    /// Adds the job, or replaces what is known about it.
    func update(_ job: Job) {
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return jobs.append(job) }
        if jobs[index] != job { jobs[index] = job }
    }

    func end(_ id: UUID) {
        if jobs.contains(where: { $0.id == id }) { jobs.removeAll { $0.id == id } }
    }
}
