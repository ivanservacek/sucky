import Foundation
import Model
import Sequencer
import Testing
@testable import AudioEngine

@Suite struct RenderCoreTests {
    private func renderStereo(_ core: RenderCore, frames: Int) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                if let lp = l.baseAddress, let rp = r.baseAddress {
                    core.process(frameCount: frames, left: lp, right: rp)
                }
            }
        }
        return (left, right)
    }

    /// A second of a decaying tone: something with pitch for the grains to chew on.
    private func tone() -> SampleBuffer {
        SampleBuffer(samples: (0..<48_000).map { sinf(Float($0) * 0.03) * 0.8 }, sampleRate: 48_000)
    }

    @Test func ambientIsSilentUntilSwitchedOnThenMakesWideFiniteSound() {
        let core = makeCore(with: tone())
        core.queue.push(EngineCommand(kind: .ambientLayer, slot: 0, value: 1, rate: 1, start: 0))
        let before = renderStereo(core, frames: 4800)
        let silentBefore = before.left.allSatisfy { $0 == 0 }
        #expect(silentBefore)

        core.queue.push(EngineCommand(kind: .ambientMaster, value: 1, rate: 0.1))
        _ = renderStereo(core, frames: 96_000)
        let playing = renderStereo(core, frames: 48_000)
        let peak = playing.left.map { abs($0) }.max() ?? 0
        let inRange = (playing.left + playing.right).allSatisfy { $0.isFinite && abs($0) <= 1 }
        let difference = zip(playing.left, playing.right).reduce(Float(0)) { $0 + abs($1.0 - $1.1) }
        #expect(peak > 0.02)
        #expect(inRange)
        // Left and right differ: the cloud is spread across the stereo field.
        #expect(difference > 1)
    }

    @Test func ambientFadesOutCompletely() {
        let core = makeCore(with: tone())
        core.queue.push(EngineCommand(kind: .ambientLayer, slot: 0, value: 1, rate: 1, start: 0))
        core.queue.push(EngineCommand(kind: .ambientMaster, value: 1, rate: 0.1))
        _ = renderStereo(core, frames: 48_000)
        core.queue.push(EngineCommand(kind: .ambientMaster, value: 0, rate: 0.5))
        _ = renderStereo(core, frames: 48_000)
        let after = renderStereo(core, frames: 4800)
        let silent = after.left.allSatisfy { $0 == 0 } && after.right.allSatisfy { $0 == 0 }
        #expect(silent)
    }

    @Test func ambientLayerOnAnEmptyPadStaysSilent() {
        let core = makeCore(with: tone())
        core.queue.push(EngineCommand(kind: .ambientLayer, slot: 0, value: 1, rate: 1, start: 7))
        core.queue.push(EngineCommand(kind: .ambientMaster, value: 1, rate: 0.1))
        let output = renderStereo(core, frames: 48_000)
        let silent = output.left.allSatisfy { $0 == 0 }
        #expect(silent)
    }

    @Test func captureRecordsExactlyWhatWasPlayed() {
        let core = makeCore(with: dc(0.5))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        core.queue.push(EngineCommand(kind: .capture, frameCount: 3000))
        let output = render(core, frames: 4096)
        #expect(core.capturedFrames.load(ordering: .relaxed) == 3000)
        let captured = Array(UnsafeBufferPointer(start: core.captureBuffer, count: 3000))
        #expect(captured == Array(output[0..<3000]))
    }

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

    /// The core reads sample memory through raw pointers, so the test must keep the buffers alive.
    private final class Keeper {
        var buffers: [SampleBuffer] = []
    }

    private let keeper = Keeper()

    private func makeCore(with buffer: SampleBuffer) -> RenderCore {
        keeper.buffers.append(buffer)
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

    @MainActor
    @Test func offlineEngineRendersThePatternWithoutHardware() async {
        let engine = SamplerEngine(offlineSampleRate: 48_000)
        engine.load(SampleBuffer(samples: [1, 0, 0, 0], sampleRate: 48_000), slot: 0)
        engine.setTempo(120)
        engine.setMetronome(false)
        engine.setPattern([ScheduledEvent(tick: 0, slot: 0, velocity: 1), ScheduledEvent(tick: 96, slot: 0, velocity: 1)], lengthInTicks: 384)
        engine.play(fromTick: 0)
        let audio = await engine.renderOffline(frames: 48_000)
        #expect(audio.left.count == 48_000)
        // One beat at 120 BPM is 24 000 frames.
        let hits = audio.left.indices.filter { abs(audio.left[$0]) > 0.3 }
        #expect(hits == [0, 24_000])
        #expect(audio.right[24_000] == audio.left[24_000])
    }

    /// A full session: every pad firing sixteenths, all four ambient layers, effects on.
    @MainActor
    @Test func aBusySessionRendersWellAheadOfRealTime() async {
        let engine = SamplerEngine(offlineSampleRate: 48_000)
        let tone = (0..<48_000).map { sinf(Float($0) * 0.05) * 0.2 }
        var events: [ScheduledEvent] = []
        for slot in 0..<12 {
            engine.load(SampleBuffer(samples: tone, sampleRate: 48_000), slot: slot)
            for step in 0..<16 {
                events.append(ScheduledEvent(tick: step * 24, slot: slot, velocity: 0.5))
            }
        }
        events.sort { ($0.tick, $0.slot) < ($1.tick, $1.slot) }
        for layer in 0..<4 {
            engine.setAmbientLayer(layer, slot: layer, gain: 1, pitchRatio: 1)
        }
        engine.setAmbientGrains(size: 0.2, density: 40, spray: 0.5, reverse: 0.3)
        engine.setAmbientTone(drift: 0.5, shimmer: 0.5, sub: 0.5, space: 0.8)
        engine.setAmbientMaster(1, fadeSeconds: 0.1)
        engine.setGroup(0, level: 0.8, pitchRatio: 1, filter: 0.5, send: 0.6)
        engine.setCompressor(true)
        engine.setDucking(true)
        engine.setTempo(160)
        engine.setPattern(events, lengthInTicks: 384)
        engine.play(fromTick: 0)
        let seconds = 10.0
        let clock = ContinuousClock()
        var audio: (left: [Float], right: [Float]) = ([], [])
        let elapsed = await clock.measure {
            audio = await engine.renderOffline(frames: Int(seconds * 48_000))
        }
        let spent = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18
        // Unoptimized test builds are several times slower than the shipping app; even so
        // the render must leave most of each audio block's time unused.
        #expect(spent < seconds / 4, "rendered \(seconds) s of audio in \(spent) s")
        #expect(audio.left.allSatisfy { $0.isFinite && abs($0) <= 1.0001 })
        #expect(audio.left.contains { abs($0) > 0.01 })
    }

    @Test func instrumentKernelPlaysTheKitFromNotesAndObeysItsLevel() {
        let kernel = InstrumentKernel(sampleRate: 48_000)
        var left = [Float](repeating: 0, count: 2048)
        var right = [Float](repeating: 0, count: 2048)
        func renderPeak() -> Float {
            left.withUnsafeMutableBufferPointer { leftBuffer in
                right.withUnsafeMutableBufferPointer { rightBuffer in
                    guard let leftBase = leftBuffer.baseAddress, let rightBase = rightBuffer.baseAddress else { return }
                    kernel.render(frameCount: 2048, left: leftBase, right: rightBase)
                }
            }
            return left.map { abs($0) }.max() ?? 0
        }
        #expect(renderPeak() == 0)
        // A note below the kit does nothing; the first kit note is the kick.
        kernel.handle(.noteOn(note: 20, velocity: 127))
        #expect(renderPeak() == 0)
        kernel.handle(.noteOn(note: InstrumentKernel.firstNote, velocity: 127))
        #expect(renderPeak() > 0.05)
        kernel.setLevel(0)
        _ = renderPeak()
        kernel.handle(.noteOn(note: InstrumentKernel.firstNote, velocity: 127))
        _ = renderPeak()
        #expect(renderPeak() < 0.001)
    }

    @Test func midiWordsBecomeMessages() {
        #expect(MidiMessage.parse(word: 0x2090_3C64) == .noteOn(note: 60, velocity: 100))
        // A note-on with velocity zero is how many keyboards say note-off.
        #expect(MidiMessage.parse(word: 0x2093_3C00) == .noteOff(note: 60))
        #expect(MidiMessage.parse(word: 0x2080_2440) == .noteOff(note: 36))
        #expect(MidiMessage.parse(word: 0x20B1_157F) == .control(number: 21, value: 127))
        #expect(MidiMessage.parse(word: 0x10FA_0000) == .start)
        #expect(MidiMessage.parse(word: 0x10F8_0000, seconds: 2) == .clock(seconds: 2))
        #expect(MidiMessage.parse(word: 0x10FC_0000) == .stop)
        // Clock ticks and pitch bend are ignored.
        #expect(MidiMessage.parse(word: 0x10FE_0000) == nil)
        #expect(MidiMessage.parse(word: 0x20E0_0040) == nil)
    }

    @Test func chanceDecidesWhetherAStepPlaysAndRepeatsFollowIt() {
        let buffer = SampleBuffer(samples: [1, 0, 0, 0], sampleRate: 48_000)
        let core = makeCore(with: buffer)
        // Step one never plays, and neither does its repeat. Step two always plays with its repeat.
        let table = EventTable([
            ScheduledEvent(tick: 0, slot: 0, velocity: 1, chance: 0),
            ScheduledEvent(tick: 12, slot: 0, velocity: 1, followsPrevious: true),
            ScheduledEvent(tick: 24, slot: 0, velocity: 1, chance: 1),
            ScheduledEvent(tick: 36, slot: 0, velocity: 1, followsPrevious: true),
        ])
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .setPattern, frameCount: table.count, start: 48, events: UnsafePointer(table.events)))
        core.queue.push(EngineCommand(kind: .play, start: 0))
        var output: [Float] = []
        for _ in 0..<24 {
            output += render(core, frames: 512)
        }
        let hits = output.indices.filter { output[$0] > 0.5 }
        #expect(hits == [6000, 9000])
    }

    @Test func halfChancePlaysRoughlyHalfTheTime() {
        let buffer = SampleBuffer(samples: [1, 0, 0, 0], sampleRate: 48_000)
        let core = makeCore(with: buffer)
        let table = EventTable([ScheduledEvent(tick: 0, slot: 0, velocity: 1, chance: 0.5)])
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        // A loop of six ticks (1500 frames) gives 200 passes in 300 000 frames.
        core.queue.push(EngineCommand(kind: .setPattern, frameCount: 1, start: 6, events: UnsafePointer(table.events)))
        core.queue.push(EngineCommand(kind: .play, start: 0))
        var count = 0
        for _ in 0..<600 {
            count += render(core, frames: 500).count { $0 > 0.5 }
        }
        #expect(count > 60)
        #expect(count < 140)
    }

    @Test func pitchLockChangesPlaybackSpeedOfOneHit() {
        // A ramp shows how fast the sample is read: twice the speed means twice the slope.
        let ramp = (0..<64).map { Float($0) / 64 }
        let buffer = SampleBuffer(samples: ramp, sampleRate: 48_000)
        let core = makeCore(with: buffer)
        let table = EventTable([ScheduledEvent(tick: 0, slot: 0, velocity: 1, pitch: 2)])
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .setPattern, frameCount: 1, start: 384, events: UnsafePointer(table.events)))
        core.queue.push(EngineCommand(kind: .play, start: 0))
        let output = render(core, frames: 64)
        let peak = output.indices.max { output[$0] < output[$1] } ?? 0
        // At double speed the 64-frame ramp is over after about 32 frames.
        #expect(peak > 24)
        #expect(peak < 36)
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

    private func dc(_ value: Float, frames: Int = 96_000) -> SampleBuffer {
        SampleBuffer(samples: [Float](repeating: value, count: frames), sampleRate: 48_000)
    }

    @Test func groupLevelAndPitchShapeTheBus() {
        let core = makeCore(with: dc(0.5, frames: 1000))
        core.queue.push(EngineCommand(kind: .group, slot: 0, value: 0.5, value3: 1, rate: 2))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let output = render(core, frames: 1000)
        #expect(abs(output[10] - tanhf(0.25)) < 0.001)
        // Double speed: the thousand-frame sample lasts five hundred frames.
        #expect(output[600] == 0)
    }

    @Test func delaySendEchoesADottedEighthLater() {
        let core = makeCore(with: SampleBuffer(samples: [1, 0, 0, 0], sampleRate: 48_000))
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .group, slot: 0, value: 1, value2: 1, value3: 1, rate: 1))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let output = render(core, frames: 40_000)
        // 72 ticks at 250 frames per tick.
        #expect(output[18_000] > 0.5)
        let between = output[100..<17_900].map { abs($0) }.max() ?? 1
        #expect(between < 0.001)
        #expect(output[36_000] > 0.05)
    }

    @Test(arguments: [UInt8(1), 2, 3])
    func otherSendEffectsAddSignalAndStayFinite(kind: UInt8) {
        func output(send: Float) -> [Float] {
            let core = makeCore(with: SampleBuffer(samples: [0.5, -0.5, 0.25, 0], sampleRate: 48_000))
            core.queue.push(EngineCommand(kind: .sendEffect, mode: kind))
            core.queue.push(EngineCommand(kind: .group, slot: 0, value: 1, value2: send, value3: 1, rate: 1))
            core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
            return render(core, frames: 20_000)
        }
        let dry = output(send: 0)
        let wet = output(send: 1)
        let difference = zip(dry, wet).reduce(Float(0)) { $0 + abs($1.0 - $1.1) }
        let finite = wet.allSatisfy { $0.isFinite }
        #expect(finite)
        #expect(difference > 0.05)
    }

    @Test func stutterKeepsRepeatingAfterTheSoundEndsAndLetsGoCleanly() {
        let core = makeCore(with: dc(0.5, frames: 12_000))
        core.queue.push(EngineCommand(kind: .tempo, rate: 120))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        _ = render(core, frames: 8000)
        core.queue.push(EngineCommand(kind: .punch, mode: 1))
        let held = render(core, frames: 30_000)
        #expect((held.last ?? 0) > 0.3)
        core.queue.push(EngineCommand(kind: .punch, mode: 0))
        let released = render(core, frames: 2048)
        #expect(released.last == 0)
    }

    @Test func tapeStopSlowsToSilenceWhileTheSoundContinues() {
        let core = makeCore(with: dc(0.5))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        _ = render(core, frames: 4800)
        core.queue.push(EngineCommand(kind: .punch, mode: 4))
        let output = render(core, frames: 72_000)
        #expect(abs(output.last ?? 1) < 0.001)
        #expect(core.activeVoiceCount == 1)
    }

    @Test func duckingTurnsOtherGroupsDownWhileGroupAPlays() {
        func level(ducking: Bool) -> Float {
            let core = makeCore(with: dc(0.4))
            let quiet = dc(0.2)
            keeper.buffers.append(quiet)
            core.queue.push(EngineCommand(kind: .loadSlot, slot: 12, samples: UnsafePointer(quiet.samples), frameCount: quiet.frameCount))
            // Group A is silenced after the detector, so only group B is heard.
            core.queue.push(EngineCommand(kind: .ducking, mode: ducking ? 1 : 0))
            core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
            core.queue.push(EngineCommand(kind: .trigger, slot: 12, value: 1))
            return render(core, frames: 9600).last ?? 0
        }
        #expect(level(ducking: true) < level(ducking: false) - 0.1)
    }

    @Test func compressorTurnsLoudSignalsDown() {
        func level(compressed: Bool) -> Float {
            let core = makeCore(with: dc(0.9))
            core.queue.push(EngineCommand(kind: .compressor, mode: compressed ? 1 : 0))
            core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
            return render(core, frames: 9600).last ?? 0
        }
        #expect(level(compressed: true) < level(compressed: false) - 0.03)
    }

    @Test func keysModePitchPlaysTheSamplePitchedForOneHit() {
        let core = makeCore(with: dc(0.5, frames: 1000))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1, rate: 2))
        let output = render(core, frames: 1000)
        #expect(output[400] > 0.4)
        #expect(output[600] == 0)
    }

    @Test func blocksLargerThanOneChunkRenderCompletely() {
        let core = makeCore(with: dc(0.5, frames: 8000))
        core.queue.push(EngineCommand(kind: .trigger, slot: 0, value: 1))
        let output = render(core, frames: 5000)
        let sounding = output.allSatisfy { $0 > 0.4 }
        #expect(sounding)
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

    @Test func instrumentPlaysAProjectsPadsOnTheirOwnNotes() {
        // A steady tone on pad 2 of group B, at half the host's sample rate.
        let tone = SampleBuffer(samples: [Float](repeating: 0.5, count: 24_000), sampleRate: 24_000)
        let slot = PadGroup.padCount + 1
        let kernel = InstrumentKernel(sampleRate: 48_000, sounds: [InstrumentSound(slot: slot, buffer: tone, pad: Pad(index: 1))])
        var left = [Float](repeating: 0, count: 4_800)
        var right = [Float](repeating: 0, count: 4_800)
        func loudest() -> Float {
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    if let lp = l.baseAddress, let rp = r.baseAddress {
                        kernel.render(frameCount: 4_800, left: lp, right: rp)
                    }
                }
            }
            return left.map(abs).max() ?? 0
        }
        // A note with no sound on it stays silent.
        kernel.handle(.noteOn(note: InstrumentKernel.firstNote, velocity: 127))
        #expect(loudest() == 0)
        kernel.handle(.noteOn(note: InstrumentKernel.firstNote + slot, velocity: 127))
        #expect(loudest() > 0.05)
    }
}
