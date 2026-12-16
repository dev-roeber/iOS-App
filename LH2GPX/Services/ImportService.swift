import Foundation
import CryptoKit
import LH2GPXCore
import SwiftData
import os
import Darwin

typealias ImportSummary = ImportCheckpoint.Counts

nonisolated struct ImportSnapshot: Sendable {
    enum Phase: Sendable { case preparing, extracting, scanning, validating, preview, saving, indexing, done, failed, cancelled }
    var phase:Phase = .preparing
    var files = 0
    var file = 0
    var filename = ""
    var bytes:Int64 = 0
    var totalBytes:Int64 = 0
    var entries = 0
    var skipped = 0
    var metadataEntries = 0
    var partialEntries = 0
    var invalidGPXPoints = 0
    var undatedGPXRecords = 0
    var recoveryCountsMayDiffer = false
    var preparedTracks = 0
    var preparedVisits = 0
    var preparedPoints = 0
    var stagedBytes:Int64 = 0
    var preparedDays = 0
    var validatedDays = 0
    var failedPhase:Phase?
    var activeBatch:Int?
    var isolatedPoints = 0
    var extremeTracks = 0
    var untimedTracks = 0
    var overallFraction = 0.0
    var summary = ImportSummary()
    var elapsed:Double = 0
    var rate:Double = 0
    var thermal = "nominal"
    var lowPower = false
    var availableMemory:UInt64?
    var recovery = false
    var memoryPaused = false
    var replace = false
    var savedDaysPerSecond:Double = 0
    var estimatedSaveSeconds:Double? {
        guard phase == .saving,summary.days>=3,savedDaysPerSecond>0 else { return nil }
        return Double(max(0,preparedDays-summary.days))/savedDaysPerSecond
    }
    var fraction:Double? {
        switch phase {
        case .preparing: totalBytes>0 ? min(1,Double(bytes)/Double(totalBytes)) : nil
        case .extracting,.scanning: totalBytes>0 ? min(1,Double(bytes)/Double(totalBytes)) : nil
        case .validating: preparedDays>0 ? Double(validatedDays)/Double(preparedDays) : nil
        case .saving: preparedDays>0 ? Double(summary.days)/Double(preparedDays) : nil
        case .preview,.indexing: nil
        case .done: 1
        case .failed,.cancelled: nil
        }
    }
}

/// One user-initiated worker. No SwiftData models cross the worker boundary.
nonisolated enum ImportService {
    enum Failure:Error { case noRecords, invalidFile, unsafeReplacement, unsupportedSize, tooManyFiles, recoveryPending, memoryPressure, duplicateDay }
    private struct DayResult:Sendable {
        var tracks = 0, visits = 0, points = 0, duplicates = 0, replaced = 0, similarVisits = 0
    }

    @concurrent
    static func run(urls:[URL],google:Bool,replace:Bool,container:ModelContainer,
                    approve:@escaping @Sendable () async throws -> Void,
                    report:@escaping @Sendable (ImportSnapshot)->Void) async throws -> ImportSummary {
        guard !urls.isEmpty,urls.count<=128 else { throw Failure.tooManyFiles }
        let base = try recoveryBase()
        guard try pendingFolder() == nil else { throw Failure.recoveryPending }
        ImportStaging.removeAbandoned(base:base)
        ImportStaging.removeAbandoned()
        let calendar = Calendar.current
        let staging = try ImportStaging(calendar:calendar,base:base)
        var retain = false
        defer { if !retain { staging.cleanup() } }
        var state = ImportSnapshot(files:urls.count)
        state.replace = replace
        let began = ContinuousClock.now
        var lastReport = began
        var lastBytes:Int64 = 0
        var lastPhase = state.phase
        var completedEntries = 0,completedSkipped = 0,completedMetadata = 0,completedPartial = 0
        var savingStarted:ContinuousClock.Instant?
        let fallbackDate = Date.now

        func publish(force:Bool = false) {
            let now = ContinuousClock.now
            let delta = lastReport.duration(to:now)
            let seconds = Double(delta.components.seconds)+Double(delta.components.attoseconds)/1e18
            guard force || seconds>=0.25 else { return }
            let duration = began.duration(to:now)
            state.elapsed = Double(duration.components.seconds)+Double(duration.components.attoseconds)/1e18
            if state.phase != lastPhase || state.bytes<lastBytes { state.rate = 0 }
            else if seconds>0 { state.rate = Double(state.bytes-lastBytes)/seconds }
            if let savingStarted,state.phase == .saving {
                let elapsed = savingStarted.duration(to:now)
                let seconds = Double(elapsed.components.seconds)+Double(elapsed.components.attoseconds)/1e18
                state.savedDaysPerSecond = seconds>0 ? Double(state.summary.days)/seconds : 0
            }
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: state.thermal = "nominal"
            case .fair: state.thermal = "fair"
            case .serious: state.thermal = "serious"
            case .critical: state.thermal = "critical"
            @unknown default: state.thermal = "unknown"
            }
            state.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            state.availableMemory = memoryHeadroom()
            state.stagedBytes = staging.totalBytes
            state.preparedDays = staging.dayCount
            let phase:ImportWorkProgress.Phase?
            switch state.phase {
            case .preparing: phase = .preparing
            case .extracting: phase = .extracting
            case .scanning: phase = .scanning
            case .validating: phase = .validating
            case .saving: phase = .saving
            case .preview: phase = nil
            case .indexing: phase = .indexing
            case .done: phase = .done
            case .failed,.cancelled: phase = nil
            }
            if let phase {
                state.overallFraction = max(state.overallFraction,ImportWorkProgress.fraction(phase:phase,file:state.file,files:state.files,phaseFraction:state.fraction))
            }
            report(state)
            lastReport = now; lastBytes = state.bytes; lastPhase = state.phase
        }
        func append(_ record:StagedImportRecord) throws {
            if (state.preparedTracks+state.preparedVisits).isMultiple(of:128),
               ImportResourcePolicy.shouldSuspend(availableBytes:memoryHeadroom()) { throw Failure.memoryPressure }
            try staging.append(record)
            if record.isTrack {
                state.preparedTracks += 1; state.preparedPoints += record.pointCount
                if record.pointCount == 1 { state.isolatedPoints += 1 }
                switch DashboardDistance.assess(meters:record.meters,start:record.start,end:record.end) {
                case .excluded: state.extremeTracks += 1
                case .unverified: state.untimedTracks += 1
                case .accepted: break
                }
            }
            else { state.preparedVisits += 1 }
            publish()
        }
        publish(force:true)
        do {
            for (i,url) in urls.enumerated() {
                try Task.checkCancellation()
                state.file = i+1
                state.filename = url.lastPathComponent
                state.bytes = 0; state.totalBytes = 0; state.phase = .preparing
                publish(force:true)
                let local = try snapshotFile(url,folder:staging.folder) { done,total in
                    state.bytes = done; state.totalBytes = total
                    publish()
                }
                defer { try? FileManager.default.removeItem(at:local) }
                if google {
                    guard ["json","zip"].contains(url.pathExtension.lowercased()) else { throw Failure.invalidFile }
                    try TimelineArchive.withJSON(at:local,temporaryDirectory:staging.folder,progress:{ done,total in
                        state.phase = .extracting; state.bytes = Int64(done); state.totalBytes = Int64(total)
                        publish()
                    }) { json in
                        state.phase = .scanning
                        state.bytes = 0; state.totalBytes = Int64((try? json.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)
                        publish(force:true)
                        _ = try GoogleTimelineParser.parse(fileAt:json,calendar:calendar,progress:{ scan in
                            state.bytes = Int64(scan.bytesRead); state.totalBytes = Int64(scan.totalBytes)
                            state.entries = completedEntries+scan.entries; state.skipped = completedSkipped+scan.skipped
                            state.metadataEntries = completedMetadata+scan.metadata
                            state.partialEntries = completedPartial+scan.partial
                            publish()
                        }) { record in
                            switch record {
                            case .visit(let v):
                                try append(StagedImportRecord(kind:.googleVisit,date:v.start,name:visitName(v.semanticType),
                                    latitude:v.latitude,longitude:v.longitude,start:v.start,end:v.end,placeID:v.placeID))
                            case .activity(let a):
                                try append(StagedImportRecord(kind:.googleTrack,date:a.start,name:ActivityName.display(for:a.type),
                                    points:[a.from,a.to],activity:a.type ?? "UNKNOWN",reportedMeters:a.distanceMeters))
                            case .path(let p):
                                var offset = 0
                                while offset<p.points.count {
                                    try Task.checkCancellation()
                                    let end = min(offset+20_000,p.points.count)
                                    let points = Array(p.points[offset..<end])
                                    try append(StagedImportRecord(kind:.googleTrack,date:p.start,name:String(localized:"Aufgezeichneter Verlauf"),points:points))
                                    if end == p.points.count { break }
                                    offset = end-1
                                }
                            }
                        }
                        state.bytes = state.totalBytes
                    }
                    completedEntries = state.entries; completedSkipped = state.skipped
                    completedMetadata = state.metadataEntries; completedPartial = state.partialEntries
                } else {
                    guard url.pathExtension.lowercased()=="gpx" else { throw Failure.invalidFile }
                    state.phase = .scanning
                    state.bytes = 0; state.totalBytes = 0
                    publish(force:true)
                    let fallback = url.deletingPathExtension().lastPathComponent
                    let diagnostics = try GPXParser.stream(fileAt:local,progress:{ done,total in
                        state.bytes = done; state.totalBytes = total
                        publish()
                    }) { record in
                        state.entries += 1
                        switch record {
                        case .track(let track):
                            let first = track.points.compactMap(\.timestamp).min()
                            if first == nil { state.undatedGPXRecords += 1 }
                            let date = first ?? fallbackDate
                            try append(StagedImportRecord(kind:.gpxTrack,date:date,name:track.name.isEmpty ? fallback : track.name,points:track.points))
                        case .waypoint(let w):
                            if w.point.timestamp == nil { state.undatedGPXRecords += 1 }
                            try append(StagedImportRecord(kind:.gpxWaypoint,date:w.point.timestamp ?? fallbackDate,name:w.name,
                                latitude:w.point.latitude,longitude:w.point.longitude,start:w.point.timestamp,end:nil,placeID:Visit.importedWaypointMarker))
                        }
                    }
                    state.invalidGPXPoints += diagnostics.invalidPoints
                }
                publish(force:true)
            }
            guard staging.dayCount>0 else { throw Failure.noRecords }
            // Never replace existing days if entire source entries were unreadable.
            if replace && (state.skipped > state.metadataEntries || state.partialEntries > 0) { throw Failure.unsafeReplacement }
            let batches = try staging.finish()
            state.phase = .validating; state.bytes = 0; state.totalBytes = 0
            publish(force:true)
            for batch in batches {
                state.activeBatch = state.validatedDays+1
                try Task.checkCancellation()
                try await resourceGate { paused in state.memoryPaused = paused; publish(force:true) }
                try autoreleasepool { try ImportStaging.validate(batch) }
                state.validatedDays += 1
                publish()
                if state.validatedDays.isMultiple(of:8) { await Task.yield() }
            }
            var checkpoint = ImportCheckpoint(files:state.files,tracks:state.preparedTracks,visits:state.preparedVisits,points:state.preparedPoints,skipped:state.skipped,batches:batches,metadataEntries:state.metadataEntries,partialEntries:state.partialEntries,undatedGPXRecords:state.undatedGPXRecords,invalidGPXPoints:state.invalidGPXPoints)
            state.activeBatch = nil
            state.phase = .preview
            publish(force:true)
            try await approve()
            try Task.checkCancellation()
            if !replace {
                checkpoint.approved = true
                try checkpoint.write(in:staging.folder)
                staging.retainForRecovery()
                retain = true
                state.recovery = true
            }
            state.phase = .saving; state.bytes = 0; state.totalBytes = 0
            savingStarted = .now
            publish(force:true)
            for batch in batches {
                state.activeBatch = state.summary.days+1
                try Task.checkCancellation()
                try await resourceGate { paused in state.memoryPaused = paused; publish(force:true) }
                // Explicitly yield CPU and memory between short-lived contexts.
                let saved = try autoreleasepool {
                    try commit(batch,replace:google && replace,container:container)
                }
                state.summary.days += 1
                state.summary.tracks += saved.tracks; state.summary.visits += saved.visits
                state.summary.points += saved.points; state.summary.duplicates += saved.duplicates
                state.summary.replaced += saved.replaced
                state.summary.similarVisits += saved.similarVisits
                if retain {
                    checkpoint.counts = state.summary
                    try checkpoint.write(in:staging.folder)
                }
                try ImportStaging.discard(batch)
                publish()
                if state.summary.days < state.preparedDays { try await resourceDelay() }
            }
            retain = false
            state.activeBatch = nil
            state.phase = .indexing
            publish(force:true)
            return state.summary
        } catch {
            if retain, var checkpoint = try? ImportCheckpoint.load(from:staging.folder) {
                checkpoint.paused = true
                try? checkpoint.write(in:staging.folder)
            }
            state.failedPhase = state.phase
            state.phase = error is CancellationError ? .cancelled : .failed
            publish(force:true)
            throw error
        }
    }

    static func recoveryBase() throws -> URL {
        var url = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("LH2GPX-Import-Recovery",isDirectory:true)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:url.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return url
    }
    static func pendingFolder() throws -> URL? {
        let base = try recoveryBase()
        let dirs = try FileManager.default.contentsOfDirectory(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        let candidates = dirs.filter { url in
            let name = url.lastPathComponent
            return name.hasPrefix("LH2GPX-Import-") && UUID(uuidString:String(name.dropFirst("LH2GPX-Import-".count))) != nil &&
                FileManager.default.fileExists(atPath:url.appendingPathComponent("checkpoint.json").path)
        }
        guard candidates.count<=1 else { throw ImportStaging.Failure.corrupt }
        if let folder = candidates.first {
            let info = try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory == true,info.isSymbolicLink != true else { throw ImportStaging.Failure.corrupt }
        }
        return candidates.first
    }
    @concurrent
    static func canAutoResume() async -> Bool {
        guard let job = try? pending() else { return false }
        return job.approved && !job.paused
    }
    static func pending() throws -> ImportCheckpoint? {
        guard let folder = try pendingFolder() else { return nil }
        return try ImportCheckpoint.load(from:folder)
    }
    static func discardRecovery() throws {
        let base = try recoveryBase()
        // Explicit discard can resolve multiple/corrupt manifests. Only our
        // UUID-named staging directories inside the dedicated base are touched.
        let children = try FileManager.default.contentsOfDirectory(at:base,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        for url in children {
            let prefix = "LH2GPX-Import-"
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix),UUID(uuidString:String(name.dropFirst(prefix.count))) != nil else { continue }
            let info = try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard info.isDirectory == true,info.isSymbolicLink != true else { throw ImportStaging.Failure.corrupt }
            try FileManager.default.removeItem(at:url)
        }
    }
    static func memoryHeadroom() -> UInt64? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return UInt64(os_proc_available_memory())
        #endif
    }
    private static func resourceDelay() async throws {
        try await Task.sleep(for:.milliseconds(ImportResourcePolicy.delayMilliseconds(availableBytes:memoryHeadroom(),
            lowPower:ProcessInfo.processInfo.isLowPowerModeEnabled,thermal:ProcessInfo.processInfo.thermalState.rawValue)))
    }
    private static func resourceGate(report:(Bool)->Void) async throws {
        var attempts = 0
        while ImportResourcePolicy.shouldSuspend(availableBytes:memoryHeadroom()) {
            try Task.checkCancellation()
            if attempts == 0 { report(true) }
            guard attempts<30 else { throw Failure.memoryPressure }
            attempts += 1
            try await Task.sleep(for:.seconds(1))
        }
        if attempts>0 { report(false) }
    }

    @concurrent
    static func resume(container:ModelContainer,report:@escaping @Sendable (ImportSnapshot)->Void) async throws -> ImportSummary {
        guard let folder = try pendingFolder() else { throw Failure.noRecords }
        var job = try ImportCheckpoint.load(from:folder)
        guard job.approved else { throw ImportStaging.Failure.corrupt }
        job.paused = false
        try job.write(in:folder)
        var state = ImportSnapshot(files:job.files)
        state.file = job.files; state.preparedDays = job.batches.count
        state.preparedTracks = job.tracks; state.preparedVisits = job.visits; state.preparedPoints = job.points
        state.skipped = job.skipped; state.summary = job.counts; state.recovery = true
        state.metadataEntries = job.metadataEntries ?? 0; state.partialEntries = job.partialEntries ?? 0
        state.undatedGPXRecords = job.undatedGPXRecords ?? 0; state.invalidGPXPoints = job.invalidGPXPoints ?? 0
        // A DB commit can survive a crash before its cursor advance. Exact
        // merge remains safe; historical inserted-vs-duplicate counts are not provable.
        state.recoveryCountsMayDiffer = true
        state.stagedBytes = job.batches.dropFirst(job.counts.days).reduce(0){ $0+$1.bytes }
        state.phase = .validating
        let began = ContinuousClock.now
        var last = began
        func publish(force:Bool = false) {
            let now = ContinuousClock.now
            guard force || last.duration(to:now) >= .milliseconds(250) else { return }
            let t = began.duration(to:now)
            state.elapsed = Double(t.components.seconds)+Double(t.components.attoseconds)/1e18
            state.availableMemory = memoryHeadroom()
            state.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            state.thermal = ["nominal","fair","serious","critical"][min(3,max(0,ProcessInfo.processInfo.thermalState.rawValue))]
            state.overallFraction = max(state.overallFraction,0.55+0.44*Double(state.summary.days)/Double(max(1,state.preparedDays)))
            report(state); last = now
        }
        do {
            let remaining = try job.batches.dropFirst(job.counts.days).map { try $0.resolve(in:folder) }
            state.validatedDays = job.counts.days
            publish(force:true)
            for batch in remaining {
                state.activeBatch = state.validatedDays+1
                try Task.checkCancellation()
                try await resourceGate { paused in state.memoryPaused = paused; publish(force:true) }
                try autoreleasepool { try ImportStaging.validate(batch) }
                state.validatedDays += 1
                publish()
                await Task.yield()
            }
            state.phase = .saving
            publish(force:true)
            for batch in remaining {
                state.activeBatch = state.summary.days+1
                try Task.checkCancellation()
                try await resourceGate { paused in state.memoryPaused = paused; publish(force:true) }
                let saved = try autoreleasepool { try commit(batch,replace:false,container:container) }
                state.summary.days += 1; state.summary.tracks += saved.tracks; state.summary.visits += saved.visits
                state.summary.points += saved.points; state.summary.duplicates += saved.duplicates
                state.summary.similarVisits += saved.similarVisits
                job.counts = state.summary
                try job.write(in:folder)
                try ImportStaging.discard(batch)
                publish()
                if state.summary.days<state.preparedDays { try await resourceDelay() }
            }
            try FileManager.default.removeItem(at:folder)
            state.activeBatch = nil
            state.phase = .indexing; state.overallFraction = 0.99
            publish(force:true)
            return state.summary
        } catch {
            if var persisted = try? ImportCheckpoint.load(from:folder) {
                persisted.paused = true
                try? persisted.write(in:folder)
            }
            state.failedPhase = state.phase
            state.phase = error is CancellationError ? .cancelled : .failed
            publish(force:true)
            throw error
        }
    }

    /// External documents may be supplied by iCloud or a third-party provider.
    /// Coordinate and copy once into a protected, stable file before mmap/XML.
    private static func snapshotFile(_ source:URL,folder:URL,progress:(Int64,Int64)->Void) throws -> URL {
        let signposter = OSSignposter(subsystem:"de.roeber.LH2GPX",category:"Import")
        let interval = signposter.beginInterval("CopyFile")
        defer { signposter.endInterval("CopyFile",interval) }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let local = folder.appendingPathComponent(UUID().uuidString+"."+source.pathExtension.lowercased())
        var coordinatedError:NSError?
        var failure:Error?
        NSFileCoordinator().coordinate(readingItemAt:source,options:[],error:&coordinatedError) { url in
            do {
                let info = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                guard info.isRegularFile == true,let size = info.fileSize,size>0,Int64(size)<=ImportStaging.maxInputBytes else { throw Failure.unsupportedSize }
                if let free = try? folder.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,
                   Int64(free)<Int64(size)+128*1024*1024 { throw ImportStaging.Failure.diskSpace }
                try Data().write(to:local,options:[.withoutOverwriting,.completeFileProtectionUntilFirstUserAuthentication])
                let input = try FileHandle(forReadingFrom:url),output = try FileHandle(forWritingTo:local)
                defer { try? input.close(); try? output.close() }
                var copied:Int64 = 0
                while true {
                    try Task.checkCancellation()
                    let data = try input.read(upToCount:1024*1024) ?? Data()
                    if data.isEmpty { break }
                    copied += Int64(data.count)
                    guard copied<=Int64(size) else { throw Failure.unsupportedSize }
                    try output.write(contentsOf:data)
                    progress(copied,Int64(size))
                }
                guard copied==Int64(size) else { throw Failure.invalidFile }
                try output.close()
            } catch { failure = error }
        }
        if let failure { throw failure }
        if let coordinatedError { throw coordinatedError }
        return local
    }

    private struct VisitKey:Hashable {
        let marker:String?
        let lat:Double,lon:Double
        let start:Date?,end:Date?
        let place:String?
        let name:String?
    }
    private static func visitKey(placeID:String?,lat:Double,lon:Double,start:Date?,end:Date?,name:String?) -> VisitKey {
        let marker = placeID == Visit.importedWaypointMarker ? "gpx" : placeID == Visit.waypointMarker ? "own" : nil
        return VisitKey(marker:marker,lat:lat,lon:lon,start:start,end:end,place:placeID,name:marker == nil ? nil : name)
    }
    private static func fingerprint(source:String,activity:String?,meters:Double,blob:Data?) -> Data? {
        guard let blob else { return nil }
        var hash = SHA256()
        hash.update(data:Data((source+"|"+(activity ?? "")+"|"+String(meters.bitPattern)+"|").utf8))
        hash.update(data:blob)
        return Data(hash.finalize())
    }

    /// The replacement and distance update of a day share a single save.
    /// No save occurs during parsing, and no existing own/GPX tracks are removed.
    private static func commit(_ batch:ImportStaging.DayBatch,replace:Bool,container:ModelContainer) throws -> DayResult {
        let signposter = OSSignposter(subsystem:"de.roeber.LH2GPX",category:"Import")
        let interval = signposter.beginInterval("CommitDay")
        defer { signposter.endInterval("CommitDay",interval) }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let date = batch.date
        var descriptor = FetchDescriptor<Day>(predicate:#Predicate { $0.date == date })
        descriptor.fetchLimit = 2
        let matches = try context.fetch(descriptor)
        guard matches.count<=1 else { throw Failure.duplicateDay }
        let day = matches.first ?? Day(date:date)
        if matches.isEmpty { context.insert(day) }
        var result = DayResult()
        var tracks = Set<Data>()
        var visits = Set<VisitKey>()
        var similar:[String:[VisitKey]] = [:]
        func remember(_ key:VisitKey) {
            if key.marker == nil,let id = key.place,similar[id,default:[]].count<128 { similar[id,default:[]].append(key) }
        }
        var activities = 0.0,rawGoogle = 0.0,other = 0.0
        var hasActivities = false
        func addDistance(_ meters:Double,google:Bool,activity:Bool) {
            let distance = meters.isFinite ? max(0,meters) : 0
            if !google { other += distance }
            else if activity { hasActivities = true; activities += distance }
            else { rawGoogle += distance }
        }
        do {
            for track in day.tracks ?? [] {
                try Task.checkCancellation()
                if replace && track.source == .googleTimeline {
                    context.delete(track); result.replaced += 1
                } else {
                    if let hash = fingerprint(source:track.sourceRaw,activity:track.activityType,meters:track.distanceMeters,blob:track.pointData) { tracks.insert(hash) }
                    addDistance(track.distanceMeters,google:track.source == .googleTimeline,activity:track.isGoogleActivity)
                }
            }
            for visit in day.visits ?? [] {
                try Task.checkCancellation()
                if replace && !visit.isWaypoint {
                    context.delete(visit); result.replaced += 1
                } else {
                    let key = visitKey(placeID:visit.placeID,lat:visit.latitude,lon:visit.longitude,start:visit.startDate,end:visit.endDate,name:visit.name)
                    visits.insert(key)
                    remember(key)
                }
            }
            try ImportStaging.read(batch) { record in
                if record.isTrack {
                    let source = record.kind == .googleTrack ? Track.Source.googleTimeline : .gpxImport
                    guard let key = fingerprint(source:source.rawValue,activity:record.activity,meters:record.meters,blob:record.blob) else { throw ImportStaging.Failure.corrupt }
                    guard tracks.insert(key).inserted else { result.duplicates += 1; return }
                    let model = Track(staged:record)
                    context.insert(model); model.day = day
                    addDistance(record.meters,google:source == .googleTimeline,activity:record.activity != nil)
                    result.tracks += 1; result.points += record.pointCount
                } else {
                    guard let lat = record.latitude,let lon = record.longitude else { throw ImportStaging.Failure.corrupt }
                    let key = visitKey(placeID:record.placeID,lat:lat,lon:lon,start:record.start,end:record.end,name:record.name)
                    guard visits.insert(key).inserted else { result.duplicates += 1; return }
                    if key.marker == nil,let id = key.place,similar[id]?.contains(where:{ other in
                        ImportSimilarity.visit(placeID:id,otherID:other.place,a:TrackPoint(latitude:key.lat,longitude:key.lon),
                            b:TrackPoint(latitude:other.lat,longitude:other.lon),start:key.start,end:key.end,otherStart:other.start,otherEnd:other.end)
                    }) == true { result.similarVisits += 1 }
                    remember(key)
                    let visit = Visit(name:record.name,latitude:lat,longitude:lon,startDate:record.start,endDate:record.end,placeID:record.placeID)
                    context.insert(visit); visit.day = day
                    result.visits += 1
                }
            }
            try Task.checkCancellation()
            day.distanceMeters = other + (hasActivities ? activities : rawGoogle)
            if result.tracks>0 || result.visits>0 || result.replaced>0 { day.aiSummary = nil }
            try context.save()
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func visitName(_ type:String?) -> String? {
        switch type?.uppercased() {
        case "HOME","INFERRED_HOME": String(localized:"Zuhause")
        case "WORK","INFERRED_WORK": String(localized:"Arbeit")
        default: nil
        }
    }
}
