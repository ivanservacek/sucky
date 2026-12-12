import AudioEngine
import Foundation
import Model
import Storage

/// The project last open in the app, as sounds the instrument can play.
enum SharedKit {
    /// Nil when the app has not left a project yet; the instrument then plays the factory kit.
    static func sounds(sampleRate: Double) -> [InstrumentSound]? {
        guard let url = ProjectPackageLayout.sharedKitURL,
              let loaded = try? ProjectStore.load(from: url)
        else { return nil }
        var factory: [String: SampleBuffer] = [:]
        var sounds: [InstrumentSound] = []
        for (groupIndex, id) in GroupID.allCases.enumerated() {
            for pad in loaded.project.group(id)?.pads ?? [] {
                guard let sample = loaded.project.sample(pad.sampleID) else { continue }
                let buffer: SampleBuffer
                if let audio = loaded.audio[sample.fileName] {
                    buffer = SampleBuffer(samples: audio.samples, sampleRate: audio.sampleRate)
                } else if let made = factory[sample.fileName] {
                    buffer = made
                } else if let voice = FactoryKit.Voice.allCases.first(where: { $0.fileName == sample.fileName }) {
                    // Factory sounds are never stored; they are made again here.
                    buffer = SampleBuffer(samples: FactorySynth.render(voice, sampleRate: sampleRate), sampleRate: sampleRate)
                    factory[sample.fileName] = buffer
                } else {
                    continue
                }
                sounds.append(InstrumentSound(slot: groupIndex * PadGroup.padCount + pad.index, buffer: buffer, pad: pad))
            }
        }
        return sounds.isEmpty ? nil : sounds
    }
}
