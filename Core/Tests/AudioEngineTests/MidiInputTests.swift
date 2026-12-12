#if canImport(CoreMIDI)
import AudioEngine
import CoreMIDI
import Foundation
import Testing

@Suite struct MidiInputTests {
    /// Sends real messages through the system MIDI server into the virtual port.
    @Test func messagesSentToTheVirtualPortArriveInOrder() async throws {
        let name = "SuckyTest-\(UUID().uuidString.prefix(8))"
        // A machine without a MIDI server cannot run this; that is not a failure of the code.
        guard let input = MidiInput(name: name) else { return }
        var client = MIDIClientRef()
        #expect(MIDIClientCreateWithBlock("\(name)-sender" as CFString, &client, nil) == noErr)
        defer { MIDIClientDispose(client) }
        var port = MIDIPortRef()
        #expect(MIDIOutputPortCreate(client, "out" as CFString, &port) == noErr)
        var destination: MIDIEndpointRef?
        for index in 0..<MIDIGetNumberOfDestinations() {
            let endpoint = MIDIGetDestination(index)
            var value: Unmanaged<CFString>?
            if MIDIObjectGetStringProperty(endpoint, kMIDIPropertyName, &value) == noErr,
               let found = value?.takeRetainedValue() as String?, found == name {
                destination = endpoint
            }
        }
        let target = try #require(destination)
        for word in [0x2090_2464, 0x20B0_1540, 0x2080_2400] as [UInt32] {
            var list = MIDIEventList()
            var value = word
            let packet = MIDIEventListInit(&list, ._1_0)
            _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &value)
            #expect(MIDISendEventList(port, target, &list) == noErr)
        }
        let received = await withTaskGroup(of: [MidiMessage].self) { group in
            group.addTask {
                var messages: [MidiMessage] = []
                for await message in input.messages where message != .setupChanged {
                    messages.append(message)
                    if messages.count == 3 { break }
                }
                return messages
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return []
            }
            let first = await group.next() ?? []
            group.cancelAll()
            return first
        }
        #expect(received == [.noteOn(note: 36, velocity: 100), .control(number: 21, value: 64), .noteOff(note: 36)])
    }
}
#endif

@Test func clockFollowerReportsTempoOncePerBeat() {
    var follower = ClockFollower()
    var reported: [Double] = []
    // 125 beats per minute: a pulse every 20 milliseconds.
    for pulse in 0...48 {
        if let tempo = follower.pulse(at: 10 + Double(pulse) * 0.02) {
            reported.append(tempo)
        }
    }
    #expect(reported.count == 2)
    #expect(reported.allSatisfy { abs($0 - 125) < 0.01 })
}

@Test func clockFollowerStartsOverAfterSilence() {
    var follower = ClockFollower()
    for pulse in 0..<12 {
        #expect(follower.pulse(at: Double(pulse) * 0.02) == nil)
    }
    // The sender stopped for three seconds; the gap must not count as one slow beat.
    var reported: [Double] = []
    for pulse in 0...24 {
        if let tempo = follower.pulse(at: 3 + Double(pulse) * 0.025) {
            reported.append(tempo)
        }
    }
    #expect(reported.count == 1)
    #expect(abs((reported.first ?? 0) - 100) < 0.01)
}

@Test(arguments: [0.75, 1.5])
func stretchChangesLengthButNotPitch(ratio: Double) {
    let rate = 48_000.0
    let tone = (0..<48_000).map { Float(sin(2 * Double.pi * 220 * Double($0) / rate)) * 0.8 }
    let stretched = TimeStretch.stretch(tone, ratio: ratio)
    #expect(stretched.count == Int(48_000 * ratio))
    func crossings(_ samples: [Float]) -> Int {
        zip(samples, samples.dropFirst()).count { $0 < 0 && $1 >= 0 }
    }
    // Same pitch means the same number of cycles per second.
    let cyclesPerSecond = Double(crossings(stretched)) / (Double(stretched.count) / rate)
    #expect(abs(cyclesPerSecond - 220) < 4)
    let loudness = sqrt(stretched.reduce(0) { $0 + $1 * $1 } / Float(stretched.count))
    #expect(abs(loudness - 0.8 / Float(2).squareRoot()) < 0.06)
    #expect(stretched.allSatisfy { $0.isFinite && abs($0) <= 1 })
}

@Test func fitPicksTheNearestWholeBeats() {
    // 1.9 seconds at 120 is 3.8 beats: stretch a little to make four.
    let fit = TimeStretch.fit(seconds: 1.9, tempo: 120)
    #expect(fit.beats == 4)
    #expect(abs(fit.ratio - 4 / 3.8) < 0.0001)
    #expect(TimeStretch.fit(seconds: 0.5, tempo: 120).beats == 1)
    #expect(TimeStretch.stretch([0, 1, 0], ratio: 2) == [0, 1, 0])
}
