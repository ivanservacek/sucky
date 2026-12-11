import Foundation
import Model

/// A control message sent from the watch to the main app.
public enum RemoteCommand: Codable, Sendable, Hashable {
    case play
    case stop
    case record
    case undo
    case ambient
    case setTempo(bpm: Double)
    case selectScene(index: Int)
    case punchIn(slot: Int, isHeld: Bool)
    /// A pad of the selected group going down or coming back up.
    case pad(index: Int, isDown: Bool)

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(RemoteCommand.self, from: data)
    }
}

/// What the main app tells the watch so its keys show the truth.
public struct RemoteStatus: Codable, Sendable, Hashable {
    public var isPlaying: Bool
    public var isRecording: Bool
    public var isAmbient: Bool
    public var tempo: Double
    /// The letter of the selected group.
    public var groupLabel: String
    /// Sample names of the selected group's pads; an empty string marks an empty pad.
    public var padNames: [String]

    public init(isPlaying: Bool, isRecording: Bool, isAmbient: Bool, tempo: Double, groupLabel: String, padNames: [String]) {
        self.isPlaying = isPlaying
        self.isRecording = isRecording
        self.isAmbient = isAmbient
        self.tempo = tempo
        self.groupLabel = groupLabel
        self.padNames = padNames
    }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(RemoteStatus.self, from: data)
    }
}
