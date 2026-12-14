import Foundation
import os

/// How much the SDK writes to the unified log (Console.app, subsystem `com.egoiapp.pushkit`).
public enum LogLevel: Int, Sendable, Comparable {
    case none = 0
    case error = 1
    case info = 2
    case debug = 3

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// SDK logger. Messages never include the SDK key, tokens are truncated.
package struct EgoiLog: Sendable {
    private static let level = OSAllocatedUnfairLock(initialState: LogLevel.error)

    package static var currentLevel: LogLevel {
        get { level.withLock { $0 } }
        set { level.withLock { $0 = newValue } }
    }

    private let logger: Logger

    package init(_ category: String) {
        logger = Logger(subsystem: "com.egoiapp.pushkit", category: category)
    }

    package func error(_ message: @autoclosure () -> String) {
        guard Self.currentLevel >= .error else { return }
        let text = message()
        logger.error("\(text, privacy: .public)")
    }

    package func info(_ message: @autoclosure () -> String) {
        guard Self.currentLevel >= .info else { return }
        let text = message()
        logger.info("\(text, privacy: .public)")
    }

    package func debug(_ message: @autoclosure () -> String) {
        guard Self.currentLevel >= .debug else { return }
        let text = message()
        logger.debug("\(text, privacy: .public)")
    }

    /// First and last characters only, for logging tokens.
    package static func redact(_ value: String) -> String {
        guard value.count > 12 else { return "…" }
        return "\(value.prefix(6))…\(value.suffix(4))"
    }
}
