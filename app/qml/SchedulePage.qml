import QtQuick 2.6
import Sailfish.Silica 1.0

// When the wallpaper changes and how pictures are loaded.
Page {
    id: page

    property var app
    readonly property var conf: app.conf

    allowedOrientations: Orientation.All

    SilicaFlickable {
        anchors.fill: parent
        contentHeight: column.height + Theme.paddingLarge

        Column {
            id: column
            width: parent.width

            PageHeader { title: "Schedule" }

            ComboBox {
                label: "Change every"
                readonly property var values: [0, 30, 60, 180, 360, 720, 1440]
                currentIndex: Math.max(0, values.indexOf(parseInt(conf.interval.value)))
                menu: ContextMenu {
                    MenuItem { text: "Off (manual only)" }
                    MenuItem { text: "30 minutes" }
                    MenuItem { text: "1 hour" }
                    MenuItem { text: "3 hours" }
                    MenuItem { text: "6 hours" }
                    MenuItem { text: "12 hours" }
                    MenuItem { text: "Day" }
                }
                onCurrentIndexChanged: if (values[currentIndex] !== parseInt(conf.interval.value))
                                           conf.interval.value = values[currentIndex]
            }

            ValueButton {
                visible: parseInt(conf.interval.value) === 1440
                label: "Change at"
                value: conf.dailyTime.value
                description: "Every day at this time. If the phone is off or asleep then, it changes as soon as it wakes up."
                onClicked: {
                    var p = String(conf.dailyTime.value).split(":")
                    var d = pageStack.push("Sailfish.Silica.TimePickerDialog", {
                        hour: parseInt(p[0]) || 0, minute: parseInt(p[1]) || 0,
                        hourMode: DateTime.TwentyFourHours
                    })
                    d.accepted.connect(function () {
                        conf.dailyTime.value = (d.hour < 10 ? "0" : "") + d.hour + ":" + (d.minute < 10 ? "0" : "") + d.minute
                    })
                }
            }

            SectionHeader { text: "Downloads" }

            ComboBox {
                label: "Keep ready"
                visible: conf.source.value !== "favorites"
                readonly property var values: [0, 1, 3, 5]
                currentIndex: Math.max(0, values.indexOf(parseInt(conf.prefetch.value)))
                description: "Downloaded on Wi-Fi, so changes are instant and use no mobile data. "
                             + conf.stQueued.value + " ready now."
                menu: ContextMenu {
                    MenuItem { text: "Off" }
                    MenuItem { text: "1 picture" }
                    MenuItem { text: "3 pictures" }
                    MenuItem { text: "5 pictures" }
                }
                onCurrentIndexChanged: if (values[currentIndex] !== parseInt(conf.prefetch.value))
                                           conf.prefetch.value = values[currentIndex]
            }

            TextSwitch {
                text: "Wi-Fi only"
                description: "Off: also downloads over mobile data when nothing is ready (1 to 5 MB per picture)"
                checked: conf.wifiOnly.value === true
                onClicked: conf.wifiOnly.value = checked
            }
        }
        VerticalScrollDecorator {}
    }
}
