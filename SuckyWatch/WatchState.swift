import Foundation
import Observation
import Remote

/// The watch knows nothing by itself: it shows what the phone last said and sends key presses back.
@MainActor
@Observable
final class WatchState {
    private(set) var status: RemoteStatus?
    private var link: RemoteLink?

    /// Previews start with a status; the real app waits for the phone.
    init(status: RemoteStatus? = nil) {
        self.status = status
    }

    /// Listens to the phone until the task is cancelled.
    func start() async {
        guard link == nil, let link = RemoteLink.make() else { return }
        self.link = link
        for await event in link.incoming {
            if case .data(let data) = event, let status = try? RemoteStatus(data: data) {
                self.status = status
            }
        }
    }

    func send(_ command: RemoteCommand) {
        guard let data = try? command.encoded() else { return }
        link?.send(data)
    }

    func togglePlay() {
        guard let status else { return }
        send(status.isPlaying ? .stop : .play)
    }

    /// Moves the tempo by whole beats per minute, within what the device allows.
    func nudgeTempo(by amount: Double) {
        guard var status else { return }
        status.tempo = min(200, max(60, status.tempo + amount))
        // Shown at once; the phone confirms with its own status a moment later.
        self.status = status
        send(.setTempo(bpm: status.tempo))
    }
}
