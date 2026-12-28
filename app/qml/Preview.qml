import QtQuick 2.6
import Sailfish.Silica 1.0

// The small picture of a wallpaper. The service loads it once and keeps it on
// the phone; app hands out the file.
Image {
    id: preview

    property var app
    property string wid
    property bool asked: false

    function show() {
        source = ""
        asked = false
        again = 2
        retry.stop()
        if (!app || wid === "")
            return
        var file = app.previewFiles[wid]
        if (file)
            source = "file://" + file
        else
            ask()
    }
    function ask() {
        asked = true
        app.wantPreview(wid)
    }

    // a slow connection can take longer than one try
    property int again: 2
    Timer {
        id: retry
        interval: 4000
        onTriggered: { preview.again--; preview.ask() }
    }

    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    clip: true
    onWidChanged: show()
    Component.onCompleted: if (source == "" && !asked) show()
    // a saved preview can be gone by now: ask for it once more
    onStatusChanged: if (status === Image.Error && !asked) ask()

    Connections {
        target: preview.app
        onPreviewReady: {
            if (wid !== preview.wid)
                return
            if (file !== "")
                preview.source = "file://" + file
            else if (preview.again > 0)
                retry.restart()
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: preview.status !== Image.Ready
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.1)
    }
}
