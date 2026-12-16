import Foundation

/// Ein Höhenraster, z. B. aus einer Terrarium-Kachel (256 × 256 Werte in Metern).
public struct ElevationGrid: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var values: [Float]

    public init(width: Int, height: Int, values: [Float]) {
        precondition(values.count == width * height, "Rastergröße passt nicht")
        self.width = width
        self.height = height
        self.values = values
    }

    public subscript(x: Int, y: Int) -> Float {
        values[y * width + x]
    }

    /// Terrarium-Kodierung von Mapzen/AWS: Höhe = R·256 + G + B/256 − 32768.
    /// `rgba` sind 4 Bytes pro Pixel, zeilenweise mit `bytesPerRow`.
    public static func terrarium(rgba: [UInt8], width: Int, height: Int, bytesPerRow: Int) -> ElevationGrid {
        var values = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * bytesPerRow + x * 4
                let r = Float(rgba[i]), g = Float(rgba[i + 1]), b = Float(rgba[i + 2])
                values[y * width + x] = r * 256 + g + b / 256 - 32768
            }
        }
        return ElevationGrid(width: width, height: height, values: values)
    }

    /// 3×3-Mittelwert, glättet Rauschen, damit die Linien ruhiger laufen.
    public func smoothed() -> ElevationGrid {
        var result = values
        for y in 0..<height {
            for x in 0..<width {
                var sum: Float = 0
                var count: Float = 0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                        sum += self[nx, ny]
                        count += 1
                    }
                }
                result[y * width + x] = sum / count
            }
        }
        return ElevationGrid(width: width, height: height, values: result)
    }
}

/// Ein Stück Höhenlinie in Rasterkoordinaten (0 … width−1, 0 … height−1).
public struct ContourSegment: Sendable, Equatable {
    public var level: Float
    public var x1: Float, y1: Float, x2: Float, y2: Float
}

/// Höhenlinien per Marching Squares.
public enum ContourBuilder {
    /// Alle Linien im Abstand `interval` (Meter). Höhen ≤ 0 werden ausgelassen (Meer, Küste).
    public static func segments(in grid: ElevationGrid, interval: Float) -> [ContourSegment] {
        guard grid.width > 1, grid.height > 1, interval > 0,
              let minValue = grid.values.min(), let maxValue = grid.values.max() else { return [] }

        var levels: [Float] = []
        var level = (minValue / interval).rounded(.up) * interval
        if level == minValue { level += interval }
        while level < maxValue {
            if level > 0 { levels.append(level) }
            level += interval
        }

        var result: [ContourSegment] = []
        for level in levels {
            for y in 0..<(grid.height - 1) {
                for x in 0..<(grid.width - 1) {
                    appendSegments(grid: grid, x: x, y: y, level: level, to: &result)
                }
            }
        }
        return result
    }

    private static func appendSegments(grid: ElevationGrid, x: Int, y: Int, level: Float, to result: inout [ContourSegment]) {
        let tl = grid[x, y], tr = grid[x + 1, y], br = grid[x + 1, y + 1], bl = grid[x, y + 1]
        var index = 0
        if tl >= level { index |= 8 }
        if tr >= level { index |= 4 }
        if br >= level { index |= 2 }
        if bl >= level { index |= 1 }
        guard index != 0, index != 15 else { return }

        let fx = Float(x), fy = Float(y)
        func t(_ a: Float, _ b: Float) -> Float { a == b ? 0.5 : (level - a) / (b - a) }
        let top = (fx + t(tl, tr), fy)
        let right = (fx + 1, fy + t(tr, br))
        let bottom = (fx + t(bl, br), fy + 1)
        let left = (fx, fy + t(tl, bl))

        func add(_ a: (Float, Float), _ b: (Float, Float)) {
            result.append(ContourSegment(level: level, x1: a.0, y1: a.1, x2: b.0, y2: b.1))
        }

        switch index {
        case 1, 14: add(left, bottom)
        case 2, 13: add(bottom, right)
        case 3, 12: add(left, right)
        case 4, 11: add(top, right)
        case 6, 9: add(top, bottom)
        case 7, 8: add(left, top)
        case 5:
            add(top, right)
            add(left, bottom)
        case 10:
            add(left, top)
            add(bottom, right)
        default:
            break
        }
    }

    /// Linienabstand je Zoomstufe: grob bei kleinem, fein bei großem Zoom.
    public static func interval(forZoom zoom: Int) -> Float {
        switch zoom {
        case ..<13: 50
        case 13...14: 20
        default: 10
        }
    }
}
