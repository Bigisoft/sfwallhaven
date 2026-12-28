import QtQuick 2.6
import Nemo.Configuration 1.0

// All settings and what the service says about itself (status/).
QtObject {
    property ConfigurationValue updateChecks: ConfigurationValue { key: "/apps/sfupdate/enabled"; defaultValue: true }
    property ConfigurationValue interval: ConfigurationValue { key: "/apps/sfwallhaven/interval"; defaultValue: 180 }
    property ConfigurationValue dailyTime: ConfigurationValue { key: "/apps/sfwallhaven/dailytime"; defaultValue: "00:00" }
    property ConfigurationValue source: ConfigurationValue { key: "/apps/sfwallhaven/source"; defaultValue: "search" }
    property ConfigurationValue query: ConfigurationValue { key: "/apps/sfwallhaven/query"; defaultValue: "" }
    property ConfigurationValue exclude: ConfigurationValue { key: "/apps/sfwallhaven/exclude"; defaultValue: "" }
    property ConfigurationValue categories: ConfigurationValue { key: "/apps/sfwallhaven/categories"; defaultValue: "100" }
    property ConfigurationValue purity: ConfigurationValue { key: "/apps/sfwallhaven/purity"; defaultValue: "100" }
    property ConfigurationValue sorting: ConfigurationValue { key: "/apps/sfwallhaven/sorting"; defaultValue: "random" }
    property ConfigurationValue topRange: ConfigurationValue { key: "/apps/sfwallhaven/toprange"; defaultValue: "1M" }
    property ConfigurationValue minRes: ConfigurationValue { key: "/apps/sfwallhaven/minres"; defaultValue: "1032x2272" }
    property ConfigurationValue portrait: ConfigurationValue { key: "/apps/sfwallhaven/portrait"; defaultValue: true }
    property ConfigurationValue wifiOnly: ConfigurationValue { key: "/apps/sfwallhaven/wifionly"; defaultValue: false }
    property ConfigurationValue prefetch: ConfigurationValue { key: "/apps/sfwallhaven/prefetch"; defaultValue: 3 }
    property ConfigurationValue apiKey: ConfigurationValue { key: "/apps/sfwallhaven/apikey"; defaultValue: "" }
    property ConfigurationValue stId: ConfigurationValue { key: "/apps/sfwallhaven/status/id"; defaultValue: "" }
    property ConfigurationValue stFile: ConfigurationValue { key: "/apps/sfwallhaven/status/file"; defaultValue: "" }
    property ConfigurationValue stChanged: ConfigurationValue { key: "/apps/sfwallhaven/status/changed"; defaultValue: "" }
    property ConfigurationValue stError: ConfigurationValue { key: "/apps/sfwallhaven/status/error"; defaultValue: "" }
    property ConfigurationValue stBusy: ConfigurationValue { key: "/apps/sfwallhaven/status/busy"; defaultValue: "" }
    property ConfigurationValue stKept: ConfigurationValue { key: "/apps/sfwallhaven/status/kept"; defaultValue: "" }
    property ConfigurationValue stFav: ConfigurationValue { key: "/apps/sfwallhaven/status/fav"; defaultValue: "" }
    property ConfigurationValue stQueued: ConfigurationValue { key: "/apps/sfwallhaven/status/queued"; defaultValue: "0" }
    property ConfigurationValue stBlocked: ConfigurationValue { key: "/apps/sfwallhaven/status/blocked"; defaultValue: "0" }
    property ConfigurationValue stFavorites: ConfigurationValue { key: "/apps/sfwallhaven/status/favorites"; defaultValue: "0" }
    property ConfigurationValue updateAvail: ConfigurationValue { key: "/apps/sfupdate/available/sfwallhaven"; defaultValue: "" }

    function bit(s, i) { return s.length === 3 && s.charAt(i) === "1" }
    function setBit(cv, i, on) {
        var s = (cv.value + "").length === 3 ? cv.value + "" : "100"
        cv.value = s.substring(0, i) + (on ? "1" : "0") + s.substring(i + 1)
    }
}
