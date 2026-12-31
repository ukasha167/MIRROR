import Foundation
import MirrorRenderer

/// Starts sessions and shows how the running one does. Nothing here closes or resizes the window.
extension MirrorWindowController {
    /// The controller found the phone. Starts a session when the stream is down or the phone
    /// moved to another transport (USB plugged in: switch to the faster cable).
    public func use(_ endpoint: PhoneEndpoint) {
        guard !closing else { return }
        if session.followsPhone {
            // Only for the commands that still go over adb.
            phone = endpoint
            return
        }
        guard endpoint.serial != phone.serial || status == .lost else { return }
        phone = endpoint
        startSession()
    }

    /// The phone answers again. Starts a session when the last one ended.
    public func restartIfLost() {
        guard !closing, status == .lost, mayStart() else { return }
        startSession()
    }

    func startSession() {
        retryTask?.cancel()
        retryTask = nil
        firstPicture?.wait()
        status = .connecting(phone.transport)
        displayID = nil
        displayIsNew = false
        surface.forgetText()
        isVideoPaused = false
        usesHome = soloApp == nil && session.hasHome
        lacksTasks = false
        if isMain { forgetScreen() }
        startMacHome(reopens: isDesk ? lastApp : nil)
        turnUpright()
        surface.fillsView = isDesk
        startMode = currentMode
        turn.asked = displaySize ?? .zero
        let config = NativeMirrorConfig(mode: startMode, serverPath: serverPath, transport: phone.transport,
                                        soloApp: soloApp != nil)
        let (session, phone, reopen) = (self.session, self.phone, isDesk ? lastApp : nil)
        Task {
            guard !closing else { return }
            do {
                try await session.start(config, on: phone, app: reopen)
                // The window may close before the session hears of its start.
                if closing { session.stop() }
            } catch {
                lost("\(error)")
            }
        }
        if config.turnsPanelOff { watchPowerKey() }
    }

    func received(_ event: WindowSessionEvent) {
        guard !closing else { return }
        switch event {
        case .size(let size):
            videoSizeChanged(size)
        case .display(let id):
            if let displayID, displayID != id {
                displayIsNew = true
                switcher?.model.close()
            }
            displayID = id
        case .live:
            live()
        case .weak:
            if status == .live { status = .weak }
        case .reconnecting:
            if status == .live || status == .weak { status = .reconnecting }
        case .noHome(let reason):
            homeIsMissing(reason)
        case .task(let answer):
            switcher?.model.received(answer)
        case .noTasks:
            tasksAreMissing()
        case .screen(let news):
            received(news)
        case .noBars:
            barsAreMissing()
        case .noQuickSettings:
            quickSettingsUnsupported()
        case .app(let answer):
            homeCatalog?.received(answer)
        case .noApps:
            macHomeIsMissing()
        case .note(let text):
            onStatus?(text)
        case .stoppedOnPhone:
            onStoppedOnPhone?()
        case .ended(let reason):
            lost(reason)
        }
    }

    private func live() {
        let old = status
        status = .live
        switch old {
        case .live, .weak: break
        case .reconnecting: catchUp()
        case .connecting, .lost: sessionStarted()
        }
    }

    private func sessionStarted() {
        coverChanged()
        if mode == .panelOff, panelOffWanted {
            session.sendControl(ScrcpyControlEncoder.setDisplayPower(on: false))
        }
        guard isDesk else { return }
        // The user may have changed the size before there was a session to tell.
        if currentMode != startMode { sendDisplaySize() } else { askForBars() }
        if isMacHomeActive { homeCatalog?.sync() }
        askForWallpaper()
        deskSessionStarted()
    }

    /// Repeats what the phone missed while it was away.
    private func catchUp() {
        guard isDesk else { return }
        // What the phone said meanwhile is lost.
        homeCatalog?.sessionReset()
        if isMacHomeActive { homeCatalog?.sync() }
        askForWallpaper()
        if displayIsNew { turnUpright() }
        // First: a new display has the size of the window's start, and an app opens on it next.
        sendDisplaySize()
        if displayIsNew {
            if let lastApp {
                session.sendControl(ScrcpyControlEncoder.startApp(packageName: lastApp))
            } else if usesHome {
                showHome()
            }
        }
        displayIsNew = false
    }

    /// Keeps the window and tries again every 3 s until a session starts or the window closes.
    /// For a session that follows the phone the owner knows when it is back, so one try is enough.
    private func lost(_ reason: String) {
        guard !closing, status != .lost else { return }
        // Give adb a second to drop the dead transport. A start that failed waits longer.
        let pause: Duration = if session.followsPhone, case .connecting = status { .seconds(3) } else { .seconds(1) }
        let once = session.followsPhone
        status = .lost
        // No keys go to a password field any more.
        surface.forgetText()
        switcher?.model.close()
        stopWatchingPowerKey()
        session.stop()
        onStatus?("Mirror lost the phone: \(reason)")
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            while !Task.isCancelled {
                self?.onLost?()
                if once { return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}
