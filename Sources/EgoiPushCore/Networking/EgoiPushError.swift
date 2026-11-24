import Foundation

/// Errors thrown or reported by the SDK.
public enum EgoiPushError: Error, Sendable, Equatable, LocalizedError {
    /// A value in `EgoiPush.Configuration` is missing or invalid. The message says which one.
    case invalidConfiguration(String)
    /// A method was called before `EgoiPush.configure(_:)`.
    case notConfigured
    /// Firebase hasn't produced a registration token yet. The SDK sends it as soon as it has one.
    case missingToken
    /// The user didn't allow notifications.
    case permissionDenied
    /// The message has no contact, so E-goi can't attribute the event.
    case missingContact
    /// E-goi answered with an HTTP error.
    case http(statusCode: Int)
    /// E-goi answered but didn't confirm success.
    case rejected
    /// The request didn't reach E-goi (offline, timeout, TLS…).
    case network(String)

    /// Whether trying again later can succeed.
    public var isRetryable: Bool {
        switch self {
        case .network: return true
        case .http(let code): return code == 408 || code == 429 || code >= 500
        default: return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let reason): return "Invalid EgoiPushKit configuration: \(reason)"
        case .notConfigured: return "EgoiPushKit is not configured. Call EgoiPush.configure(_:) first."
        case .missingToken: return "There is no Firebase registration token yet."
        case .permissionDenied: return "The user did not allow notifications."
        case .missingContact: return "The message has no contact ID."
        case .http(let code): return "E-goi returned HTTP \(code)."
        case .rejected: return "E-goi did not confirm the request."
        case .network(let reason): return "Network error: \(reason)"
        }
    }
}
