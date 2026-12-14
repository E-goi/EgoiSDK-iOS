import Foundation

/// `EgoiPushKit/1.0.0 (iOS 26.1; iPhone17,3)`, sent with every request so E-goi can tell
/// which SDK version, OS version and device model made it.
package enum UserAgent {
    package static let value: String = {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion =
            os.patchVersion > 0
            ? "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
            : "\(os.majorVersion).\(os.minorVersion)"
        return "EgoiPushKit/\(SDKVersion.current) (iOS \(osVersion); \(deviceModel))"
    }()

    private static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &buffer, &size, nil, 0)
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
