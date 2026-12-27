import SwiftUI
import WidgetKit

/// Shared snapshot schema matching `MirrorDesk.WidgetSnapshot`.
private struct BatteryWidgetSnapshot: Codable {
    var phoneName: String?
    var state: String
    var battery: Int?
    var isCharging: Bool
    var batteryIsOld: Bool?
    var nowPlayingTitle: String?
    var nowPlayingArtist: String?
    var isPlaying: Bool
    var liveUpdateTitle: String?
    var liveUpdateStatus: String?
    var updatedAt: Date

    static func load() -> BatteryWidgetSnapshot {
        // The sandbox has a home of its own. The entitlement opens this one file in the user's real home.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        let url = URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Mirror/Phone/widget-state.json")
        if let data = try? Data(contentsOf: url),
           data.count <= 65_536,
           let decoded = try? JSONDecoder().decode(BatteryWidgetSnapshot.self, from: data) {
            return decoded
        }
        return BatteryWidgetSnapshot(
            phoneName: nil, state: "Not connected", battery: nil, isCharging: false,
            nowPlayingTitle: nil, nowPlayingArtist: nil, isPlaying: false,
            liveUpdateTitle: nil, liveUpdateStatus: nil, updatedAt: Date()
        )
    }
}

private struct MirrorBatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: BatteryWidgetSnapshot
}

private struct MirrorBatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> MirrorBatteryEntry {
        MirrorBatteryEntry(
            date: Date(),
            snapshot: BatteryWidgetSnapshot(
                phoneName: "Pixel 7 Pro", state: "Connected", battery: 84, isCharging: true,
                nowPlayingTitle: "Midnight City", nowPlayingArtist: "M83", isPlaying: true,
                liveUpdateTitle: nil, liveUpdateStatus: nil, updatedAt: Date()
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (MirrorBatteryEntry) -> Void) {
        completion(MirrorBatteryEntry(date: Date(), snapshot: .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MirrorBatteryEntry>) -> Void) {
        let now = Date()
        let entry = MirrorBatteryEntry(date: now, snapshot: .load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

private struct MirrorBatteryWidgetView: View {
    let entry: MirrorBatteryEntry
    @Environment(\.widgetFamily) private var family

    private var battery: Int { min(max(entry.snapshot.battery ?? 0, 0), 100) }
    private var hasBattery: Bool { entry.snapshot.battery != nil }
    private var ringColor: Color {
        guard hasBattery, entry.snapshot.batteryIsOld != true else { return .secondary }
        if entry.snapshot.isCharging { return .green }
        if battery <= 20 { return .red }
        return .green
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumLayout
            } else {
                smallLayout
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                batteryRing(size: 56)
                Spacer()
                Image(systemName: "smartphone")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.phoneName ?? "Mirror")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(entry.snapshot.state.isEmpty ? "Not connected" : entry.snapshot.state)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(2)
    }

    private var mediumLayout: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                batteryRing(size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.snapshot.phoneName ?? "Mirror")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(entry.snapshot.state.isEmpty ? "Not connected" : entry.snapshot.state)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                if let liveTitle = entry.snapshot.liveUpdateTitle, !liveTitle.isEmpty {
                    infoTile(
                        symbol: "bolt.horizontal.circle.fill",
                        tint: .blue,
                        title: liveTitle,
                        subtitle: entry.snapshot.liveUpdateStatus ?? ""
                    )
                } else if let track = entry.snapshot.nowPlayingTitle, !track.isEmpty {
                    infoTile(
                        symbol: entry.snapshot.isPlaying ? "music.note" : "pause.circle.fill",
                        tint: .pink,
                        title: track,
                        subtitle: entry.snapshot.nowPlayingArtist ?? ""
                    )
                } else {
                    infoTile(
                        symbol: "smartphone",
                        tint: .accentColor,
                        title: entry.snapshot.phoneName ?? "Mirror",
                        subtitle: hasBattery ? "\(battery)%" : "Open Mirror to sync"
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(4)
    }

    private func batteryRing(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.14), lineWidth: 6)
            if hasBattery {
                Circle()
                    .trim(from: 0, to: CGFloat(battery) / 100.0)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            VStack(spacing: 0) {
                if entry.snapshot.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ringColor)
                }
                Text(hasBattery ? "\(battery)%" : "--")
                    .font(.system(size: size > 60 ? 15 : 13, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
    }

    private func infoTile(symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct MirrorBatteryWidget: Widget {
    let kind = "MirrorBatteryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MirrorBatteryProvider()) { entry in
            MirrorBatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("Phone Battery")
        .description("Shows your paired Android phone's battery level, connection state and live activity.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MirrorWidgetBundle: WidgetBundle {
    var body: some Widget {
        MirrorBatteryWidget()
    }
}
