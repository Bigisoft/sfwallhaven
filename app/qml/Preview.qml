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

    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    clip: true
    onWidChanged: show()
    Component.onCompleted: if (source == "" && !asked) show()
    // a saved preview can be gone by now: ask for it once more
    onStatusChanged: if (status === Image.Error && !asked) ask()

    Connections {
        target: preview.app
        onPreviewReady: if (wid === preview.wid && file !== "") preview.source = "file://" + file
    }

    Rectangle {
        anchors.fill: parent
        visible: preview.status !== Image.Ready
        color: Theme.rgba(Theme.highlightBackgroundColor, 0.1)
    }
}
