import Testing
import LH2GPXCore

@Test func headingUsesOnlyResolvedCity() {
    let title = DayHeading.make(city: " Oldenburg ", moving: true, german: true, fallback: "Freitag")
    #expect(title == "Unterwegs · Oldenburg")
    #expect(DayHeading.current(title))
    #expect(!DayHeading.current("Regen-Ausflug in München"))
    for name: String? in [nil, "   ", "Ort\u{1E}Text", "A\nB"] {
        #expect(DayHeading.make(city: name, moving: false, german: false, fallback: "Friday") == "Stay · Friday")
    }
}
