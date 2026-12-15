/// Buffer for presentation only. The caller must flush before completion or cancellation.
public struct StreamPresentationBuffer: Sendable {
    public private(set) var text = ""
    private var lastPublish: Double?
    public init() {}

    public mutating func receive(_ value: String, replaces: Bool, time: Double) -> String? {
        if replaces { text = value } else { text += value }
        guard time.isFinite else { return nil }
        if let lastPublish, time >= lastPublish, time - lastPublish < 0.1 { return nil }
        lastPublish = time
        return text
    }
}
