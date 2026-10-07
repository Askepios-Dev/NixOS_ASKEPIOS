import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

ShellRoot {
    id: root

    // =========================================================
    // TEMA (cambia un color aqui y cambia en todo el shell)
    // =========================================================

    readonly property color accent: "#f3d9ff"
    readonly property color bgSolid: "#1a1a1a"
    readonly property color bgPanel: "#e61a1a1a"
    readonly property color bgItem: "#2a2a2a"
    readonly property color borderColor: "#444444"
    readonly property string fontFamily: "Iosevka Nerd Font Mono"

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    property var player: Mpris.players.values.length > 0
        ? Mpris.players.values[0]
        : null

    property var cavaValues: []

    // =========================================================
    // FUNCIONES PARA ABRIR/CERRAR (las usan atajos Y botones)
    // El resto de la logica (grab, foco) vive en onVisibleChanged
    // =========================================================

    // Al hacer click en un boton de la barra con un popup abierto, el
    // focus grab lo cierra primero y luego el click lo reabriria.
    // Con estas marcas de tiempo ignoramos esa reapertura inmediata.
    property double launcherClosedAt: 0
    property double powerClosedAt: 0

    function toggleLauncher() {
        if (!launcher.visible && Date.now() - root.launcherClosedAt < 250)
            return

        powerMenu.visible = false
        launcher.visible = !launcher.visible
    }

    function togglePower() {
        if (!powerMenu.visible && Date.now() - root.powerClosedAt < 250)
            return

        launcher.visible = false
        powerMenu.visible = !powerMenu.visible
    }

    function toggleSidebar() {
        root.sidebarOpen = !root.sidebarOpen

        // primera vez que se abre: carga imagenes
        if (root.sidebarOpen && root.sbPosts.length === 0)
            root.fetchPosts()
    }

    // =========================================================
    // GLOBAL SHORTCUTS
    // En hyprland.conf:
    //   bind = SUPER, R, global, quickshell:sidebar
    // =========================================================

    GlobalShortcut {
        name: "launcher"
        description: "Open application launcher"
        onPressed: root.toggleLauncher()
    }

    GlobalShortcut {
        name: "power"
        description: "Open power menu"
        onPressed: root.togglePower()
    }

    GlobalShortcut {
        name: "sidebar"
        description: "Toggle right sidebar (Danbooru)"
        onPressed: root.toggleSidebar()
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
                        values.push(Math.max(0, Math.min(1, value / 1000)))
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
    // Iconos como escapes unicode (\uf028 etc.) para que no se
    // pierdan al copiar/pegar el archivo.
    // =========================================================

    property string volumeText: "\uf026 --%"
    property bool volumeMuted: false

    Process {
        id: volumeProcess

        command: ["sh", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@"]

        stdout: SplitParser {
            onRead: data => {
                var parts = data.trim().split(" ")
                var volume = parseFloat(parts[1])

                if (!isNaN(volume)) {
                    var percentage = Math.round(volume * 100)
                    var muted = data.includes("[MUTED]")
                    var icon

                    if (muted || percentage === 0)
                        icon = "\uf026"       // mute
                    else if (percentage < 50)
                        icon = "\uf027"       // bajo
                    else
                        icon = "\uf028"       // alto

                    root.volumeMuted = muted
                    root.volumeText = icon + " " + percentage + "%"
                }
            }
        }
    }

    Timer {
        interval: 500
        running: true
        repeat: true
        triggeredOnStart: true

        onTriggered: volumeProcess.running = true
    }

    // =========================================================
    // BATTERY (solo se muestra si existe una bateria)
    // =========================================================

    property string batteryText: ""
    property bool hasBattery: false
    property int batteryPercent: 100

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
                    var icon

                    if (percentage >= 90)
                        icon = "\uf240"
                    else if (percentage >= 60)
                        icon = "\uf241"
                    else if (percentage >= 30)
                        icon = "\uf242"
                    else if (percentage >= 10)
                        icon = "\uf243"
                    else
                        icon = "\uf244"

                    root.hasBattery = true
                    root.batteryPercent = percentage
                    root.batteryText = icon + " " + percentage + "%"
                }
            }
        }
    }

    Timer {
        interval: 10000
        running: true
        repeat: true
        triggeredOnStart: true

        onTriggered: batteryProcess.running = true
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
            return a.name.localeCompare(b.name, undefined, { sensitivity: "base" })
        })

        root.launcherApps = apps
        root.updateLauncherFilter()
    }

    function updateLauncherFilter() {
        var query = launcherSearch.text.trim().toLowerCase()
        var result = []

        for (var i = 0; i < root.launcherApps.length; i++) {
            var app = root.launcherApps[i]

            var name = app.name ? app.name.toLowerCase() : ""
            var comment = app.comment ? app.comment.toLowerCase() : ""
            var genericName = app.genericName ? app.genericName.toLowerCase() : ""
            var keywords = app.keywords ? app.keywords.join(" ").toLowerCase() : ""
            var categories = app.categories ? app.categories.join(" ").toLowerCase() : ""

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

        // los que EMPIEZAN con lo escrito van primero
        if (query !== "") {
            result.sort(function(a, b) {
                var aStarts = a.name.toLowerCase().startsWith(query) ? 0 : 1
                var bStarts = b.name.toLowerCase().startsWith(query) ? 0 : 1
                return aStarts - bStarts
            })
        }

        root.filteredLauncherApps = result

        if (result.length === 0) {
            launcherList.currentIndex = -1
        } else {
            launcherList.currentIndex = Math.max(
                0,
                Math.min(launcherList.currentIndex, result.length - 1)
            )
        }
    }

    function launchSelectedApplication() {
        var index = launcherList.currentIndex

        if (index < 0 || index >= root.filteredLauncherApps.length)
            return

        var app = root.filteredLauncherApps[index]

        if (app) {
            launcherGrab.active = false
            app.execute()
            launcher.visible = false
        }
    }

    // =========================================================
    // POWER MENU DATA
    // =========================================================

    property int powerIndex: 0

    function runPowerAction(action) {
        powerGrab.active = false
        powerMenu.visible = false

        if (action === "shutdown") {
            Quickshell.execDetached(["systemctl", "poweroff"])
        } else if (action === "reboot") {
            Quickshell.execDetached(["systemctl", "reboot"])
        } else if (action === "suspend") {
            Quickshell.execDetached(["systemctl", "suspend"])
        } else if (action === "logout") {
            Quickshell.execDetached(["uwsm", "stop"])
        }
    }

    // =========================================================
    // DANBOORU DATA
    // =========================================================

    property bool sidebarOpen: false

    property string sbTags: ""
    property string sbRating: "general"
    property int sbPage: 1
    property int sbLimit: 20
    property bool sbLoading: false
    property string sbError: ""
    property var sbPosts: []

    readonly property var sbRatings: ["general", "sensitive", "questionable", "explicit"]

    function cycleRating() {
        var i = root.sbRatings.indexOf(root.sbRating)
        root.sbRating = root.sbRatings[(i + 1) % root.sbRatings.length]
        root.sbPage = 1
        root.fetchPosts()
    }

    function fetchPosts() {
        root.sbLoading = true
        root.sbError = ""

        // Nota: sin cuenta Danbooru solo permite 2 tags por busqueda,
        // y "rating:xxx" cuenta como uno. Te queda 1 tag libre.
        var fullTags = (root.sbTags.trim() + " rating:" + root.sbRating).trim()

        var url = "https://danbooru.donmai.us/posts.json"
            + "?limit=" + root.sbLimit
            + "&page=" + root.sbPage
            + "&tags=" + encodeURIComponent(fullTags)

        var xhr = new XMLHttpRequest()

        xhr.onreadystatechange = function() {
            if (xhr.readyState !== 4)
                return

            root.sbLoading = false

            if (xhr.status !== 200) {
                root.sbError = "Error " + xhr.status
                    + (xhr.status === 422 ? " (maximo 2 tags sin cuenta)" : "")
                return
            }

            try {
                var data = JSON.parse(xhr.responseText)
                var out = []

                for (var i = 0; i < data.length; i++) {
                    var p = data[i]

                    // algunos posts (restringidos) no traen preview
                    if (!p.preview_file_url)
                        continue

                    out.push({
                        id: p.id,
                        preview: p.preview_file_url,
                        full: p.file_url ? p.file_url : p.preview_file_url,
                        page: "https://danbooru.donmai.us/posts/" + p.id
                    })
                }

                root.sbPosts = out

                if (out.length === 0)
                    root.sbError = "Sin resultados"
            } catch (e) {
                root.sbError = "Respuesta invalida"
            }
        }

        xhr.open("GET", url)
        xhr.send()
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

            color: root.bgSolid
            opacity: 0.9
        }

        // ---------------- IZQUIERDA ----------------

        RowLayout {
            anchors {
                left: parent.left
                leftMargin: 10
                verticalCenter: parent.verticalCenter
            }

            spacing: 10
            z: 2

            // Boton launcher
            Text {
                text: "\uf303"
                color: root.accent

                font {
                    family: root.fontFamily
                    pixelSize: 15
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.toggleLauncher()
                }
            }

            // Workspaces
            RowLayout {
                spacing: 6

                Repeater {
                    model: Hyprland.workspaces

                    Rectangle {
                        required property var modelData

                        // ignora workspaces especiales (id negativo)
                        visible: modelData.id > 0

                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        radius: 0

                        color: modelData.focused ? root.accent : root.bgItem

                        Text {
                            anchors.centerIn: parent
                            text: modelData.id

                            color: modelData.focused ? root.bgSolid : "#ffffff"

                            font {
                                family: root.fontFamily
                                pixelSize: 13
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: modelData.activate()
                        }
                    }
                }
            }

            // Media: click = play/pausa, click derecho = siguiente
            Text {
                visible: root.player !== null

                text: root.player !== null
                    ? "\u266b  " + root.player.trackTitle + " \u2014 " + root.player.trackArtist
                    : ""

                color: "white"

                font {
                    family: root.fontFamily
                    pixelSize: 13
                }

                elide: Text.ElideRight
                Layout.maximumWidth: 450

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    onClicked: mouse => {
                        if (!root.player)
                            return

                        if (mouse.button === Qt.LeftButton)
                            root.player.togglePlaying()
                        else
                            root.player.next()
                    }
                }
            }

            // Visualizador cava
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

                                return Math.max(2, root.cavaValues[index] * parent.height)
                            }

                            anchors.bottom: parent.bottom

                            color: root.accent
                            opacity: 0.3
                            radius: 0
                        }
                    }
                }
            }
        }

        // ---------------- CENTRO ----------------

        Text {
            anchors.centerIn: parent
            z: 3

            text: Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")

            color: "white"

            font {
                family: root.fontFamily
                pixelSize: 14
            }
        }

        // ---------------- DERECHA ----------------

        RowLayout {
            anchors {
                right: parent.right
                rightMargin: 12
                verticalCenter: parent.verticalCenter
            }

            spacing: 12
            z: 3

            // Bandeja del sistema
            Repeater {
                model: SystemTray.items

                Item {
                    required property var modelData

                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16

                    Image {
                        anchors.fill: parent
                        source: modelData.icon
                        sourceSize.width: 32
                        sourceSize.height: 32
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        onClicked: mouse => {
                            if (mouse.button === Qt.LeftButton)
                                modelData.activate()
                            else
                                modelData.secondaryActivate()
                        }
                    }
                }
            }

            // Volumen: click = mute, scroll = subir/bajar
            Text {
                text: root.volumeText

                color: root.volumeMuted ? "#888888" : "white"

                font {
                    family: root.fontFamily
                    pixelSize: 13
                }

                MouseArea {
                    anchors.fill: parent

                    onClicked: Quickshell.execDetached([
                        "wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"
                    ])

                    onWheel: wheel => {
                        var arg = wheel.angleDelta.y > 0 ? "5%+" : "5%-"

                        Quickshell.execDetached([
                            "wpctl", "set-volume", "-l", "1.0",
                            "@DEFAULT_AUDIO_SINK@", arg
                        ])
                    }
                }
            }

            // Bateria (rojo si baja de 20%)
            Text {
                visible: root.hasBattery
                text: root.batteryText

                color: root.batteryPercent < 20 ? "#ff6b6b" : "white"

                font {
                    family: root.fontFamily
                    pixelSize: 13
                }
            }

            // Boton sidebar
            Text {
                text: "\uf03e"

                color: root.sidebarOpen ? root.accent : "white"

                font {
                    family: root.fontFamily
                    pixelSize: 14
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.toggleSidebar()
                }
            }

            // Boton power
            Text {
                text: "\uf011"

                color: "#ff6b6b"

                font {
                    family: root.fontFamily
                    pixelSize: 14
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.togglePower()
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
        color: root.bgPanel
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: root.bgPanel

            border.color: root.accent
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
                            family: root.fontFamily
                            pixelSize: 14
                        }

                        background: Rectangle {
                            color: root.bgItem

                            border.color: root.borderColor
                            border.width: 1

                            radius: 0
                        }

                        onTextChanged: root.updateLauncherFilter()

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Down) {
                                if (launcherList.count > 0) {
                                    launcherList.currentIndex = Math.min(
                                        launcherList.currentIndex + 1,
                                        launcherList.count - 1
                                    )
                                }

                                event.accepted = true

                            } else if (event.key === Qt.Key_Up) {
                                if (launcherList.count > 0) {
                                    launcherList.currentIndex = Math.max(
                                        launcherList.currentIndex - 1,
                                        0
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
                            id: appRow

                            required property var modelData
                            required property int index

                            readonly property bool selected:
                                index === launcherList.currentIndex

                            width: launcherList.width
                            height: 44

                            color: selected ? root.accent : "transparent"

                            Image {
                                id: appIcon

                                anchors {
                                    left: parent.left
                                    leftMargin: 12
                                    verticalCenter: parent.verticalCenter
                                }

                                width: 26
                                height: 26

                                sourceSize.width: 52
                                sourceSize.height: 52

                                source: Quickshell.iconPath(
                                    appRow.modelData.icon,
                                    "application-x-executable"
                                )
                            }

                            Text {
                                anchors {
                                    left: appIcon.right
                                    leftMargin: 12
                                    right: parent.right
                                    rightMargin: 12
                                    verticalCenter: parent.verticalCenter
                                }

                                text: appRow.modelData.name

                                color: appRow.selected ? root.bgSolid : "white"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 13
                                }

                                elide: Text.ElideRight
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true

                                onEntered: launcherList.currentIndex = appRow.index

                                onClicked: {
                                    launcherList.currentIndex = appRow.index
                                    root.launchSelectedApplication()
                                }
                            }
                        }

                        onCurrentIndexChanged: {
                            if (currentIndex >= 0)
                                positionViewAtIndex(currentIndex, ListView.Contain)
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                root.launcherClosedAt = Date.now()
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
            if (launcher.visible)
                launcher.visible = false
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
        color: root.bgPanel
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: root.bgPanel

            border.color: root.accent
            border.width: 1

            FocusScope {
                id: powerScope

                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Down) {
                        root.powerIndex = Math.min(root.powerIndex + 1, 3)
                        event.accepted = true

                    } else if (event.key === Qt.Key_Up) {
                        root.powerIndex = Math.max(root.powerIndex - 1, 0)
                        event.accepted = true

                    } else if (
                        event.key === Qt.Key_Return ||
                        event.key === Qt.Key_Enter
                    ) {
                        var actions = ["shutdown", "reboot", "suspend", "logout"]
                        root.runPowerAction(actions[root.powerIndex])
                        event.accepted = true

                    } else if (event.key === Qt.Key_Escape) {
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
                            family: root.fontFamily
                            pixelSize: 16
                        }

                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: 8
                    }

                    Repeater {
                        model: [
                            { name: "\udb81\udc25  Shutdown", action: "shutdown" },
                            { name: "\udb81\udf09  Reboot",   action: "reboot" },
                            { name: "\udb82\udd04  Suspend",  action: "suspend" },
                            { name: "\udb81\uddfc  Logout",   action: "logout" }
                        ]

                        Rectangle {
                            required property int index
                            required property var modelData

                            Layout.fillWidth: true
                            Layout.preferredHeight: 42

                            color: index === root.powerIndex ? root.accent : root.bgItem

                            border.color: "#3a3a3a"
                            border.width: 1

                            radius: 0

                            Text {
                                anchors.centerIn: parent

                                text: modelData.name

                                color: index === root.powerIndex ? root.bgSolid : "white"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 13
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true

                                onEntered: root.powerIndex = index

                                onClicked: {
                                    root.powerIndex = index
                                    root.runPowerAction(modelData.action)
                                }
                            }
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                root.powerClosedAt = Date.now()
                powerGrab.active = false
                return
            }

            root.powerIndex = 0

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
            if (powerMenu.visible)
                powerMenu.visible = false
        }
    }

    // =========================================================
    // SIDEBAR DERECHA (DANBOORU) - Super + R
    // =========================================================

    PanelWindow {
        id: sidebar

        visible: root.sidebarOpen

        anchors {
            top: true
            right: true
            bottom: true
        }

        // se pone debajo de la barra superior y flota sobre las ventanas
        margins {
            top: panel.implicitHeight + 6
            right: 8
            bottom: 8
        }

        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 420
        color: "transparent"

        // permite escribir en el campo de tags al hacer click en el
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Rectangle {
            anchors.fill: parent

            color: root.bgPanel
            border.color: root.accent
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                // ---- Cabecera ----
                RowLayout {
                    Layout.fillWidth: true

                    Text {
                        text: "Danbooru"
                        color: "white"

                        font {
                            family: root.fontFamily
                            pixelSize: 16
                        }

                        Layout.fillWidth: true
                    }

                    Text {
                        text: "\uf00d"
                        color: "#ff6b6b"

                        font {
                            family: root.fontFamily
                            pixelSize: 16
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.sidebarOpen = false
                        }
                    }
                }

                // ---- Buscador de tags ----
                TextField {
                    id: tagField

                    Layout.fillWidth: true
                    Layout.preferredHeight: 38

                    placeholderText: "Tag (ej: hatsune_miku) y Enter..."

                    color: "white"
                    placeholderTextColor: "#888888"

                    font {
                        family: root.fontFamily
                        pixelSize: 13
                    }

                    background: Rectangle {
                        color: root.bgItem
                        border.color: root.borderColor
                        border.width: 1
                        radius: 0
                    }

                    onAccepted: {
                        root.sbTags = text
                        root.sbPage = 1
                        root.fetchPosts()
                    }

                    Keys.onEscapePressed: root.sidebarOpen = false
                }

                // ---- Controles: rating y paginas ----
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // anterior
                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 30
                        color: root.bgItem
                        border.color: root.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: "\uf053"
                            color: "white"
                            font.family: root.fontFamily
                        }

                        MouseArea {
                            anchors.fill: parent

                            onClicked: {
                                if (root.sbPage > 1) {
                                    root.sbPage--
                                    root.fetchPosts()
                                }
                            }
                        }
                    }

                    // pagina actual
                    Text {
                        text: "Pag " + root.sbPage
                        color: "white"
                        font {
                            family: root.fontFamily
                            pixelSize: 13
                        }
                    }

                    // siguiente
                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 30
                        color: root.bgItem
                        border.color: root.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: "\uf054"
                            color: "white"
                            font.family: root.fontFamily
                        }

                        MouseArea {
                            anchors.fill: parent

                            onClicked: {
                                root.sbPage++
                                root.fetchPosts()
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // rating (click = cambia)
                    Rectangle {
                        Layout.preferredWidth: 120
                        Layout.preferredHeight: 30
                        color: root.accent

                        Text {
                            anchors.centerIn: parent
                            text: root.sbRating
                            color: root.bgSolid
                            font {
                                family: root.fontFamily
                                pixelSize: 12
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.cycleRating()
                        }
                    }

                    // recargar
                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 30
                        color: root.bgItem
                        border.color: root.borderColor

                        Text {
                            anchors.centerIn: parent
                            text: "\uf021"
                            color: "white"
                            font.family: root.fontFamily
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.fetchPosts()
                        }
                    }
                }

                // ---- Estado ----
                Text {
                    visible: root.sbLoading || root.sbError !== ""

                    text: root.sbLoading ? "Cargando..." : root.sbError

                    color: root.sbError !== "" ? "#ff6b6b" : "#aaaaaa"

                    font {
                        family: root.fontFamily
                        pixelSize: 12
                    }
                }

                // ---- Grilla de imagenes ----
                GridView {
                    id: postGrid

                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    clip: true

                    cellWidth: Math.floor(width / 2)
                    cellHeight: 190

                    model: root.sbPosts

                    delegate: Item {
                        id: cell

                        required property var modelData

                        width: postGrid.cellWidth
                        height: postGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 3

                            color: root.bgItem
                            clip: true

                            Image {
                                anchors.fill: parent

                                source: cell.modelData.preview
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop

                                opacity: status === Image.Ready ? 1 : 0

                                Behavior on opacity {
                                    NumberAnimation { duration: 200 }
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                border.color: root.accent
                                border.width: cellMouse.containsMouse ? 2 : 0
                            }

                            // click izq = abrir en navegador, der = copiar URL
                            MouseArea {
                                id: cellMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton

                                onClicked: mouse => {
                                    if (mouse.button === Qt.LeftButton)
                                        Quickshell.execDetached(["xdg-open", cell.modelData.page])
                                    else
                                        Quickshell.execDetached(["wl-copy", cell.modelData.full])
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
