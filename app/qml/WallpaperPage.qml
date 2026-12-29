import QtQuick 2.6
import Sailfish.Silica 1.0

// One wallpaper with its tags: the current one, or one from Browse, History or
// Favorites. Shows the small preview at once, and the full picture as soon as
// the service has it (loaded on Wi-Fi only).
Page {
    id: page

    property var app
    property string wid
    property string res
    property bool fav
    property var tellFav    // told after a change of the favorites
    property var blocked    // told after the wallpaper was blocked

    readonly property bool isCurrent: wid === app.currentId

    function loadFull() {
        app.openFull(wid, function(file) {
            if (file === "loading") {
                // slow Wi-Fi: ask again as long as somebody looks
                if (page.status === PageStatus.Active)
                    loadFull()
            } else if (file !== "") {
                full.source = "file://" + file
            }
        })
    }

    allowedOrientations: Orientation.All
    Component.onCompleted: {
        app.lastMessage = ""
        if (isCurrent && app.currentFile !== "")
            full.source = "file://" + app.currentFile
        else
            loadFull()
        app.loadTags(wid, function(list) { tagFlow.tags = list })
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: frame.height + below.height

        PullDownMenu {
            busy: app.busy
            MenuItem {
                text: "Never show again"
                onClicked: app.call("Block", [wid], function(answer) {
                    if (answer !== "")
                        return // busy, the message is shown
                    if (page.blocked)
                        page.blocked(wid)
                    pageStack.pop(pageStack.previousPage(page))
                })
            }
            MenuItem {
                text: "Open on Wallhaven"
                onClicked: app.openOnWallhaven(wid)
            }
        }

        Item {
            id: frame
            width: parent.width
            height: Math.max(page.height - below.height, Math.round(page.height * 0.5))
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

        Column {
            id: below
            anchors.top: frame.bottom
            width: parent.width
            topPadding: Theme.paddingMedium
            bottomPadding: Theme.paddingMedium
            spacing: Theme.paddingMedium

            // a list item only for its menu, which opens below the tags
            ListItem {
                id: tagItem
                property string chosen
                width: parent.width
                contentHeight: tagFlow.height
                visible: tagFlow.tags.length > 0
                _backgroundColor: "transparent"
                TagFlow {
                    id: tagFlow
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    conf: page.app.conf
                    onTapped: {
                        tagItem.chosen = name
                        tagItem.openMenu()
                    }
                }
                menu: ContextMenu {
                    MenuItem {
                        readonly property bool out: app.conf.isLeftOut(tagItem.chosen)
                        textFormat: Text.PlainText
                        text: (out ? "Allow again: " : "Leave out: ") + tagItem.chosen
                        onClicked: {
                            var on = !out
                            app.conf.leaveOut(tagItem.chosen, on)
                            app.lastMessage = on ? "Wallpapers with this tag are left out from now on"
                                                 : "Wallpapers with this tag can come again"
                        }
                    }
                }
            }
            Label {
                readonly property string msg: app.lastMessage !== "" ? app.lastMessage : app.serviceError
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeSmall
                color: msg !== "" ? Theme.highlightColor : Theme.secondaryColor
                visible: text !== ""
                text: msg !== "" ? msg
                    : res + (res !== "" && isCurrent ? "  ·  " : "") + (isCurrent ? "current wallpaper" : "")
            }
            Row {
                x: Theme.paddingMedium
                width: parent.width - 2 * x
                ActionButton {
                    width: parent.width / 3
                    readonly property bool kept: isCurrent && app.conf.stKept.value === "1"
                    icon: isCurrent ? "image://theme/icon-m-ambience" : "image://theme/icon-m-accept"
                    text: kept ? "Kept" : isCurrent ? "Keep as ambience" : "Use as wallpaper"
                    enabled: !app.busy && !kept
                    onClicked: isCurrent ? app.call("Keep", []) : app.call("Use", [wid])
                }
                ActionButton {
                    width: parent.width / 3
                    icon: fav ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    text: "Favorite"
                    onClicked: {
                        var on = !fav
                        app.call("Favorite", [wid, on], function(answer) {
                            // the service names what it did; anything else is a failure
                            if (on && !/favorite/.test(answer))
                                return
                            fav = on
                            if (page.tellFav)
                                page.tellFav(wid, on)
                        })
                    }
                }
                ActionButton {
                    width: parent.width / 3
                    icon: "image://theme/icon-m-device-download"
                    text: "Save to Gallery"
                    onClicked: app.call("Save", [wid])
                }
            }
        }
        VerticalScrollDecorator {}
    }
}
