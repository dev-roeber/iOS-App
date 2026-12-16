import CoreTransferable
import Foundation
import LH2GPXCore
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml)
}

/// Eine fertige GPX-Datei zum Teilen.
struct GPXFile: Transferable, Sendable {
    let fileName: String
    let url: URL
    let policy: ExportPolicy
    let skippedTracks: Int

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .gpx) { file in
            guard try ExportPolicy.load() == file.policy,
                  FileManager.default.fileExists(atPath: file.url.path) else {
                throw CocoaError(.fileReadNoPermission)
            }
            return SentTransferredFile(file.url, allowAccessingOriginalFile: false)
        }.suggestedFileName { $0.fileName }
    }
}

enum GPXExport {
    static func clearTemporaryFiles() throws {
        let directory = URL.cachesDirectory.appending(path:"GPX-Temporary",directoryHint:.isDirectory)
        if FileManager.default.fileExists(atPath:directory.path) { try FileManager.default.removeItem(at:directory) }
    }

    @concurrent
    static func file(container: ModelContainer, ids: Set<PersistentIdentifier>, range: ClosedRange<Date>,
                     policy: ExportPolicy, name: String) async throws -> GPXFile {
        let directory = URL.cachesDirectory.appending(path: "GPX-Temporary", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Remove abandoned files only, not a recently presented share.
        for old in (try? FileManager.default.contentsOfDirectory(at:directory, includingPropertiesForKeys:[.contentModificationDateKey])) ?? [] {
            if let date = try? old.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
               date < .now.addingTimeInterval(-86400) { try? FileManager.default.removeItem(at:old) }
        }
        let url = directory.appending(path: UUID().uuidString + ".gpx")
        guard FileManager.default.createFile(atPath:url.path,contents:nil,attributes:[.protectionKey:FileProtectionType.complete]) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let handle = try FileHandle(forWritingTo:url)
            defer { try? handle.close() }
            var stream = try GPXWriter.Stream(handle:handle)
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let start = range.lowerBound, end = range.upperBound
            let descriptor = FetchDescriptor<Day>(predicate:#Predicate { $0.date >= start && $0.date <= end },sortBy:[SortDescriptor(\Day.date)])
            var count = 0
            var skippedTracks = 0
            if !policy.active {
                try context.enumerate(descriptor,batchSize:32) { day in
                    try Task.checkCancellation()
                    guard ids.contains(day.persistentModelID) else { return }
                    for visit in day.visits ?? [] {
                        let point = TrackPoint(latitude:visit.latitude,longitude:visit.longitude,timestamp:visit.startDate)
                        guard point.isValid else { continue }
                        try stream.append(waypoints:[GPXWaypoint(name:visit.name,point:point)])
                        count += 1
                    }
                }
            }
            try context.enumerate(descriptor,batchSize:32) { day in
                try Task.checkCancellation()
                guard ids.contains(day.persistentModelID) else { return }
                for track in day.displayTracks.sorted(by:{ ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }) {
                    try Task.checkCancellation()
                    guard let blob = track.pointData,let points = try? PointCodec.decode(blob) else {
                        skippedTracks += 1; continue
                    }
                    let pieces = policy.active ? ExportMask.segments(points,zones:policy.zones,endpoints:policy.endpoints) : [GPXTrack(name:track.name,points:points)]
                    for piece in pieces where piece.points.contains(where: \.isValid) {
                        try stream.append(tracks:[piece]); count += 1
                    }
                }
            }
            guard count > 0 else { throw CocoaError(.fileWriteUnknown) }
            try stream.finish()
            return GPXFile(fileName:policy.active ? "LH2GPX.gpx" : name,url:url,policy:policy,skippedTracks:skippedTracks)
        } catch { try? FileManager.default.removeItem(at:url); throw error }
    }

    static func fileName(for days: [Day]) -> String {
        let dates = days.map(\.date).sorted()
        guard let first = dates.first, let last = dates.last else { return "LH2GPX.gpx" }
        let format = Date.ISO8601FormatStyle().year().month().day()
        if first == last { return "LH2GPX \(first.formatted(format)).gpx" }
        let from = first.formatted(format), to = last.formatted(format)
        return String(localized: "LH2GPX \(from) bis \(to).gpx")
    }
}
