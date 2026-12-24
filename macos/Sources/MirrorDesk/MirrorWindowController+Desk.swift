import AppKit
import Combine
import MirrorRenderer
import SwiftUI

/// Desk mode: a virtual display sized to the window, a Mac-drawn launcher and dock.
extension MirrorWindowController {
    /// Video area plus dock, then the launcher over the video.
    func buildDeskContent() {
        let content = NSView()
        let dock = NSHostingView(rootView: DeskDockView(model: apps))
        let launcher = NSHostingView(rootView: DeskLauncherView(model: apps))
        let overview = NSHostingView(rootView: DeskOverviewView(model: apps))
        overview.isHidden = true
        for view in [surface, dock, launcher, overview] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            surface.topAnchor.constraint(equalTo: content.topAnchor),
            surface.bottomAnchor.constraint(equalTo: dock.topAnchor),
            dock.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            dock.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            dock.heightAnchor.constraint(equalToConstant: DeskDockView.height),
            launcher.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            launcher.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            launcher.topAnchor.constraint(equalTo: surface.topAnchor),
            launcher.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
            overview.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            overview.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            overview.topAnchor.constraint(equalTo: surface.topAnchor),
            overview.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
        ])
        addSwitcher(to: content)
        window.contentView = content
        window.contentMinSize = NSSize(width: 480, height: 360)
        addStatusLabel(over: content)
        apps.open = { [weak self] in self?.open($0) }
        apps.openWindow = { [weak self] in self?.onOpenAppWindow?($0) }
        apps.closeTask = { [weak self] task in
            guard let self else { return }
            self.runAdb(DeskTasks.removeArguments(serial: self.phone.serial, taskId: task.id))
        }
        apps.launcherShown = !usesHome
        launcherObserver = apps.$launcherShown.sink { [weak self, weak launcher] shown in
            launcher?.isHidden = !shown
            if shown {
                self?.apps.overview = nil
                self?.switcher?.model.close()
            }
            // Mirror Home needs no list, so it is loaded for the first look at this launcher.
            if shown, self?.displayID != nil { self?.loadApps() }
            if !shown, let self { self.window.makeFirstResponder(self.surface) }
        }
        overviewObserver = apps.$overview.sink { [weak self, weak overview] tasks in
            overview?.isHidden = tasks == nil
            if tasks != nil { self?.apps.launcherShown = false }
            if tasks == nil, let self { self.window.makeFirstResponder(self.surface) }
        }
    }

    /// 1100 x 688 points of video (16:10) or 70% of the screen, whichever is smaller.
    func sizeDeskWindow() {
        if soloApp != nil {
            // Phone-shaped, so the app picks its phone layout (420 dp wide).
            window.setContentSize(NSSize(width: 420, height: 760))
            return
        }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let width = min(1100, screen.width * 0.7)
        let video = CGSize(width: width.rounded(), height: (width * 10 / 16).rounded())
        window.setContentSize(NSSize(width: video.width, height: video.height + DeskDockView.height))
    }

    /// Desk mode sized to the video area as it is now, so a reconnect keeps the window's shape.
    var currentMode: MirrorMode {
        guard isDesk else { return .panelOff }
        window.contentView?.layoutSubtreeIfNeeded()
        let points = surface.bounds.size
        guard points.width > 0, points.height > 0 else { return mode }
        let px = MirrorMode.deskPixels(forPoints: points)
        return .desk(width: px.width, height: px.height, dpi: MirrorMode.deskDpi)
    }

    func deskSessionStarted() {
        guard soloApp == nil else { return }
        if usesHome {
            if lastApp == nil { showHome() }
            return
        }
        loadApps()
        // A reconnect reopened the last app (`initialPackage`); otherwise the display shows
        // only wallpaper while the phone is locked, so start on the launcher.
        if lastApp == nil { apps.launcherShown = true }
    }

    /// Brings Mirror Home to the front, and takes the Mac's own screens away from over it.
    func showHome() {
        apps.launcherShown = false
        apps.overview = nil
        switcher?.model.close()
        session.openHome()
    }

    /// Mirror Home did not open: the Mac's launcher takes its place until the next session.
    func homeIsMissing(_ reason: String) {
        guard usesHome else { return }
        usesHome = false
        onStatus?(reason)
        showMacHome()
    }

    private func showMacHome() {
        lastApp = nil
        apps.launcherShown = true
        if let displayID { runAdb(PhoneApps.homeArguments(serial: phone.serial, displayId: displayID)) }
    }

    /// Does nothing when the list is here or on its way.
    func loadApps() {
        guard apps.apps == nil, !loadingApps else { return }
        loadingApps = true
        let (adb, serial, server, listApps) = (self.adb, phone.serial, serverPath, self.listApps)
        Task {
            defer { loadingApps = false }
            do {
                apps.setApps(try await listApps(adb, serial, server))
            } catch {
                apps.setApps([])
                onStatus?("Could not list phone apps: \(error)")
            }
        }
    }

    func open(_ app: PhoneApp) {
        lastApp = app.package
        // START_APP opens the app on this session's display, or brings its task to the front.
        session.sendControl(ScrcpyControlEncoder.startApp(packageName: app.package))
    }

    /// Returns true when desk mode handled the button itself.
    func deskHandles(_ button: NavigationButtons.Button) -> Bool {
        switch NavigationButtons.deskAction(button, soloApp: soloApp != nil) {
        case .ignore:
            return true
        case .home:
            // The Home key is dropped while the phone is locked: open Mirror Home, or start the
            // desktop home (which sends the current app to the background) and show the Mac
            // launcher over it.
            guard usesHome else {
                showMacHome()
                return true
            }
            lastApp = nil
            showHome()
            return true
        case .launcher:
            apps.launcherShown.toggle()
            return true
        case .overview:
            toggleSwitcher()
            return true
        case .sendKey:
            return false
        }
    }

    /// Lists the apps open on this desk's display and shows them as cards.
    func showOverview() {
        guard let displayID else { return }
        let (adb, serial) = (self.adb, phone.serial)
        Task {
            let out = try? await ProcessCommandRunner().run(adb, DeskTasks.listArguments(serial: serial))
            apps.overview = DeskTasks.parse(out?.stdout ?? "", displayId: displayID)
        }
    }

    /// Resizes the virtual display to the new video area once the user stops dragging for
    /// 150 ms. The server debounces too, but each resize restarts the encoder.
    func deskWindowResized() {
        resizeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, case .desk(let w, let h, _) = self.currentMode else { return }
            self.session.sendControl(ScrcpyControlEncoder.resizeDisplay(width: w, height: h))
        }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }
}
