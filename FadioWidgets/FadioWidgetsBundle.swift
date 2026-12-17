import SwiftUI
import WidgetKit

/// L'extension des widgets, de la Live Activity et des commandes du Centre de contrôle (agent « Surfaces »).
@main
struct FadioWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PlaceholderWidget()
    }
}

/// Provisoire : remplacé par les vrais widgets.
struct PlaceholderWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "fr.pixelprestige.fadio.placeholder", provider: PlaceholderProvider()) { _ in
            Text("shell.placeholder")
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("tab.today")
        .supportedFamilies([.systemSmall])
    }
}

struct PlaceholderProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}
