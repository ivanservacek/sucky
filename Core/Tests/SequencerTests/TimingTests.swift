import Model
import Testing
@testable import Sequencer

@Suite struct TimingTests {
    @Test(arguments: [(0, 0), (11, 0), (13, 24), (30, 24), (380, 0), (-5, 0)])
    func quantizeSnapsToNearestSixteenthAndWraps(input: Int, expected: Int) {
        #expect(Quantize.snap(tick: input, length: 384) == expected)
    }

    @Test func swingDelaysOnlyOffbeatSixteenths() {
        #expect(Swing.offset(forTick: 0, amount: 1) == 0)
        #expect(Swing.offset(forTick: 24, amount: 1) == 12)
        #expect(Swing.offset(forTick: 48, amount: 1) == 0)
        #expect(Swing.offset(forTick: 24, amount: 0) == 0)
    }

    @Test func toggleAddsAndRemovesASteps() {
        var pattern = Pattern(group: .a)
        pattern.toggle(step: 4, pad: 2)
        #expect(pattern.notes == [Note(tick: 96, pad: 2)])
        #expect(pattern.hasNote(step: 4, pad: 2))
        pattern.toggle(step: 4, pad: 2)
        #expect(pattern.notes.isEmpty)
    }

    @Test func compilerMapsGroupsToSlotsAndRepeatsShortPatterns() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { $0.add(Note(tick: 0, pad: 0)) }
        project.editPattern(for: .b) {
            $0.bars = 2
            $0.add(Note(tick: 400, pad: 3))
        }
        let compiled = PatternCompiler.compile(project, swing: 0)
        #expect(compiled.lengthInTicks == 768)
        #expect(compiled.events.map(\.tick) == [0, 384, 400])
        #expect(compiled.events.map(\.slot) == [0, 0, 15])
    }

    @Test func undoAndRedoWalkTheHistory() {
        var stack = UndoStack<Int>()
        stack.record(1)
        stack.record(2)
        #expect(stack.undo(current: 3) == 2)
        #expect(stack.undo(current: 2) == 1)
        #expect(stack.undo(current: 1) == nil)
        #expect(stack.redo(current: 1) == 2)
        stack.record(2)
        #expect(!stack.canRedo)
    }
}
