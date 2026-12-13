import Foundation

/// Findet die Elemente großer JSON-Arrays, ohne die ganze Datei in Objekte zu verwandeln.
/// Jedes Element wird einzeln dekodiert. So bleibt der Speicherbedarf auch bei
/// Dateien mit mehreren hundert MB klein (die Datei selbst ist nur gemappt).
struct JSONElementScanner {
    enum ScanError: Error, Equatable {
        case malformed(offset: Int)
    }

    private let bytes: UnsafeRawBufferPointer

    init(_ bytes: UnsafeRawBufferPointer) {
        self.bytes = bytes
    }

    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
    private static let openBrace = UInt8(ascii: "{"), closeBrace = UInt8(ascii: "}")
    private static let openBracket = UInt8(ascii: "["), closeBracket = UInt8(ascii: "]")
    private static let comma = UInt8(ascii: ","), colon = UInt8(ascii: ":")

    func skipWhitespace(_ index: Int) -> Int {
        var i = index
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
        // UTF-8 BOM am Dateianfang überspringen.
        if i == 0, bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            return skipWhitespace(3)
        }
        return i
    }

    func byte(at index: Int) -> UInt8? {
        index < bytes.count ? bytes[index] : nil
    }

    /// Ende (exklusiv) eines Strings, der bei `index` mit `"` beginnt.
    func endOfString(_ index: Int) throws -> Int {
        var i = index + 1
        while i < bytes.count {
            switch bytes[i] {
            case Self.backslash: i += 2
            case Self.quote: return i + 1
            default: i += 1
            }
        }
        throw ScanError.malformed(offset: index)
    }

    /// Ende (exklusiv) eines beliebigen JSON-Werts ab `index`.
    func endOfValue(_ index: Int) throws -> Int {
        guard let first = byte(at: index) else { throw ScanError.malformed(offset: index) }
        if first == Self.quote { return try endOfString(index) }
        if first == Self.openBrace || first == Self.openBracket {
            var depth = 0
            var i = index
            while i < bytes.count {
                switch bytes[i] {
                case Self.quote:
                    i = try endOfString(i)
                    continue
                case Self.openBrace, Self.openBracket:
                    depth += 1
                case Self.closeBrace, Self.closeBracket:
                    depth -= 1
                    if depth == 0 { return i + 1 }
                default:
                    break
                }
                i += 1
            }
            throw ScanError.malformed(offset: index)
        }
        // Zahl, true, false, null
        var i = index
        while i < bytes.count, ![Self.comma, Self.closeBrace, Self.closeBracket, 0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) {
            i += 1
        }
        return i
    }

    /// Ruft `body` für jedes Element des Arrays auf, das bei `index` mit `[` beginnt.
    /// Gibt das Ende des Arrays zurück.
    @discardableResult
    func forEachElement(ofArrayAt index: Int, _ body: (Range<Int>) throws -> Void) throws -> Int {
        guard byte(at: index) == Self.openBracket else { throw ScanError.malformed(offset: index) }
        var i = skipWhitespace(index + 1)
        if byte(at: i) == Self.closeBracket { return i + 1 }
        while i < bytes.count {
            let end = try endOfValue(i)
            try body(i..<end)
            i = skipWhitespace(end)
            switch byte(at: i) {
            case Self.comma: i = skipWhitespace(i + 1)
            case Self.closeBracket: return i + 1
            default: throw ScanError.malformed(offset: i)
            }
        }
        throw ScanError.malformed(offset: index)
    }

    /// Ruft `body` für jedes Schlüssel-Wert-Paar des Objekts bei `index` auf.
    /// `body` bekommt den Schlüssel und den Beginn des Werts.
    func forEachMember(ofObjectAt index: Int, _ body: (String, Int) throws -> Void) throws {
        guard byte(at: index) == Self.openBrace else { throw ScanError.malformed(offset: index) }
        var i = skipWhitespace(index + 1)
        if byte(at: i) == Self.closeBrace { return }
        while i < bytes.count {
            guard byte(at: i) == Self.quote else { throw ScanError.malformed(offset: i) }
            let keyEnd = try endOfString(i)
            let key = String(decoding: UnsafeRawBufferPointer(rebasing: bytes[(i + 1)..<(keyEnd - 1)]), as: UTF8.self)
            i = skipWhitespace(keyEnd)
            guard byte(at: i) == Self.colon else { throw ScanError.malformed(offset: i) }
            let valueStart = skipWhitespace(i + 1)
            try body(key, valueStart)
            i = skipWhitespace(try endOfValue(valueStart))
            switch byte(at: i) {
            case Self.comma: i = skipWhitespace(i + 1)
            case Self.closeBrace: return
            default: throw ScanError.malformed(offset: i)
            }
        }
        throw ScanError.malformed(offset: index)
    }

    func data(_ range: Range<Int>) -> Data {
        Data(UnsafeRawBufferPointer(rebasing: bytes[range]))
    }
}
