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

    init(model: TrackerModel, sync: SyncModel) {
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
            guard !Task.isCancelled else { return }
            let year = WidgetSnapshot.year(Calendar.current.component(.year, from: Date()), from: sync.statsByYear)
            var next = WidgetSnapshot(updated: written?.updated ?? .distantPast, days: sums.days, latest: sums.latest,
                                      year: year.0, total: year.total, miles: sync.usesMiles, paired: sync.paired)
            if model.tracking, let start = model.sessionStart {
                next.recording = .init(startedAt: start, distance: model.sessionDistanceMetres, points: model.acceptedThisSession,
                                       live: model.liveSince != nil, profile: model.profile.title,
                                       pausedAt: model.pausedAt, pausedSeconds: model.pausedSeconds)
            }
            guard next != written else { return }
            next.updated = Date()
            do { try next.save() } catch { return }
            written = next
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
