import QtQuick 2.6
import Sailfish.Silica 1.0

// A row that names a page and says what is set there.
BackgroundItem {
    id: row

    property string label
    property string value

    width: parent.width
    height: Theme.itemSizeSmall

    Label {
        id: name
        anchors { left: parent.left; leftMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
        highlighted: row.highlighted
        text: row.label
    }
    Label {
        anchors {
            left: name.right; leftMargin: Theme.paddingLarge
            right: arrow.left; rightMargin: Theme.paddingSmall
            verticalCenter: parent.verticalCenter
        }
        horizontalAlignment: Text.AlignRight
        truncationMode: TruncationMode.Fade
        color: Theme.highlightColor
        text: row.value
    }
    Icon {
        id: arrow
        anchors { right: parent.right; rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
        source: "image://theme/icon-m-right"
        highlighted: row.highlighted
    }
}
