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
    property alias textInput: passwordInput

    // True from submit until the attempt completes (failure shown
    // or a fresh prompt arrives). Drives the "Authenticating..."
    // indicator and blocks double submits from this UI.
    property bool awaitingResult: false
    readonly property bool promptActive: root.pam ? root.pam.responseRequired : false

    onAuthFailedChanged: {
        if (authFailed)
            awaitingResult = false;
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
        if (root.visible && !root.authenticating && !passwordInput.activeFocus) {
            passwordInput.forceActiveFocus();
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
            if (passwordInput.activeFocus) {
                stop();
            } else if (root.visible && !root.authenticating) {
                passwordInput.forceActiveFocus();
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
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.updateClock()
    }

    Column {
        anchors.centerIn: parent
        spacing: 10

        Text {
            id: clockText
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.textColor
            font.family: root.fontFamily
            font.pixelSize: Theme.fontSize * 4
            font.bold: true
        }

        Text {
            id: dateText
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.mutedColor
            font.family: root.fontFamily
            font.pixelSize: Theme.fontSize
        }

        // Plain TextInput (no QtQuick.Controls): avoids loading the
        // Controls machinery into the idle shell process.
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 260
            height: 28

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: Theme.surfaceColor
                border.color: Theme.mutedColor
                border.width: 1
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 10
                visible: passwordInput.text === ""
                text: root.pam && root.pam.responseVisible ? root.pam.message : "Password"
                color: Theme.mutedColor
                font.family: root.fontFamily
                font.pixelSize: Theme.fontSize
            }

            TextInput {
                id: passwordInput
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                verticalAlignment: Text.AlignVCenter
                echoMode: TextInput.Password
                color: Theme.textColor
                font.family: root.fontFamily
                font.pixelSize: Theme.fontSize
                focus: true
                // Never disabled (disabling drops activeFocus and
                // re-enabling does not restore it). While a PAM
                // conversation is authenticating with no prompt
                // outstanding the field is readOnly instead; focus
                // persists through the gap.
                enabled: true
                readOnly: root.authenticating || root.awaitingResult
                onAccepted: {
                    if (root.awaitingResult)
                        return;
                    root.awaitingResult = true;
                    root.submitted(text);
                    text = "";
                }
                onActiveFocusChanged: {
                    if (!activeFocus)
                        Qt.callLater(root.armFocusGuard);
                }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.awaitingResult
            text: "Authenticating..."
            color: Theme.mutedColor
            font.family: root.fontFamily
            font.pixelSize: Theme.fontSize
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.authFailed && !root.awaitingResult
            text: "Authentication failed"
            color: Theme.accentColor
            font.family: root.fontFamily
            font.pixelSize: Theme.fontSize
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.pam && root.pam.message !== "" && !root.authFailed
            text: root.pam ? root.pam.message : ""
            color: Theme.mutedColor
            font.family: root.fontFamily
            font.pixelSize: Theme.fontSize
        }
    }
}
