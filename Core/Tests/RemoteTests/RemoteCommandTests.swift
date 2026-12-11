import Foundation
import Testing
@testable import Remote

@Suite struct RemoteCommandTests {
    @Test(arguments: [
        RemoteCommand.play,
        .stop,
        .setTempo(bpm: 128.5),
        .selectScene(index: 3),
        .punchIn(slot: 2, isHeld: true),
        .record,
        .undo,
        .ambient,
        .pad(index: 11, isDown: false),
    ])
    func commandSurvivesEncoding(command: RemoteCommand) throws {
        #expect(try RemoteCommand(data: command.encoded()) == command)
    }

    @Test func statusSurvivesEncoding() throws {
        let status = RemoteStatus(isPlaying: true, isRecording: false, isAmbient: true, tempo: 92, groupLabel: "B", padNames: ["Kick", "", "Hat"])
        #expect(try RemoteStatus(data: status.encoded()) == status)
    }

    @Test func unknownCommandsAreRejectedNotMisread() {
        #expect(throws: (any Error).self) {
            try RemoteCommand(data: Data(#"{"selfDestruct":{}}"#.utf8))
        }
    }
}
