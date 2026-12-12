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

    /// Clock sent with exact time stamps comes back at the tempo it was sent at.
    @Test func clockSentOutIsFollowedAtTheSameTempo() async throws {
        let name = "SuckyClock-\(UUID().uuidString.prefix(8))"
        guard let input = MidiInput(name: name), let output = MidiOutput(name: "\(name)-out", onlyDestination: name) else { return }
        let start = output.now + 0.1
        output.send(.start, at: start)
        var schedule = ClockSchedule(startingAt: start)
        for pulse in schedule.pulses(until: start + 1.2, tempo: 150) {
            output.send(.clock, at: pulse)
        }
        let tempos = await withTaskGroup(of: [Double].self) { group in
            group.addTask {
                var follower = ClockFollower()
                var found: [Double] = []
                for await message in input.messages {
                    if case .clock(let seconds) = message, let tempo = follower.pulse(at: seconds) {
                        found.append(tempo)
                        if found.count == 2 { break }
                    }
                }
                return found
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return []
            }
            let first = await group.next() ?? []
            group.cancelAll()
            return first
        }
        #expect(tempos.count == 2)
        #expect(tempos.allSatisfy { abs($0 - 150) < 1 })
    }
}
#endif

@Test func clockScheduleCarriesOnAcrossCallsAndTempoChanges() {
    var schedule = ClockSchedule(startingAt: 10)
    // 120 beats per minute: 48 pulses a second.
    let first = schedule.pulses(until: 10.5, tempo: 120)
    #expect(first.count == 24)
    #expect(first.first == 10)
    let second = schedule.pulses(until: 11, tempo: 60)
    #expect(second.count == 12)
    #expect(abs((second.first ?? 0) - 10.5) < 0.0001)
    #expect(schedule.pulses(until: 11, tempo: 60).isEmpty)
}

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

@Test func onsetsFindEachDrumHit() {
    let rate = 48_000.0
    var sound = [Float](repeating: 0, count: 48_000)
    // Four decaying bursts, a quarter of a second apart, the third one quieter.
    for (hit, level) in [(0, 0.9), (1, 0.8), (2, 0.4), (3, 0.9)] as [(Int, Float)] {
        for frame in 0..<6_000 {
            let decay = Float(exp(-Double(frame) / 1_200))
            sound[hit * 12_000 + frame] = level * decay * Float(sin(Double(frame) * 0.9))
        }
    }
    let starts = Onsets.find(in: sound, sampleRate: rate, limit: 12)
    #expect(starts.count == 4)
    for (found, expected) in zip(starts, [0, 0.25, 0.5, 0.75]) {
        #expect(abs(found - expected) < 0.01)
    }
    // Asked for fewer, the quiet hit is the one dropped.
    let loudest = Onsets.find(in: sound, sampleRate: rate, limit: 3)
    #expect(loudest.count == 3)
    #expect(!loudest.contains { abs($0 - 0.5) < 0.01 })
}

@Test func steadySoundHasNoHitsToCutAt() {
    let tone = (0..<48_000).map { Float(sin(Double($0) * 0.05)) * 0.5 }
    #expect(Onsets.find(in: tone, sampleRate: 48_000, limit: 12) == [0])
    #expect(Onsets.find(in: [], sampleRate: 48_000, limit: 12) == [0])
}
