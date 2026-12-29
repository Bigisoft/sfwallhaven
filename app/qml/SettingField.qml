import QtQuick 2.6
import Sailfish.Silica 1.0

// A text setting, saved when the field or its page is left.
TextField {
    property var setting

    function save() { if (setting.value !== text) setting.value = text }

    width: parent.width
    text: setting.value
    placeholderText: label
    EnterKey.iconSource: "image://theme/icon-m-enter-close"
    EnterKey.onClicked: focus = false
    onActiveFocusChanged: if (!activeFocus) save()
}
