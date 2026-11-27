import CryptoKit
import FirebaseCore
import FirebaseMessaging
import Foundation

/// What has been sent to E-goi, persisted in the App Group.
struct TokenState: Codable, Equatable {
    var token: String?
    var identity: ContactIdentity?
    /// Fingerprint of the last (appID, token, identity) E-goi confirmed.
    var syncedFingerprint: String?

    func fingerprint(appID: String) -> String? {
        guard let token else { return nil }
        let raw = [appID, token, identity?.field ?? "", identity?.value ?? ""].joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Keeps the Firebase token registered in E-goi.
///
/// - Registers only when the token, the identity or the app changes, or a previous attempt failed.
/// - Retries network and server errors with backoff (5 s, 10 s, 20 s, 40 s, 80 s) and again
///   every time the app becomes active.
@MainActor
final class TokenRegistrar {
    typealias TokenProvider = @MainActor () async -> String?

    private let appID: String
    private let store: SharedStore
    private let client: EgoiAPIClient
    private let tokenProvider: TokenProvider
    private let retryDelays: [Duration]
    private let onError: @MainActor (EgoiPushError) -> Void
    private let log = EgoiLog("registration")
    private var retryTask: Task<Void, Never>?
    private var isSyncing = false

    init(
        appID: String,
        store: SharedStore,
        client: EgoiAPIClient,
        retryDelays: [Duration] = [5, 10, 20, 40, 80].map { .seconds($0) },
        tokenProvider: @escaping TokenProvider = FirebaseToken.current,
        onError: @escaping @MainActor (EgoiPushError) -> Void = { _ in }
    ) {
        self.appID = appID
        self.store = store
        self.client = client
        self.retryDelays = retryDelays
        self.tokenProvider = tokenProvider
        self.onError = onError
    }

    var state: TokenState { store.value(TokenState.self, for: .tokenState) ?? TokenState() }

    var isSynced: Bool {
        let state = state
        return state.fingerprint(appID: appID) != nil && state.fingerprint(appID: appID) == state.syncedFingerprint
    }

    /// Reads the current token from Firebase and registers it if it changed.
    func refreshToken() async {
        if let token = await tokenProvider(), token != state.token {
            log.info("Firebase token \(EgoiLog.redact(token))")
            update { $0.token = token }
        }
        await syncInBackground()
    }

    /// Links the device to a contact and registers it.
    func identify(_ identity: ContactIdentity) async throws {
        update { $0.identity = identity }
        try await registerNow()
    }

    /// Registers the token, throwing if it fails. Retries in the background on retryable errors.
    func registerNow() async throws {
        if state.token == nil, let token = await tokenProvider() {
            update { $0.token = token }
        }
        guard state.token != nil else {
            // The identity is saved; it is sent as soon as Firebase provides a token.
            throw EgoiPushError.missingToken
        }
        do {
            try await sync()
        } catch let error as EgoiPushError {
            if error.isRetryable { scheduleRetry(attempt: 0) }
            throw error
        }
    }

    /// Registers if needed. Errors are logged and retried, not thrown.
    func syncInBackground() async {
        do {
            try await sync()
        } catch let error as EgoiPushError {
            log.error("Token registration failed: \(error.localizedDescription)")
            onError(error)
            if error.isRetryable { scheduleRetry(attempt: 0) }
        } catch {}
    }

    func cancel() {
        retryTask?.cancel()
        retryTask = nil
    }

    private func sync() async throws {
        let current = state
        guard let token = current.token, let fingerprint = current.fingerprint(appID: appID) else { return }
        guard fingerprint != current.syncedFingerprint else { return }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        try await client.registerToken(token, identity: current.identity)
        // Only mark as synced if nothing changed while the request was in flight.
        if state.fingerprint(appID: appID) == fingerprint {
            update { $0.syncedFingerprint = fingerprint }
        }
        retryTask?.cancel()
        retryTask = nil
        log.info("Token registered in E-goi")
    }

    private func scheduleRetry(attempt: Int) {
        guard attempt < retryDelays.count else {
            log.error("Token registration gave up after \(retryDelays.count) retries; it will be tried again on the next launch")
            return
        }
        retryTask?.cancel()
        let delay = retryDelays[attempt]
        log.info("Token registration will be retried in \(delay) (retry \(attempt + 1) of \(retryDelays.count))")
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            do {
                try await self.sync()
            } catch let error as EgoiPushError where error.isRetryable {
                self.scheduleRetry(attempt: attempt + 1)
            } catch {}
        }
    }

    private func update(_ change: (inout TokenState) -> Void) {
        var state = state
        change(&state)
        store.set(state, for: .tokenState)
    }
}

/// The E-goi API sends pushes to FCM registration tokens.
///
/// Firebase 13 deprecates the token API in favour of an opt-in "Installation ID" mode
/// (`FirebaseMessagingInstallationIdEnabled` in Info.plist), where no token exists. Until E-goi
/// supports installation IDs, the SDK keeps using tokens and reports that mode as an error.
enum FirebaseToken {
    /// Value of `Notification.Name.MessagingRegistrationTokenRefreshed` (deprecated in Firebase 13,
    /// still posted while tokens are used).
    static let refreshedNotification = Notification.Name("com.firebase.messaging.notif.fcm-token-refreshed")

    @MainActor
    static func current() async -> String? {
        let log = EgoiLog("registration")
        guard FirebaseApp.app() != nil else {
            log.error("Firebase is not configured. Call FirebaseApp.configure() before EgoiPush.configure(_:).")
            return nil
        }
        let messaging = Messaging.messaging()
        guard !messaging.isInstallationIdEnabled else {
            log.error(
                "FirebaseMessagingInstallationIdEnabled is on: Firebase produces no FCM token and E-goi can't reach this device. Remove that Info.plist key."
            )
            return nil
        }
        do {
            return try await (messaging as any FCMTokenFetching).token()
        } catch {
            // Usually: the APNs token isn't available yet. Firebase posts a refresh notification later.
            log.info("Firebase token not available yet: \(error.localizedDescription)")
            if error.localizedDescription.localizedCaseInsensitiveContains("APNS") {
                log.error(
                    "Firebase has no APNs token. With SwiftUI, or if Firebase swizzling is off, set "
                        + "Messaging.messaging().apnsToken in application(_:didRegisterForRemoteNotificationsWithDeviceToken:)."
                )
            }
            return nil
        }
    }
}

/// Calls the token API through a protocol so its deprecation doesn't warn on every build.
private protocol FCMTokenFetching {
    func token() async throws -> String
}

extension Messaging: FCMTokenFetching {}
