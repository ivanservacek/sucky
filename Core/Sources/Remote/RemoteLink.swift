import Foundation

/// Something that came over the link between phone and watch.
public enum RemoteEvent: Sendable {
    case data(Data)
    /// The other side appeared or went away; a good moment to send fresh status.
    case linkChanged
}

#if canImport(WatchConnectivity)
import WatchConnectivity

/// The connection between the phone app and the watch app. Keep a strong reference to it.
public final class RemoteLink: NSObject, WCSessionDelegate, Sendable {
    private static let contextKey = "status"

    /// Everything received, in order. Read from one task only.
    public let incoming: AsyncStream<RemoteEvent>
    private let continuation: AsyncStream<RemoteEvent>.Continuation

    /// Returns nil on devices that cannot pair with a watch.
    public static func make() -> RemoteLink? {
        guard WCSession.isSupported() else { return nil }
        let link = RemoteLink()
        WCSession.default.delegate = link
        WCSession.default.activate()
        return link
    }

    private override init() {
        (incoming, continuation) = AsyncStream.makeStream(of: RemoteEvent.self, bufferingPolicy: .bufferingNewest(64))
        super.init()
    }

    /// Sends right now, or not at all: a late pad hit is worse than a missed one.
    public func send(_ data: Data) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
    }

    /// Sends state the other side should also find when it wakes up later.
    public func publish(_ data: Data) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        try? session.updateApplicationContext([Self.contextKey: data])
        if session.isReachable {
            session.sendMessageData(data, replyHandler: nil, errorHandler: nil)
        }
    }

    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        if let data = session.receivedApplicationContext[Self.contextKey] as? Data {
            continuation.yield(.data(data))
        }
        continuation.yield(.linkChanged)
    }

    public func sessionReachabilityDidChange(_ session: WCSession) {
        continuation.yield(.linkChanged)
    }

    public func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        continuation.yield(.data(messageData))
    }

    public func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let data = applicationContext[Self.contextKey] as? Data {
            continuation.yield(.data(data))
        }
    }

    #if os(iOS)
    public func sessionDidBecomeInactive(_ session: WCSession) {}

    public func sessionDidDeactivate(_ session: WCSession) {
        // The user switched watches; connect to the new one.
        session.activate()
    }
    #endif
}
#else
/// On platforms without a paired watch the link never exists.
public final class RemoteLink: Sendable {
    public let incoming: AsyncStream<RemoteEvent>

    public static func make() -> RemoteLink? { nil }

    private init() {
        incoming = AsyncStream { $0.finish() }
    }

    public func send(_ data: Data) {}
    public func publish(_ data: Data) {}
}
#endif
