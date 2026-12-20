pragma Singleton
import QtQuick

// Token stub for Phase 1a — real token engine is Phase 7.
// Do NOT read ~/.config/meridian/tokens.json yet (does not exist in Phase 1a).
QtObject {
    property int barHeight: 28
    property int radius: 6
    property color surfaceColor: "#282a36"
    property color textColor: "#f8f8f2"
    property color accentColor: "#bd93f9"
    property color mutedColor: "#6272a4"
    property int fontSize: 13
}
