import UIKit
import UserNotifications

/// Entry point of the E-goi push SDK.
///
/// ```swift
/// FirebaseApp.configure()
/// try EgoiPush.configure(.init(appID: "…", sdkKey: "…", appGroup: "group.com.yourcompany.app"))
/// EgoiPush.shared.delegate = self
/// ```
@MainActor
public final class EgoiPush {
    public static let shared = EgoiPush()

    public weak var delegate: EgoiPushDelegate?

    /// Location permission requests, needed for geopush.
    public let location = LocationPermissions()

    private var runtime: Runtime?
    private var observers: [NSObjectProtocol] = []
    private let log = EgoiLog("sdk")

    private init() {}

    // MARK: - Configuration

    /// Starts the SDK. Call it in `application(_:didFinishLaunchingWithOptions:)`, after
    /// `FirebaseApp.configure()`, so taps that launched the app are handled.
    ///
    /// Calling it again with the same configuration does nothing; with a different one, the SDK
    /// restarts with the new values and keeps its stored state.
    public static func configure(_ configuration: Configuration) throws {
        try shared.configure(configuration)
    }

    /// Whether ``configure(_:)`` has succeeded.
    public var isConfigured: Bool { runtime != nil }

    func configure(_ configuration: Configuration) throws {
        try configuration.validate()
        if runtime?.configuration == configuration { return }

        guard let group = AppGroup(identifier: configuration.appGroup) else {
            throw EgoiPushError.invalidConfiguration(
                "the App Group '\(configuration.appGroup)' is not available. Add it to the app's entitlements (Signing & Capabilities → App Groups)."
            )
        }
        EgoiLog.currentLevel = configuration.logLevel

        let credentials = Credentials(appID: configuration.appID, sdkKey: configuration.sdkKey, baseURL: configuration.server.url)
        try KeychainCredentialStore(accessGroup: configuration.appGroup).save(credentials)

        runtime?.stop()
        let runtime = Runtime(configuration: configuration, group: group, credentials: credentials, push: self)
        self.runtime = runtime
        runtime.start()
        observeLifecycle()
        log.info("Configured for app \(configuration.appID)")
    }

    // MARK: - Permissions and registration

    /// Asks the user to allow notifications and registers with APNs.
    ///
    /// The SDK never asks on its own: call this when it makes sense in your app.
    /// - Returns: Whether notifications are allowed.
    @discardableResult
    public func requestNotificationAuthorization(
        options: UNAuthorizationOptions = [.alert, .sound, .badge]
    ) async throws -> Bool {
        let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: options)
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return granted
    }

    /// Links this device to a contact of the E-goi list, using a list field (for example `email`).
    ///
    /// The identity is saved: if Firebase has no token yet, this throws ``EgoiPushError/missingToken``
    /// and the SDK registers the device with this identity as soon as the token arrives.
    public func identify(field: String, value: String) async throws {
        let field = field.trimmingCharacters(in: .whitespaces)
        let value = value.trimmingCharacters(in: .whitespaces)
        guard !field.isEmpty, !value.isEmpty else {
            throw EgoiPushError.invalidConfiguration("identify(field:value:) needs a non-empty field and value")
        }
        try await requireRuntime().registrar.identify(ContactIdentity(field: field, value: value))
    }

    /// Registers the device in E-goi without linking it to a contact.
    /// The SDK already does this automatically; call it to get the result.
    public func register() async throws {
        try await requireRuntime().registrar.registerNow()
    }

    // MARK: - Notifications

    /// Call from `application(_:didReceiveRemoteNotification:)`.
    ///
    /// - Returns: `nil` when the notification isn't from E-goi.
    public func didReceiveRemoteNotification(_ userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult? {
        guard let message = EgoiPayload.message(from: userInfo) else { return nil }
        guard let runtime else {
            log.error("E-goi notification received before EgoiPush.configure(_:)")
            return .failed
        }
        await flushEvents()
        if message.geo != nil, let geo = runtime.geoPush {
            return await geo.schedule(message) ? .newData : .noData
        }
        return .noData
    }

    /// Manual mode: call from `userNotificationCenter(_:willPresent:)`.
    ///
    /// - Returns: How to show the notification, or `nil` when it isn't from E-goi.
    public func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        guard EgoiPayload.message(from: notification.request.content.userInfo) != nil else { return nil }
        return runtime?.configuration.foregroundPresentation ?? [.banner, .list, .sound, .badge]
    }

    /// Manual mode: call from `userNotificationCenter(_:didReceive:)`.
    ///
    /// - Returns: `false` when the notification isn't from E-goi, so your app can handle it.
    @discardableResult
    public func handle(_ response: UNNotificationResponse) async -> Bool {
        guard let message = EgoiPayload.message(from: response.notification.request.content.userInfo) else {
            return false
        }
        await handle(NotificationInteraction(actionIdentifier: response.actionIdentifier), message: message)
        return true
    }

    /// The E-goi message carried by a notification's `userInfo`, or `nil`.
    public static func message(from userInfo: [AnyHashable: Any]) -> EgoiMessage? {
        EgoiPayload.message(from: userInfo)
    }

    // MARK: - Actions and events

    /// Reports "opened" and opens the action link. Use it from your own dialog.
    public func performAction(for message: EgoiMessage) async {
        await trackQuietly(.opened, message)
        if let action = message.action {
            runtime?.actions.perform(action, for: message)
        }
    }

    /// Reports "canceled". Use it from your own dialog.
    public func dismissAction(for message: EgoiMessage) async {
        await trackQuietly(.canceled, message)
    }

    /// Reports an event to E-goi.
    ///
    /// The event is stored first and sent right away; if the device is offline it is sent later.
    /// Throws only when it can never be sent (SDK not configured, message without contact).
    public func track(_ event: EgoiEvent, for message: EgoiMessage) async throws {
        let runtime = try requireRuntime()
        await runtime.outbox.enqueue(try EventRecord(event: event, message: message))
        await flushEvents()
    }

    // MARK: - Internals

    func handle(_ interaction: NotificationInteraction, message: EgoiMessage) async {
        guard let runtime else {
            log.error("E-goi notification opened before EgoiPush.configure(_:)")
            return
        }
        await runtime.router.handle(interaction, message: message)
    }

    func showDialog(for message: EgoiMessage) async {
        guard let action = message.action, let runtime else { return }
        guard delegate?.egoiPush(self, shouldPresentDialogFor: message) ?? true else { return }
        await runtime.dialog.present(
            message,
            action: action,
            onConfirm: { [weak self] in Task { await self?.performAction(for: message) } },
            onCancel: { [weak self] in Task { await self?.dismissAction(for: message) } }
        )
    }

    func trackQuietly(_ event: EgoiEvent, _ message: EgoiMessage) async {
        do {
            try await track(event, for: message)
        } catch let error as EgoiPushError {
            log.info("Event \(event.rawValue) not reported: \(error.localizedDescription)")
        } catch {}
    }

    func report(_ error: EgoiPushError) {
        delegate?.egoiPush(self, didFailWith: error)
    }

    func flushEvents() async {
        guard let runtime else { return }
        let task = BackgroundTask(name: "EgoiPushKit events")
        defer { task.end() }
        await runtime.outbox.flush()
    }

    private func requireRuntime() throws -> Runtime {
        guard let runtime else { throw EgoiPushError.notConfigured }
        return runtime
    }

    private func observeLifecycle() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task {
                        await self.flushEvents()
                        await self.runtime?.registrar.syncInBackground()
                    }
                }
            })
        observers.append(
            center.addObserver(forName: FirebaseToken.refreshedNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { await self.runtime?.registrar.refreshToken() }
                }
            })
    }
}

/// Everything built from a configuration.
@MainActor
private final class Runtime {
    let configuration: EgoiPush.Configuration
    let group: AppGroup
    let outbox: EventOutbox
    let categories: CategoryRegistry
    let registrar: TokenRegistrar
    let badge: BadgeManager
    let dialog = DialogPresenter()
    let actions: ActionRouter
    let router: NotificationRouter
    let geoPush: GeoPushEngine?
    private var proxy: AutomaticNotificationProxy?

    init(configuration: EgoiPush.Configuration, group: AppGroup, credentials: Credentials, push: EgoiPush) {
        self.configuration = configuration
        self.group = group

        let client = EgoiAPIClient(credentials: credentials)
        outbox = EventOutbox(directory: group.outboxDirectory) { client }
        categories = CategoryRegistry(store: group.store)
        badge = BadgeManager(policy: configuration.badgePolicy, store: group.store)
        registrar = TokenRegistrar(
            appID: configuration.appID,
            store: group.store,
            client: client,
            onError: { [weak push] in push?.report($0) }
        )

        actions = ActionRouter { [weak push] url, message in
            guard let push, let delegate = push.delegate else { return false }
            delegate.egoiPush(push, didReceiveDeepLink: url, message: message)
            return true
        }

        let categories = categories
        let badge = badge
        router = NotificationRouter(
            handlers: .init(
                showDialog: { [weak push] in await push?.showDialog(for: $0) },
                performAction: { [weak push] in await push?.performAction(for: $0) },
                track: { [weak push] in await push?.trackQuietly($0, $1) },
                didOpen: { [weak push] message in
                    guard let push else { return }
                    push.delegate?.egoiPush(push, didOpen: message)
                },
                cleanUp: { message in
                    await categories.remove(forMessageHash: message.hash)
                    await badge.didOpenNotification()
                }
            ))

        if configuration.geoPushEnabled {
            let scheduler = LocalNotificationScheduler(categories: categories, downloader: AttachmentDownloader())
            geoPush = GeoPushEngine(store: group.store) { [weak push] message in
                do {
                    try await scheduler.show(message, badge: badge.nextValueForLocalNotification())
                    await push?.trackQuietly(.received, message)
                } catch {
                    EgoiLog("geopush").error("Could not show geopush \(message.hash): \(error.localizedDescription)")
                }
            }
        } else {
            geoPush = nil
        }

        if configuration.integration == .automatic {
            proxy = AutomaticNotificationProxy(presentation: configuration.foregroundPresentation) { [weak push] interaction, message in
                await push?.handle(interaction, message: message)
            }
        }
    }

    func start() {
        proxy?.install()
        let categories = categories
        let geoPush = geoPush
        let registrar = registrar
        Task {
            await categories.prune()
            await geoPush?.start()
            await registrar.refreshToken()
        }
    }

    func stop() {
        registrar.cancel()
        geoPush?.stop()
    }
}
