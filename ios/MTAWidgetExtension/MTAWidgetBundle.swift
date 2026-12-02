import SwiftUI
import WidgetKit

struct MTASubwayBoardWidget: Widget {
    let kind = "MTASubwayBoardWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: SubwayBoardConfigurationIntent.self,
            provider: SubwayTimelineProvider()
        ) { entry in
            SubwayWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("MTA Subway Board")
        .description("Live NYC subway countdowns with in-place refresh, direction toggle, and multi-line paging.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct MTAWidgetBundle: WidgetBundle {
    var body: some Widget {
        MTASubwayBoardWidget()
        MTASubwayLiveActivity()
    }
}
