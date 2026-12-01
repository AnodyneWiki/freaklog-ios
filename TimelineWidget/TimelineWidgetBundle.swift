import SwiftUI
import WidgetKit

@main
struct TimelineWidgetBundle: WidgetBundle {
    var body: some Widget {
        TimelineWidgetLiveActivity()
        ContinueJournalWidget()
    }
}

private struct ContinueJournalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ContinueJournal", provider: LauncherProvider()) { _ in
            Group {
                if #available(iOSApplicationExtension 17, *) {
                    launcher.containerBackground(.fill.tertiary, for: .widget)
                } else {
                    launcher
                }
            }
            .widgetURL(continueJournalURL)
        }
        .configurationDisplayName("Continue Journal")
        .description("Open your latest active experience.")
        .supportedFamilies([.systemSmall])
    }

    private var launcher: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "book.closed")
                .font(.title2)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            Text("Continue Journal")
                .font(.headline)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct LauncherProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
    }

    func placeholder(in context: Context) -> Entry { Entry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}
