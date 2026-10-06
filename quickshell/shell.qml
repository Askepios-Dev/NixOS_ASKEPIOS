import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ShellRoot {
    id: root

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    property var player: Mpris.players.values.length > 0
        ? Mpris.players.values[0]
        : null

    property var cavaValues: []

    // =========================================================
    // GLOBAL SHORTCUTS
    // =========================================================

    GlobalShortcut {
        id: launcherShortcut

        name: "launcher"
        description: "Open application launcher"

        onPressed: {
            if (launcher.visible) {
                launcherGrab.active = false
                launcher.visible = false
                return
            }

            root.refreshLauncherApps()

            launcher.visible = true

            launcherSearch.text = ""
            launcherList.currentIndex = 0

            Qt.callLater(function() {
                launcherGrab.active = true
                launcherSearch.forceActiveFocus()
            })
        }
    }

    GlobalShortcut {
        id: powerShortcut

        name: "power"
        description: "Open power menu"

        onPressed: {
            if (powerMenu.visible) {
                powerGrab.active = false
                powerMenu.visible = false
                return
            }

            powerIndex = 0
            powerMenu.visible = true

            Qt.callLater(function() {
                powerGrab.active = true
                powerScope.forceActiveFocus()
            })
        }
    }

    // =========================================================
    // CAVA
    // =========================================================

    Process {
        id: cavaProcess

        running: true

        command: [
            "sh",
            "-c",
            "sleep 5; printf '%s\\n' " +
            "'[general]' " +
            "'bars = 18' " +
            "'framerate = 30' " +
            "'[input]' " +
            "'method = pipewire' " +
            "'source = auto' " +
            "'channels = mono' " +
            "'mono_option = average' " +
            "'[output]' " +
            "'method = raw' " +
            "'raw_target = /dev/stdout' " +
            "'data_format = ascii' " +
            "'ascii_max_range = 1000' " +
            "'bar_delimiter = 32' " +
            "'frame_delimiter = 10' " +
            "| cava -p /dev/stdin"
        ]

        stdout: SplitParser {
            splitMarker: "\n"

            onRead: data => {
                if (!data)
                    return

                var parts = data.trim().split(/\s+/)
                var values = []

                for (var i = 0; i < parts.length; i++) {
                    var value = Number(parts[i])

                    if (!isNaN(value)) {
                        values.push(
                            Math.max(
                                0,
                                Math.min(1, value / 1000)
                            )
                        )
                    }
                }

                if (values.length > 0) {
                    root.cavaValues = values
                }
            }
        }

        stderr: SplitParser {
            splitMarker: "\n"

            onRead: data => {
                if (data)
                    console.log("CAVA: " + data)
            }
        }
    }

    // =========================================================
    // VOLUME
    // =========================================================

    property string volumeText: " --%"

    Process {
        id: volumeProcess

        command: [
            "sh",
            "-c",
            "wpctl get-volume @DEFAULT_AUDIO_SINK@"
        ]

        stdout: SplitParser {
            onRead: data => {
                var parts = data.trim().split(" ")
                var volume = parseFloat(parts[1])

                if (!isNaN(volume)) {
                    var percentage = Math.round(volume * 100)

                    if (data.includes("[MUTED]")) {
                        root.volumeText = " " + percentage + "%"
                    } else if (percentage == 0) {
                        root.volumeText = " " + percentage + "%"
                    } else if (percentage < 50) {
                        root.volumeText = " " + percentage + "%"
                    } else {
                        root.volumeText = " " + percentage + "%"
                    }
                }
            }
        }
    }

    Timer {
        interval: 200
        running: true
        repeat: true

        onTriggered: {
            volumeProcess.running = true
        }
    }

    // =========================================================
    // BATTERY
    // =========================================================

    property string batteryText: " --%"

    Process {
        id: batteryProcess

        command: [
            "sh",
            "-c",
            "for f in /sys/class/power_supply/BAT*/capacity; do cat \"$f\"; break; done"
        ]

        stdout: SplitParser {
            onRead: data => {
                var percentage = parseInt(data.trim())

                if (!isNaN(percentage)) {
                    if (percentage >= 90) {
                        root.batteryText = " " + percentage + "%"
                    } else if (percentage >= 60) {
                        root.batteryText = " " + percentage + "%"
                    } else if (percentage >= 30) {
                        root.batteryText = " " + percentage + "%"
                    } else {
                        root.batteryText = " " + percentage + "%"
                    }
                }
            }
        }
    }

    Timer {
        interval: 10000
        running: true
        repeat: true

        onTriggered: {
            batteryProcess.running = true
        }
    }

    // =========================================================
    // LAUNCHER DATA
    // =========================================================

    property var launcherApps: []
    property var filteredLauncherApps: []

    function refreshLauncherApps() {
        var apps = []

        for (var i = 0; i < DesktopEntries.applications.values.length; i++) {
            var app = DesktopEntries.applications.values[i]

            if (app && app.name && !app.noDisplay) {
                apps.push(app)
            }
        }

        apps.sort(function(a, b) {
            return a.name.localeCompare(
                b.name,
                undefined,
                {
                    sensitivity: "base"
                }
            )
        })

        root.launcherApps = apps
        root.updateLauncherFilter()
    }

    function updateLauncherFilter() {
        var query = launcherSearch.text.trim().toLowerCase()
        var result = []

        for (var i = 0; i < root.launcherApps.length; i++) {
            var app = root.launcherApps[i]

            var name = app.name
                ? app.name.toLowerCase()
                : ""

            var comment = app.comment
                ? app.comment.toLowerCase()
                : ""

            var genericName = app.genericName
                ? app.genericName.toLowerCase()
                : ""

            var keywords = app.keywords
                ? app.keywords.join(" ").toLowerCase()
                : ""

            var categories = app.categories
                ? app.categories.join(" ").toLowerCase()
                : ""

            if (
                query === "" ||
                name.includes(query) ||
                comment.includes(query) ||
                genericName.includes(query) ||
                keywords.includes(query) ||
                categories.includes(query)
            ) {
                result.push(app)
            }
        }

        root.filteredLauncherApps = result

        if (result.length === 0) {
            launcherList.currentIndex = -1
        } else {
            launcherList.currentIndex = Math.max(
                0,
                Math.min(
                    launcherList.currentIndex,
                    result.length - 1
                )
            )
        }
    }

    function launchSelectedApplication() {
        var index = launcherList.currentIndex

        if (
            index < 0 ||
            index >= root.filteredLauncherApps.length
        ) {
            return
        }

        var app = root.filteredLauncherApps[index]

        if (app) {
            launcherGrab.active = false
            app.execute()
            launcher.visible = false
        }
    }

    // =========================================================
    // POWER MENU
    // =========================================================

    property int powerIndex: 0

    function runPowerAction(action) {
        powerGrab.active = false
        powerMenu.visible = false

        if (action === "shutdown") {
            Quickshell.execDetached([
                "systemctl",
                "poweroff"
            ])
        } else if (action === "reboot") {
            Quickshell.execDetached([
                "systemctl",
                "reboot"
            ])
        } else if (action === "suspend") {
            Quickshell.execDetached([
                "systemctl",
                "suspend"
            ])
        } else if (action === "logout") {
            Quickshell.execDetached([
                "uwsm",
                "stop"
            ])
        }
    }

    // =========================================================
    // MAIN BAR
    // =========================================================

    PanelWindow {
        id: panel

        anchors {
            top: true
            left: true
            right: true
        }

        implicitHeight: 26
        color: "#801a1a1a"

        BackgroundEffect.blurRegion: Region {
            item: panel.contentItem
        }

        Rectangle {
            anchors.fill: parent
            z: 1

            color: "#1a1a1a"
            opacity: 0.9
        }

        RowLayout {
            anchors {
                left: parent.left
                leftMargin: 10
                verticalCenter: parent.verticalCenter
            }

            spacing: 10
            z: 2

            RowLayout {
                spacing: 6

                Repeater {
                    model: Hyprland.workspaces

                    Rectangle {
                        required property var modelData

                        width: 22
                        height: 22
                        radius: 0

                        color: modelData.focused
                            ? "#f3d9ff"
                            : "#2a2a2a"

                        Text {
                            anchors.centerIn: parent

                            text: modelData.id

                            color: modelData.focused
                                ? "#1a1a1a"
                                : "#ffffff"

                            font {
                                family: "Iosevka Nerd Font Mono"
                                pixelSize: 13
                            }
                        }

                        MouseArea {
                            anchors.fill: parent

                            onClicked: {
                                modelData.activate()
                            }
                        }
                    }
                }
            }

            Text {
                visible: player !== null

                text: player !== null
                    ? "♫  " + player.trackTitle + " — " + player.trackArtist
                    : ""

                color: "white"

                font {
                    family: "Iosevka Nerd Font Mono"
                    pixelSize: 13
                }

                elide: Text.ElideRight
                Layout.maximumWidth: 450
            }

            Item {
                width: 180
                height: 22
                clip: true

                Row {
                    anchors.fill: parent
                    spacing: 1

                    Repeater {
                        model: 18

                        Rectangle {
                            required property int index

                            width: 9

                            height: {
                                if (index >= root.cavaValues.length)
                                    return 2

                                return Math.max(
                                    2,
                                    root.cavaValues[index] * parent.height
                                )
                            }

                            anchors.bottom: parent.bottom

                            color: "#f3d9ff"
                            opacity: 0.3
                            radius: 0
                        }
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            z: 3

            text: Qt.formatDateTime(clock.date, "HH:mm")

            color: "white"

            font {
                family: "Iosevka Nerd Font Mono"
                pixelSize: 14
            }
        }

        RowLayout {
            anchors {
                right: parent.right
                rightMargin: 12
                verticalCenter: parent.verticalCenter
            }

            spacing: 12
            z: 3

            Text {
                text: root.volumeText

                color: "white"

                font {
                    family: "Iosevka Nerd Font Mono"
                    pixelSize: 13
                }
            }

            Text {
                text: root.batteryText

                color: "white"

                font {
                    family: "Iosevka Nerd Font Mono"
                    pixelSize: 13
                }
            }
        }
    }

    // =========================================================
    // APPLICATION LAUNCHER
    // =========================================================

    PopupWindow {
        id: launcher

        anchor.window: panel

        anchor.rect.x: (panel.width - 600) / 2
        anchor.rect.y: panel.height + 30

        implicitWidth: 600
        implicitHeight: 500

        visible: false
        color: "#e61a1a1a"
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: "#e61a1a1a"

            border.color: "#f3d9ff"
            border.width: 1

            FocusScope {
                id: launcherScope

                anchors.fill: parent
                focus: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 20

                    spacing: 12

                    TextField {
                        id: launcherSearch

                        Layout.fillWidth: true
                        Layout.preferredHeight: 42

                        placeholderText: "Search applications..."

                        color: "white"
                        placeholderTextColor: "#888888"

                        font {
                            family: "Iosevka Nerd Font Mono"
                            pixelSize: 14
                        }

                        background: Rectangle {
                            color: "#2a2a2a"

                            border.color: "#444444"
                            border.width: 1

                            radius: 0
                        }

                        onTextChanged: {
                            root.updateLauncherFilter()
                        }

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Down) {
                                if (launcherList.count > 0) {
                                    launcherList.currentIndex = Math.min(
                                        launcherList.currentIndex + 1,
                                        launcherList.count - 1
                                    )

                                    launcherList.positionViewAtIndex(
                                        launcherList.currentIndex,
                                        ListView.Contain
                                    )
                                }

                                event.accepted = true

                            } else if (event.key === Qt.Key_Up) {
                                if (launcherList.count > 0) {
                                    launcherList.currentIndex = Math.max(
                                        launcherList.currentIndex - 1,
                                        0
                                    )

                                    launcherList.positionViewAtIndex(
                                        launcherList.currentIndex,
                                        ListView.Contain
                                    )
                                }

                                event.accepted = true

                            } else if (
                                event.key === Qt.Key_Return ||
                                event.key === Qt.Key_Enter
                            ) {
                                root.launchSelectedApplication()
                                event.accepted = true

                            } else if (event.key === Qt.Key_Escape) {
                                launcherGrab.active = false
                                launcher.visible = false
                                event.accepted = true
                            }
                        }
                    }

                    ListView {
                        id: launcherList

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        clip: true

                        model: root.filteredLauncherApps

                        currentIndex: 0

                        delegate: Rectangle {
                            required property var modelData

                            width: launcherList.width
                            height: 44

                            color: modelData ===
                                   root.filteredLauncherApps[
                                       launcherList.currentIndex
                                   ]
                                ? "#f3d9ff"
                                : "transparent"

                            Text {
                                anchors {
                                    left: parent.left
                                    leftMargin: 12
                                    verticalCenter: parent.verticalCenter
                                }

                                width: parent.width - 24

                                text: modelData.name

                                color: modelData ===
                                       root.filteredLauncherApps[
                                           launcherList.currentIndex
                                       ]
                                    ? "#1a1a1a"
                                    : "white"

                                font {
                                    family: "Iosevka Nerd Font Mono"
                                    pixelSize: 13
                                }

                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent

                                onClicked: {
                                    launcherList.currentIndex =
                                        launcherList.indexAt(
                                            mouse.x,
                                            mouse.y
                                        )

                                    root.launchSelectedApplication()
                                }

                                onEntered: {
                                    launcherList.currentIndex =
                                        launcherList.indexAt(
                                            mouse.x,
                                            mouse.y
                                        )
                                }
                            }
                        }

                        onCurrentIndexChanged: {
                            if (currentIndex >= 0) {
                                positionViewAtIndex(
                                    currentIndex,
                                    ListView.Contain
                                )
                            }
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                launcherGrab.active = false
                return
            }

            root.refreshLauncherApps()

            launcherList.currentIndex = 0
            launcherSearch.text = ""

            Qt.callLater(function() {
                launcherGrab.active = true
                launcherSearch.forceActiveFocus()
            })
        }
    }

    HyprlandFocusGrab {
        id: launcherGrab

        windows: [launcher]
        active: false

        onCleared: {
            if (launcher.visible) {
                launcher.visible = false
            }
        }
    }

    // =========================================================
    // POWER MENU
    // =========================================================

    PopupWindow {
        id: powerMenu

        anchor.window: panel

        anchor.rect.x: (panel.width - 320) / 2
        anchor.rect.y: panel.height + 30

        implicitWidth: 320
        implicitHeight: 270

        visible: false
        color: "#e61a1a1a"
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: "#e61a1a1a"

            border.color: "#f3d9ff"
            border.width: 1

            FocusScope {
                id: powerScope

                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down) {
                        powerIndex = Math.min(
                            powerIndex + 1,
                            3
                        )

                        event.accepted = true

                    } else if (event.key === Qt.Key_Up) {
                        powerIndex = Math.max(
                            powerIndex - 1,
                            0
                        )

                        event.accepted = true

                    } else if (
                        event.key === Qt.Key_Return ||
                        event.key === Qt.Key_Enter
                    ) {
                        if (powerIndex === 0) {
                            root.runPowerAction("shutdown")
                        } else if (powerIndex === 1) {
                            root.runPowerAction("reboot")
                        } else if (powerIndex === 2) {
                            root.runPowerAction("suspend")
                        } else if (powerIndex === 3) {
                            root.runPowerAction("logout")
                        }

                        event.accepted = true

                    } else if (event.key === Qt.Key_Escape) {
                        powerGrab.active = false
                        powerMenu.visible = false
                        event.accepted = true
                    }
                }

                ColumnLayout {
                    anchors {
                        fill: parent
                        margins: 20
                    }

                    spacing: 8

                    Text {
                        text: "Power"

                        color: "white"

                        font {
                            family: "Iosevka Nerd Font Mono"
                            pixelSize: 16
                        }

                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: 8
                    }

                    Repeater {
                        model: [
                            {
                                name: "󰐥  Shutdown",
                                action: "shutdown"
                            },
                            {
                                name: "󰜉  Reboot",
                                action: "reboot"
                            },
                            {
                                name: "󰤄  Suspend",
                                action: "suspend"
                            },
                            {
                                name: "󰗼  Logout",
                                action: "logout"
                            }
                        ]

                        Rectangle {
                            required property int index
                            required property var modelData

                            Layout.fillWidth: true
                            Layout.preferredHeight: 42

                            color: index === root.powerIndex
                                ? "#f3d9ff"
                                : "#2a2a2a"

                            border.color: "#3a3a3a"
                            border.width: 1

                            radius: 0

                            Text {
                                anchors.centerIn: parent

                                text: modelData.name

                                color: index === root.powerIndex
                                    ? "#1a1a1a"
                                    : "white"

                                font {
                                    family: "Iosevka Nerd Font Mono"
                                    pixelSize: 13
                                }
                            }

                            MouseArea {
                                anchors.fill: parent

                                onClicked: {
                                    root.powerIndex = index

                                    root.runPowerAction(
                                        modelData.action
                                    )
                                }

                                onEntered: {
                                    root.powerIndex = index
                                }
                            }
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                powerGrab.active = false
                return
            }

            powerIndex = 0

            Qt.callLater(function() {
                powerGrab.active = true
                powerScope.forceActiveFocus()
            })
        }
    }

    HyprlandFocusGrab {
        id: powerGrab

        windows: [powerMenu]
        active: false

        onCleared: {
            if (powerMenu.visible) {
                powerMenu.visible = false
            }
        }
    }
}
