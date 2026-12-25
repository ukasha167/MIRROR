import AppKit
import MirrorLink

/// The hand on the bar, and the App Switcher over the Mac's own Home. It is one scene: the app gets small under the
/// hand, the other cards come in beside it when the hand rests, and the same card grows or lands at the end.
extension MirrorWindowController {
    // MARK: - The bar

    func macHomeBar(_ gesture: HomeBarView.Gesture) {
        guard let macHome, let stage, let switcher, connect?.screen == nil else { return }
        switch gesture {
        case .moved(let offset):
            guard !surface.reducesMotion(), screen.away == nil else { return }
            if switcher.isShown, !switcher.isHeld { return }
            switcher.prepare()
            guard homeScene != .home else {
                if !switcher.isShown { macHome.setCover(min(0.9, max(0, offset.dy) / 130)) }
                return
            }
            takeAppAlong()
            let rect = HomeDrag.place(offset, in: surface.bounds.size)
            let place = CardPlace(rect: rect, corner: chrome.phoneCorner * rect.width / max(1, surface.bounds.width))
            barPlace = place
            if switcher.isShown { switcher.hold(at: place) } else { stage.move(to: place) }
        case .rested:
            guard !switcher.isShown, screen.away == nil else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if homeScene != .home, let barPlace { switcher.hold(at: barPlace) }
            showDeck()
        case .ended(let end, let speed):
            let isHeld = stage.state == .held || switcher.isHeld
            barPlace = nil
            switch end {
            case .home: if isHeld { letAppGoHome(speed) } else { macHomePressed() }
            case .recents: letGoIntoDeck()
            case .nothing: letAppGoBack(speed)
            }
        }
    }

    /// The first movement: the app becomes a card, and Home shows behind it.
    private func takeAppAlong() {
        guard let stage, stage.state != .held, switcher?.isHeld != true else { return }
        // On its way in, the hand catches the card that is there.
        guard let card = stage.state == .opening ? stage.card : cardOfApp() else { return }
        endLaunch()
        stage.hold(card)
        macHome?.isHidden = false
        macHome?.setCover(1)
        surface.isHidden = true
    }

    private func letAppGoHome(_ speed: CGVector) {
        guard switcher?.isShown == true else {
            switcher?.letGo()
            switcher?.cancel()
            return goHome(hand: speed)
        }
        leaveDeck(hand: speed)
    }

    private func letGoIntoDeck() {
        guard let switcher else { return }
        switcher.letGo()
        if switcher.isShown {
            // The phone sees another app in front than the window does.
            if stage?.state == .held { stage?.clear() }
        } else {
            showDeck()
        }
    }

    private func letAppGoBack(_ speed: CGVector) {
        guard let switcher else { return }
        if switcher.isShown {
            if switcher.isHeld { switcher.close(.back) }
            return
        }
        switcher.letGo()
        switcher.cancel()
        if homeScene == .home { macHome?.setCover(0, after: 0.3) } else { putAppBack(speed) }
    }

    private func putAppBack(_ speed: CGVector = .zero) {
        guard stage?.state == .held else { return }
        homeScene = .opening
        stage?.putBack(hand: speed)
        stage?.showLive()
    }

    // MARK: - The App Switcher

    func connectDeck() {
        guard let switcher else { return }
        switcher.takeCard = { [weak self] in
            guard let self, isMacHomeActive, homeScene != .home, let stage else { return nil }
            if stage.state == .empty { takeAppAlong() }
            endLaunch()
            return stage.release()
        }
        switcher.overStage = { [weak self] in self?.stage?.layer }
        switcher.look = { [weak self] card in
            guard let self else { return AppLook() }
            var look = look(nil, package: card.package, name: card.name, icon: card.icon)
            if let picture = card.image { look.last = picture }
            return look
        }
        switcher.openCard = { [weak self] card, isNew in
            guard let self, isMacHomeActive, let stage else { return false }
            stage.open(card)
            if isNew {
                openedApp = nil
                waitForApp(nil)
            } else {
                homeScene = .opening
                stage.showLive()
            }
            return true
        }
    }

    /// The button and Cmd-2.
    func toggleDeck() {
        guard let switcher else { return }
        if switcher.isShown { switcher.close(.back) } else { showDeck() }
    }

    private func showDeck() {
        // Without a connection nobody would answer.
        guard let switcher, status == .live || status == .weak else { return }
        forgetAway()
        macHome?.closeOverlays()
        if homeScene == .home { macHome?.setCover(1, after: 0.34) }
        switcher.present()
        overlay?.hidesStatus = true
    }

    /// Home, from the App Switcher.
    func leaveDeck(hand: CGVector = .zero) {
        guard let switcher else { return }
        let card = switcher.releaseFront()
        switcher.close(.home)
        if let card { goHome(card: card, hand: hand) } else { arriveFromDeck() }
    }

    private func arriveFromDeck() {
        homeScene = .home
        lastApp = nil
        macHome?.setCover(0, after: 0.3)
        showScene()
        focusPicture()
        showHome()
    }

    /// The cards are gone, or never came.
    func deckClosed() {
        guard isMacHomeActive else { return }
        overlay?.hidesStatus = false
        switch homeScene {
        case .home: macHome?.setCover(0, after: 0.3)
        // The phone sent no list.
        case .app where stage?.state == .held: putAppBack()
        case .app, .opening: break
        }
        focusPicture()
    }

    /// The user threw this app away.
    func deckEnded(_ package: String) {
        guard lastApp == package else { return }
        lastApp = nil
        if isMacHomeActive { homeScene = .home }
    }
}
