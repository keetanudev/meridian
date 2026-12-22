import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import ".."

// Meridian lock module (Phase 1c, dev mode).
//
// Safety contract (vision M3/M4):
// - WlSessionLock.locked is set true ONLY from engageNow(), which is
//   gated on screen availability (see gateTimer). Never bound true.
// - locked is set false ONLY after PamResult.Success (ordering).
// - No BackgroundEffect.blurRegion on the lock surface (M3).
// - PAM uses the user-owned service file in lock/pam/meridian via
//   configDirectory (never /etc/pam.d, never edited there).
//
// Provisional Phase 1c IPC (D-Bus name org.keetanu.Meridian.Shell is
// OQ1, pending approval): Quickshell IpcHandler target
// "meridian-lock" with engage()/status(), driven by `mer lock` via
// `quickshell ipc --pid <shellpid> call meridian-lock <fn>`.
Item {
    id: root

    // Set by shell.qml from the Bar window's screen. Fallback gate
    // signal for this build, where Quickshell.screens.values stays
    // empty even though PanelWindow.screen is populated (verified
    // by probe, Dec 2026). Primary gate remains screens.length > 0.
    property bool screenReady: false
    property bool engaging: false
    property bool engageFailed: false
    property bool authFailed: false
    property int gateAttempts: 0

    // Retry-path state (fix for "one wrong password wedges the
    // lock"): after any non-Success completion the conversation is
    // restarted fresh (restartPam), and a submitted password is
    // queued until the PAM prompt actually arrives
    // (onPamMessage), never responded to blindly after start().
    property string pendingPassword: ""
    property bool hasPendingPassword: false
    property int pamRestarts: 0
    property int successfulUnlocks: 0
    // True between respond() delivery and completed/error: a
    // second submit in that window is ignored, never queued or
    // responded twice.
    property bool authInFlight: false

    // Injectable PamContext for tests (mock conversation); null in
    // production, where pamLoader below creates the real PamContext.
    property var pamOverride: null
    readonly property var pam: pamOverride !== null ? pamOverride : pamLoader.item

    readonly property bool isLocked: sessionLock.locked

    function screensGateOk() {
        try {
            var screens = Quickshell.screens;
            // QS 0.3.2 ObjectModel: .length / [i] access (values can
            // stay empty on this build — verified by probe).
            var n = 0;
            if (screens) {
                if (screens.length > 0)
                    n = screens.length;
                else if (screens.values)
                    n = screens.values.length;
            }
            if (n > 0)
                return true;
        } catch (e) {
        }
        return root.screenReady;
    }

    function engageNow() {
        if (sessionLock.locked)
            return;
        console.log("meridian-lock: engaging (gate source: screens.length="
            + (Quickshell.screens ? Quickshell.screens.length : "n/a")
            + " screenReady=" + root.screenReady + ")");
        sessionLock.locked = true;
        // PAM starts from onLockStateChanged below, once locked.
    }

    // Returns "locked" | "pending" | "failed" | "unlocked".
    function engage() {
        if (sessionLock.locked)
            return "locked";
        if (root.engageFailed)
            return "failed";
        if (!root.engaging) {
            root.engaging = true;
            root.engageFailed = false;
            root.authFailed = false;
            root.gateAttempts = 0;
            gateTimer.restart();
        }
        return "pending";
    }

    function status() {
        if (sessionLock.locked)
            return "locked";
        if (root.engageFailed)
            return "failed";
        if (root.engaging)
            return "pending";
        return "unlocked";
    }

    function submitPassword(password) {
        var p = root.pam;
        if (!p) {
            root.authFailed = true;
            console.log("meridian-lock: no PAM context on submit");
            return;
        }
        if (root.authInFlight) {
            console.log("meridian-lock: ignoring submit while authenticating");
            return;
        }
        if (p.active && p.responseRequired) {
            root.authInFlight = true;
            p.respond(password);
        } else {
            // No prompt yet: queue and deliver on pamMessage.
            // Responding synchronously after start() (pre-prompt)
            // gets dropped by PamContext — that wedged retries.
            root.pendingPassword = password;
            root.hasPendingPassword = true;
            if (!p.active)
                root.restartPam();
        }
    }

    // Start a fresh PAM conversation on the existing PamContext
    // (verified on QS 0.3.2: start() after completion returns true
    // and yields a new completed()).
    function restartPam() {
        var p = root.pam;
        if (!p)
            return false;
        root.pamRestarts++;
        var ok = p.start();
        if (!ok)
            console.log("meridian-lock: PAM (re)start failed");
        return ok;
    }

    WlSessionLock {
        id: sessionLock
        locked: false

        surface: Component {
            WlSessionLockSurface {
                color: Theme.surfaceColor

                LockUi {
                    anchors.fill: parent
                    pam: root.pam
                    authFailed: root.authFailed
                    onSubmitted: function (password) { root.submitPassword(password); }
                }
            }
        }

        onLockStateChanged: {
            console.log("meridian-lock: locked=" + sessionLock.locked + " secure=" + sessionLock.secure);
            if (sessionLock.locked && root.pam) {
                if (!root.pam.start())
                    console.log("meridian-lock: PAM start failed at lock engage");
            }
        }
    }

    Component {
        id: pamComponent

        PamContext {
            config: "meridian"
            configDirectory: Quickshell.shellDir + "/lock/pam"
            user: Quickshell.env("USER")
        }
    }

    Loader {
        id: pamLoader
        active: root.pamOverride === null
        sourceComponent: pamComponent
    }

    Connections {
        target: root.pam

        function onCompleted(result) {
            root.authInFlight = false;
            root.hasPendingPassword = false;
            root.pendingPassword = "";
            if (result === PamResult.Success) {
                // Strict ordering (M4): unlock only AFTER PAM success.
                root.authFailed = false;
                root.engageFailed = false;
                root.engaging = false;
                root.successfulUnlocks++;
                sessionLock.locked = false;
                console.log("meridian-lock: PAM success, unlocked");
            } else {
                // Failed/Error/MaxTries: stay locked, show failure,
                // and restart a FRESH conversation for the next
                // attempt (the spent context must not be reused
                // as-is — that wedged retries after one failure).
                root.authFailed = true;
                console.log("meridian-lock: PAM result=" + result + " (not unlocking; restarting conversation)");
                root.restartPam();
            }
        }

        function onError(error) {
            root.authInFlight = false;
            root.authFailed = true;
            root.hasPendingPassword = false;
            root.pendingPassword = "";
            console.log("meridian-lock: PAM error=" + error + " (restarting conversation)");
            root.restartPam();
        }

        function onPamMessage(message, isError, responseRequired, responseVisible) {
            if (responseRequired) {
                root.authFailed = false;
                if (root.hasPendingPassword && root.pam) {
                    var pw = root.pendingPassword;
                    root.hasPendingPassword = false;
                    root.pendingPassword = "";
                    root.authInFlight = true;
                    root.pam.respond(pw);
                }
            }
        }
    }

    // Screen gate with retry (vision §5): engage only once screen
    // info exists; fail closed (mer lock falls back to hyprlock)
    // after ~10s instead of locking blind.
    Timer {
        id: gateTimer
        interval: 500
        repeat: true
        onTriggered: {
            root.gateAttempts++;
            if (root.screensGateOk()) {
                gateTimer.stop();
                root.engageNow();
            } else if (root.gateAttempts >= 20) {
                gateTimer.stop();
                root.engaging = false;
                root.engageFailed = true;
                console.log("meridian-lock: screen gate timed out, engage failed");
            }
        }
    }

    // NOTE: the "meridian-lock" IpcHandler lives in shell.qml, so
    // this module (WlSessionLock/PamContext/LockUi) is only created
    // when the Loader activates on first engage — idle shell cost
    // stays at the Phase 1a level.
}
