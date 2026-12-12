import Foundation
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

    @Test(arguments: [(4, 16, [0, 4, 8, 12]), (3, 8, [0, 3, 6]), (0, 8, []), (5, 4, [0, 1, 2, 3])])
    func euclidSpreadsHitsEvenly(hits: Int, steps: Int, expected: [Int]) {
        let pattern = Euclid.pattern(hits: hits, steps: steps)
        #expect(pattern.count == steps)
        #expect(pattern.indices.filter { pattern[$0] } == expected)
    }

    @Test func euclidRotationMovesHitsLater() {
        let pattern = Euclid.pattern(hits: 4, steps: 16, rotation: 2)
        #expect(pattern.indices.filter { pattern[$0] } == [2, 6, 10, 14])
    }

    @Test func ratchetsSplitAStepAndFollowTheFirstHit() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { $0.add(Note(tick: 24, pad: 0, probability: 0.5, ratchet: 3, pitch: 12)) }
        let events = PatternCompiler.compile(project, swing: 0).events
        #expect(events.map(\.tick) == [24, 32, 40])
        #expect(events.map(\.followsPrevious) == [false, true, true])
        #expect(events.allSatisfy { $0.chance == 0.5 && $0.pitch == 2 })
    }

    @Test func tracksOfDifferentLengthsDriftUntilTheyLineUp() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { pattern in
            pattern.add(Note(tick: 0, pad: 0))
            pattern.add(Note(tick: 0, pad: 1))
            pattern.setSteps(12, forPad: 1)
        }
        let compiled = PatternCompiler.compile(project, swing: 0)
        // Sixteen and twelve steps meet again after forty-eight steps: three bars.
        #expect(compiled.lengthInTicks == 3 * Pattern.ticksPerBar)
        #expect(compiled.events.filter { $0.slot == 0 }.map(\.tick) == [0, 384, 768])
        #expect(compiled.events.filter { $0.slot == 1 }.map(\.tick) == [0, 288, 576, 864])
    }

    @Test func loopLengthIsCappedWhenTracksNeverLineUp() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { pattern in
            for (pad, steps) in [(0, 16), (1, 15), (2, 13), (3, 11), (4, 7)] {
                pattern.add(Note(tick: 0, pad: pad))
                pattern.setSteps(steps, forPad: pad)
            }
        }
        let compiled = PatternCompiler.compile(project, swing: 0)
        #expect(compiled.lengthInTicks == PatternCompiler.maximumBars * Pattern.ticksPerBar)
    }

    @Test func trackEditsKeepLocksAndWrap() {
        var pattern = Pattern(group: .a)
        pattern.editNote(step: 2, pad: 0) { $0.probability = 0.25 }
        pattern.setTrack(pad: 0, steps: Euclid.pattern(hits: 8, steps: 16))
        #expect(pattern.notes.count == 8)
        #expect(pattern.note(step: 2, pad: 0)?.probability == 0.25)
        pattern.setSteps(8, forPad: 0)
        pattern.rotateTrack(pad: 0, by: 7)
        // Step two moved seven later in a track of eight steps, so it wrapped to step one.
        #expect(pattern.note(step: 1, pad: 0)?.probability == 0.25)
        #expect(pattern.steps(forPad: 0) == 8)
        pattern.setSteps(16, forPad: 0)
        #expect(pattern.trackSteps.isEmpty)
    }

    @Test func patternsSavedBeforeStepLocksStillOpen() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","group":"a","bars":1,"notes":[{"tick":24,"pad":3,"velocity":0.5}]}"#
        let pattern = try JSONDecoder().decode(Pattern.self, from: Data(json.utf8))
        #expect(pattern.notes.first?.ratchet == 1)
        #expect(pattern.notes.first?.probability == 1)
        #expect(pattern.trackSteps.isEmpty)
        var changed = pattern
        changed.setSteps(5, forPad: 3)
        let restored = try JSONDecoder().decode(Pattern.self, from: JSONEncoder().encode(changed))
        #expect(restored == changed)
    }

    @Test func scenesKeepTheirOwnPatternsAndOldProjectsBecomeSceneOne() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { $0.add(Note(tick: 0, pad: 0)) }
        project.selectScene(1)
        #expect(project.scenes.count == Project.sceneCount)
        #expect(project.pattern(for: .a) == nil)
        project.editPattern(for: .a) { $0.add(Note(tick: 48, pad: 3)) }
        #expect(PatternCompiler.compile(project, swing: 0).events.map(\.tick) == [48])
        project.selectScene(0)
        #expect(PatternCompiler.compile(project, swing: 0).events.map(\.tick) == [0])
        #expect(project.sceneHasNotes(1))
        #expect(!project.sceneHasNotes(2))
    }

    @Test func songModePlaysScenesWithNotesInOrderAndSkipsEmptyOnes() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { $0.add(Note(tick: 0, pad: 0)) }
        project.selectScene(2)
        project.editPattern(for: .b) { $0.add(Note(tick: 24, pad: 1)) }
        project.songMode = true
        let compiled = PatternCompiler.compile(project, swing: 0)
        #expect(compiled.lengthInTicks == 2 * Pattern.ticksPerBar)
        #expect(compiled.events.map(\.tick) == [0, Pattern.ticksPerBar + 24])
        #expect(compiled.events.map(\.slot) == [0, 13])
    }

    @Test func copyingASceneDuplicatesPatternsSoEditsStaySeparate() {
        var project = Project(name: "Test")
        project.editPattern(for: .a) { $0.add(Note(tick: 0, pad: 0)) }
        project.copyScene(from: 0, to: 1)
        project.selectScene(1)
        project.editPattern(for: .a) { $0.add(Note(tick: 96, pad: 0)) }
        #expect(project.pattern(for: .a, inScene: 0)?.notes.count == 1)
        #expect(project.pattern(for: .a, inScene: 1)?.notes.count == 2)
        // Copying over a scene again leaves no orphaned patterns behind.
        project.copyScene(from: 0, to: 1)
        #expect(project.patterns.count == 2)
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

@Test func longerPatternRepeatsItsFirstBar() {
    var pattern = Pattern(group: .a, notes: [Note(tick: 0, pad: 0), Note(tick: 30, pad: 1, pitch: 3)])
    pattern.setBars(2)
    #expect(pattern.stepCount == 32)
    #expect(pattern.notes.map(\.tick).sorted() == [0, 30, 384, 414])
    #expect(pattern.note(step: 17, pad: 1)?.pitch == 3)
}

@Test func shorterPatternKeepsHiddenNotesForLater() {
    var pattern = Pattern(group: .a, bars: 2, notes: [Note(tick: 0, pad: 0), Note(tick: 480, pad: 0)])
    pattern.setBars(1)
    #expect(PatternCompiler.compile([pattern], swing: 0).events.count == 1)
    pattern.setBars(2)
    #expect(pattern.notes.count == 2)
    #expect(PatternCompiler.compile([pattern], swing: 0).events.map(\.tick) == [0, 480])
}

@Test func shortTrackSurvivesLongerPattern() {
    var pattern = Pattern(group: .a, notes: [Note(tick: 0, pad: 0)])
    pattern.setSteps(12, forPad: 0)
    pattern.setBars(2)
    #expect(pattern.steps(forPad: 0) == 12)
    #expect(pattern.steps(forPad: 1) == 32)
}

@Test func nudgedNotePlaysLateButStaysOnItsStep() {
    var pattern = Pattern(group: .a)
    pattern.editNote(step: 4, pad: 0) { $0.tick += 6 }
    #expect(pattern.hasNote(step: 4, pad: 0))
    #expect(PatternCompiler.compile([pattern], swing: 0).events.first?.tick == 102)
}
