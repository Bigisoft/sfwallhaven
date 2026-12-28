import QtQuick 2.6
import Sailfish.Silica 1.0

// One wallpaper from Browse. Shows the small preview at once, and the full
// picture as soon as the service has it (loaded on Wi-Fi only).
Page {
    id: page

    property var app
    property string wid
    property string res
    property bool fav
    property var tellFav
    property var blocked

    readonly property bool isCurrent: wid === app.currentId

    allowedOrientations: Orientation.All
    Component.onCompleted: {
        app.lastMessage = ""
        app.openFull(wid, function(file) { if (file !== "") full.source = "file://" + file })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: height

        PullDownMenu {
            busy: app.busy
            MenuItem {
                text: "Never show again"
                onClicked: app.call("Block", [wid], function(answer) {
                    if (answer !== "")
                        return // busy, the message is shown
                    page.blocked(wid)
                    pageStack.pop(pageStack.previousPage(page))
                })
            }
            MenuItem {
                text: "Open on Wallhaven"
                onClicked: app.openOnWallhaven(wid)
            }
            MenuItem {
                text: "Save to Gallery"
                onClicked: app.call("Save", [wid])
            }
        }

        Item {
            id: frame
            anchors {
                top: parent.top; topMargin: Theme.paddingLarge
                left: parent.left; right: parent.right
                bottom: info.top; bottomMargin: Theme.paddingMedium
            }
            Preview {
                anchors.fill: parent
                app: page.app
                wid: page.wid
                fillMode: Image.PreserveAspectFit
                visible: full.status !== Image.Ready
            }
            Image {
                id: full
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize.width: Screen.width
            }
            BusyIndicator {
                anchors.centerIn: parent
                size: BusyIndicatorSize.Large
                running: app.busy
            }
        }

        Label {
            id: info
            anchors { bottom: buttons.top; bottomMargin: Theme.paddingMedium }
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Theme.fontSizeSmall
            readonly property string msg: app.lastMessage !== "" ? app.lastMessage : app.serviceError
            color: msg !== "" ? Theme.highlightColor : Theme.secondaryColor
            text: msg !== "" ? msg : res + (isCurrent ? "  ·  current wallpaper" : "")
        }

        Column {
            id: buttons
            anchors { bottom: parent.bottom; bottomMargin: Theme.paddingLarge }
            width: parent.width
            spacing: Theme.paddingMedium
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                preferredWidth: Theme.buttonWidthLarge
                text: "Use as wallpaper"
                enabled: !isCurrent && !app.busy
                onClicked: app.call("Use", [wid])
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                preferredWidth: Theme.buttonWidthLarge
                text: fav ? "Remove from favorites" : "Add to favorites"
                onClicked: {
                    var on = !fav
                    app.call("Favorite", [wid, on], function(answer) {
                        // the service names what it did; anything else is a failure
                        if (on ? /favorite/.test(answer) : true) {
                            fav = on
                            page.tellFav(wid, on)
                        }
                    })
                }
            }
        }
    }
}
