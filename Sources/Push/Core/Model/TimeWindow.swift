import Foundation

/// A daily time range, such as 09:00–18:00 or 22:00–06:00 (crossing midnight).
///
/// Both ends are inclusive and use the device's time zone.
public struct TimeWindow: Sendable, Codable, Hashable {
    /// Minutes since midnight, 0...1439.
    public let startMinute: Int
    /// Minutes since midnight, 0...1439.
    public let endMinute: Int

    public init?(startMinute: Int, endMinute: Int) {
        guard (0..<1440).contains(startMinute), (0..<1440).contains(endMinute) else { return nil }
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    /// Parses two "HH:mm" strings. Returns `nil` when either one is missing or invalid.
    public init?(start: String?, end: String?) {
        guard let start = start.flatMap(Self.minutes(from:)),
            let end = end.flatMap(Self.minutes(from:))
        else { return nil }
        self.init(startMinute: start, endMinute: end)
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)

        if startMinute <= endMinute {
            return minute >= startMinute && minute <= endMinute
        }
        // Crosses midnight, e.g. 22:00–06:00.
        return minute >= startMinute || minute <= endMinute
    }

    static func minutes(from text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 2,
            let hour = Int(parts[0]), (0..<24).contains(hour),
            let minute = Int(parts[1]), (0..<60).contains(minute)
        else { return nil }
        return hour * 60 + minute
    }
}
