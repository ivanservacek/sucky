import Model
import Sequencer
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

    @Test func gateStopsOnReleaseButOneShotKeepsPlaying() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 48_000), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        core.queue.push(EngineCommand(kind: .release, slot: 0))
        _ = render(core, frames: 1024)
        #expect(core.activeVoiceCount == 1)

        core.queue.push(EngineCommand(kind: .configureSlot, slot: 0, frameCount: 48_000, rate: 1, start: 0, mode: 1))
        core.queue.push(EngineCommand(kind: .release, slot: 0))
        _ = render(core, frames: 1024)
        #expect(core.activeVoiceCount == 0)
    }

    @Test func loopKeepsPlayingPastTheEndUntilReleased() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 100), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .configureSlot, slot: 0, frameCount: 100, rate: 1, start: 0, mode: 2))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let output = render(core, frames: 1000)
        #expect((output.last ?? 0) > 0.4)
        core.queue.push(EngineCommand(kind: .release, slot: 0))
        _ = render(core, frames: 1000)
        #expect(core.activeVoiceCount == 0)
    }

    @Test func trimAndPitchShortenPlayback() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 1000), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        // Second half only, one octave up: 500 frames at double speed is 250 frames of output.
        core.queue.push(EngineCommand(kind: .configureSlot, slot: 0, frameCount: 1000, rate: 2, start: 500, mode: 0))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let output = render(core, frames: 400)
        let sounding = output.filter { $0 > 0.1 }.count
        #expect((245...255).contains(sounding))
    }

    @Test func chokeGroupCutsTheOtherPad() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.5, count: 48_000), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        core.queue.push(EngineCommand(kind: .loadSlot, slot: 1, samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount))
        for slot in [Int32(0), 1] {
            core.queue.push(EngineCommand(kind: .configureSlot, slot: slot, frameCount: 48_000, rate: 1, start: 0, mode: 0, choke: 1))
        }
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        _ = render(core, frames: 64)
        core.queue.push(EngineCommand(kind: .trigger, slot: 1, value: 1))
        _ = render(core, frames: 1024)
        #expect(core.activeVoiceCount == 1)
    }

    @Test func cleanerDropsLeadingSilenceAndRaisesLevel() {
        let take = [Float](repeating: 0, count: 4800) + [Float](repeating: 0.1, count: 9600)
        let cleaned = RecordingCleaner.clean(take, sampleRate: 48_000)
        #expect(cleaned.count < 9600 + 200)
        #expect(cleaned.count >= 9600)
        let peak = cleaned.map { abs($0) }.max() ?? 0
        #expect(peak > 0.7)
        let tooShort = RecordingCleaner.clean([Float](repeating: 0.5, count: 100), sampleRate: 48_000)
        #expect(tooShort.isEmpty)
        let silent = RecordingCleaner.clean([Float](repeating: 0, count: 48_000), sampleRate: 48_000)
        #expect(silent.isEmpty)
    }

    @Test func peaksSummarizeTheWaveform() {
        let buffer = SampleBuffer(samples: [0, 0.5, 0, 0, -1, 0, 0, 0.25], sampleRate: 48_000)
        #expect(buffer.peaks(count: 4) == [0.5, 0, 1, 0.25])
    }

    @Test func sequencerFiresEventsOnExactFramesAndLoops() {
        // An impulse sample makes each trigger visible as a single loud frame.
        let buffer = SampleBuffer(samples: [1, 0, 0, 0], sampleRate: 48_000)
        let core = makeCore(with: buffer)
        // 120 BPM at 48 kHz: one tick is 250 frames, one sixteenth step is 6000 frames.
        let table = EventTable([
            ScheduledEvent(tick: 0, slot: 0, velocity: 1),
            ScheduledEvent(tick: 24, slot: 0, velocity: 1),
        ])
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .setPattern, frameCount: table.count, start: 48, events: UnsafePointer(table.events)))
        core.queue.push(EngineCommand(kind: .play, start: 0))
        var output: [Float] = []
        for _ in 0..<50 {
            output += render(core, frames: 512)
        }
        let hits = output.indices.filter { output[$0] > 0.5 }
        // The pattern is 48 ticks (12000 frames) long, so it repeats.
        #expect(hits == [0, 6000, 12_000, 18_000, 24_000])
        #expect(core.playheadLoop.load(ordering: .relaxed) == 2)
    }

    @Test func countInClicksButPlaysNoNotesAndStopSilencesTheTransport() {
        let buffer = SampleBuffer(samples: [Float](repeating: 0.9, count: 64), sampleRate: 48_000)
        let core = makeCore(with: buffer)
        let table = EventTable([ScheduledEvent(tick: 0, slot: 0, velocity: 1)])
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .setPattern, frameCount: 1, start: 384, events: UnsafePointer(table.events)))
        core.queue.push(EngineCommand(kind: .play, start: -96))
        let countIn = render(core, frames: 12_000)
        let countInPeak = countIn.map { abs($0) }.max() ?? 0
        #expect(countInPeak > 0.05)
        #expect(countInPeak < 0.5)
        #expect(core.activeVoiceCount == 0)
        let firstBeat = render(core, frames: 24_000)
        #expect((firstBeat.map { abs($0) }.max() ?? 0) > 0.6)
        core.queue.push(EngineCommand(kind: .stop))
        _ = render(core, frames: 4096)
        let afterStop = render(core, frames: 48_000)
        #expect(afterStop.allSatisfy { $0 == 0 })
        #expect(core.playheadTick.load(ordering: .relaxed) == Int.min)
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
