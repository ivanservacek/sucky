import Foundation
import Model
import Remote

/// The watch as a remote: it sends commands, the device answers with its status.
extension DeviceState {
    /// Everything the watch draws. When this changes, the watch is told.
    var remoteStatus: RemoteStatus {
        RemoteStatus(
            isPlaying: isPlaying,
            isRecording: isRecording,
            isAmbient: isAmbient,
            tempo: project.tempo,
            groupLabel: selectedGroup.label,
            padNames: pads.map { name(of: $0) ?? "" }
        )
    }

    /// Listens to the watch until the task is cancelled. Does nothing where no watch can pair.
    func startRemote() async {
        guard remote == nil, let link = RemoteLink.make() else { return }
        remote = link
        for await event in link.incoming {
            switch event {
            case .linkChanged:
                pushRemoteStatus()
            case .data(let data):
                // A message from a newer watch app that this version cannot read is dropped.
                if let command = try? RemoteCommand(data: data) {
                    handle(command)
                }
            }
        }
    }

    func pushRemoteStatus() {
        guard let remote, let data = try? remoteStatus.encoded() else { return }
        remote.publish(data)
    }

    private func handle(_ command: RemoteCommand) {
        switch command {
        case .play:
            if !isPlaying { togglePlay() }
        case .stop:
            if isPlaying { togglePlay() }
        case .record:
            toggleRecord()
        case .undo:
            undo()
        case .ambient:
            toggleAmbient()
        case .setTempo(let bpm):
            tempoKnob = min(1, max(0, (bpm - 60) / 140))
        case .selectScene:
            // Scenes are not built yet; the message is understood and ignored.
            break
        case .punchIn(let slot, let isHeld):
            guard let kind = PunchKind(rawValue: slot) else { return }
            if isHeld { holdPunch(kind) } else { releasePunch(kind) }
        case .pad(let index, let isDown):
            // An empty pad would start a microphone recording, which makes no sense from the wrist.
            guard pads.indices.contains(index), !pads[index].isEmpty else { return }
            if isDown { press(pads[index]) } else { release(pads[index]) }
        }
    }
}
