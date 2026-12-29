import QtQuick 2.6
import Sailfish.Silica 1.0

// The current wallpaper with what can be done about it. Everything that is
// set only now and then has a page of its own.
Page {
    id: page

    property var app
    readonly property var conf: app.conf

    allowedOrientations: Orientation.All

    function whenText() {
        var every = parseInt(conf.interval.value)
        var ready = parseInt(conf.stQueued.value) || 0
        var t = every === 0 ? "Changes only when you ask"
              : every === 1440 ? "Next change at " + conf.dailyTime.value
              : "Changes every " + (every < 60 ? every + " minutes" : every === 60 ? "hour" : every / 60 + " hours")
        if (conf.source.value !== "favorites" && ready > 0)
            t += ", " + ready + (ready === 1 ? " picture" : " pictures") + " ready"
        return t
    }
    function scheduleText() {
        var every = parseInt(conf.interval.value)
        return every === 0 ? "Off" : every === 1440 ? "Every day"
             : every < 60 ? "Every " + every + " min" : every === 60 ? "Every hour" : "Every " + every / 60 + " hours"
    }
    function picturesText() {
        if (conf.source.value === "favorites")
            return "Favorites only"
        var names = ["General", "Anime", "People"], on = []
        for (var i = 0; i < 3; i++)
            if (conf.bit(conf.categories.value + "", i))
                on.push(names[i])
        var sorts = { "random": "random", "toplist": "toplist", "favorites": "most favorited",
                      "views": "most viewed", "date_added": "newest" }
        return (on.length === 3 ? "All" : on.join(", ") || "General") + ", " + (sorts[conf.sorting.value] || "random")
    }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: picture.height + below.height

        PullDownMenu {
            busy: app.busy
            MenuItem {
                text: "Settings"
                onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"), { "app": app })
            }
            MenuItem {
                text: "Favorites (" + conf.stFavorites.value + ")"
                onClicked: app.showList("Favorites")
            }
        }

        BackgroundItem {
            id: picture
            width: parent.width
            // what the rest leaves, but never too small to see something
            height: Math.max(page.height - below.height, Math.round(page.height * 0.4))
            enabled: conf.stId.value !== ""
            onClicked: pageStack.push(Qt.resolvedUrl("WallpaperPage.qml"), {
                "app": app, "wid": conf.stId.value, "fav": conf.stFav.value === "1" })

            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                clip: true
                sourceSize.width: Screen.width
                source: conf.stFile.value !== "" ? "file://" + conf.stFile.value : ""
                opacity: picture.highlighted ? 0.7 : 1.0
            }
            Label {
                anchors.centerIn: parent
                visible: conf.stFile.value === "" && !app.busy
                text: "Tap Next for the first wallpaper"
                color: Theme.secondaryHighlightColor
            }
            BusyIndicator {
                anchors.centerIn: parent
                size: BusyIndicatorSize.Large
                running: app.busy
            }
        }

        Column {
            id: below
            anchors.top: picture.bottom
            width: parent.width

            BackgroundItem {
                id: updateNotice
                width: parent.width
                height: updateLabel.height + 2 * Theme.paddingMedium
                visible: conf.updateAvail.value !== "" && conf.updateChecks.value !== false
                onClicked: Qt.openUrlExternally("https://github.com/Bigisoft/sfwallhaven/releases/latest")
                Rectangle { anchors.fill: parent; color: Theme.rgba(Theme.highlightBackgroundColor, 0.25) }
                Label {
                    id: updateLabel
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: updateNotice.highlighted ? Theme.highlightColor : Theme.primaryColor
                    text: "Version " + conf.updateAvail.value + " is available. Tap to open the download page."
                }
            }

            Item { width: 1; height: Theme.paddingMedium }
            Label {
                readonly property string msg: app.lastMessage !== "" ? app.lastMessage : app.serviceError
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeSmall
                color: msg === "" ? Theme.secondaryColor
                     : msg === app.serviceError ? Theme.errorColor : Theme.highlightColor
                text: msg !== "" ? msg : page.whenText()
            }
            Item { width: 1; height: Theme.paddingMedium }

            Row {
                x: Theme.paddingMedium
                width: parent.width - 2 * x
                ActionButton {
                    width: parent.width / 4
                    icon: "image://theme/icon-m-next"
                    text: "Next"
                    enabled: !app.busy
                    onClicked: app.call("Next", [])
                }
                ActionButton {
                    width: parent.width / 4
                    icon: "image://theme/icon-m-image"
                    text: "Browse"
                    onClicked: pageStack.push(Qt.resolvedUrl("BrowsePage.qml"), { "app": app })
                }
                ActionButton {
                    readonly property bool on: conf.stFav.value === "1"
                    width: parent.width / 4
                    icon: on ? "image://theme/icon-m-favorite-selected" : "image://theme/icon-m-favorite"
                    text: "Favorite"
                    enabled: conf.stId.value !== ""
                    onClicked: app.call("Favorite", ["", !on])
                }
                ActionButton {
                    width: parent.width / 4
                    icon: "image://theme/icon-m-history"
                    text: "History"
                    onClicked: app.showList("History")
                }
            }

            PageRow {
                label: "Schedule"
                value: page.scheduleText()
                onClicked: pageStack.push(Qt.resolvedUrl("SchedulePage.qml"), { "app": app })
            }
            PageRow {
                label: "Pictures"
                value: page.picturesText()
                onClicked: pageStack.push(Qt.resolvedUrl("PicturesPage.qml"), { "app": app })
            }
            Item { width: 1; height: Theme.paddingMedium }
        }
        VerticalScrollDecorator {}
    }
}
