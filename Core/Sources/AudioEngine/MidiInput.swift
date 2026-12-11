/// One thing a MIDI device said, reduced to what the sampler acts on.
public enum MidiMessage: Sendable, Hashable {
    case noteOn(note: Int, velocity: Int)
    case noteOff(note: Int)
    case control(number: Int, value: Int)
    case start
    case stop
    /// A device was plugged in or removed.
    case setupChanged

    /// Reads one Universal MIDI Packet word carrying a MIDI 1.0 message.
    public static func parse(word: UInt32) -> MidiMessage? {
        let status = Int((word >> 16) & 0xFF)
        let first = Int((word >> 8) & 0x7F)
        let second = Int(word & 0x7F)
        switch word >> 28 {
        case 0x1:
            // System real-time: transport from a sequencer or drum machine.
            switch status {
            case 0xFA, 0xFB: return .start
            case 0xFC: return .stop
            default: return nil
            }
        case 0x2:
            switch status & 0xF0 {
            case 0x90: return second > 0 ? .noteOn(note: first, velocity: second) : .noteOff(note: first)
            case 0x80: return .noteOff(note: first)
            case 0xB0: return .control(number: first, value: second)
            default: return nil
            }
        default:
            return nil
        }
    }
}

#if canImport(CoreMIDI)
import CoreMIDI

/// Listens to every MIDI source on the system and to a virtual port other apps can send to.
public final class MidiInput: Sendable {
    /// Messages in the order they arrived. Read from one task only.
    public let messages: AsyncStream<MidiMessage>
    private let client: MIDIClientRef
    private let port: MIDIPortRef
    private let destination: MIDIEndpointRef

    /// Returns nil when the system refuses a MIDI client, as it does where MIDI is unavailable.
    public init?(name: String) {
        let (stream, continuation) = AsyncStream.makeStream(of: MidiMessage.self, bufferingPolicy: .bufferingNewest(256))
        var client = MIDIClientRef()
        let created = MIDIClientCreateWithBlock(name as CFString, &client) { notification in
            if notification.pointee.messageID == .msgSetupChanged {
                continuation.yield(.setupChanged)
            }
        }
        guard created == noErr else { return nil }
        // Called on a high-priority thread owned by the system; it only parses and hands over.
        let receive: MIDIReceiveBlock = { list, _ in
            for packet in list.unsafeSequence() {
                let count = min(Int(packet.pointee.wordCount), 64)
                Swift.withUnsafeBytes(of: packet.pointee.words) { raw in
                    for index in 0..<count {
                        let word = raw.load(fromByteOffset: index * MemoryLayout<UInt32>.size, as: UInt32.self)
                        if let message = MidiMessage.parse(word: word) {
                            continuation.yield(message)
                        }
                    }
                }
            }
        }
        var port = MIDIPortRef()
        guard MIDIInputPortCreateWithProtocol(client, "\(name) In" as CFString, ._1_0, &port, receive) == noErr else {
            MIDIClientDispose(client)
            return nil
        }
        var destination = MIDIEndpointRef()
        // Optional: without it, hardware still works; only other apps cannot find the sampler.
        _ = MIDIDestinationCreateWithProtocol(client, name as CFString, ._1_0, &destination, receive)
        self.client = client
        self.port = port
        self.destination = destination
        messages = stream
    }

    deinit {
        MIDIClientDispose(client)
    }

    /// Connects every source present right now. Call again after `.setupChanged`.
    /// Returns how many hardware or app sources are connected.
    @discardableResult
    public func connectAllSources() -> Int {
        let count = MIDIGetNumberOfSources()
        for index in 0..<count {
            MIDIPortConnectSource(port, MIDIGetSource(index), nil)
        }
        return count
    }
}
#endif
