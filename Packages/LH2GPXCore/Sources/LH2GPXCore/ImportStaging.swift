import Foundation

/// A protected, disk-backed staging area. No application database is touched
/// until every selected input has been scanned. One bounded file per day.
public struct StagedImportRecord: Codable, Sendable {
    public enum Kind: String,Codable,Sendable { case googleTrack,gpxTrack,googleVisit,gpxWaypoint }
    public let kind:Kind
    public let date:Date
    public let name:String?
    public let activity:String?
    public let start:Date?
    public let end:Date?
    public let latitude:Double?
    public let longitude:Double?
    public let placeID:String?
    public let blob:Data?
    public let pointCount:Int
    public let meters:Double

    public init(kind:Kind,date:Date,name:String?,points:[TrackPoint],activity:String? = nil,reportedMeters:Double? = nil) {
        self.kind = kind; self.date = date; self.name = name; self.activity = activity
        var first:Date?,last:Date?
        for point in points {
            if let time = point.timestamp {
                first = min(first ?? time,time); last = max(last ?? time,time)
            }
        }
        start = first; end = last
        latitude = nil; longitude = nil; placeID = nil
        blob = PointCodec.encode(points); pointCount = points.count
        let distance = reportedMeters ?? TrackStats.totalDistance(points)
        meters = distance.isFinite && distance >= 0 ? distance : 0
    }

    public init(kind:Kind,date:Date,name:String?,latitude:Double,longitude:Double,start:Date?,end:Date?,placeID:String? = nil) {
        self.kind = kind; self.date = date; self.name = name; self.activity = nil
        self.start = start; self.end = end; self.latitude = latitude; self.longitude = longitude; self.placeID = placeID
        blob = nil; pointCount = 1; meters = 0
    }
    public var isTrack:Bool { blob != nil }
}

public final class ImportStaging {
    public enum Failure:Error,Equatable { case limits, diskSpace, corrupt }
    public struct DayBatch:Sendable {
        public let date:Date
        fileprivate let url:URL
        public fileprivate(set) var bytes:Int64
        public fileprivate(set) var records:Int
    }
    public static let maxRecordBytes = 16*1024*1024
    public static let maxDayBytes:Int64 = 64*1024*1024
    public static let maxTotalBytes:Int64 = 4*1024*1024*1024
    public static let maxDayRecords = 20_000
    public static let maxDays = 50_000
    public static let maxInputBytes:Int64 = 2*1024*1024*1024
    public let folder:URL
    private let calendar:Calendar
    private var batches:[Date:DayBatch] = [:]
    private var openDate:Date?
    private var output:FileHandle?
    private let encoder = JSONEncoder()
    public private(set) var totalBytes:Int64 = 0
    public var dayCount:Int { batches.count }

    public init(calendar:Calendar = .current,base:URL = FileManager.default.temporaryDirectory) throws {
        self.calendar = calendar
        folder = base.appendingPathComponent("LH2GPX-Import-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:folder.path)
        #endif
    }
    private var retained = false
    public func retainForRecovery() { retained = true }
    deinit { if !retained { cleanup() } }

    public func cleanup() {
        try? output?.close()
        output = nil; openDate = nil
        try? FileManager.default.removeItem(at:folder)
    }
    public static func removeAbandoned(base:URL = FileManager.default.temporaryDirectory) {
        // Only called by the single-job coordinator before a new import.
        guard let children = try? FileManager.default.contentsOfDirectory(at:base,includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles]) else { return }
        for item in children where item.lastPathComponent.hasPrefix("LH2GPX-Import-") {
            let suffix = String(item.lastPathComponent.dropFirst("LH2GPX-Import-".count))
            if UUID(uuidString:suffix) != nil,(try? item.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
                try? FileManager.default.removeItem(at:item)
            }
        }
    }

    public func append(_ record:StagedImportRecord) throws {
        try Task.checkCancellation()
        let date = calendar.startOfDay(for:record.date)
        let bytes = try encoder.encode(record)
        guard bytes.count <= Self.maxRecordBytes else { throw Failure.limits }
        let cost = Int64(bytes.count+4)
        guard totalBytes+cost <= Self.maxTotalBytes else { throw Failure.limits }
        if batches[date] == nil {
            guard batches.count < Self.maxDays else { throw Failure.limits }
            let url = folder.appendingPathComponent(UUID().uuidString)
            #if os(iOS)
            try Data().write(to:url,options:[.withoutOverwriting,.completeFileProtectionUntilFirstUserAuthentication])
            #else
            try Data().write(to:url,options:.withoutOverwriting)
            #endif
            batches[date] = DayBatch(date:date,url:url,bytes:0,records:0)
        }
        guard var batch = batches[date],batch.records < Self.maxDayRecords,batch.bytes+cost <= Self.maxDayBytes else { throw Failure.limits }
        if totalBytes % (16*1024*1024) < cost,let free = try? folder.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,
           Int64(free)<cost+128*1024*1024 { throw Failure.diskSpace }
        if openDate != date {
            try output?.close(); output = nil
            let handle = try FileHandle(forWritingTo:batch.url)
            try handle.seekToEnd()
            output = handle; openDate = date
        }
        guard let output else { throw Failure.corrupt }
        var length = UInt32(bytes.count).littleEndian
        try withUnsafeBytes(of:&length) { try output.write(contentsOf:Data($0)) }
        try output.write(contentsOf:bytes)
        batch.bytes += cost; batch.records += 1
        batches[date] = batch; totalBytes += cost
    }

    public func finish() throws -> [DayBatch] {
        try output?.close()
        output = nil; openDate = nil
        return batches.values.sorted { $0.date < $1.date }
    }

    /// The caller can process each record without allocating a whole day array.
    public static func read(_ batch:DayBatch,onRecord:(StagedImportRecord)throws->Void) throws {
        let handle = try FileHandle(forReadingFrom:batch.url)
        defer { try? handle.close() }
        let decoder = JSONDecoder()
        var bytes:Int64 = 0
        for _ in 0..<batch.records {
            try Task.checkCancellation()
            guard let header = try handle.read(upToCount:4),header.count==4 else { throw Failure.corrupt }
            let n = header.enumerated().reduce(0) { $0 | (Int($1.element) << ($1.offset*8)) }
            guard n>0,n<=maxRecordBytes,bytes+Int64(n+4)<=batch.bytes,
                  let data = try handle.read(upToCount:n),data.count==n else { throw Failure.corrupt }
            try onRecord(decoder.decode(StagedImportRecord.self,from:data))
            bytes += Int64(n+4)
        }
        guard bytes==batch.bytes,(try handle.read(upToCount:1))?.isEmpty != false else { throw Failure.corrupt }
    }
    /// Content failures identify the record ordinal and a stable, non-sensitive
    /// reason. Never include a coordinate, timestamp, filename or raw record.
    public struct ValidationFailure:Error,Equatable,Sendable {
        public enum Reason:String,Sendable { case metadata, pointCount, payload, coordinate, singletonDistance, visitShape }
        public let record:Int
        public let reason:Reason
    }

    /// Read all staged records before permitting any database mutation.
    /// A valid isolated observation is a one-point track, not a corrupt route.
    public static func validate(_ batch:DayBatch) throws {
        var ordinal = 0
        try read(batch) { record in
            ordinal += 1
            func fail(_ reason:ValidationFailure.Reason) -> ValidationFailure {
                ValidationFailure(record:ordinal,reason:reason)
            }
            guard record.date.timeIntervalSinceReferenceDate.isFinite,
                  record.meters.isFinite,record.meters >= 0,
                  record.start?.timeIntervalSinceReferenceDate.isFinite != false,
                  record.end?.timeIntervalSinceReferenceDate.isFinite != false else { throw fail(.metadata) }
            switch record.kind {
            case .googleTrack,.gpxTrack:
                guard (1...20_000).contains(record.pointCount),
                      record.activity == nil || record.pointCount == 2 else { throw fail(.pointCount) }
                guard let blob = record.blob,blob.count == 5+32*record.pointCount,
                      let points = try? PointCodec.decode(blob),points.count == record.pointCount else { throw fail(.payload) }
                guard points.allSatisfy({ $0.isValid &&
                    $0.timestamp?.timeIntervalSinceReferenceDate.isFinite != false &&
                    $0.elevation?.isFinite != false }) else { throw fail(.coordinate) }
                guard record.pointCount != 1 || record.meters == 0 else { throw fail(.singletonDistance) }
            case .googleVisit,.gpxWaypoint:
                guard record.blob == nil,record.pointCount == 1,record.meters == 0 else { throw fail(.visitShape) }
                guard let lat = record.latitude,let lon = record.longitude,
                      TrackPoint(latitude:lat,longitude:lon).isValid else { throw fail(.coordinate) }
            }
        }
    }

    public struct BatchReference: Codable, Sendable {
        public let date:Date
        public let filename:String
        public let bytes:Int64
        public let records:Int
        public init(_ batch:DayBatch) {
            date = batch.date; filename = batch.url.lastPathComponent
            bytes = batch.bytes; records = batch.records
        }
        public func resolve(in folder:URL) throws -> DayBatch {
            guard UUID(uuidString:filename) != nil,date.timeIntervalSinceReferenceDate.isFinite,
                  bytes>0,bytes<=ImportStaging.maxDayBytes,records>0,records<=ImportStaging.maxDayRecords else { throw Failure.corrupt }
            let url = folder.appendingPathComponent(filename)
            let values = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard values.isRegularFile == true,values.isSymbolicLink != true,Int64(values.fileSize ?? -1)==bytes else { throw Failure.corrupt }
            return DayBatch(date:date,url:url,bytes:bytes,records:records)
        }
    }

    public static func discard(_ batch:DayBatch) throws { try FileManager.default.removeItem(at:batch.url) }
}

/// Work-stage estimate, not elapsed-time prediction. Unknown phase offsets
/// contribute zero; callers preserve the high-water mark across updates.
public enum ImportWorkProgress {
    public enum Phase: Sendable { case preparing, extracting, scanning, validating, saving, indexing, done }
    public static func fraction(phase:Phase,file:Int,files:Int,phaseFraction:Double?) -> Double {
        let f = phaseFraction.map { $0.isFinite ? max(0,min(1,$0)) : 0 } ?? 0
        let n = max(1,files)
        let completed = min(n-1,max(0,file-1))
        let part:Double
        switch phase {
        case .preparing: part = f*0.25
        case .extracting: part = 0.25+f*0.25
        case .scanning: part = 0.5+f*0.5
        case .validating: return 0.45+f*0.10
        case .saving: return 0.55+f*0.44
        case .indexing: return 0.99
        case .done: return 1
        }
        return 0.45*(Double(completed)+part)/Double(n)
    }
}
