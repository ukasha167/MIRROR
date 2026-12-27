import SwiftUI

/// Over the black picture of an app that Android does not let Mirror show.
struct HiddenCard: View {
    let app: String
    let back: () -> Void
    let openOnPhone: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "eye.slash").font(.system(size: 30, weight: .medium)).accessibilityHidden(true)
            Text(words("\(app.isEmpty ? words("This app") : app) hides this screen")).font(.headline).multilineTextAlignment(.center)
            Text(words("Android shows it only on the phone itself.")).font(.callout).multilineTextAlignment(.center).opacity(0.8)
            HStack(spacing: 10) {
                Button(words("Back"), action: back)
                Button(words("Open on Phone"), action: openOnPhone)
            }
            .modifier(MainButton())
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: 300)
        .modifier(CardGlass())
        .padding(16)
        .environment(\.colorScheme, .dark)
    }
}

/// Over an app that asks for a fingerprint: Android shows the question on the phone's own screen only.
struct ConfirmCard: View {
    let app: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "touchid").font(.system(size: 34, weight: .medium)).accessibilityHidden(true)
            Text(words("Confirm on your phone")).font(.headline)
            Text(words("\(app.isEmpty ? words("This app") : app) asks for your fingerprint, face or PIN there."))
                .font(.callout).multilineTextAlignment(.center).opacity(0.8)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: 300)
        .modifier(CardGlass())
        .padding(16)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }
}

private struct CardGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 26))
        } else {
            content.background(.regularMaterial, in: .rect(cornerRadius: 26))
        }
    }
}
