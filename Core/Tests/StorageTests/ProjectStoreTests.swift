import Foundation
import Model
import Testing
@testable import Storage

@Suite struct ProjectStoreTests {
    @Test func waveFileRoundTripsSamplesExactly() throws {
        let samples: [Float] = [0, 0.5, -0.25, 1, -1, 0.123456]
        let decoded = try WaveFile.decode(WaveFile.encode(samples: samples, sampleRate: 44_100))
        #expect(decoded.samples == samples)
        #expect(decoded.sampleRate == 44_100)
    }

    @Test func garbageIsNotAWaveFile() {
        #expect(throws: WaveFile.Failure.self) {
            _ = try WaveFile.decode(Data(repeating: 7, count: 100))
        }
    }

    @Test func packageRoundTripsProjectAndUserSamples() throws {
        let package = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).sucky", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: package) }
        var project = FactoryKit.project(name: "Saved")
        let recording = Sample(name: "Rec 1", fileName: "rec.wav")
        project.samples.append(recording)
        project.groups[1].pads[0] = Pad(index: 0, sampleID: recording.id, playMode: .loop, pitch: 7)
        project.editPattern(for: .a) { $0.toggle(step: 4, pad: 1) }
        let audio = ["rec.wav": StoredAudio(samples: [0.1, 0.2, 0.3], sampleRate: 48_000)]

        try ProjectStore.save(project, audio: audio, to: package)
        let loaded = try ProjectStore.load(from: package)

        #expect(loaded.project == project)
        // Factory sounds are synthesized, so only the recording has a file.
        #expect(loaded.audio == audio)
    }

    @Test func stereoExportHasAValidHeaderAndClampedSamples() {
        let data = WaveFile.encodeStereo16(left: [0, 1, 2], right: [0, -1, -2], sampleRate: 48_000)
        let bytes = [UInt8](data)
        #expect(bytes.count == 44 + 3 * 4)
        #expect(Array(bytes[0..<4]) == Array("RIFF".utf8))
        // Channel count, sample rate and bit depth sit at fixed offsets in the header.
        #expect(bytes[22] == 2)
        #expect(UInt32(bytes[24]) | UInt32(bytes[25]) << 8 | UInt32(bytes[26]) << 16 == 48_000)
        #expect(bytes[34] == 16)
        // The loudest values clamp to full scale instead of wrapping around.
        #expect(Array(bytes[48..<52]) == [0xFF, 0x7F, 0x01, 0x80])
        #expect(Array(bytes[52..<56]) == [0xFF, 0x7F, 0x01, 0x80])
    }
}
