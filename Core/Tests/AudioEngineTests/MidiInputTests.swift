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
