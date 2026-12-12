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
        let bytes = [UInt8](data)
        guard bytes.count >= 5 else { throw DecodingError.truncated }
        guard bytes[0] == version else { throw DecodingError.unsupportedVersion(bytes[0]) }
        let count = Int(readInteger(bytes, at: 1))
        guard bytes.count >= 5 + count * bytesPerPoint else { throw DecodingError.truncated }

        var points: [TrackPoint] = []
        points.reserveCapacity(count)
        var offset = 5
        for _ in 0..<count {
            let lat = readDouble(bytes, at: offset)
            let lon = readDouble(bytes, at: offset + 8)
            let time = readDouble(bytes, at: offset + 16)
            let elevation = readDouble(bytes, at: offset + 24)
            points.append(TrackPoint(
                latitude: lat,
                longitude: lon,
                timestamp: time.isNaN ? nil : Date(timeIntervalSince1970: time),
                elevation: elevation.isNaN ? nil : elevation
            ))
            offset += bytesPerPoint
        }
        return points
    }

    private static func append(_ value: Double, to data: inout Data) {
        appendInteger(value.bitPattern, to: &data)
    }

    private static func appendInteger<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private static func readInteger(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
    }

    private static func readDouble(_ bytes: [UInt8], at offset: Int) -> Double {
        let bits = (0..<8).reduce(UInt64(0)) { $0 | UInt64(bytes[offset + $1]) << (8 * UInt64($1)) }
        return Double(bitPattern: bits)
    }
}
