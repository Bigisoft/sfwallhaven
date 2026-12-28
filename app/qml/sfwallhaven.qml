import QtQuick 2.6
import Sailfish.Silica 1.0
import Nemo.Configuration 1.0
import Nemo.DBus 2.0

ApplicationWindow {
    id: app
    ConfigurationValue { id: updateChecks; key: "/apps/sfupdate/enabled"; defaultValue: true }

    readonly property string prefix: "/apps/sfwallhaven/"

    ConfigurationValue { id: interval; key: prefix + "interval"; defaultValue: 180 }
    ConfigurationValue { id: dailyTime; key: prefix + "dailytime"; defaultValue: "00:00" }
    ConfigurationValue { id: source; key: prefix + "source"; defaultValue: "search" }
    ConfigurationValue { id: query; key: prefix + "query"; defaultValue: "" }
    ConfigurationValue { id: exclude; key: prefix + "exclude"; defaultValue: "" }
    ConfigurationValue { id: categories; key: prefix + "categories"; defaultValue: "100" }
    ConfigurationValue { id: purity; key: prefix + "purity"; defaultValue: "100" }
    ConfigurationValue { id: sorting; key: prefix + "sorting"; defaultValue: "random" }
    ConfigurationValue { id: topRange; key: prefix + "toprange"; defaultValue: "1M" }
    ConfigurationValue { id: minRes; key: prefix + "minres"; defaultValue: "1032x2272" }
    ConfigurationValue { id: portrait; key: prefix + "portrait"; defaultValue: true }
    ConfigurationValue { id: wifiOnly; key: prefix + "wifionly"; defaultValue: false }
    ConfigurationValue { id: prefetch; key: prefix + "prefetch"; defaultValue: 3 }
    ConfigurationValue { id: apiKey; key: prefix + "apikey"; defaultValue: "" }

    ConfigurationValue { id: stId; key: prefix + "status/id"; defaultValue: "" }
    ConfigurationValue { id: stFile; key: prefix + "status/file"; defaultValue: "" }
    ConfigurationValue { id: stChanged; key: prefix + "status/changed"; defaultValue: "" }
    ConfigurationValue { id: stError; key: prefix + "status/error"; defaultValue: "" }
    ConfigurationValue { id: stBusy; key: prefix + "status/busy"; defaultValue: "" }
    ConfigurationValue { id: stKept; key: prefix + "status/kept"; defaultValue: "" }
    ConfigurationValue { id: stFav; key: prefix + "status/fav"; defaultValue: "" }
    ConfigurationValue { id: stQueued; key: prefix + "status/queued"; defaultValue: "0" }
    ConfigurationValue { id: stBlocked; key: prefix + "status/blocked"; defaultValue: "0" }
    ConfigurationValue { id: stFavorites; key: prefix + "status/favorites"; defaultValue: "0" }

    DBusInterface {
        id: service
        service: "org.sfwallhaven"
        path: "/org/sfwallhaven"
        iface: "org.sfwallhaven"
    }

    property string lastMessage: ""
    readonly property bool busy: stBusy.value === "1"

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
    readonly property string currentId: stId.value
    readonly property string serviceError: stError.value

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
        }, function() {})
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
    function openOnWallhaven(wid) {
        if (/^[A-Za-z0-9]+$/.test(wid))
            Qt.openUrlExternally("https://wallhaven.cc/w/" + wid)
    }

    function bit(s, i) { return s.length === 3 && s.charAt(i) === "1" }
    function setBit(cv, i, on) {
        var s = (cv.value + "").length === 3 ? cv.value + "" : "100"
        cv.value = s.substring(0, i) + (on ? "1" : "0") + s.substring(i + 1)
    }

    // ----- shared menu for a wallpaper (current or from a list) -----
    Component {
        id: wallpaperMenu
        ContextMenu {
            property string wid
            property bool fav
            property string pageUrl
            property bool isCurrent: wid === stId.value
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
                visible: isCurrent && stKept.value !== "1"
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

    initialPage: Component {
        Page {
            allowedOrientations: Orientation.All

            SilicaFlickable {
                anchors.fill: parent
                contentHeight: column.height + Theme.paddingLarge

                PullDownMenu {
                    busy: app.busy
                    MenuItem {
                        text: "Favorites (" + stFavorites.value + ")"
                        onClicked: pageStack.push(listPage, { "mode": "Favorites" })
                    }
                    MenuItem {
                        text: "History"
                        onClicked: pageStack.push(listPage, { "mode": "History" })
                    }
                    MenuItem {
                        text: "Browse"
                        onClicked: pageStack.push(Qt.resolvedUrl("BrowsePage.qml"), { "app": app })
                    }
                    MenuItem {
                        text: "Next wallpaper"
                        enabled: !app.busy
                        onClicked: call("Next", [])
                    }
                }

                Column {
                    id: column
                    width: parent.width
                    spacing: Theme.paddingMedium

                    PageHeader { title: "Wallhaven" }
                    BackgroundItem {
                        id: updateNotice
                        width: parent.width
                        height: updateLabel.height + 2 * Theme.paddingMedium
                        visible: updateAvail.value !== "" && updateChecks.value !== false
                        onClicked: Qt.openUrlExternally("https://github.com/Bigisoft/sfwallhaven/releases/latest")
                        ConfigurationValue { id: updateAvail; key: "/apps/sfupdate/available/sfwallhaven"; defaultValue: "" }
                        Rectangle { anchors.fill: parent; color: Theme.rgba(Theme.highlightBackgroundColor, 0.25) }
                        Label {
                            id: updateLabel
                            x: Theme.horizontalPageMargin
                            width: parent.width - 2 * x
                            anchors.verticalCenter: parent.verticalCenter
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.fontSizeSmall
                            color: updateNotice.highlighted ? Theme.highlightColor : Theme.primaryColor
                            text: "Version " + updateAvail.value + " is available. Tap to open the download page."
                        }
                    }

                    ListItem {
                        id: current
                        width: parent.width
                        contentHeight: Math.round(app.height * 0.42)
                        enabled: stId.value !== ""
                        onClicked: openMenu({ "wid": stId.value, "fav": stFav.value === "1", "pageUrl": "" })
                        menu: wallpaperMenu

                        Image {
                            anchors.centerIn: parent
                            height: current.contentHeight
                            width: current.width - 2 * Theme.horizontalPageMargin
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            sourceSize.height: height
                            source: stFile.value !== "" ? "file://" + stFile.value : ""
                        }
                        Icon {
                            anchors { right: parent.right; bottom: parent.bottom; margins: Theme.horizontalPageMargin }
                            source: "image://theme/icon-m-favorite-selected"
                            visible: stFav.value === "1"
                        }
                        BusyIndicator {
                            anchors.centerIn: parent
                            size: BusyIndicatorSize.Large
                            running: app.busy
                        }
                        Label {
                            anchors.centerIn: parent
                            visible: stFile.value === "" && !app.busy
                            text: "Pull down for the first wallpaper"
                            color: Theme.secondaryHighlightColor
                        }
                    }

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                        visible: stId.value !== ""
                        text: stId.value + (stChanged.value !== "" ? "  ·  " + stChanged.value : "")
                              + (stKept.value === "1" ? "  ·  kept" : "")
                              + "  ·  tap for options"
                    }

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: Theme.fontSizeSmall
                        readonly property string msg: lastMessage !== "" ? lastMessage : stError.value
                        color: msg === stError.value && msg !== "" ? Theme.errorColor : Theme.highlightColor
                        visible: msg !== ""
                        text: msg
                    }

                    SectionHeader { text: "Schedule" }

                    ComboBox {
                        label: "Change every"
                        readonly property var values: [0, 30, 60, 180, 360, 720, 1440]
                        currentIndex: Math.max(0, values.indexOf(parseInt(interval.value)))
                        menu: ContextMenu {
                            MenuItem { text: "Off (manual only)" }
                            MenuItem { text: "30 minutes" }
                            MenuItem { text: "1 hour" }
                            MenuItem { text: "3 hours" }
                            MenuItem { text: "6 hours" }
                            MenuItem { text: "12 hours" }
                            MenuItem { text: "Day" }
                        }
                        onCurrentIndexChanged: if (values[currentIndex] !== parseInt(interval.value))
                                                   interval.value = values[currentIndex]
                    }

                    ValueButton {
                        visible: parseInt(interval.value) === 1440
                        label: "Change at"
                        value: dailyTime.value
                        description: "Every day at this time. If the phone is off or asleep then, it changes as soon as it wakes up."
                        onClicked: {
                            var p = String(dailyTime.value).split(":")
                            var d = pageStack.push("Sailfish.Silica.TimePickerDialog", {
                                hour: parseInt(p[0]) || 0, minute: parseInt(p[1]) || 0,
                                hourMode: DateTime.TwentyFourHours
                            })
                            d.accepted.connect(function () {
                                dailyTime.value = (d.hour < 10 ? "0" : "") + d.hour + ":" + (d.minute < 10 ? "0" : "") + d.minute
                            })
                        }
                    }

                    ComboBox {
                        label: "Source"
                        readonly property var values: ["search", "favorites"]
                        currentIndex: Math.max(0, values.indexOf(source.value))
                        description: source.value === "favorites"
                                     ? "Rotates through your favorites, no data used"
                                     : "New wallpapers from Wallhaven"
                        menu: ContextMenu {
                            MenuItem { text: "Wallhaven search" }
                            MenuItem { text: "Favorites only" }
                        }
                        onCurrentIndexChanged: if (values[currentIndex] !== source.value)
                                                   source.value = values[currentIndex]
                    }

                    ComboBox {
                        label: "Pre-download"
                        visible: source.value !== "favorites"
                        readonly property var values: [0, 1, 3, 5]
                        currentIndex: Math.max(0, values.indexOf(parseInt(prefetch.value)))
                        description: "Downloaded on Wi-Fi, so changes are instant and use no mobile data. "
                                     + stQueued.value + " ready now."
                        menu: ContextMenu {
                            MenuItem { text: "Off" }
                            MenuItem { text: "1 image" }
                            MenuItem { text: "3 images" }
                            MenuItem { text: "5 images" }
                        }
                        onCurrentIndexChanged: if (values[currentIndex] !== parseInt(prefetch.value))
                                                   prefetch.value = values[currentIndex]
                    }

                    TextSwitch {
                        text: "Wi-Fi only"
                        description: "Off: also downloads over mobile data when nothing is ready (1 to 5 MB per image)"
                        checked: wifiOnly.value === true
                        onClicked: wifiOnly.value = checked
                    }

                    SectionHeader { text: "Images" }

                    TextField {
                        width: parent.width
                        label: "Search words"
                        placeholderText: "Search words, empty for anything"
                        text: query.value
                        EnterKey.iconSource: "image://theme/icon-m-enter-close"
                        EnterKey.onClicked: focus = false
                        onActiveFocusChanged: if (!activeFocus) query.value = text
                    }

                    TextField {
                        width: parent.width
                        label: "Exclude tags, comma separated"
                        placeholderText: "Exclude tags, e.g. text, car"
                        text: exclude.value
                        inputMethodHints: Qt.ImhNoAutoUppercase
                        EnterKey.iconSource: "image://theme/icon-m-enter-close"
                        EnterKey.onClicked: focus = false
                        onActiveFocusChanged: if (!activeFocus) exclude.value = text
                    }

                    TextSwitch {
                        text: "General"
                        checked: bit(categories.value + "", 0)
                        onClicked: setBit(categories, 0, checked)
                    }
                    TextSwitch {
                        text: "Anime"
                        checked: bit(categories.value + "", 1)
                        onClicked: setBit(categories, 1, checked)
                    }
                    TextSwitch {
                        text: "People"
                        checked: bit(categories.value + "", 2)
                        onClicked: setBit(categories, 2, checked)
                    }

                    ComboBox {
                        label: "Sorting"
                        readonly property var values: ["random", "toplist", "favorites", "views", "date_added"]
                        currentIndex: Math.max(0, values.indexOf(sorting.value))
                        menu: ContextMenu {
                            MenuItem { text: "Random" }
                            MenuItem { text: "Toplist" }
                            MenuItem { text: "Most favorited" }
                            MenuItem { text: "Most viewed" }
                            MenuItem { text: "Newest" }
                        }
                        onCurrentIndexChanged: if (values[currentIndex] !== sorting.value)
                                                   sorting.value = values[currentIndex]
                    }

                    ComboBox {
                        label: "Toplist period"
                        visible: sorting.value === "toplist"
                        readonly property var values: ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
                        currentIndex: Math.max(0, values.indexOf(topRange.value))
                        menu: ContextMenu {
                            MenuItem { text: "Day" }
                            MenuItem { text: "3 days" }
                            MenuItem { text: "Week" }
                            MenuItem { text: "Month" }
                            MenuItem { text: "3 months" }
                            MenuItem { text: "6 months" }
                            MenuItem { text: "Year" }
                        }
                        onCurrentIndexChanged: if (values[currentIndex] !== topRange.value)
                                                   topRange.value = values[currentIndex]
                    }

                    TextSwitch {
                        text: "Portrait only"
                        checked: portrait.value === true
                        onClicked: portrait.value = checked
                    }

                    TextField {
                        width: parent.width
                        label: "Minimum resolution"
                        placeholderText: "Minimum resolution, e.g. 1032x2272"
                        text: minRes.value
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                        EnterKey.iconSource: "image://theme/icon-m-enter-close"
                        EnterKey.onClicked: focus = false
                        onActiveFocusChanged: if (!activeFocus) minRes.value = text
                    }

                    SectionHeader { text: "Blocked" }

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryHighlightColor
                        text: stBlocked.value + " wallpapers blocked. Tap a wallpaper and choose "
                              + "\"Never show again\" to add more."
                    }
                    Button {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "Unblock all"
                        enabled: parseInt(stBlocked.value) > 0
                        onClicked: call("UnblockAll", [])
                    }

                    SectionHeader { text: "Account" }

                    PasswordField {
                        width: parent.width
                        label: "Wallhaven API key (optional)"
                        placeholderText: "Wallhaven API key (optional)"
                        text: apiKey.value
                        EnterKey.iconSource: "image://theme/icon-m-enter-close"
                        EnterKey.onClicked: focus = false
                        onActiveFocusChanged: if (!activeFocus) apiKey.value = text
                    }

                    TextSwitch {
                        text: "Sketchy"
                        description: "Needs an API key"
                        enabled: apiKey.value !== ""
                        checked: bit(purity.value + "", 1)
                        onClicked: setBit(purity, 1, checked)
                    }
                    TextSwitch {
                        text: "NSFW"
                        description: "Needs an API key"
                        enabled: apiKey.value !== ""
                        checked: bit(purity.value + "", 2)
                        onClicked: setBit(purity, 2, checked)
                    }

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontSizeExtraSmall
                        color: Theme.secondaryColor
                        text: "Changes apply at the next wallpaper. The home and lock screen share one image. "
                              + "Kept wallpapers stay in Settings > Ambience; saved ones go to Pictures/Wallhaven."
                    }

                    TextSwitch {
                        text: "Check for updates"
                        description: "Once a day, asks GitHub whether a newer version of this app or of the other add-ons from the same author is out, and shows a notification. Applies to all of them."
                        checked: updateChecks.value !== false
                        onClicked: updateChecks.value = checked
                    }
                }
                VerticalScrollDecorator {}
            }
        }
    }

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
                                               "time": e.time || "", "url": e.url || "", "fav": !!e.fav })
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
                              ? "Tap a wallpaper and choose Add to favorites"
                              : "Wallpapers appear here after they are shown"
                }

                delegate: ListItem {
                    id: item
                    contentHeight: Theme.itemSizeExtraLarge + Theme.paddingMedium
                    onClicked: openMenu({ "wid": model.wid, "fav": model.fav, "pageUrl": model.url,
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
                            text: model.wid + (model.wid === stId.value ? "  ·  current" : "")
                            color: item.highlighted || model.wid === stId.value ? Theme.highlightColor : Theme.primaryColor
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
                text: lastMessage !== "" ? lastMessage : stError.value
            }

            Connections {
                target: stId
                onValueChanged: lp.reload()
            }
        }
    }

    cover: Component {
        CoverBackground {
            Image {
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: stFile.value !== "" ? "file://" + stFile.value : ""
                sourceSize.height: height
                opacity: 0.8
            }
            CoverActionList {
                CoverAction {
                    iconSource: "image://theme/icon-cover-favorite"
                    onTriggered: call("Favorite", ["", stFav.value !== "1"])
                }
                CoverAction {
                    iconSource: "image://theme/icon-cover-next"
                    onTriggered: call("Next", [])
                }
            }
        }
    }
}
