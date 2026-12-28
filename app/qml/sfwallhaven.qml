import QtQuick 2.6
import Sailfish.Silica 1.0
import Nemo.DBus 2.0

ApplicationWindow {
    id: app

    // the pages in files of their own get this window as "app"
    readonly property var self: app
    readonly property var conf: settings
    Conf { id: settings }

    DBusInterface {
        id: service
        service: "org.sfwallhaven"
        path: "/org/sfwallhaven"
        iface: "org.sfwallhaven"
    }

    property string lastMessage: ""
    readonly property bool busy: conf.stBusy.value === "1"

    // call(method, [args...], onDone): string args are sent as "s", booleans as "b"
    function call(method, args, onDone) {
        lastMessage = ""
        var typed = []
        for (var i = 0; i < (args || []).length; i++)
            typed.push({ "type": typeof args[i] === "boolean" ? "b" : "s", "value": args[i] })
        service.typedCall(method, typed,
            function(result) { lastMessage = result; if (onDone) onDone(result) },
            function() { lastMessage = "No answer from the Wallhaven service, try again" })
    }

    // for the pages in files of their own
    readonly property string currentId: conf.stId.value
    readonly property string currentFile: conf.stFile.value
    readonly property string serviceError: conf.stError.value

    // files with saved previews by wallpaper id, as the service named them
    property var previewFiles: ({})
    signal previewReady(string wid, string file)

    function wantPreview(wid) {
        service.typedCall("Preview", [{ "type": "s", "value": wid }], function(file) {
            if (file !== "")
                previewFiles[wid] = file
            else
                delete previewFiles[wid]
            previewReady(wid, file)
        }, function() { previewReady(wid, "") })
    }
    function browse(page, seed, onDone) {
        service.typedCall("Browse", [{ "type": "i", "value": page }, { "type": "s", "value": seed }],
            function(json) {
                var answer = null
                try { answer = JSON.parse(json) } catch (err) {}
                onDone(answer)
            }, function() { onDone(null) })
    }
    function openFull(wid, onDone) {
        service.typedCall("Open", [{ "type": "s", "value": wid }], onDone, function() {})
    }
    // tags of a wallpaper as [{name, purity}], nothing when there are none to be had
    function loadTags(wid, onDone) {
        service.typedCall("Tags", [{ "type": "s", "value": wid }], function(json) {
            var list = []
            try { list = JSON.parse(json) || [] } catch (err) {}
            onDone(list)
        }, function() {})
    }
    function loadBlocked(onDone) {
        service.typedCall("Blocked", [], function(json) {
            var ids = []
            try { ids = JSON.parse(json) || [] } catch (err) { lastMessage = json }
            onDone(ids)
        }, function() { lastMessage = "No answer from the Wallhaven service"; onDone([]) })
    }
    function showList(mode) { pageStack.push(listPage, { "mode": mode }) }
    function openOnWallhaven(wid) {
        if (/^[A-Za-z0-9]+$/.test(wid))
            Qt.openUrlExternally("https://wallhaven.cc/w/" + wid)
    }

    // ----- shared menu for a wallpaper (current or from a list) -----
    Component {
        id: wallpaperMenu
        ContextMenu {
            property string wid
            property bool fav
            property bool isCurrent: wid === conf.stId.value
            property var after

            MenuItem {
                text: "Use as wallpaper"
                visible: !isCurrent
                onClicked: call("Use", [wid])
            }
            MenuItem {
                text: fav ? "Remove from favorites" : "Add to favorites"
                onClicked: call("Favorite", [wid, !fav], after)
            }
            MenuItem {
                text: "Save to Gallery"
                onClicked: call("Save", [wid])
            }
            MenuItem {
                text: "Keep as ambience"
                visible: isCurrent && conf.stKept.value !== "1"
                onClicked: call("Keep", [])
            }
            MenuItem {
                text: "Never show again"
                onClicked: call("Block", [wid], after)
            }
            MenuItem {
                text: "Open on Wallhaven"
                onClicked: openOnWallhaven(wid)
            }
        }
    }

    initialPage: Component { FirstPage { app: self } }

    // ----- History and Favorites -----
    Component {
        id: listPage

        Page {
            id: lp
            property string mode: "History"
            property var window: app
            property bool loading: true
            allowedOrientations: Orientation.All

            ListModel { id: listModel }

            function reload() {
                loading = true
                service.typedCall(mode, [], function(json) {
                    listModel.clear()
                    try {
                        var list = JSON.parse(json) || []
                        for (var i = 0; i < list.length; i++) {
                            var e = list[i]
                            listModel.append({ "wid": e.id, "res": e.res || "",
                                               "time": e.time || "", "fav": !!e.fav })
                        }
                    } catch (err) {
                        lastMessage = json
                    }
                    loading = false
                }, function() { loading = false; lastMessage = "No answer from the Wallhaven service" })
            }
            Component.onCompleted: { lastMessage = ""; reload() }

            SilicaListView {
                anchors.fill: parent
                model: listModel
                header: PageHeader { title: lp.mode }

                ViewPlaceholder {
                    enabled: !lp.loading && listModel.count === 0
                    text: lp.mode === "Favorites" ? "No favorites yet" : "No history yet"
                    hintText: lp.mode === "Favorites"
                              ? "Open a wallpaper and tap the heart"
                              : "Wallpapers appear here after they are shown"
                }

                delegate: ListItem {
                    id: item
                    contentHeight: Theme.itemSizeExtraLarge + Theme.paddingMedium
                    onClicked: pageStack.push(Qt.resolvedUrl("WallpaperPage.qml"), {
                        "app": app, "wid": model.wid, "res": model.res, "fav": model.fav,
                        "tellFav": function() { lp.reload() }, "blocked": function() { lp.reload() } })
                    openMenuOnPressAndHold: false // it needs to know the wallpaper
                    onPressAndHold: openMenu({ "wid": model.wid, "fav": model.fav,
                                               "after": function() { lp.reload() } })
                    menu: wallpaperMenu

                    Preview {
                        id: thumb
                        app: lp.window
                        wid: model.wid
                        x: Theme.horizontalPageMargin
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.itemSizeExtraLarge * 0.75
                        height: Theme.itemSizeExtraLarge
                    }
                    Column {
                        anchors {
                            left: thumb.right; leftMargin: Theme.paddingLarge
                            right: parent.right; rightMargin: Theme.horizontalPageMargin
                            verticalCenter: parent.verticalCenter
                        }
                        Label {
                            text: model.wid + (model.wid === conf.stId.value ? "  ·  current" : "")
                            color: item.highlighted || model.wid === conf.stId.value ? Theme.highlightColor : Theme.primaryColor
                        }
                        Label {
                            text: model.res
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.secondaryColor
                        }
                        Label {
                            text: model.time
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.secondaryColor
                        }
                    }
                    Icon {
                        anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter }
                        source: "image://theme/icon-s-favorite"
                        visible: model.fav
                    }
                }

                PullDownMenu {
                    busy: app.busy
                    MenuItem { text: "Refresh"; onClicked: lp.reload() }
                }
                VerticalScrollDecorator {}
            }

            Label {
                anchors { bottom: parent.bottom; bottomMargin: Theme.paddingLarge }
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * x
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.highlightColor
                visible: text !== ""
                text: lastMessage !== "" ? lastMessage : conf.stError.value
            }

            Connections {
                target: conf.stId
                onValueChanged: lp.reload()
            }
        }
    }

    cover: Component {
        CoverBackground {
            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: conf.stFile.value !== "" ? "file://" + conf.stFile.value : ""
                sourceSize.height: height
                opacity: 0.8
            }
            CoverActionList {
                CoverAction {
                    iconSource: "image://theme/icon-cover-favorite"
                    onTriggered: call("Favorite", ["", conf.stFav.value !== "1"])
                }
                CoverAction {
                    iconSource: "image://theme/icon-cover-next"
                    onTriggered: call("Next", [])
                }
            }
        }
    }
}
