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
}
