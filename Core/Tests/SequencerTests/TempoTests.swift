import Testing
import Model
@testable import Sequencer

@Suite struct TempoTests {
    @Test(arguments: [(10.0, 40.0), (120.0, 120.0), (999.0, 300.0)])
    func tempoIsClamped(input: Double, expected: Double) {
        var tempo = Tempo(bpm: input)
        #expect(tempo.bpm == expected)
        tempo.bpm = input
        #expect(tempo.bpm == expected)
    }

    @Test func beatDurationAt120IsHalfASecond() {
        #expect(Tempo(bpm: 120).beatDuration == 0.5)
    }

    @Test func stepGridMath() {
        let grid = StepGrid(tempo: Tempo(bpm: 120), sampleRate: 48_000)
        #expect(grid.framesPerStep == 6_000)
        #expect(grid.stepCount(for: Pattern(group: .a, bars: 2)) == 32)
    }
}
