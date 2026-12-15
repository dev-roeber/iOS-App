import Foundation
import CZip

/// Read exactly one timeline. Never use an archive path on disk.
public enum TimelineArchive {
    public enum Failure: Error { case invalid, ambiguous, tooLarge }

    public static func withJSON<T>(at url: URL, temporaryDirectory:URL = FileManager.default.temporaryDirectory, progress: ((Int,Int)->Void)? = nil, _ consume: (URL) throws -> T) throws -> T {
        guard url.pathExtension.lowercased() == "zip" else { return try consume(url) }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        func read(_ offset: Int, _ count: Int) throws -> Data {
            try input.seek(toOffset: UInt64(offset))
            guard let bytes = try input.read(upToCount: count), bytes.count == count else { throw Failure.invalid }
            return bytes
        }
        let length = Int(try input.seekToEnd())
        guard length >= 22 else { throw Failure.invalid }
        let start = max(0, length - 65557)
        let tail = try read(start, length - start)
        guard let end = (0...tail.count-22).reversed().first(where: {
            tail.num($0,4) == 0x06054b50 && $0 + 22 + tail.num($0+20) == tail.count
        }), tail.num(end+4,4) == 0, tail.num(end+8) == tail.num(end+10) else { throw Failure.invalid }
        let directory = tail.num(end+16,4)
        guard directory + tail.num(end+12,4) == start + end,
              tail.num(end+10) <= 10000 else { throw Failure.invalid }
        var cursor = directory
        var candidates: [(String, Data)] = []
        for _ in 0..<tail.num(end+10) {
            try Task.checkCancellation()
            let h = try read(cursor, 46)
            guard h.num(0,4) == 0x02014b50, h.num(28) <= 4096 else { throw Failure.invalid }
            let name = String(decoding: try read(cursor+46, h.num(28)), as: UTF8.self).lowercased()
            cursor += 46 + h.num(28) + h.num(30) + h.num(32)
            guard cursor <= start + end else { throw Failure.invalid }
            let base = String(name.split(separator: "/").last ?? "")
            if base.hasSuffix(".json"), !base.hasPrefix("."), !name.hasPrefix("__macosx/") {
                candidates.append((base,h))
            }
        }
        let known = candidates.filter { ["records.json","timeline.json","location-history.json","location history.json"].contains($0.0) }
        guard cursor == start + end, (known.isEmpty ? candidates : known).count == 1,
              let h = (known.first ?? candidates.first)?.1 else { throw Failure.ambiguous }
        let size = h.num(24,4), packed = h.num(20,4), method = h.num(10)
        guard max(size,packed) <= 2 * 1024 * 1024 * 1024 else { throw Failure.tooLarge }
        let local = h.num(42,4)
        let header = try read(local,30)
        let offset = local + 30 + header.num(26) + header.num(28)
        guard offset + packed <= directory, h.num(8) & 1 == 0, [0,8].contains(method),
              header.num(0,4) == 0x04034b50, header.num(8) == method,
              header.num(6) == h.num(8), size > 0 else { throw Failure.invalid }
        let free = try? temporaryDirectory.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity
        if let free, free < size + 64*1024*1024 { throw Failure.tooLarge }
        let file = temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        #if os(iOS)
        try Data().write(to: file, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try Data().write(to: file, options: .withoutOverwriting)
        #endif
        defer { try? FileManager.default.removeItem(at: file) }
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        var total = 0, checksum: uLong = 0
        func emit(_ bytes: Data) throws {
            total += bytes.count
            guard total <= size else { throw Failure.invalid }
            checksum = bytes.withUnsafeBytes { crc32(checksum, $0.bindMemory(to: Bytef.self).baseAddress, uInt(bytes.count)) }
            try output.write(contentsOf: bytes)
            progress?(total,size)
        }
        var stream = z_stream()
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Failure.invalid }
        defer { inflateEnd(&stream) }
        var finished = false
        let chunk = 65536
        for position in stride(from: 0, to: packed, by: chunk) {
            try Task.checkCancellation()
            guard !finished else { throw Failure.invalid }
            var bytes = try read(offset+position, min(chunk, packed-position))
            if method == 0 { try emit(bytes); continue }
            try bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
                stream.next_in = raw.bindMemory(to: Bytef.self).baseAddress
                stream.avail_in = uInt(raw.count)
                repeat {
                    try Task.checkCancellation()
                    var buffer = Data(count: chunk)
                    let status = buffer.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
                        stream.next_out = out.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(chunk)
                        return inflate(&stream, Z_NO_FLUSH)
                    }
                    guard status == Z_OK || status == Z_STREAM_END else { throw Failure.invalid }
                    buffer.count = chunk - Int(stream.avail_out)
                    if !buffer.isEmpty { try emit(buffer) }
                    if status == Z_STREAM_END {
                        guard stream.avail_in == 0 else { throw Failure.invalid }
                        finished = true
                        break
                    }
                } while stream.avail_in > 0 || (stream.avail_out == 0 && position + chunk >= packed)
            }
        }
        guard (method == 0 || finished), total == size, checksum == h.num(16,4) else { throw Failure.invalid }
        try output.close()
        return try consume(file)
    }
}

private extension Data {
    func num(_ i: Int, _ n: Int = 2) -> Int {
        (0..<n).reduce(0) { $0 | (Int(self[i+$1]) << (8 * $1)) }
    }
}
