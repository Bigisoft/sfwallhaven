import QtQuick 2.6
import Sailfish.Silica 1.0

// Pages of previews that match the search settings, to choose from.
Page {
    id: page

    property var app
    property int next: 1        // page to load next
    property string seed
    property bool more: true
    property bool loading: false
    property string error
    property int empty: 0       // pages in a row that brought nothing to show
    property int round: 0       // answers of an earlier selection are dropped

    allowedOrientations: Orientation.All

    function restart() {
        round++
        loading = false
        next = 1
        seed = ""
        empty = 0
        more = true
        error = ""
        papers.clear()
        load()
    }

    function load() {
        if (loading || !more || error !== "")
            return
        loading = true
        var asked = round
        app.browse(next, seed, function(answer) {
            if (asked !== round)
                return
            loading = false
            if (!answer || answer.error) {
                error = answer ? answer.error : "No answer from the Wallhaven service"
                return
            }
            var known = {}, before = papers.count
            for (var i = 0; i < papers.count; i++)
                known[papers.get(i).wid] = true
            for (i = 0; i < answer.items.length; i++) {
                var e = answer.items[i]
                if (!known[e.id])
                    papers.append({ "wid": e.id, "res": e.res || "", "type": e.type || "", "fav": !!e.fav })
            }
            seed = answer.seed || ""
            more = answer.more
            next++
            // the settings can drop a whole page; look a little further then
            empty = papers.count > before ? 0 : empty + 1
            if (empty > 0 && empty < 4 || papers.count < 3 * grid.columns && next <= 4)
                load()
        })
    }

    function drop(wid) {
        for (var i = 0; i < papers.count; i++) {
            if (papers.get(i).wid === wid) {
                papers.remove(i)
                return
            }
        }
    }

    Component.onCompleted: load()

    ListModel { id: papers }

    SilicaGridView {
        id: grid

        readonly property int columns: Math.max(3, Math.floor(width / Theme.itemSizeHuge / 1.2))

        anchors.fill: parent
        cellWidth: Math.floor(width / columns)
        cellHeight: Math.floor(cellWidth * 4 / 3)
        cacheBuffer: cellHeight * 2
        model: papers

        header: PageHeader { title: "Browse" }

        PullDownMenu {
            MenuItem {
                text: "Load again"
                onClicked: page.restart()
            }
        }

        delegate: BackgroundItem {
            id: cell
            width: grid.cellWidth
            height: grid.cellHeight

            Component.onCompleted: if (index >= papers.count - 3 * grid.columns) page.load()
            onClicked: pageStack.push(Qt.resolvedUrl("WallpaperPage.qml"), {
                "app": page.app, "wid": model.wid, "res": model.res, "fav": model.fav,
                "tellFav": function(wid, on) {
                    for (var i = 0; i < papers.count; i++)
                        if (papers.get(i).wid === wid)
                            papers.setProperty(i, "fav", on)
                },
                "blocked": page.drop
            })

            Preview {
                anchors { fill: parent; margins: Theme.paddingSmall / 2 }
                app: page.app
                wid: model.wid
                opacity: cell.highlighted ? 0.6 : 1.0
            }
            Icon {
                anchors { right: parent.right; bottom: parent.bottom; margins: Theme.paddingMedium }
                source: "image://theme/icon-s-favorite"
                visible: model.fav
            }
        }

        footer: BackgroundItem {
            width: grid.width
            height: papers.count > 0 && (page.loading || page.error !== "")
                    ? Math.max(Theme.itemSizeLarge, footerText.height + 2 * Theme.paddingMedium) : Theme.paddingLarge
            enabled: page.error !== ""
            onClicked: { page.error = ""; page.load() }
            BusyIndicator {
                anchors.centerIn: parent
                size: BusyIndicatorSize.Medium
                running: page.loading && papers.count > 0
            }
            Label {
                id: footerText
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                anchors.verticalCenter: parent.verticalCenter
                visible: papers.count > 0 && page.error !== ""
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.highlightColor
                text: page.error + "\nTap to try again"
            }
        }

        ViewPlaceholder {
            enabled: papers.count === 0 && !page.loading
            text: page.error !== "" ? page.error : "No wallpapers match these settings"
            hintText: page.error !== "" ? "Pull down to try again" : "Change the search on the first page"
        }

        VerticalScrollDecorator {}
    }

    BusyIndicator {
        anchors.centerIn: parent
        size: BusyIndicatorSize.Large
        running: page.loading && papers.count === 0
    }
}
