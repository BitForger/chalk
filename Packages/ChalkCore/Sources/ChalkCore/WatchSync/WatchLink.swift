#if os(iOS) || os(watchOS)
import Foundation
import WatchConnectivity

/// The WatchConnectivity session, for both sides.
///
/// Callbacks arrive on a background queue. They are decoded there and handed over through `events`,
/// which keeps their order and lets a main-actor owner read them one by one.
public final class WatchLink: NSObject, WCSessionDelegate, Sendable {
    public enum Event: Sendable {
        case received(WatchMessage)
        /// Activation, pairing, installation or reachability changed.
        case statusChanged
        /// A live message did not arrive.
        case sendFailed
    }

    public let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private static let key = "chalk"

    public override init() {
        (events, continuation) = AsyncStream.makeStream()
        super.init()
    }

    deinit { continuation.finish() }

    public static var isSupported: Bool { WCSession.isSupported() }

    public func activate() {
        guard Self.isSupported else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    public var isActivated: Bool { Self.isSupported && WCSession.default.activationState == .activated }
    public var hasContentPending: Bool { WCSession.default.hasContentPending }
    public var isReachable: Bool { isActivated && WCSession.default.isReachable }

    /// Without an app on the other side there is nobody to send to, and trying is an error.
    private var canSend: Bool {
        #if os(iOS)
        isWatchAppInstalled
        #else
        isActivated
        #endif
    }

    #if os(iOS)
    public var isPaired: Bool { isActivated && WCSession.default.isPaired }
    public var isWatchAppInstalled: Bool { isPaired && WCSession.default.isWatchAppInstalled }
    #endif

    /// Replaces the state the other side reads when it next wakes up.
    public func setLatest(_ message: WatchMessage) throws {
        guard canSend else { return }
        try WCSession.default.updateApplicationContext([Self.key: message.encoded()])
    }

    /// Delivers now, waking the phone app if needed. Reports `sendFailed` if it does not arrive.
    public func sendLive(_ message: WatchMessage) throws {
        let continuation = continuation
        try WCSession.default.sendMessage([Self.key: message.encoded()], replyHandler: nil) { _ in
            continuation.yield(.sendFailed)
        }
    }

    /// Delivers for certain, even after this app has closed. Replaces earlier transfers that are still waiting,
    /// because every message contains all that is still relevant.
    public func queue(_ message: WatchMessage) throws {
        guard canSend else { return }
        let payload = try [Self.key: message.encoded()]
        let earlier = WCSession.default.outstandingUserInfoTransfers
        WCSession.default.transferUserInfo(payload)
        earlier.forEach { $0.cancel() }
    }

    private func receive(_ payload: [String: Any]) {
        guard let data = payload[Self.key] as? Data, let message = WatchMessage(data: data) else { return }
        continuation.yield(.received(message))
    }

    public func session(
        _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
    ) {
        receive(session.receivedApplicationContext)
        continuation.yield(.statusChanged)
    }

    public func sessionReachabilityDidChange(_ session: WCSession) { continuation.yield(.statusChanged) }
    public func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { receive(context) }
    public func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
    public func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }

    #if os(iOS)
    public func sessionWatchStateDidChange(_ session: WCSession) { continuation.yield(.statusChanged) }
    public func sessionDidBecomeInactive(_ session: WCSession) { continuation.yield(.statusChanged) }
    /// The user switched to another watch.
    public func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
#endif
