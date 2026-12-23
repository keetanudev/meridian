pragma Singleton
import QtQuick
import Quickshell

// Meridian design tokens (Phase 4.5).
//
// One source of truth for colour, spacing, radius, typography and
// motion. Consumers must not hardcode literals; the legacy Phase 1a
// names (surfaceColor/textColor/accentColor/mutedColor/barHeight/
// fontSize/radius) stay as aliases so every existing binding and
// test keeps working unchanged.
//
// MER_REDUCE_MOTION=1 collapses every duration to 0 and swaps the
// bezier curves for linear, without changing layout or behaviour.
QtObject {
    id: theme

    readonly property bool reduceMotion: Quickshell.env("MER_REDUCE_MOTION") === "1"

    // ---------------------------------------------------------- color
    // Mutable palette tokens: the Phase 5 picker previews by assigning
    // these through applyTokens(), so every consumer's ColorAnimation
    // on Theme.* fires (liquid crossfade) instead of snapping.
    readonly property color bg: "#16161e"              // app/screen backdrop
    property color surface: "#1a1b26"                   // panels/bar/cards
    readonly property color surfaceAlt: "#24283b"       // inputs, tracks
    readonly property color surfaceElevated: "#2a2f45"  // hover/select
    readonly property color border: "#14ffffff"         // 8% white
    readonly property color borderStrong: "#29ffffff"   // 16% white
    property color text: "#c0caf5"
    readonly property color textDim: "#a9b1d6"
    property color muted: "#565f89"                     // captions/empty
    property color accent: "#7aa2f7"
    readonly property color accentDim: Qt.rgba(accent.r, accent.g, accent.b, 0.2)
    readonly property color accentText: "#16161e"       // on accent
    readonly property color error: "#f7768e"
    readonly property color success: "#9ece6a"
    readonly property color warning: "#e0af68"
    readonly property color shadow: "#00000066"

    // Effective aliases: what the running shell is actually showing
    // (committed palette, or a picker preview on top of it).
    readonly property color effectiveAccent: accent
    readonly property color effectiveSurface: surface
    readonly property color effectiveText: text
    readonly property color effectiveMuted: muted

    // Apply a palette (theme.state or a picker preview). Only the
    // fields present are changed, so partial previews are safe.
    function applyTokens(tokens) {
        if (!tokens)
            return;
        if (tokens.accent !== undefined)
            accent = tokens.accent;
        if (tokens.surface !== undefined)
            surface = tokens.surface;
        if (tokens.text !== undefined)
            text = tokens.text;
        if (tokens.muted !== undefined)
            muted = tokens.muted;
        if (tokens.radius !== undefined)
            radius = tokens.radius;
    }

    // Restore the built-in baseline palette.
    function resetTokens() {
        surface = "#1a1b26";
        text = "#c0caf5";
        muted = "#565f89";
        accent = "#7aa2f7";
        radius = 8;
    }


    // --------------------------------------------------------- spacing
    readonly property int space1: 4
    readonly property int space2: 8
    readonly property int space3: 12
    readonly property int space4: 16
    readonly property int space5: 20
    readonly property int space6: 24

    // ---------------------------------------------------------- radius
    readonly property int radiusPanel: 10
    readonly property int radiusRow: 8
    readonly property int radiusPill: 999
    readonly property int radiusChip: 6

    // ------------------------------------------------------ typography
    readonly property string fontFamily: "JetBrainsMono Nerd Font,Adwaita Mono,monospace"
    readonly property int typeBase: 12
    readonly property int typeSmall: 11
    readonly property int typeEmphasis: 13
    readonly property int typeLockClock: 72
    readonly property int iconSize: 14
    readonly property int iconSizeHeader: 18

    // ---------------------------------------------------------- motion
    // Durations in ms. Reduced motion => 0 (instant, no overshoot).
    readonly property int motionFast: reduceMotion ? 0 : 120
    readonly property int motionBase: reduceMotion ? 0 : 200
    readonly property int motionSlow: reduceMotion ? 0 : 280
    readonly property int motionOverlay: reduceMotion ? 0 : 220
    readonly property int motionSpring: reduceMotion ? 0 : 320

    // Easing.Bezier control points [x1, y1, x2, y2].
    readonly property var curveEnter: reduceMotion ? [0, 0, 1, 1] : [0.22, 1, 0.36, 1]
    readonly property var curveExit: reduceMotion ? [0, 0, 1, 1] : [0.64, 0, 0.78, 0]
    readonly property var curveMove: reduceMotion ? [0, 0, 1, 1] : [0.16, 1, 0.30, 1]
    readonly property var curveSpring: reduceMotion ? [0, 0, 1, 1] : [0.34, 1.56, 0.64, 1]

    // ------------------------------------------------ legacy aliases
    readonly property int barHeight: 24
    property int radius: 8
    readonly property color surfaceColor: surface
    readonly property color textColor: text
    readonly property color accentColor: accent
    readonly property color mutedColor: muted
    readonly property int fontSize: typeBase
}
