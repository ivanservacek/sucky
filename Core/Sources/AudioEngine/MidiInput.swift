/// One thing a MIDI device said, reduced to what the sampler acts on.
public enum MidiMessage: Sendable, Hashable {
    case noteOn(note: Int, velocity: Int)
    case noteOff(note: Int)
    case control(number: Int, value: Int)
    case start
    case stop
    /// One of the 24 clock pulses a sequencer sends per beat, with its arrival time in seconds.
    case clock(seconds: Double)
    /// A device was plugged in or removed.
    case setupChanged

    /// Reads one Universal MIDI Packet word carrying a MIDI 1.0 message.
    public static func parse(word: UInt32, seconds: Double = 0) -> MidiMessage? {
        let status = Int((word >> 16) & 0xFF)
        let first = Int((word >> 8) & 0x7F)
        let second = Int(word & 0x7F)
        switch word >> 28 {
        case 0x1:
            // System real-time: transport from a sequencer or drum machine.
            switch status {
            case 0xFA, 0xFB: return .start
            case 0xFC: return .stop
            case 0xF8: return .clock(seconds: seconds)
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

/// Works out the tempo of an outside sequencer from its clock pulses, once per beat.
public struct ClockFollower: Sendable {
    public static let pulsesPerBeat = 24
    /// A longer silence than this means the sender stopped; the next pulse starts a new count.
    public static let timeout = 0.5

    private var lastPulse: Double?
    private var beatStart: Double?
    private var pulses = 0

    public init() {}

    /// Feed every pulse. Returns beats per minute each time a full beat has gone by.
    public mutating func pulse(at seconds: Double) -> Double? {
        if let lastPulse, seconds - lastPulse > Self.timeout || seconds < lastPulse {
            beatStart = nil
        }
        lastPulse = seconds
        guard let start = beatStart else {
            beatStart = seconds
            pulses = 0
            return nil
        }
        pulses += 1
        guard pulses == Self.pulsesPerBeat else { return nil }
        beatStart = seconds
        pulses = 0
        let beat = seconds - start
        return beat > 0 ? 60 / beat : nil
    }
}

/// Works out when the clock pulses for other gear are due, 24 per beat.
public struct ClockSchedule: Sendable {
    /// When the next pulse goes out, in seconds on the host clock.
    public private(set) var nextPulse: Double

    public init(startingAt seconds: Double) {
        nextPulse = seconds
    }

    /// The pulses due before `horizon`, at the tempo in force right now. Each call carries
    /// on where the last one stopped, so a tempo change takes hold from the next pulse.
    public mutating func pulses(until horizon: Double, tempo: Double) -> [Double] {
        let interval = 60 / max(1, tempo) / Double(ClockFollower.pulsesPerBeat)
        var due: [Double] = []
        while nextPulse < horizon {
            due.append(nextPulse)
            nextPulse += interval
        }
        return due
    }
}

#if canImport(CoreMIDI)
import CoreMIDI

/// Sends transport and clock to every MIDI destination and to a virtual port other apps can read.
public final class MidiOutput: Sendable {
    public enum Signal: UInt32, Sendable {
        case clock = 0x10F8_0000
        case start = 0x10FA_0000
        case stop = 0x10FC_0000
    }

    private let client: MIDIClientRef
    private let port: MIDIPortRef
    private let source: MIDIEndpointRef
    private let unitsPerSecond: Double
    private let onlyDestination: String?

    /// With `onlyDestination`, signals go to the destination of that name and nowhere else.
    public init?(name: String, onlyDestination: String? = nil) {
        self.onlyDestination = onlyDestination
        var client = MIDIClientRef()
        guard MIDIClientCreateWithBlock("\(name) Out" as CFString, &client, nil) == noErr else { return nil }
        var port = MIDIPortRef()
        guard MIDIOutputPortCreate(client, "\(name) Out" as CFString, &port) == noErr else {
            MIDIClientDispose(client)
            return nil
        }
        var source = MIDIEndpointRef()
        _ = MIDISourceCreateWithProtocol(client, "\(name) Clock" as CFString, ._1_0, &source)
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        unitsPerSecond = Double(timebase.denom) / Double(max(1, timebase.numer)) * 1_000_000_000
        self.client = client
        self.port = port
        self.source = source
    }

    deinit {
        MIDIClientDispose(client)
    }

    private static func name(of endpoint: MIDIEndpointRef) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// The host clock right now, in seconds, on the scale `send` expects.
    public var now: Double {
        Double(mach_absolute_time()) / unitsPerSecond
    }

    /// Hands the signal to the system to deliver at exactly `seconds` on the host clock.
    public func send(_ signal: Signal, at seconds: Double) {
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        var word = signal.rawValue
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, MIDITimeStamp(max(0, seconds) * unitsPerSecond), 1, &word)
        for index in 0..<MIDIGetNumberOfDestinations() {
            let destination = MIDIGetDestination(index)
            if let onlyDestination, Self.name(of: destination) != onlyDestination { continue }
            MIDISendEventList(port, destination, &list)
        }
        if source != 0, onlyDestination == nil {
            MIDIReceivedEventList(source, &list)
        }
    }
}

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
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let secondsPerUnit = Double(timebase.numer) / Double(max(1, timebase.denom)) / 1_000_000_000
        let receive: MIDIReceiveBlock = { list, _ in
            for packet in list.unsafeSequence() {
                // A stamp of zero means "now".
                let stamp = packet.pointee.timeStamp == 0 ? mach_absolute_time() : packet.pointee.timeStamp
                let seconds = Double(stamp) * secondsPerUnit
                let count = min(Int(packet.pointee.wordCount), 64)
                Swift.withUnsafeBytes(of: packet.pointee.words) { raw in
                    for index in 0..<count {
                        let word = raw.load(fromByteOffset: index * MemoryLayout<UInt32>.size, as: UInt32.self)
                        if let message = MidiMessage.parse(word: word, seconds: seconds) {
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
