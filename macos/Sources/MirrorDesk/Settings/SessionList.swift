import SwiftUI

/// The newest sessions in the Phone tab, and all of them in a sheet.
struct SessionSection: View {
    static let shown = 3

    @ObservedObject var model: DockModel
    @State private var showsAll = false

    var body: some View {
        Section {
            if model.facts.sessions.isEmpty {
                Text(words("No sessions yet")).foregroundStyle(.secondary)
            } else {
                rows(model.facts.sessions.prefix(Self.shown))
                LabeledContent("") {
                    HStack {
                        if model.facts.sessions.count > Self.shown { Button(words("Show All...")) { showsAll = true } }
                        Button(words("Clear History")) { model.dock?.connector.clearHistory() }
                    }
                }
            }
        } header: {
            Text(words("Sessions"))
        } footer: {
            SettingsNote(words("When this Mac showed the phone. Mirror keeps the last \(SessionHistory.limit) on this Mac, without the names of apps."))
        }
        .sheet(isPresented: $showsAll) {
            VStack(spacing: 0) {
                Form { Section { rows(model.facts.sessions[...]) } header: { Text(words("Sessions")) } }.formStyle(.grouped)
                HStack {
                    Spacer()
                    Button(words("Done")) { showsAll = false }.keyboardShortcut(.defaultAction)
                }
                .padding()
            }
            .frame(width: 420, height: 440)
        }
    }

    private func rows(_ sessions: ArraySlice<SavedSession>) -> some View {
        ForEach(Array(sessions.enumerated()), id: \.offset) { index, session in
            LabeledContent(session.start.formatted(date: .abbreviated, time: .shortened),
                           value: session.length(isRunning: index == 0 && model.facts.isInSession))
        }
    }
}

extension SavedSession {
    /// How long it was, for the user.
    func length(isRunning: Bool) -> String {
        if isRunning { return words("Now") }
        guard let end else { return words("End unknown") }
        let seconds = Int(end.timeIntervalSince(start))
        guard seconds >= 60 else { return words("Under a minute") }
        return Duration.seconds(seconds / 60 * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
