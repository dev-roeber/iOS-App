import Combine
import Foundation
import WidgetKit

/// Keeps the widgets up to date: after a start or stop, after an abgleich and now and then while recording.
@MainActor
final class WidgetBridge {
    private let model: TrackerModel
    private let sync: SyncModel
    private let feed = WidgetFeed()
    private var watching: Set<AnyCancellable> = []
    private var written: WidgetSnapshot?
    private var task: Task<Void, Never>?

    private let notices: NoticeCenter
    private var memories: (key: String, list: [WidgetSnapshot.Memory])?

    init(model: TrackerModel, sync: SyncModel, notices: NoticeCenter) {
        self.notices = notices
        self.model = model
        self.sync = sync
        let changes: [AnyPublisher<Void, Never>] = [
            model.$tracking.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$liveSince.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$pausedAt.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            sync.$revision.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            sync.$statsByYear.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            // iOS grants a widget only some dozens of updates a day.
            model.$meter.map { _ in }.throttle(for: .seconds(900), scheduler: DispatchQueue.main, latest: true).eraseToAnyPublisher()
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self] in Task { @MainActor in self?.refresh() } }
            .store(in: &watching)
    }

    func refresh() {
        // Without the app group (unsigned build) there is nowhere to write to.
        guard WidgetSnapshot.url != nil, let store = sync.store else { return }
        task?.cancel()
        task = Task {
            let sums = await feed.collect(from: store, excluding: model.recordingID,
                                          since: model.tracking ? model.sessionStart : nil)
            let memories = await nextMemories()
            guard !Task.isCancelled else { return }
            let year = WidgetSnapshot.year(Calendar.current.component(.year, from: Date()), from: sync.statsByYear)
            var next = WidgetSnapshot(updated: written?.updated ?? .distantPast, days: sums.days, latest: sums.latest,
                                      year: year.0, total: year.total, miles: sync.usesMiles, paired: sync.paired)
            next.goalWeek = sync.goal(Goals.week)
            next.goalMonth = sync.goal(Goals.month)
            next.memories = memories
            if model.tracking, let start = model.sessionStart {
                next.recording = .init(startedAt: start, distance: model.sessionDistanceMetres, points: model.acceptedThisSession,
                                       live: model.liveSince != nil, profile: model.profile.title,
                                       pausedAt: model.pausedAt, pausedSeconds: model.pausedSeconds,
                                       shape: RouteShape.make(model.sessionPoints.map { ($0.latitude, $0.longitude) }))
            }
            guard next != written else { return }
            next.updated = Date()
            do { try next.save() } catch { return }
            written = next
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// For a week ahead, so that the widget is right without the app being opened.
    private func nextMemories() async -> [WidgetSnapshot.Memory] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        let key = "\(today) \(sync.dataKey)"
        if let memories, memories.key == key { return memories.list }
        var list: [WidgetSnapshot.Memory] = []
        for ahead in 0..<7 {
            guard !Task.isCancelled, let day = calendar.date(byAdding: .day, value: ahead, to: today) else { return [] }
            if let best = await notices.memories(on: day).max(by: { $0.sum.metres < $1.sum.metres }) {
                list.append(.init(on: day, day: best.day, years: best.years, metres: best.sum.metres))
            }
        }
        guard !Task.isCancelled else { return [] }
        memories = (key, list)
        return list
    }
}
