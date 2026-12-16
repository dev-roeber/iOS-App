import Foundation

/// Local, versioned manifest. The database save always precedes the journal
/// advance. A crash between them replays at most one day in exact-merge mode.
public struct ImportCheckpoint: Codable, Sendable {
    public struct Counts: Codable, Sendable {
        public var days = 0, tracks = 0, visits = 0, points = 0, duplicates = 0, replaced = 0, similarVisits = 0
        public init() {}
    }
    public let version:Int
    public let id:UUID
    public let created:Date
    public let files:Int
    public let tracks:Int
    public let visits:Int
    public let points:Int
    public let skipped:Int
    public let metadataEntries:Int?
    public let partialEntries:Int?
    public let undatedGPXRecords:Int?
    public let invalidGPXPoints:Int?
    public let batches:[ImportStaging.BatchReference]
    public var counts = Counts()
    public var approved = false
    public var paused = false
    public init(files:Int,tracks:Int,visits:Int,points:Int,skipped:Int,batches:[ImportStaging.DayBatch],metadataEntries:Int? = nil,partialEntries:Int? = nil,undatedGPXRecords:Int? = nil,invalidGPXPoints:Int? = nil) {
        version = 1; id = UUID(); created = .now
        self.files = files; self.tracks = tracks; self.visits = visits; self.points = points; self.skipped = skipped
        self.batches = batches.map(ImportStaging.BatchReference.init)
        self.metadataEntries = metadataEntries; self.partialEntries = partialEntries
        self.undatedGPXRecords = undatedGPXRecords; self.invalidGPXPoints = invalidGPXPoints
    }
    private static let name = "checkpoint.json"
    public var remaining:Int { max(0,batches.count-counts.days) }

    private struct Cursor:Codable {
        let id:UUID
        let counts:Counts
        let approved:Bool
        let paused:Bool
    }
    private static func atomic(_ data:Data,to url:URL) throws {
        #if os(iOS)
        try data.write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to:url,options:.atomic)
        #endif
    }
    public func write(in folder:URL) throws {
        let manifest = folder.appendingPathComponent(Self.name)
        // Manifest is immutable after creation. Only a small cursor is
        // rewritten per save, even for tens of thousands of days.
        if !FileManager.default.fileExists(atPath:manifest.path) {
            let data = try JSONEncoder().encode(self)
            guard data.count <= 16*1024*1024 else { throw ImportStaging.Failure.limits }
            try Self.atomic(data,to:manifest)
        }
        let cursor = Cursor(id:id,counts:counts,approved:approved,paused:paused)
        try Self.atomic(JSONEncoder().encode(cursor),to:folder.appendingPathComponent("cursor.json"))
    }
    public static func load(from folder:URL) throws -> Self {
        let url = folder.appendingPathComponent(name)
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true,info.isSymbolicLink != true,let size = info.fileSize,size>0,size<=16*1024*1024 else { throw ImportStaging.Failure.corrupt }
        var value = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        let cursorURL = folder.appendingPathComponent("cursor.json")
        let ci = try cursorURL.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard ci.isRegularFile == true,ci.isSymbolicLink != true,let cs = ci.fileSize,cs>0,cs<=16*1024 else { throw ImportStaging.Failure.corrupt }
        let cursor = try JSONDecoder().decode(Cursor.self,from:Data(contentsOf:cursorURL))
        guard cursor.id == value.id else { throw ImportStaging.Failure.corrupt }
        value.counts = cursor.counts; value.approved = cursor.approved; value.paused = cursor.paused
        guard value.version == 1,(1...128).contains(value.files),
              (1...ImportStaging.maxDays).contains(value.batches.count),
              (0...value.batches.count).contains(value.counts.days),
              [value.tracks,value.visits,value.points,value.skipped,value.counts.tracks,value.counts.visits,value.counts.points,value.counts.duplicates,value.counts.replaced,value.counts.similarVisits].allSatisfy({ $0>=0 }),
              [value.metadataEntries,value.partialEntries,value.undatedGPXRecords,value.invalidGPXPoints].compactMap({$0}).allSatisfy({$0 >= 0}),
              (value.metadataEntries ?? 0) <= value.skipped,
              value.counts.replaced==0,Set(value.batches.map(\.filename)).count==value.batches.count,
              value.batches.allSatisfy({ UUID(uuidString:$0.filename) != nil && $0.bytes>0 && $0.bytes<=ImportStaging.maxDayBytes && $0.records>0 && $0.records<=ImportStaging.maxDayRecords }),
              value.batches.reduce(Int64(0),{ $0+$1.bytes })<=ImportStaging.maxTotalBytes,
              zip(value.batches,value.batches.dropFirst()).allSatisfy({ $0.0.date < $0.1.date }) else { throw ImportStaging.Failure.corrupt }
        return value
    }
}

/// Conservative candidate flag: same stable place ID, near-identical interval
/// and location. Never automatically delete or merge non-identical visits.
public enum ImportSimilarity {
    public static func visit(placeID:String?,otherID:String?,a:TrackPoint,b:TrackPoint,start:Date?,end:Date?,otherStart:Date?,otherEnd:Date?) -> Bool {
        guard let placeID,!placeID.isEmpty,placeID==otherID,
              let start,let end,let otherStart,let otherEnd,
              end>=start,otherEnd>=otherStart,
              abs(start.timeIntervalSince(otherStart))<=60,abs(end.timeIntervalSince(otherEnd))<=60,
              a.isValid,b.isValid else { return false }
        return TrackStats.distance(a,b)<=15
    }
}

public enum ImportResourcePolicy {
    /// Process headroom, not total physical RAM. Thresholds are conservative
    /// engineering defaults and must be tuned with on-device measurements.
    public static func delayMilliseconds(availableBytes:UInt64?,lowPower:Bool,thermal:Int) -> Int {
        let low = availableBytes.map { $0<256*1024*1024 } ?? false
        if thermal>=3 || low { return 600 }
        if thermal>=2 || lowPower || (availableBytes.map { $0<512*1024*1024 } ?? false) { return 150 }
        return 15
    }
    public static func shouldSuspend(availableBytes:UInt64?) -> Bool {
        availableBytes.map { $0<128*1024*1024 } ?? false
    }
}

/// Reproducible, bounded synthetic workload. Does not read or write the user's
/// database. The result is a Core staging/validation measurement, not UI FPS.
public enum ImportBenchmark {
    public struct Sample:Sendable {
        public let points:Int
        public let total:Int
        public let validating:Bool
    }
    public struct Result:Sendable {
        public let points:Int
        public let bytes:Int64
        public let stagingSeconds:Double
        public let totalSeconds:Double
        public var pointsPerSecond:Double { totalSeconds>0 ? Double(points)/totalSeconds : 0 }
    }
    private static func seconds(_ duration:Duration)->Double {
        Double(duration.components.seconds)+Double(duration.components.attoseconds)/1e18
    }
    public static func run(points count:Int,check:()throws->Void = {},report:(Sample)->Void = {_ in}) throws -> Result {
        guard (20_000...5_000_000).contains(count) else { throw ImportStaging.Failure.limits }
        let stage = try ImportStaging()
        defer { stage.cleanup() }
        let began = ContinuousClock.now
        let date = Date(timeIntervalSince1970:1_700_000_000)
        for offset in stride(from:0,to:count,by:20_000) {
            try Task.checkCancellation()
            try check()
            let end = min(count,offset+20_000)
            let points = (offset..<end).map { i in
                TrackPoint(latitude:53+Double(i%10000)*0.000001,longitude:8+Double(i%500)*0.000001,timestamp:date.addingTimeInterval(Double(i)))
            }
            try stage.append(StagedImportRecord(kind:.gpxTrack,date:date.addingTimeInterval(Double(offset)),name:"benchmark",points:points))
            report(Sample(points:end,total:count,validating:false))
        }
        let staging = seconds(began.duration(to:.now))
        let batches = try stage.finish()
        var decoded = 0
        for batch in batches {
            try Task.checkCancellation()
            try check()
            try ImportStaging.validate(batch)
            try ImportStaging.read(batch) { decoded += $0.pointCount }
            report(Sample(points:decoded,total:count,validating:true))
        }
        guard decoded==count else { throw ImportStaging.Failure.corrupt }
        return Result(points:decoded,bytes:stage.totalBytes,stagingSeconds:staging,totalSeconds:seconds(began.duration(to:.now)))
    }
}
