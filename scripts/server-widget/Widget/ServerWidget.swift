import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let status: Status
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, status: Status(mode: .server, pluggedIn: true, battery: 100))
    }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, status: .current()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // server.py asks for a refresh after each change. This one only keeps the battery level fresh.
        let next = Date.now.addingTimeInterval(15 * 60)
        completion(Timeline(entries: [Entry(date: .now, status: .current())], policy: .after(next)))
    }
}

struct ServerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let status: Status

    private var tint: Color { status.mode == .server ? .green : .orange }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top) {
                Image(systemName: status.symbol).font(.title2).foregroundStyle(tint).widgetAccentable()
                Spacer()
                if family == .systemMedium { switchButton }
            }
            Spacer(minLength: 0)
            Text(status.title).font(.headline)
            Text(status.detail).font(.caption).foregroundStyle(.secondary)
            Label(status.power, systemImage: status.pluggedIn ? "powerplug.fill" : "battery.50")
                .font(.caption2)
                .foregroundStyle(status.needsAttention ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            if family == .systemSmall { switchButton.padding(.top, 4) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(.background, for: .widget)
        // A small widget is one single button, so a click anywhere on it switches.
        .widgetURL(family == .systemSmall ? status.mode.other.url : URL(string: "servermode://show"))
    }

    @ViewBuilder private var switchButton: some View {
        // macOS ignores links inside a small widget, where widgetURL does the job.
        if family == .systemSmall { switchLabel } else { Link(destination: status.mode.other.url) { switchLabel } }
    }

    private var switchLabel: some View {
        Label(status.switchLabel, systemImage: status.mode == .server ? "suitcase.fill" : "house.fill")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.quaternary, in: Capsule())
    }
}

@main
struct ServerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ServerMode", provider: Provider()) { ServerWidgetView(status: $0.status) }
            .configurationDisplayName("Server Mode")
            .description("Shows whether this Mac stays awake, and switches it for travel.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
