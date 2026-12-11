import Foundation
import Model

/// A control message sent from the watch or a MIDI controller to the main app.
public enum RemoteCommand: Codable, Sendable, Hashable {
    case play
    case stop
    case setTempo(bpm: Double)
    case selectScene(index: Int)
    case punchIn(slot: Int, isHeld: Bool)

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(RemoteCommand.self, from: data)
    }
}
