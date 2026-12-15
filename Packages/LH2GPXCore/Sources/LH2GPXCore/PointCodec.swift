import Foundation

/// Kompaktes Binärformat für Punktlisten, damit ein Weg in SwiftData/CloudKit
/// als ein einziger Blob statt als tausende Datensätze gespeichert wird.
///
/// Format (Little Endian): Version `UInt8` (1), Anzahl `UInt32`,
/// danach je Punkt: lat `Float64`, lon `Float64`, Zeit `Float64`
/// (Sekunden seit 1970, NaN = keine), Höhe `Float64` (NaN = keine).
public enum PointCodec {
    public static let version: UInt8 = 1
    private static let bytesPerPoint = 32

    public enum DecodingError: Error, Equatable {
        case unsupportedVersion(UInt8)
        case truncated
    }

    public static func encode(_ points: [TrackPoint]) -> Data {
        var data = Data(capacity: 5 + points.count * bytesPerPoint)
        data.append(version)
        appendInteger(UInt32(points.count), to: &data)
        for point in points {
            append(point.latitude, to: &data)
            append(point.longitude, to: &data)
            append(point.timestamp?.timeIntervalSince1970 ?? .nan, to: &data)
            append(point.elevation ?? .nan, to: &data)
        }
        return data
    }

    public static func decode(_ data: Data) throws -> [TrackPoint] {
        try data.withUnsafeBytes { bytes in
            guard bytes.count >= 5 else { throw DecodingError.truncated }
            guard bytes[0] == version else { throw DecodingError.unsupportedVersion(bytes[0]) }
            let count = Int(UInt32(littleEndian:bytes.loadUnaligned(fromByteOffset:1,as:UInt32.self)))
            guard count <= (bytes.count-5)/bytesPerPoint else { throw DecodingError.truncated }
            var points:[TrackPoint] = []
            points.reserveCapacity(count)
            func value(_ offset:Int) -> Double {
                Double(bitPattern:UInt64(littleEndian:bytes.loadUnaligned(fromByteOffset:offset,as:UInt64.self)))
            }
            for i in 0..<count {
                let offset = 5+i*bytesPerPoint
                let time = value(offset+16),elevation = value(offset+24)
                points.append(TrackPoint(latitude:value(offset),longitude:value(offset+8),
                    timestamp:time.isNaN ? nil : Date(timeIntervalSince1970:time),
                    elevation:elevation.isNaN ? nil : elevation))
            }
            return points
        }
    }

    private static func append(_ value: Double, to data: inout Data) {
        appendInteger(value.bitPattern, to: &data)
    }

    private static func appendInteger<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

}
