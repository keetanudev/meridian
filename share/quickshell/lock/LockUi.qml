import QtQuick
import ".."

// Lock screen UI content (Phase 1c). Plain Item: used inside
// WlSessionLockSurface at real lock time, and directly in a preview
// window for dry-run tests (pam == null there).
//
// No BackgroundEffect/blurRegion anywhere (vision M3: attaching it
// to WlSessionLockSurface aborts lock-surface creation on QS 0.3.2).
Item {
    id: root

    // PamContext instance when running for real; null in preview.
    property var pam: null
    property bool authFailed: false

    // True while a PAM conversation is active but no prompt is
    // outstanding (including restart gaps). The field is readOnly
    // then, but stays enabled so focus is never dropped by a
    // disable/enable cycle (Omarchy lock-focus pattern).
    property bool authenticating: root.pam ? (root.pam.active && !root.pam.responseRequired) : false

    // Test/observability handle to the password input.
    property alias textInput: field.textInput

    // True from submit until the attempt completes (failure shown
    // or a fresh prompt arrives). Drives the "Authenticating..."
    // indicator and blocks double submits from this UI.
    property bool awaitingResult: false
    readonly property bool promptActive: root.pam ? root.pam.responseRequired : false

    onAuthFailedChanged: {
        if (authFailed) {
            awaitingResult = false;
            errorFlash = true;
            errorTimer.restart();
            shake.restart();
        }
    }

    onPromptActiveChanged: {
        if (promptActive)
            awaitingResult = false;
    }

    Connections {
        target: root.pam
        function onPamMessage(message, isError, responseRequired, responseVisible) {
            if (responseRequired)
                root.awaitingResult = false;
        }
    }

    signal submitted(string password)

    // Self-healing focus guard: on WlSessionLock surfaces the
    // initial forceActiveFocus() (at creation, pre-map) is often
    // dropped by the compositor, and disabling the field during
    // PAM restarts drops it again. Retry until activeFocus sticks.
    function armFocusGuard() {
        if (root.visible && !root.authenticating && !textInput.activeFocus) {
            textInput.forceActiveFocus();
            focusGuardTimer.restart();
        }
    }

    onVisibleChanged: {
        if (visible)
            Qt.callLater(root.armFocusGuard);
    }

    onAuthenticatingChanged: {
        if (!authenticating)
            Qt.callLater(root.armFocusGuard);
    }

    Timer {
        id: focusGuardTimer
        interval: 120
        repeat: true
        running: false
        onTriggered: {
            if (textInput.activeFocus) {
                stop();
            } else if (root.visible && !root.authenticating) {
                textInput.forceActiveFocus();
            }
        }
    }

    readonly property string fontFamily: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"

    function updateClock() {
        var d = new Date();
        var hh = (d.getHours() < 10 ? "0" : "") + d.getHours();
        var mm = (d.getMinutes() < 10 ? "0" : "") + d.getMinutes();
        clockText.text = hh + ":" + mm;
        var days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        dateText.text = days[d.getDay()] + " " + d.getDate() + " " + months[d.getMonth()];
    }

    Component.onCompleted: {
        updateClock();
        Qt.callLater(root.armFocusGuard);
        enterAnim.start();
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.updateClock()
    }

    // Full-bleed backdrop; the lock surface itself is opaque too, so
    // this mainly guarantees the token colour in preview windows.
    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        z: -1
    }

    property bool errorFlash: false

    Timer {
        id: errorTimer
        interval: 160
        onTriggered: root.errorFlash = false
    }

    // ±6px, 3 cycles, ~160ms. Zero-length under MER_REDUCE_MOTION.
    SequentialAnimation {
        id: shake
        NumberAnimation { target: fieldBox; property: "x"; from: 0; to: -6; duration: Theme.reduceMotion ? 0 : 26 }
        NumberAnimation { target: fieldBox; property: "x"; from: -6; to: 6; duration: Theme.reduceMotion ? 0 : 52 }
        NumberAnimation { target: fieldBox; property: "x"; from: 6; to: -6; duration: Theme.reduceMotion ? 0 : 52 }
        NumberAnimation { target: fieldBox; property: "x"; from: -6; to: 0; duration: Theme.reduceMotion ? 0 : 30 }
    }

    // Entry choreography: clock (fade + 1.04 -> 1), date +120ms,
    // field +200ms, all on the enter curve.
    SequentialAnimation {
        id: enterAnim

        ParallelAnimation {
            NumberAnimation {
                target: clockText
                property: "opacity"
                from: 0
                to: 1
                duration: Theme.motionSlow
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveEnter
            }
            NumberAnimation {
                target: clockText
                property: "scale"
                from: 1.04
                to: 1
                duration: Theme.motionSlow
                easing.type: Easing.Bezier
                easing.bezierCurve: Theme.curveMove
            }
        }

        PauseAnimation { duration: Theme.reduceMotion ? 0 : 120 }

        NumberAnimation {
            target: dateText
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.motionSlow
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEnter
        }

        PauseAnimation { duration: Theme.reduceMotion ? 0 : 80 }

        NumberAnimation {
            target: fieldWrap
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.motionSlow
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.curveEnter
        }
    }

    Connections {
        target: textInput

        function onActiveFocusChanged() {
            if (!textInput.activeFocus)
                Qt.callLater(root.armFocusGuard);
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: Theme.space3

        Text {
            id: clockText
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.text
            font.family: root.fontFamily
            font.pixelSize: Theme.typeLockClock
            font.weight: Font.Light
            font.letterSpacing: 0.5
            opacity: 0
            scale: 1.04
        }

        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.muted
            font.family: root.fontFamily
            font.pixelSize: Theme.typeSmall
            font.letterSpacing: 1.2
            font.capitalization: Font.AllUppercase
            opacity: 0
        }

        Item {
            id: fieldWrap
            anchors.horizontalCenter: parent.horizontalCenter
            width: 280
            height: 36
            opacity: 0

            Item {
                id: fieldBox
                anchors.fill: parent

                TextInputField {
                    id: field
                    anchors.fill: parent
                    radius: Theme.radiusPill
                    placeholder: root.pam && root.pam.responseVisible ? root.pam.message : "Password"
                    echoMode: TextInput.Password
                    readOnly: root.authenticating || root.awaitingResult
                    showError: root.errorFlash
                    onAccepted: {
                        if (root.awaitingResult)
                            return;
                        root.awaitingResult = true;
                        root.submitted(textInput.text);
                        textInput.text = "";
                    }
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.awaitingResult
            text: "Authenticating…"
            color: Theme.muted
            font.family: root.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.authFailed && !root.awaitingResult
            text: "Authentication failed"
            color: Theme.error
            font.family: root.fontFamily
            font.pixelSize: Theme.typeSmall
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.pam && root.pam.message !== "" && !root.authFailed
            text: root.pam ? root.pam.message : ""
            color: Theme.muted
            font.family: root.fontFamily
            font.pixelSize: Theme.typeSmall
        }
    }
}
