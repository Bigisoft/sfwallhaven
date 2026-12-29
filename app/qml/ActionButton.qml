import QtQuick 2.6
import Sailfish.Silica 1.0

// An icon with its name below, for a row of actions.
BackgroundItem {
    id: button

    property string icon
    property string text

    height: column.height + 2 * Theme.paddingSmall
    opacity: enabled ? 1.0 : Theme.opacityLow

    Column {
        id: column
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            source: button.icon
            highlighted: button.highlighted
        }
        Label {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            truncationMode: TruncationMode.Fade
            font.pixelSize: Theme.fontSizeExtraSmall
            highlighted: button.highlighted
            text: button.text
        }
    }
}
