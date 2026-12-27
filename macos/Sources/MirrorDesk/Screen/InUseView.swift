import AppKit
import SwiftUI

/// Over the whole picture: the app that was here is open on the phone's own screen now. It looks like what
/// iPhone Mirroring shows while the iPhone is in use: a blurred screen, an icon, a title, one sentence, one button.
final class InUseView: NSView {
    private let still = CALayer(), shade = CALayer()
    private let texts: NSHostingView<InUseTexts>
    let picture: CGImage?

    init(app: String, icon: CGImage?, iconCorner: CGFloat, phone: String, behind picture: CGImage?, useHere: @escaping () -> Void) {
        texts = NSHostingView(rootView: InUseTexts(app: app, icon: icon, iconCorner: iconCorner, phone: phone, useHere: useHere))
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        still.contents = picture
        still.contentsGravity = .resize
        still.backgroundColor = CGColor(gray: 0.12, alpha: 1)
        shade.backgroundColor = CGColor(gray: 0, alpha: 0.42)
        for each in [still, shade] { layer?.addSublayer(each) }
        addSubview(texts)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The picture under it is not for clicks now.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) }
    override func mouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    var content: InUseTexts { texts.rootView }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for each in [still, shade] { each.frame = bounds }
        CATransaction.commit()
        texts.frame = bounds
    }
}

struct InUseTexts: View {
    let app: String
    let icon: CGImage?
    let iconCorner: CGFloat
    let phone: String
    let useHere: () -> Void

    var title: String { words("\(app.isEmpty ? words("App") : app) in Use") }
    var text: String { words("It is open on \(phone) now. You can bring it back to this window.") }

    var body: some View {
        VStack(spacing: 0) {
            picture.padding(.bottom, 18)
            Text(title).font(.system(size: 20, weight: .semibold)).padding(.bottom, 6)
            Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75)).padding(.bottom, 20)
            Button(words("Use Here"), action: useHere).modifier(MainButton()).keyboardShortcut(.defaultAction)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .frame(maxWidth: 260)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }

    /// The app's own icon with a small phone at its corner.
    @ViewBuilder private var picture: some View {
        if let icon {
            Image(decorative: icon, scale: 1).resizable().interpolation(.high).frame(width: 68, height: 68)
                .clipShape(.rect(cornerRadius: 68 * iconCorner))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: Self.symbol).font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(.ultraThickMaterial, in: .circle)
                        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                        .offset(x: 7, y: 7)
                }
                .accessibilityHidden(true)
        } else {
            Image(systemName: Self.symbol).font(.system(size: 46, weight: .light)).accessibilityHidden(true)
        }
    }

    static let symbol = "smartphone"
}
