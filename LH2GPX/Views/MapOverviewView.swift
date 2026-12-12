import SwiftData
import SwiftUI

/// Alle Wege der letzten 30 erfassten Tage auf einer Karte.
struct MapOverviewView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]

    var body: some View {
        let recent = days.prefix(30)
        DayMap(
            tracks: recent.flatMap { $0.tracks ?? [] },
            visits: recent.flatMap { $0.visits ?? [] }
        )
    }
}
