import QtQuick
import ".."

// Shared panel chrome: surface card, 1px border, 10px radius, 14px
// padding, optional header (icon + uppercase title + "esc" hint),
// hairline divider and a scrollable content area capped at
// `maxHeight`. Children declared on the card land in the content
// column in order.
//
// `open` drives enter (fade + 0.97 scale from the top edge,
// Theme.motionBase/curveEnter) and exit (Theme.motionFast/
// curveExit). Owners keep the surface mapped during exit via
// requestClose() and only then set visible=false.
Rectangle {
    id: root

    property string title: ""
    property string icon: ""
    property bool closeHint: true
    property int padding: 14
    property int contentSpacing: Theme.space2
    property int maxHeight: 100000
    property color borderColor: Theme.borderStrong
    property bool open: true

    default property alias contentData: contentColumn.data
    property alias flickable: flick

    readonly property int headerHeight: headerRow.visible ? headerRow.implicitHeight : 0
    readonly property int dividerHeight: headerDivider.visible ? headerDivider.implicitHeight : 0

    width: 340
    implicitHeight: padding * 2 + headerHeight + dividerHeight + flick.height
    height: implicitHeight
    radius: Theme.radius
    color: Theme.surface
    border.width: 1
    border.color: borderColor

    opacity: open ? 1 : 0
    scale: open ? 1 : 0.97
    transformOrigin: Item.Top

    Behavior on opacity {
        NumberAnimation {
            duration: root.open ? Theme.motionBase : Theme.motionFast
            easing.type: Easing.Bezier
            easing.bezierCurve: root.open ? Theme.curveEnter : Theme.curveExit
        }
    }
    Behavior on scale {
        NumberAnimation {
            duration: root.open ? Theme.motionBase : Theme.motionFast
            easing.type: Easing.Bezier
            easing.bezierCurve: root.open ? Theme.curveEnter : Theme.curveExit
        }
    }

    // Cheap elevation: offset shadow tint behind the card (no blur, M3).
    Rectangle {
        x: 0
        y: 3
        width: root.width
        height: root.height
        radius: root.radius
        color: Theme.shadow
        z: -1
    }

    Column {
        id: layout
        anchors.fill: parent
        anchors.margins: root.padding
        spacing: 0

        Row {
            id: headerRow
            width: parent.width
            spacing: Theme.space2
            visible: root.title !== ""

            Icon {
                id: headerIcon
                glyph: root.icon
                size: Theme.iconSizeHeader
                tint: Theme.accent
                anchors.verticalCenter: parent.verticalCenter
            }

            SectionTitle {
                id: headerTitle
                text: root.title
                anchors.verticalCenter: parent.verticalCenter
            }

            Item {
                width: Math.max(0, parent.width - headerIcon.implicitWidth
                                - headerTitle.implicitWidth - escHint.implicitWidth
                                - parent.spacing * 3)
                height: 1
            }

            Text {
                id: escHint
                anchors.verticalCenter: parent.verticalCenter
                visible: root.closeHint
                text: "esc"
                color: Theme.muted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.typeSmall
            }
        }

        Divider {
            id: headerDivider
            width: parent.width
            visible: root.title !== ""
            verticalMargin: Theme.space2
        }

        Flickable {
            id: flick
            width: parent.width
            height: Math.min(contentColumn.implicitHeight,
                             Math.max(0, root.maxHeight - root.padding * 2
                                      - root.headerHeight - root.dividerHeight))
            contentHeight: contentColumn.implicitHeight
            contentWidth: width
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: contentColumn
                width: flick.width
                spacing: root.contentSpacing
            }
        }
    }
}
