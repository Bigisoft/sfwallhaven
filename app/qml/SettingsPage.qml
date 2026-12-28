import QtQuick 2.6
import Sailfish.Silica 1.0

// What is set once: the account, blocked wallpapers, update checks.
Page {
    id: page

    property var app
    readonly property var conf: app.conf

    allowedOrientations: Orientation.All
    onStatusChanged: if (status === PageStatus.Deactivating) { key.save() }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: "Settings" }

            SectionHeader { text: "Wallhaven account" }

            PasswordField {
                id: key
                function save() { if (conf.apiKey.value !== text) conf.apiKey.value = text }
                width: parent.width
                label: "API key (optional)"
                placeholderText: label
                text: conf.apiKey.value
                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: focus = false
                onActiveFocusChanged: if (!activeFocus) save()
            }

            TextSwitch {
                text: "Sketchy"
                description: "Needs an API key"
                enabled: conf.apiKey.value !== ""
                checked: conf.bit(conf.purity.value + "", 1)
                onClicked: conf.setBit(conf.purity, 1, checked)
            }
            TextSwitch {
                text: "NSFW"
                description: "Needs an API key"
                enabled: conf.apiKey.value !== ""
                checked: conf.bit(conf.purity.value + "", 2)
                onClicked: conf.setBit(conf.purity, 2, checked)
            }

            SectionHeader { text: "Blocked" }

            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.secondaryHighlightColor
                text: conf.stBlocked.value + " wallpapers blocked. Open a wallpaper, pull down and choose "
                      + "\"Never show again\" to add more."
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Unblock all"
                enabled: parseInt(conf.stBlocked.value) > 0
                onClicked: app.call("UnblockAll", [])
            }

            SectionHeader { text: "App" }

            TextSwitch {
                text: "Check for updates"
                description: "Once a day, asks GitHub whether a newer version of this app or of the other add-ons from the same author is out, and shows a notification. Applies to all of them."
                checked: conf.updateChecks.value !== false
                onClicked: conf.updateChecks.value = checked
            }
        }
        VerticalScrollDecorator {}
    }
}
