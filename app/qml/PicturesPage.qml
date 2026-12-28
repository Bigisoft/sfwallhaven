import QtQuick 2.6
import Sailfish.Silica 1.0

// What kind of wallpapers there will be.
Page {
    id: page

    property var app
    readonly property var conf: app.conf

    allowedOrientations: Orientation.All
    onStatusChanged: if (status === PageStatus.Deactivating) { words.save(); without.save(); size.save() }

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: "Pictures" }

            ComboBox {
                label: "Take from"
                readonly property var values: ["search", "favorites"]
                currentIndex: Math.max(0, values.indexOf(conf.source.value))
                description: conf.source.value === "favorites"
                             ? "Rotates through your favorites, no data used"
                             : "New wallpapers from Wallhaven"
                menu: ContextMenu {
                    MenuItem { text: "Wallhaven search" }
                    MenuItem { text: "Favorites only" }
                }
                onCurrentIndexChanged: if (values[currentIndex] !== conf.source.value)
                                           conf.source.value = values[currentIndex]
            }

            // the rest is for the search only
            Column {
                width: parent.width
                visible: conf.source.value !== "favorites"

                SettingField {
                    id: words
                    setting: conf.query
                    label: "Search words, empty for anything"
                }

                TextField {
                    id: without
                    // adds what was typed to the tags below
                    function save() {
                        var typed = text.split(",")
                        for (var i = 0; i < typed.length; i++)
                            if (typed[i].trim() !== "")
                                conf.leaveOut(typed[i], true)
                        text = ""
                    }
                    width: parent.width
                    label: "Leave out a tag, e.g. night sky"
                    placeholderText: label
                    inputMethodHints: Qt.ImhNoAutoUppercase
                    EnterKey.enabled: text.trim() !== ""
                    EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                    EnterKey.onClicked: save()
                    onActiveFocusChanged: if (!activeFocus) save()
                }

                Column {
                    width: parent.width
                    visible: leftOut.count > 0
                    bottomPadding: Theme.paddingLarge
                    spacing: Theme.paddingMedium
                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.secondaryColor
                        text: "Left out, tap one to allow it again:"
                    }
                    Flow {
                        id: chips
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2 * x
                        spacing: Theme.paddingMedium
                        Repeater {
                            id: leftOut
                            model: conf.leftOut()
                            BackgroundItem {
                                id: tagChip
                                width: Math.min(tagName.implicitWidth + cross.width + 3 * Theme.paddingMedium, chips.width)
                                height: Theme.itemSizeExtraSmall * 0.8
                                onClicked: conf.leaveOut(modelData, false)
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.paddingSmall
                                    color: Theme.rgba(Theme.primaryColor, 0.1)
                                }
                                Label {
                                    id: tagName
                                    anchors {
                                        left: parent.left; leftMargin: Theme.paddingMedium
                                        right: cross.left; rightMargin: Theme.paddingSmall
                                        verticalCenter: parent.verticalCenter
                                    }
                                    truncationMode: TruncationMode.Fade
                                    textFormat: Text.PlainText
                                    font.pixelSize: Theme.fontSizeSmall
                                    highlighted: tagChip.highlighted
                                    text: modelData
                                }
                                Icon {
                                    id: cross
                                    anchors { right: parent.right; rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                                    source: "image://theme/icon-s-clear-opaque-cross"
                                    highlighted: tagChip.highlighted
                                }
                            }
                        }
                    }
                }

                Row {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2 * x
                    spacing: Theme.paddingMedium
                    Repeater {
                        model: ["General", "Anime", "People"]
                        BackgroundItem {
                            id: chip
                            readonly property bool on: conf.bit(conf.categories.value + "", index)
                            width: (parent.width - 2 * parent.spacing) / 3
                            height: Theme.itemSizeExtraSmall
                            // one of them always stays on
                            onClicked: if (!on || conf.categories.value.replace(/0/g, "").length > 1)
                                           conf.setBit(conf.categories, index, !on)
                            Rectangle {
                                anchors.fill: parent
                                radius: Theme.paddingSmall
                                color: Theme.rgba(chip.on ? Theme.highlightBackgroundColor : Theme.primaryColor, chip.on ? 0.4 : 0.1)
                            }
                            Label {
                                anchors.centerIn: parent
                                color: chip.on ? Theme.highlightColor : Theme.primaryColor
                                text: modelData
                            }
                        }
                    }
                }

                ComboBox {
                    label: "Sorting"
                    readonly property var values: ["random", "toplist", "favorites", "views", "date_added"]
                    currentIndex: Math.max(0, values.indexOf(conf.sorting.value))
                    menu: ContextMenu {
                        MenuItem { text: "Random" }
                        MenuItem { text: "Toplist" }
                        MenuItem { text: "Most favorited" }
                        MenuItem { text: "Most viewed" }
                        MenuItem { text: "Newest" }
                    }
                    onCurrentIndexChanged: if (values[currentIndex] !== conf.sorting.value)
                                               conf.sorting.value = values[currentIndex]
                }

                ComboBox {
                    label: "Toplist period"
                    visible: conf.sorting.value === "toplist"
                    readonly property var values: ["1d", "3d", "1w", "1M", "3M", "6M", "1y"]
                    currentIndex: Math.max(0, values.indexOf(conf.topRange.value))
                    menu: ContextMenu {
                        MenuItem { text: "Day" }
                        MenuItem { text: "3 days" }
                        MenuItem { text: "Week" }
                        MenuItem { text: "Month" }
                        MenuItem { text: "3 months" }
                        MenuItem { text: "6 months" }
                        MenuItem { text: "Year" }
                    }
                    onCurrentIndexChanged: if (values[currentIndex] !== conf.topRange.value)
                                               conf.topRange.value = values[currentIndex]
                }

                TextSwitch {
                    text: "Portrait only"
                    checked: conf.portrait.value === true
                    onClicked: conf.portrait.value = checked
                }

                SettingField {
                    id: size
                    setting: conf.minRes
                    label: "Minimum resolution, empty for 1032x2272"
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                }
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
        }
        VerticalScrollDecorator {}
    }
}
