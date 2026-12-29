import QtQuick 2.6
import Sailfish.Silica 1.0

// The tags of a wallpaper in the colours of wallhaven.cc: green for sfw,
// yellow for sketchy, red for nsfw.
Flow {
    id: flow

    property var tags: []
    property var conf          // knows the tags that are left out
    signal tapped(string name)

    spacing: Theme.paddingSmall

    Repeater {
        model: flow.tags
        Rectangle {
            readonly property var shades: ({ "sfw": ["#94db94", "#3d5c3d"], "sketchy": ["#dbdb94", "#5c5c3d"],
                                             "nsfw": ["#db9494", "#5c3d3d"] })[modelData.purity] || ["#cccccc", "#4d4d4d"]
            width: Math.min(name.implicitWidth + 2 * Theme.paddingMedium, flow.width)
            height: name.height + Theme.paddingSmall
            radius: Theme.paddingSmall / 2
            color: touch.pressed ? Theme.rgba(shades[0], 0.4) : shades[1]
            opacity: name.font.strikeout ? 0.6 : 1.0
            MouseArea {
                id: touch
                anchors.fill: parent
                onClicked: flow.tapped(modelData.name)
            }
            Label {
                id: name
                anchors.centerIn: parent
                width: Math.min(implicitWidth, flow.width - 2 * Theme.paddingMedium)
                truncationMode: TruncationMode.Fade
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeExtraSmall
                // reads the setting, so that it follows a change of it
                font.strikeout: flow.conf.exclude.value !== "" && flow.conf.isLeftOut(modelData.name)
                color: parent.shades[0]
                text: modelData.name
            }
        }
    }
}
