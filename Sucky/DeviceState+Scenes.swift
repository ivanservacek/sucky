import Foundation
import Model
import Sequencer

/// Scenes: four sets of patterns. One loops, or song mode plays them in order.
extension DeviceState {
    func selectScene(_ index: Int) {
        project.selectScene(index)
        selectedStep = min(selectedStep, selectedTrackSteps - 1)
        sendPattern()
        say(
            String(localized: "Scene \(project.currentScene + 1)"),
            project.sceneHasNotes(project.currentScene) ? String(localized: "Selected") : String(localized: "Empty. Record or tap steps")
        )
    }

    /// Copies the current scene into the next one and moves there, ready for a variation.
    func copySceneForward() {
        history.record(project)
        let source = project.currentScene
        let target = (source + 1) % Project.sceneCount
        project.copyScene(from: source, to: target)
        project.selectScene(target)
        sendPattern()
        say(String(localized: "Scene \(target + 1)"), String(localized: "Copy of scene \(source + 1)"))
    }

    func toggleSong() {
        history.record(project)
        project.songMode.toggle()
        sendPattern()
        say(String(localized: "Song"), project.songMode ? String(localized: "Plays the scenes in order") : String(localized: "Off. Loops one scene"))
    }
}
