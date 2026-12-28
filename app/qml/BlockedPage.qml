import QtQuick 2.6
import Sailfish.Silica 1.0

// The wallpapers that are never shown again, to let single ones back in.
Page {
    id: page

    property var app
    property bool loading: true

    allowedOrientations: Orientation.All
    Component.onCompleted: {
        app.lastMessage = ""
        app.loadBlocked(function(ids) {
            for (var i = 0; i < ids.length; i++)
                blocked.append({ "wid": ids[i] })
            loading = false
        })
    }

    ListModel { id: blocked }
    RemorsePopup { id: remorse }

    SilicaListView {
        anchors.fill: parent
        model: blocked
        header: PageHeader { title: "Blocked" }

        PullDownMenu {
            visible: blocked.count > 0
            MenuItem {
                text: "Unblock all"
                onClicked: remorse.execute("Unblocking all", function() {
                    app.call("UnblockAll", [], function() { blocked.clear() })
                })
            }
        }

        ViewPlaceholder {
            enabled: !page.loading && blocked.count === 0
            text: "Nothing blocked"
            hintText: "Open a wallpaper and pull down to never see it again"
        }

        delegate: ListItem {
            id: item
            contentHeight: Theme.itemSizeExtraLarge + Theme.paddingMedium
            onClicked: openMenu()
            menu: ContextMenu {
                MenuItem {
                    text: "Unblock"
                    onClicked: {
                        var id = wid
                        app.call("Unblock", [id], function(answer) {
                            if (answer !== "Unblocked")
                                return // the message says why
                            for (var i = 0; i < blocked.count; i++) {
                                if (blocked.get(i).wid === id) {
                                    blocked.remove(i)
                                    return
                                }
                            }
                        })
                    }
                }
                MenuItem {
                    text: "Open on Wallhaven"
                    onClicked: app.openOnWallhaven(wid)
                }
            }

            Preview {
                id: thumb
                x: Theme.horizontalPageMargin
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.itemSizeExtraLarge * 0.75
                height: Theme.itemSizeExtraLarge
                app: page.app
                wid: model.wid
            }
            Label {
                anchors { left: thumb.right; leftMargin: Theme.paddingLarge; verticalCenter: parent.verticalCenter }
                highlighted: item.highlighted
                text: model.wid
            }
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
        text: app.lastMessage
    }
}
