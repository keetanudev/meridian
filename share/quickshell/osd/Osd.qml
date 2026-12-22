import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// OSD watcher (Phase 3). Eager: created at shell startup so the
// first volume change is caught. The surface itself is lazy
// (OsdSurface Loader active=false until first event, unmapped
// when idle). Failure-isolated: a broken OsdSurface cannot blank
// the Bar (M16), notifications, or lock.
Item {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null

    PwObjectTracker {
        objects: root.sink ? [root.sink] : []
    }

    function showOsd() {
        if (!osdLoader.active)
            osdLoader.active = true;
        if (osdLoader.item && root.audio)
            osdLoader.item.show(root.audio.volume, root.audio.muted);
    }

    Connections {
        target: root.audio

        function onVolumesChanged() { root.showOsd(); }
        function onMutedChanged() { root.showOsd(); }
    }

    Loader {
        id: osdLoader
        active: false
        sourceComponent: osdComponent
    }

    Component {
        id: osdComponent

        OsdSurface {
        }
    }
}
