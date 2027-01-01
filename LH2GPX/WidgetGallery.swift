#if DEBUG
import SwiftUI
import WidgetKit

/// All widgets on one page with example data, photographed by scripts/simulator-widgets.sh.
struct WidgetGallery: View {
    private let idle = WidgetMoment(date: Date(), data: .example())
    private let running: WidgetMoment = {
        var data = WidgetSnapshot.example()
        data.recording = .init(startedAt: Date().addingTimeInterval(-4210), distance: 6840, points: 842, live: true, profile: "Sport", shape: data.latest?.shape)
        return WidgetMoment(date: Date(), data: data)
    }()
    private let empty = WidgetMoment(date: Date(), data: nil)
    private var page: Int { UserDefaults.standard.integer(forKey: "page") }

    private func state(live: Bool, finished: Bool = false, paused: Bool = false) -> RecordingAttributes.ContentState {
        .init(distance: 12_840, points: 842, ascent: 214, speed: 5.4, altitude: 712, live: live, waiting: 0, profile: "Sport",
              route: WidgetSnapshot.example().latest!.shape, finished: finished ? Date() : nil,
              pausedAt: paused ? Date().addingTimeInterval(-300) : nil, lastSplit: 312)
    }

    private func box(_ width: CGFloat, _ height: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(14).frame(width: width, height: height)
            .background(WidgetStyle.night, in: RoundedRectangle(cornerRadius: 22))
    }
    private func lock(_ width: CGFloat, _ height: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: width, height: height).padding(4).foregroundStyle(.white)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                switch page {
                case 0:
                    HStack { box(158, 158) { RecordingWidgetView(moment: idle, family: .systemSmall) }
                        box(158, 158) { RecordingWidgetView(moment: running, family: .systemSmall) } }
                    box(338, 158) { RecordingWidgetView(moment: idle, family: .systemMedium) }
                    box(338, 158) { RecordingWidgetView(moment: running, family: .systemMedium) }
                    HStack { box(158, 158) { RouteWidgetView(moment: idle, family: .systemSmall) }
                        box(158, 158) { RouteWidgetView(moment: empty, family: .systemSmall) } }
                case 1:
                    HStack { box(158, 158) { DistanceWidgetView(moment: idle, family: .systemSmall) }
                        box(158, 158) { DistanceWidgetView(moment: empty, family: .systemSmall, period: .year) } }
                    box(338, 158) { DistanceWidgetView(moment: idle, family: .systemMedium, period: .month) }
                    box(338, 354) { DistanceWidgetView(moment: idle, family: .systemLarge, period: .year) }
                case 3:
                    HStack { box(158, 158) { GoalsWidgetView(moment: idle, family: .systemSmall) }
                        box(158, 158) { MemoryWidgetView(moment: idle, family: .systemSmall) } }
                    box(338, 158) { GoalsWidgetView(moment: idle, family: .systemMedium) }
                    box(338, 158) { CalendarWidgetView(moment: idle, family: .systemMedium) }
                    HStack { box(158, 158) { CalendarWidgetView(moment: idle, family: .systemSmall) }
                        box(158, 158) { GoalsWidgetView(moment: empty, family: .systemSmall) } }
                    HStack { lock(160, 66) { GoalsWidgetView(moment: idle, family: .accessoryRectangular) }
                        lock(66, 66) { GoalsWidgetView(moment: idle, family: .accessoryCircular) } }
                default:
                    ForEach([0, 1, 2], id: \.self) { index in
                        ActivityCard(startedAt: Date().addingTimeInterval(-4210), state: state(live: index == 1, finished: index == 2, paused: index == 0))
                            .background(Color(red: 0.06, green: 0.22, blue: 0.17), in: RoundedRectangle(cornerRadius: 22))
                    }
                    IslandBottom(state: state(live: true)).padding().foregroundStyle(.white)
                        .background(.black, in: RoundedRectangle(cornerRadius: 44))
                    HStack { lock(160, 66) { RecordingWidgetView(moment: running, family: .accessoryRectangular) }
                        lock(160, 66) { DistanceWidgetView(moment: idle, family: .accessoryRectangular) } }
                    HStack { lock(66, 66) { RecordingWidgetView(moment: running, family: .accessoryCircular) }
                        lock(66, 66) { RecordingWidgetView(moment: idle, family: .accessoryCircular) }
                        lock(66, 66) { DistanceWidgetView(moment: idle, family: .accessoryCircular) }
                        ActivitySmall(startedAt: Date().addingTimeInterval(-4210), state: state(live: true)).frame(width: 150, height: 80)
                            .background(.black, in: RoundedRectangle(cornerRadius: 14)) }
                }
            }
            .padding(8)
        }
        .background(Color.gray.opacity(0.4))
    }
}
#endif
