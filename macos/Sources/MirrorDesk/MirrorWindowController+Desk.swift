import AppKit
import Combine
import MirrorLink
import MirrorRenderer
import SwiftUI

/// Desk mode: a virtual display sized to the window, a Mac-drawn launcher and dock.
extension MirrorWindowController {
    /// Video area plus dock, then the launcher over the video.
    func buildDeskContent() {
        let content = chrome.picture
        surface.fillsView = true
        let dock = NSHostingView(rootView: DeskDockView(model: apps))
        let launcher = NSHostingView(rootView: DeskLauncherView(model: apps))
        let overview = NSHostingView(rootView: DeskOverviewView(model: apps))
        overview.isHidden = true
        dock.isHidden = isPhone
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
            dock.heightAnchor.constraint(equalToConstant: dockHeight),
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
        window.contentMinSize = chrome.edges.window(for: CGSize(width: ChromeLayout.minWidth, height: 360))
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
            if !shown { self?.focusPicture() }
        }
        overviewObserver = apps.$overview.sink { [weak self, weak overview] tasks in
            overview?.isHidden = tasks == nil
            if tasks != nil { self?.apps.launcherShown = false }
            if tasks == nil { self?.focusPicture() }
        }
    }

    /// 1100 x 688 points of video (16:10) or 70% of the screen, whichever is smaller.
    var deskPictureSize: CGSize {
        if isPhone { return DisplayScale.phonePicture(phoneSize, on: screenFrame.size) }
        // Phone-shaped, so the app picks its phone layout (420 dp wide).
        if soloApp != nil { return CGSize(width: 420, height: 760) }
        let width = min(1100, screenFrame.width * 0.7)
        return CGSize(width: width.rounded(), height: (width * 10 / 16).rounded() + dockHeight)
    }

    var dockHeight: CGFloat { isPhone || soloApp != nil ? 0 : DeskDockView.height }

    func sizeDeskWindow() {
        scale.zoom = isPhone ? deskPictureSize.width / phoneSize.width : 1
        window.setContentSize(chrome.edges.window(for: deskPictureSize))
    }

    /// Desk mode sized to the video area as it is now, so a reconnect keeps the window's shape.
    var currentMode: MirrorMode {
        guard isDesk else { return .panelOff }
        window.contentView?.layoutSubtreeIfNeeded()
        let points = surface.bounds.size
        guard points.width > 0, points.height > 0 else { return mode }
        let display = scale.display(for: points)
        return .desk(width: Int(display.width), height: Int(display.height), dpi: Int(display.dpi))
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
        if !isMacHomeActive { switcher?.model.close() }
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
        // The dock stays in reach beside the switcher, which would cover the app.
        switcher?.model.close()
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
            if isMacHomeActive {
                macHomePressed()
                return true
            }
            lastApp = nil
            if isMain { leaveForHome() }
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

    /// The picture for a new size takes about 400 ms. After this the phone will not send one.
    private static let pictureLimit = DispatchTimeInterval.seconds(1)

    /// Gives the virtual display the new size once the user has not dragged for 120 ms: each size
    /// starts the phone's encoder again. Until its picture comes, the last one fills the window.
    func deskWindowResized() {
        resizeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.sendDisplaySize() }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func sendDisplaySize() {
        macHome?.veilDown()
        guard case .desk(let width, let height, let dpi) = currentMode else { return }
        surface.fillsView = true
        turn.asked = CGSize(width: width, height: height)
        session.resize(ResizeDisplay(width: UInt16(width), height: UInt16(height), dpi: UInt16(dpi)))
        askForBars()
        surface.releasePicture(at: CGSize(width: width, height: height))
        let work = DispatchWorkItem { [weak self] in self?.surface.releasePicture() }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pictureLimit, execute: work)
    }
}
