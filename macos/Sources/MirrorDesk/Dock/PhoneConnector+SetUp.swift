import MirrorLink

/// The set-up of a phone, from the first step to "You can unplug the cable".
extension PhoneConnector {
    /// Without a paired phone, the one on the cable gets paired. Not one that the user has just forgotten.
    func pairFirstPhone() {
        guard isPairingKnown, facts.phone == nil, facts.pairsByItself, facts.setUp == nil else { return }
        pair()
    }

    /// Pairs the phone on the cable. Replaces an older pairing on both sides.
    func pair() {
        switch facts.setUp {
        case .step, .pictures: return
        case .done, .failed, nil: break
        }
        guard let link, let serial, facts.cable == .ready else { return }
        let model = self.model
        endCode()
        change { $0.setUp = .step(.installing) }
        _ = setUp(byCode: false) { onStep in try await link.pair(serial: serial, model: model, onStep: onStep) }
    }

    /// Pairs with `work`, and reports how far it is.
    func setUp(byCode: Bool, _ work: @escaping @Sendable (@escaping @Sendable (PairingStep) -> Void) async throws -> Void) -> Task<Void, Never> {
        change { $0.isByCode = byCode }
        return Task {
            do {
                try await work { step in
                    Task { @MainActor in self.reached(step) }
                }
                waitFromNow()
                hasFreshLook = false
                isUnlocked = true
                change {
                    $0.code = nil
                    $0.pairsByItself = true
                    $0.failure = nil
                    $0.needsUnlock = false
                    $0.setUp = $0.session == .live ? .done : .pictures
                }
                if facts.setUp == .done { finishSetUp() }
                if facts.isReachable { readLook() }
                onPaired()
            } catch {
                // The user went back, or plugged the cable in.
                if byCode, Task.isCancelled { return }
                let reason = byCode ? codeAdvice(error) : Advice(error).text
                change {
                    $0.code = nil
                    $0.setUp = .failed(reason)
                }
            }
        }
    }

    private func reached(_ step: PairingStep) {
        // These come through another task, so a late one must not undo the end.
        guard facts.code != nil || facts.setUp?.isStep == true else { return }
        change {
            $0.code = nil
            $0.setUp = .step(step)
        }
    }

    func finishSetUp() {
        change { $0.setUp = .done }
        let end = clock.now + Self.doneTime
        ending = Task { [weak self, clock] in
            do { try await clock.sleep(until: end) } catch { return }
            self?.change { $0.setUp = nil }
        }
    }
}
