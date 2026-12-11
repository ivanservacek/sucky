import Model
import Testing
@testable import AudioEngine

@Suite struct RenderCoreTests {
    private func render(_ core: RenderCore, frames: Int) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                if let lp = l.baseAddress, let rp = r.baseAddress {
                    core.process(frameCount: frames, left: lp, right: rp)
                }
            }
        }
        return left
    }

    private func makeCore(with buffer: SampleBuffer) -> RenderCore {
        let core = RenderCore(configuration: .default, slotCount: 48)
        core.queue.push(EngineCommand(kind: .loadSlot, slot: 0, samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount))
        core.queue.push(EngineCommand(kind: .masterLevel, value: 1))
        return core
    }

    @Test func silentUntilAPadIsTriggered() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 200), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        #expect(render(core, frames: 64).allSatisfy { $0 == 0 })
    }

    @Test func triggeredSamplePlaysOnceAndStops() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 200), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let first = render(core, frames: 128)
        #expect(first.allSatisfy { $0 > 0.4 })
        #expect(core.activeVoiceCount == 1)
        let rest = render(core, frames: 256)
        #expect(rest.last == 0)
        #expect(core.activeVoiceCount == 0)
    }

    @Test func emptySlotMakesNoSoundAndUsesNoVoice() {
        let buffer = SampleBuffer(samples: [1, 1, 1, 1], sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .trigger, slot: 5, value: 1))
        #expect(render(core, frames: 32).allSatisfy { $0 == 0 })
        #expect(core.activeVoiceCount == 0)
    }

    @Test func polyphonyNeverExceedsTheVoicePool() {
        let core = RenderCore(configuration: .default, slotCount: 128)
        let buffer = SampleBuffer(samples: [Float](repeating: 0.01, count: 48_000), sampleRate: 48_000)
        for slot in 0..<100 {
            core.queue.push(EngineCommand(kind: .loadSlot, slot: Int32(slot), samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount))
        }
        _ = render(core, frames: 16)
        for slot in 0..<100 {
            core.queue.push(EngineCommand(kind: .trigger, slot: Int32(slot), value: 1))
        }
        let output = render(core, frames: 64)
        #expect(core.activeVoiceCount == EngineConfiguration.default.maxVoices)
        #expect(output.allSatisfy { $0.isFinite && abs($0) <= 1 })
    }

    @Test func masterLevelScalesTheMix() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 400), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .masterLevel, value: 0))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        #expect(render(core, frames: 64).allSatisfy { $0 == 0 })
    }

    @Test func queueKeepsOrderAndRefusesWhenFull() {
        let queue = CommandQueue(capacity: 4)
        for slot in 0..<4 {
            #expect(queue.push(EngineCommand(kind: .trigger, slot: Int32(slot))))
        }
        #expect(!queue.push(EngineCommand(kind: .trigger, slot: 9)))
        #expect(queue.pop()?.slot == 0)
        #expect(queue.pop()?.slot == 1)
        #expect(queue.push(EngineCommand(kind: .trigger, slot: 4)))
        let remaining = (0..<3).compactMap { _ in queue.pop()?.slot }
        #expect(remaining == [2, 3, 4])
        let leftover = queue.pop()
        #expect(leftover == nil)
    }

    @Test func everyFactoryVoiceRendersAudibleFiniteAudio() {
        for voice in FactoryKit.Voice.allCases {
            let samples = FactorySynth.render(voice, sampleRate: 48_000)
            #expect(samples.count == Int(FactorySynth.duration(of: voice) * 48_000))
            let isFinite = samples.allSatisfy { $0.isFinite }
            let peak = samples.map { abs($0) }.max() ?? 0
            #expect(isFinite)
            #expect(peak > 0.1, "\(voice) is too quiet")
            #expect(abs(samples.last ?? 1) < 0.01, "\(voice) ends on a click")
        }
    }
}
