import Foundation

/// Pause reasons (lock, sleep, idle) and Touch ID / password unlock gating for `PhoneConnector`.
extension PhoneConnector {
    var shouldRequireUnlock: Bool {
        guard facts.phone != nil, facts.setUp == nil, !facts.isPaused else { return false }
        return authPolicy() == .everyTime && !isUnlocked
    }

    /// Evaluates whether the current window needs Touch ID before starting a session.
    func prepareUnlock() {
        let needed = shouldRequireUnlock
        if !needed { isUnlockingReset() }
        change {
            $0.needsUnlock = needed
            if !needed {
                $0.isUnlocking = false
                $0.unlockError = nil
            }
        }
    }

    /// Clears the per-session unlock when the window closes or the Mac locks/sleeps.
    func clearUnlock() {
        isUnlocked = false
        change {
            $0.needsUnlock = false
            $0.isUnlocking = false
            $0.unlockError = nil
        }
    }

    /// Marks that a Touch ID or password sheet is currently presented. Returns false if already active.
    func beginUnlock() -> Bool {
        guard facts.needsUnlock, !facts.isUnlocking else { return false }
        change {
            $0.isUnlocking = true
            $0.unlockError = nil
        }
        return true
    }

    /// Applies the result of Touch ID or Mac password authentication.
    func finishUnlock(_ outcome: AuthOutcome) {
        switch outcome {
        case .unlocked:
            isUnlocked = true
            waitFromNow()
            change {
                $0.needsUnlock = false
                $0.isUnlocking = false
                $0.unlockError = nil
            }
        case .cancelled:
            change {
                $0.isUnlocking = false
                $0.unlockError = nil
            }
        case .failed(let message):
            change {
                $0.isUnlocking = false
                $0.unlockError = message
            }
        }
    }

    /// Pauses for lock, sleep or inactivity, or resumes from a pause.
    func pause(_ reason: ConnectFacts.Pause?) {
        if let reason {
            isUnlocked = false
            change {
                $0.pause = reason
                $0.needsUnlock = false
                $0.isUnlocking = false
                $0.unlockError = nil
            }
        } else {
            waitFromNow()
            change {
                $0.pause = nil
                $0.needsUnlock = $0.phone != nil && $0.setUp == nil && authPolicy() == .everyTime && !isUnlocked
                $0.isUnlocking = false
                $0.unlockError = nil
            }
        }
    }

    /// Kept for existing callers and tests.
    func pause(_ isPaused: Bool) {
        pause(isPaused ? .locked : nil)
    }

    private func isUnlockingReset() {
        // Hook for readability; state is updated inside `change`.
    }
}
