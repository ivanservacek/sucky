import Testing
@testable import Remote

@Suite struct RemoteCommandTests {
    @Test(arguments: [
        RemoteCommand.play,
        .stop,
        .setTempo(bpm: 128.5),
        .selectScene(index: 3),
        .punchIn(slot: 2, isHeld: true),
    ])
    func commandSurvivesEncoding(command: RemoteCommand) throws {
        #expect(try RemoteCommand(data: command.encoded()) == command)
    }
}
