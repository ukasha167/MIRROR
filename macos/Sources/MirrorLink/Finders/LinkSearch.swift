import Foundation

/// Asks every finder at the same time and tries each path they name. The first phone that proves
/// who it is and says `Welcome` wins. All other attempts are closed before this returns.
enum LinkSearch {
    private enum Event {
        case answer(Result<LinkConnection, LinkFailure>)
        case finderEnded
    }

    /// After a failure of all, the error is the one that tells the user most.
    static func run(
        _ finders: [any LinkFinder], for phone: PairedPhone, credentials: LinkCredentials,
        clock: any LinkClock, limit: Duration
    ) async -> Result<LinkConnection, LinkFailure> {
        guard !finders.isEmpty else { return .failure(.notConnected) }
        let (events, feed) = AsyncStream<Event>.makeStream()
        return await withTaskGroup(of: Void.self) { group in
            for finder in finders {
                group.addTask {
                    await withTaskGroup(of: Void.self) { attempts in
                        do {
                            for try await path in finder.paths(for: phone) {
                                attempts.addTask {
                                    feed.yield(.answer(await attempt(path, credentials, clock, limit)))
                                }
                            }
                        } catch {
                            feed.yield(.answer(.failure(LinkFailure(error))))
                        }
                    }
                    feed.yield(.finderEnded)
                }
            }

            var winner: LinkConnection?
            var worst = LinkFailure.notConnected
            var running = finders.count
            // After a win the loop goes on, to close whoever answered in the same moment.
            for await event in events {
                switch event {
                case .answer(.success(let connection)) where winner == nil:
                    winner = connection
                    group.cancelAll()
                case .answer(.success(let connection)):
                    connection.close()
                case .answer(.failure(let failure)):
                    if failure.weight > worst.weight { worst = failure }
                case .finderEnded:
                    running -= 1
                    if running == 0 { feed.finish() }
                }
            }
            if Task.isCancelled {
                winner?.close()
                return .failure(.cancelled)
            }
            return winner.map { .success($0) } ?? .failure(worst)
        }
    }

    private static func attempt(
        _ path: LinkPath, _ credentials: LinkCredentials, _ clock: any LinkClock, _ limit: Duration
    ) async -> Result<LinkConnection, LinkFailure> {
        do {
            return .success(try await LinkConnection.open(path, credentials: credentials, clock: clock, limit: limit))
        } catch {
            return .failure(error)
        }
    }
}
