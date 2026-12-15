import Testing
import LH2GPXCore

@Test func streamPresentationCoalescesWithoutDroppingDeltas() {
    var buffer = StreamPresentationBuffer()
    #expect(buffer.receive("a", replaces: false, time: 0) == "a")
    #expect(buffer.receive("b", replaces: false, time: 0.02) == nil)
    #expect(buffer.receive("c", replaces: false, time: 0.11) == "abc")
    #expect(buffer.receive("d", replaces: false, time: 0.12) == nil)
    #expect(buffer.text == "abcd")
}

@Test func streamPresentationReplacesSnapshots() {
    var buffer = StreamPresentationBuffer()
    #expect(buffer.receive("a", replaces: true, time: 0) == "a")
    #expect(buffer.receive("ab", replaces: true, time: 0.02) == nil)
    #expect(buffer.receive("abc", replaces: true, time: 0.11) == "abc")
    #expect(buffer.text == "abc")
}
