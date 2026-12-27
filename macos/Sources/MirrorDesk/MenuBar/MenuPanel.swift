import AppKit
import SwiftUI

/// The menu bar panel: the phone with its battery, what moves, the recent files, and the way to the window and the settings.
@MainActor
final class MenuPanel: NSViewController {
    static let width: CGFloat = 340
    private let dock: DockController
    private let files: RecentGrid
    private let close: () -> Void

    init(_ dock: DockController, close: @escaping () -> Void = {}) {
        (self.dock, self.close) = (dock, close)
        files = RecentGrid(dock.desk.share)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        dock.model.update()
        let top = NSHostingView(rootView: PanelTop(model: dock.model))
        let bottom = NSHostingView(rootView: PanelBottom(
            open: { [weak self] in self?.leave { $0.showWindow(from: .menuBar) } }, settings: { [weak self] in self?.leave { $0.showSettings() } }))
        for part in [top, bottom] as [NSView] { part.setContentCompressionResistancePriority(.required, for: .vertical) }
        top.safeAreaRegions = []
        bottom.safeAreaRegions = []
        let content = NSStackView(views: [top, files.view, bottom])
        content.orientation = .vertical
        content.spacing = 0
        NSLayoutConstraint.activate([content.widthAnchor.constraint(equalToConstant: Self.width), files.view.heightAnchor.constraint(equalToConstant: 276)]
            + content.arrangedSubviews.map { $0.widthAnchor.constraint(equalTo: content.widthAnchor) })
        view = content
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        files.isShown = true
        files.load()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        files.isShown = false
    }

    /// For the pictures of `mirror-window screens`.
    var grid: RecentGrid { files }

    private func leave(_ action: (DockController) -> Void) {
        close()
        action(dock)
    }
}

private struct PanelTop: View {
    @ObservedObject var model: DockModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.facts.phone ?? "Mirror").font(.headline).lineLimit(1)
                    Text(model.facts.state).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                if let battery = model.facts.battery { charge(battery) }
            }
            if let transfer = model.facts.transfer {
                HStack {
                    Text(transfer).font(.subheadline).monospacedDigit().lineLimit(2)
                    Spacer()
                    if model.facts.canStop { Button(words("Stop")) { model.dock?.desk.stopSending() }.controlSize(.small) }
                }
            }
            if let otp = model.facts.activeOTP, !otp.isExpired() {
                OTPPanelCard(event: otp) { model.dock?.desk.continuity.copyOTP(otp) }
            }
            if let playing = model.facts.nowPlaying {
                NowPlayingCard(item: playing) { model.dock?.desk.continuity.sendMedia($0) }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    private func charge(_ battery: Int) -> some View {
        HStack(spacing: 4) {
            Text("\(battery)%").monospacedDigit()
            Image(systemName: model.facts.isCharging ? "battery.100percent.bolt" : Self.symbol(battery))
        }
        .font(.subheadline)
        .foregroundStyle(battery <= 20 && !model.facts.isCharging ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words("Battery"))
        .accessibilityValue(model.facts.isCharging ? words("\(battery)%, charging") : "\(battery)%")
    }

    private static func symbol(_ battery: Int) -> String {
        "battery.\([0, 25, 50, 75, 100].min { abs($0 - battery) < abs($1 - battery) } ?? 100)percent"
    }
}

private struct PanelBottom: View {
    let open: () -> Void
    let settings: () -> Void

    var body: some View {
        HStack {
            Button(action: open) { Text(words("Show Phone")).frame(maxWidth: .infinity) }.keyboardShortcut(.defaultAction).modifier(PanelButton(isMain: true))
            Button(words("Settings"), systemImage: "gearshape", action: settings).labelStyle(.iconOnly).modifier(PanelButton(isMain: false)).buttonBorderShape(.circle).help(words("Settings"))
        }
        .controlSize(.extraLarge)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
}

private struct PanelButton: ViewModifier {
    let isMain: Bool

    func body(content: Content) -> some View {
        if isMain {
            content.buttonStyle(CapsuleButton())
        } else if #available(macOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// A wide button of macOS has small corners in a panel, whatever shape it is given.
private struct CapsuleButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.medium)).foregroundStyle(.white).frame(height: 34)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}
