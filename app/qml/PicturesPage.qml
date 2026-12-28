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

                SettingField {
                    id: without
                    setting: conf.exclude
                    label: "Leave out tags, e.g. text, night sky"
                    inputMethodHints: Qt.ImhNoAutoUppercase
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
