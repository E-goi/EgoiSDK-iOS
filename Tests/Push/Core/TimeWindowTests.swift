import Foundation
import Testing

@testable import EgoiPushCore

@Suite("Time window")
struct TimeWindowTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Lisbon")!
        return calendar
    }

    private func date(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: hour, minute: minute))!
    }

    @Test(arguments: [
        ("9", "18:00"), ("25:00", "18:00"), ("09:60", "18:00"), ("aa:bb", "18:00"), ("", "18:00"), ("09:00", "-1:00"),
    ])
    func rejectsInvalidInput(start: String, end: String) {
        #expect(TimeWindow(start: start, end: end) == nil)
    }

    @Test func rejectsMissingEnds() {
        #expect(TimeWindow(start: nil, end: "18:00") == nil)
        #expect(TimeWindow(start: "09:00", end: nil) == nil)
    }

    @Test func acceptsSecondsSuffix() {
        #expect(TimeWindow(start: "09:00:00", end: "18:00:59") == TimeWindow(startMinute: 540, endMinute: 1080))
    }

    @Test func sameDayWindowIsInclusive() throws {
        let window = try #require(TimeWindow(start: "09:00", end: "18:30"))
        #expect(window.contains(date(9, 0), calendar: calendar))
        #expect(window.contains(date(12, 15), calendar: calendar))
        #expect(window.contains(date(18, 30), calendar: calendar))
        #expect(!window.contains(date(8, 59), calendar: calendar))
        #expect(!window.contains(date(18, 31), calendar: calendar))
    }

    @Test func windowCrossingMidnight() throws {
        let window = try #require(TimeWindow(start: "22:00", end: "06:00"))
        #expect(window.contains(date(23, 30), calendar: calendar))
        #expect(window.contains(date(0, 0), calendar: calendar))
        #expect(window.contains(date(6, 0), calendar: calendar))
        #expect(!window.contains(date(6, 1), calendar: calendar))
        #expect(!window.contains(date(12, 0), calendar: calendar))
    }
}
