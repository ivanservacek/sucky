import Foundation
import Testing
@testable import Model

@Suite struct ProjectTests {
    @Test func newProjectHasFourGroupsOfTwelveEmptyPads() {
        let project = Project(name: "Test")
        #expect(project.groups.map(\.id) == GroupID.allCases)
        for group in project.groups {
            #expect(group.pads.count == PadGroup.padCount)
            let allEmpty = group.pads.allSatisfy(\.isEmpty)
            #expect(allEmpty)
            #expect(group.pads.map(\.index) == Array(0..<12))
        }
    }

    @Test func projectSurvivesJSONRoundTrip() throws {
        var project = Project(name: "Round Trip", tempo: 93)
        let sample = Sample(name: "Kick", fileName: "kick.wav")
        let pattern = Pattern(group: .b, bars: 4)
        project.samples = [sample]
        project.groups[0].pads[3].sampleID = sample.id
        project.patterns = [pattern]
        project.scenes = [SongScene(patternIDs: [.b: pattern.id])]

        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        #expect(decoded == project)
    }

    @Test(arguments: [(0, 1), (1, 1), (50, 50), (99, 99), (500, 99)])
    func patternLengthIsClamped(input: Int, expected: Int) {
        var pattern = Pattern(group: .a, bars: input)
        #expect(pattern.bars == expected)
        pattern.bars = input
        #expect(pattern.bars == expected)
    }

    @Test func groupLabelsAreUppercaseLetters() {
        #expect(GroupID.allCases.map(\.label) == ["A", "B", "C", "D"])
    }
}

@Suite struct FactoryKitTests {
    @Test func factoryProjectFillsGroupAAndLeavesTheRestEmpty() {
        let project = FactoryKit.project(name: "First")
        #expect(project.samples.count == 12)
        #expect(project.group(.a)?.pads.allSatisfy { !$0.isEmpty } == true)
        #expect(project.group(.b)?.pads.allSatisfy(\.isEmpty) == true)
        let firstPad = project.group(.a)?.pads.first
        #expect(project.sample(firstPad?.sampleID)?.name == "Kick")
    }
}

@Suite struct MixerModelTests {
    @Test func faderSubscriptReadsWritesAndClamps() {
        var group = PadGroup.empty(.a)
        group[.send] = 0.4
        group[.level] = 3
        #expect(group.send == 0.4)
        #expect(group.level == 1)
        #expect(group[.filter] == 1)
        #expect(group.pitchRatio == 1)
        group[.pitch] = 1
        #expect(group.pitchRatio == 2)
    }

    @Test func projectsSavedBeforeTheMixerStillOpen() throws {
        let old = """
        {"id":"7B0E2F4C-3B9E-4B43-9B0D-0B3F4C2D1E5A","name":"Old","tempo":96,"samples":[],"patterns":[],"scenes":[],
         "groups":[{"id":"a","pads":[]}]}
        """
        let project = try JSONDecoder().decode(Project.self, from: Data(old.utf8))
        #expect(project.tempo == 96)
        #expect(project.sendEffect == .delay)
        #expect(project.compressor)
        #expect(project.groups.first?.level == 0.8)
        #expect(project.groups.first?.faderTarget == .level)
    }
}

@Suite struct AmbientSettingsTests {
    @Test func knobsMapToMusicalRanges() {
        var settings = AmbientSettings()
        settings.grain = 0
        settings.density = 1
        #expect(abs(settings.grainSeconds - 0.05) < 0.0001)
        #expect(abs(settings.grainsPerSecond - 40) < 0.0001)
        #expect(AmbientSettings.pitchRatio(forLayer: 1) == 0.5)
        #expect(AmbientScale.minor.ratios.first == 1)
        #expect(settings.isEmpty)
    }

    @Test func settingsSurviveEncodingWithEmptyLayers() throws {
        var settings = AmbientSettings()
        settings.layers[2] = AmbientLayer(group: .b, pad: 5)
        let decoded = try JSONDecoder().decode(AmbientSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }
}

@Test func unusedSoundsAreLeftOutWhenWritingButKeptInMemory() {
    var project = FactoryKit.project(name: "Test")
    let replaced = project.groups[0].pads[0].sampleID
    let fresh = Sample(name: "Rec 1", fileName: "rec.wav")
    project.samples.append(fresh)
    project.groups[0].pads[0].sampleID = fresh.id
    let written = project.withoutUnusedSamples()
    #expect(written.samples.count == 12)
    #expect(written.samples.contains(fresh))
    #expect(!written.samples.contains { $0.id == replaced })
    #expect(project.samples.count == 13)
}
