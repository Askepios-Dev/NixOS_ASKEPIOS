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

    // Prefiere Spotify si esta abierto; si no, el primer reproductor
    property var player: {
        var list = Mpris.players.values

        for (var i = 0; i < list.length; i++) {
            var id = list[i].identity ? list[i].identity.toLowerCase() : ""

            if (id.includes("spotify"))
                return list[i]
        }

        return list.length > 0 ? list[0] : null
    }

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

        if (root.sidebarOpen) {
            root.updateCover()

            // primera vez que se abre: carga una imagen
            if (root.sbPosts.length === 0)
                root.fetchRandom()
        }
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

    // Alternativa que NO depende de los global shortcuts. En hyprland.conf:
    //   bind = SUPER, R, exec, qs ipc call sidebar toggle
    // (usa UNA de las dos formas, no las dos a la vez, o se abre y se cierra)
    IpcHandler {
        target: "sidebar"

        function toggle(): void {
            root.toggleSidebar()
        }
    }

    IpcHandler {
        target: "launcher"

        function toggle(): void {
            root.toggleLauncher()
        }
    }

    IpcHandler {
        target: "power"

        function toggle(): void {
            root.togglePower()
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
    // DANBOORU DATA (curl + JSON)
    //
    // Todo lo de red lo hace curl (con User-Agent propio) y las
    // imagenes se guardan en /tmp/qs-sidebar. QML solo muestra
    // archivos locales: asi no depende del soporte https de Qt.
    // =========================================================

    readonly property string userAgent: "quickshell-sidebar/1.0"
    readonly property string cacheDir: "/tmp/qs-sidebar"

    // descarga $1 en $2 (si no existe ya). Sale con error si falla.
    readonly property string dlScript:
        'mkdir -p "$(dirname "$2")"; '
        + '[ -s "$2" ] || curl -fsL -m 30 -A "$3" -o "$2" "$1"; '
        + '[ -s "$2" ] || { rm -f "$2"; exit 1; }'

    property bool sidebarOpen: false

    property string sbTags: ""
    property string sbRating: "general"
    property bool sbLoading: false
    property string sbError: ""

    // historial de imagenes de esta sesion (para poder volver atras)
    property var sbPosts: []
    property int sbIndex: 0

    // imagen ya descargada que se esta mostrando
    property string sbImageFile: ""
    property bool sbImageLoading: false

    property string imgJobId: ""
    property string imgJobPath: ""

    readonly property var sbCurrent:
        (sbPosts.length > 0 && sbIndex >= 0 && sbIndex < sbPosts.length)
            ? sbPosts[sbIndex]
            : null

    // cada vez que cambia la imagen actual, la descarga y la muestra
    onSbCurrentChanged: root.showCurrent()

    // proporcion alto/ancho de la imagen actual: la caja de la sidebar
    // se ajusta a ella para no recortar nada (tope 2.2 = muy vertical)
    readonly property real sbRatio: {
        var p = root.sbCurrent

        if (p && p.w > 0 && p.h > 0)
            return Math.min(2.2, p.h / p.w)

        return 1.2
    }

    readonly property var sbRatings: ["general", "sensitive", "questionable", "explicit"]

    function cycleRating() {
        var i = root.sbRatings.indexOf(root.sbRating)
        root.sbRating = root.sbRatings[(i + 1) % root.sbRatings.length]
        root.sbPosts = []
        root.sbIndex = 0
        root.fetchRandom()
    }

    // Si escribes solo numeros = ID de post de Danbooru.
    // Si no, se toma como tag y trae una imagen al azar.
    function searchTags(text) {
        var t = text.trim()

        if (/^[0-9]+$/.test(t)) {
            root.fetchById(t)
            return
        }

        root.sbTags = t
        root.sbPosts = []
        root.sbIndex = 0
        root.fetchRandom()
    }

    function fetchById(id) {
        root.runDanbooru("https://danbooru.donmai.us/posts/" + id + ".json")
    }

    function fetchRandom() {
        // Sin cuenta: maximo 2 tags en total, y "rating:" cuenta como uno.
        var tags = (root.sbTags.trim() + " rating:" + root.sbRating).trim()

        root.runDanbooru(
            "https://danbooru.donmai.us/posts/random.json?tags="
            + encodeURIComponent(tags)
        )
    }

    function runDanbooru(url) {
        if (danbooruProc.running)
            return

        root.sbLoading = true
        root.sbError = ""

        danbooruProc.command = [
            "curl", "-sL", "-m", "15",
            "-A", root.userAgent,
            "-w", "\n%{http_code}",
            url
        ]

        danbooruProc.running = true
    }

    function handleDanbooru(raw) {
        root.sbLoading = false

        var nl = raw.lastIndexOf("\n")
        var code = parseInt(raw.substring(nl + 1))
        var body = raw.substring(0, nl)

        if (code !== 200) {
            root.sbError = "Error " + (isNaN(code) ? "de red" : code)
                + (code === 422 ? " (maximo 2 tags sin cuenta)" : "")
                + (code === 404 ? " (ese post o tag no existe)" : "")
            return
        }

        try {
            var data = JSON.parse(body)

            if (!Array.isArray(data))
                data = [data]

            var okExt = ["jpg", "jpeg", "png", "webp"]
            var out = []

            for (var i = 0; i < data.length; i++) {
                var p = data[i]

                if (!p || okExt.indexOf(p.file_ext) < 0)
                    continue

                var img = p.large_file_url || p.file_url

                if (!img)
                    continue

                out.push({
                    id: p.id,
                    image: img,
                    ext: p.file_ext,
                    w: p.image_width,
                    h: p.image_height,
                    full: p.file_url || img,
                    page: "https://danbooru.donmai.us/posts/" + p.id
                })
            }

            if (out.length === 0) {
                root.sbError = "Ese post no tiene imagen disponible (video o requiere cuenta)"
                return
            }

            root.sbPosts = root.sbPosts.concat(out)
            root.sbIndex = root.sbPosts.length - 1
        } catch (e) {
            root.sbError = "Respuesta invalida"
        }
    }

    function nextPost() {
        if (root.sbIndex < root.sbPosts.length - 1)
            root.sbIndex++
        else
            root.fetchRandom()
    }

    function prevPost() {
        if (root.sbIndex > 0)
            root.sbIndex--
    }

    function showCurrent() {
        var post = root.sbCurrent

        if (!post) {
            root.sbImageFile = ""
            return
        }

        // si ya hay una descarga en curso, onExited volvera a llamar aqui
        if (imageProc.running)
            return

        root.sbError = ""
        root.sbImageFile = ""
        root.sbImageLoading = true

        root.imgJobId = String(post.id)
        root.imgJobPath = root.cacheDir + "/post-" + post.id + "." + post.ext

        imageProc.command = [
            "sh", "-c", root.dlScript, "sh",
            post.image, root.imgJobPath, root.userAgent
        ]

        imageProc.running = true
    }

    Process {
        id: danbooruProc

        stdout: StdioCollector {
            onStreamFinished: root.handleDanbooru(this.text)
        }
    }

    Process {
        id: imageProc

        onExited: (exitCode, exitStatus) => {
            root.sbImageLoading = false

            var cur = root.sbCurrent

            if (cur && String(cur.id) === root.imgJobId) {
                if (exitCode === 0)
                    root.sbImageFile = "file://" + root.imgJobPath
                else
                    root.sbError = "No se pudo descargar la imagen"
            } else if (cur) {
                // mientras descargaba, cambiaste de imagen: baja la nueva
                root.showCurrent()
            }
        }
    }

    // =========================================================
    // PORTADA DE SPOTIFY (tambien descargada con curl)
    // =========================================================

    readonly property string coverUrl:
        (root.player && root.player.trackArtUrl)
            ? String(root.player.trackArtUrl)
            : ""

    property string coverFile: ""
    property string coverJobUrl: ""
    property string coverJobPath: ""

    onCoverUrlChanged: root.updateCover()

    function updateCover() {
        var url = root.coverUrl

        if (url === "") {
            root.coverFile = ""
            return
        }

        if (url.indexOf("file://") === 0) {
            root.coverFile = url
            return
        }

        if (coverProc.running)
            return

        var name = url.split("/").pop().replace(/[^A-Za-z0-9_-]/g, "")

        if (name === "")
            name = "cover"

        root.coverJobUrl = url
        root.coverJobPath = root.cacheDir + "/cover-" + name + ".jpg"

        coverProc.command = [
            "sh", "-c", root.dlScript, "sh",
            url, root.coverJobPath, root.userAgent
        ]

        coverProc.running = true
    }

    Process {
        id: coverProc

        onExited: (exitCode, exitStatus) => {
            if (root.coverUrl !== root.coverJobUrl) {
                // cambio la cancion mientras descargaba
                root.updateCover()
                return
            }

            root.coverFile = exitCode === 0
                ? "file://" + root.coverJobPath
                : ""
        }
    }

    // =========================================================
    // USO DE HARDWARE (CPU / RAM / GPU)
    // Solo se consulta mientras la sidebar esta abierta.
    // CPU y RAM salen de /proc; la GPU NVIDIA de nvidia-smi.
    // =========================================================

    // Pon false si no quieres que se consulte la GPU NVIDIA (en laptops
    // con GPU hibrida, consultarla puede impedir que se "duerma").
    readonly property bool hwShowGpu: true

    property real cpuUsage: 0
    property real ramUsage: 0
    property string ramText: "-"
    property real gpuUsage: 0
    property string gpuText: "n/a"

    property real cpuPrevTotal: 0
    property real cpuPrevIdle: 0

    function hwLabel(i) {
        return i === 0 ? "CPU" : (i === 1 ? "RAM" : "GPU")
    }

    function hwValue(i) {
        return i === 0 ? root.cpuUsage : (i === 1 ? root.ramUsage : root.gpuUsage)
    }

    function hwText(i) {
        if (i === 0)
            return Math.round(root.cpuUsage * 100) + "%"

        return i === 1 ? root.ramText : root.gpuText
    }

    function runStats() {
        if (statsProc.running)
            return

        var gpuCmd = root.hwShowGpu
            ? "nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null || echo NOGPU"
            : "echo NOGPU"

        statsProc.command = [
            "sh", "-c",
            "head -n1 /proc/stat; "
            + "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo; "
            + gpuCmd
        ]

        statsProc.running = true
    }

    function parseStats(raw) {
        var lines = raw.split("\n")
        var memTotal = 0
        var memAvail = 0

        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim()

            if (line.indexOf("cpu ") === 0) {
                var f = line.split(/\s+/).slice(1).map(Number)
                var idle = f[3] + (f[4] || 0)
                var total = 0

                for (var k = 0; k < 8 && k < f.length; k++)
                    total += f[k]

                if (root.cpuPrevTotal > 0) {
                    var dt = total - root.cpuPrevTotal
                    var di = idle - root.cpuPrevIdle

                    if (dt > 0)
                        root.cpuUsage = Math.max(0, Math.min(1, 1 - di / dt))
                }

                root.cpuPrevTotal = total
                root.cpuPrevIdle = idle

            } else if (line.indexOf("MemTotal:") === 0) {
                memTotal = parseInt(line.split(/\s+/)[1])

            } else if (line.indexOf("MemAvailable:") === 0) {
                memAvail = parseInt(line.split(/\s+/)[1])

            } else if (line === "NOGPU") {
                root.gpuUsage = 0
                root.gpuText = "n/a"

            } else if (/^[0-9]+\s*,/.test(line)) {
                // utilizacion, mem usada, mem total, temperatura
                var g = line.split(",").map(function(x) { return parseFloat(x) })

                root.gpuUsage = Math.max(0, Math.min(1, g[0] / 100))
                root.gpuText = Math.round(g[0]) + "% " + Math.round(g[3]) + "\u00b0C"
            }
        }

        if (memTotal > 0) {
            var used = memTotal - memAvail

            root.ramUsage = Math.max(0, Math.min(1, used / memTotal))
            root.ramText = (used / 1048576).toFixed(1)
                + " / " + (memTotal / 1048576).toFixed(0) + " GiB"
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.sidebarOpen
        triggeredOnStart: true

        onTriggered: root.runStats()
    }

    Process {
        id: statsProc

        stdout: StdioCollector {
            onStreamFinished: root.parseStats(this.text)
        }
    }

    // =========================================================
    // CALENDARIO + FORMATO DE TIEMPO
    // =========================================================

    property int calYear: new Date().getFullYear()
    property int calMonth: new Date().getMonth()

    readonly property var monthNames: [
        "Enero", "Febrero", "Marzo", "Abril", "Mayo", "Junio",
        "Julio", "Agosto", "Septiembre", "Octubre", "Noviembre", "Diciembre"
    ]

    // la semana empieza en lunes
    readonly property int calOffset:
        (new Date(calYear, calMonth, 1).getDay() + 6) % 7

    function shiftMonth(delta) {
        var d = new Date(root.calYear, root.calMonth + delta, 1)
        root.calYear = d.getFullYear()
        root.calMonth = d.getMonth()
    }

    function goToday() {
        var d = new Date()
        root.calYear = d.getFullYear()
        root.calMonth = d.getMonth()
    }

    function fmtTime(seconds) {
        if (isNaN(seconds) || seconds < 0)
            return "0:00"

        var m = Math.floor(seconds / 60)
        var s = Math.floor(seconds % 60)

        return m + ":" + (s < 10 ? "0" : "") + s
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
    // SIDEBAR DERECHA - Super + R
    // Imagen de Danbooru + Spotify + calendario.
    // exclusionMode Auto = reserva su espacio (no tapa ventanas).
    // =========================================================

    PanelWindow {
        id: sidebar

        visible: root.sidebarOpen

        anchors {
            top: true
            right: true
            bottom: true
        }

        exclusionMode: ExclusionMode.Auto
        implicitWidth: 260
        color: "transparent"

        // permite escribir en el campo al hacer click en el
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        // actualiza la barra de progreso de la cancion
        Timer {
            interval: 1000
            repeat: true

            running: root.sidebarOpen
                && root.player !== null
                && root.player.isPlaying

            onTriggered: {
                if (root.player)
                    root.player.positionChanged()
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "#f01a1a1a"

            // linea de acento en el borde izquierdo
            Rectangle {
                anchors {
                    left: parent.left
                    top: parent.top
                    bottom: parent.bottom
                }

                width: 1
                color: root.accent
            }

            ColumnLayout {
                id: sideCol

                anchors {
                    fill: parent
                    margins: 8
                    leftMargin: 10
                }

                spacing: 8

                // ---------- Buscador (ID o tag) + rating ----------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    TextField {
                        id: tagField

                        Layout.fillWidth: true
                        Layout.preferredHeight: 28

                        placeholderText: "ID o tag + Enter"

                        color: "white"
                        placeholderTextColor: "#888888"

                        font {
                            family: root.fontFamily
                            pixelSize: 11
                        }

                        background: Rectangle {
                            color: root.bgItem
                            border.color: root.borderColor
                            border.width: 1
                            radius: 0
                        }

                        onAccepted: root.searchTags(text)

                        Keys.onEscapePressed: root.sidebarOpen = false
                    }

                    Rectangle {
                        Layout.preferredWidth: 84
                        Layout.preferredHeight: 28
                        color: root.accent

                        Text {
                            anchors.centerIn: parent
                            text: root.sbRating
                            color: root.bgSolid

                            font {
                                family: root.fontFamily
                                pixelSize: 10
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.cycleRating()
                        }
                    }
                }

                // ---------- Imagen ----------
                // Su altura sigue la proporcion de la imagen (no recorta).
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: sideCol.width * root.sbRatio
                    Layout.minimumHeight: 120

                    color: root.bgItem
                    clip: true

                    Image {
                        id: waifuImage

                        anchors.fill: parent

                        source: root.sbImageFile
                        asynchronous: true
                        fillMode: Image.PreserveAspectFit

                        opacity: status === Image.Ready ? 1 : 0

                        Behavior on opacity {
                            NumberAnimation { duration: 200 }
                        }
                    }

                    // mensajes de estado / error
                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 20

                        visible: root.sbLoading
                            || root.sbImageLoading
                            || root.sbError !== ""
                            || waifuImage.status === Image.Error

                        text: {
                            if (root.sbError !== "")
                                return root.sbError

                            if (waifuImage.status === Image.Error)
                                return "No se pudo abrir la imagen"

                            return "Cargando..."
                        }

                        color: (root.sbError !== "" || waifuImage.status === Image.Error)
                            ? "#ff6b6b"
                            : "#aaaaaa"

                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap

                        font {
                            family: root.fontFamily
                            pixelSize: 11
                        }
                    }

                    // ID del post (arriba a la izquierda)
                    Rectangle {
                        visible: root.sbCurrent !== null

                        anchors {
                            left: parent.left
                            top: parent.top
                            margins: 6
                        }

                        width: idLabel.implicitWidth + 12
                        height: 20
                        color: "#aa000000"

                        Text {
                            id: idLabel

                            anchors.centerIn: parent

                            text: root.sbCurrent ? "#" + root.sbCurrent.id : ""
                            color: "white"

                            font {
                                family: root.fontFamily
                                pixelSize: 10
                            }
                        }
                    }

                    // controles sobre la imagen
                    Rectangle {
                        anchors {
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                        }

                        height: 30
                        color: "#aa000000"

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 14

                            // anterior
                            Text {
                                text: "\uf053"
                                color: root.sbIndex > 0 ? "white" : "#666666"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: root.prevPost()
                                }
                            }

                            Text {
                                text: root.sbPosts.length > 0
                                    ? (root.sbIndex + 1) + "/" + root.sbPosts.length
                                    : "-"

                                color: "white"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 11
                                }
                            }

                            // siguiente
                            Text {
                                text: "\uf054"
                                color: "white"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: root.nextPost()
                                }
                            }

                            // nueva al azar
                            Text {
                                text: "\uf074"
                                color: root.accent
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: root.fetchRandom()
                                }
                            }

                            // abrir post en el navegador
                            Text {
                                text: "\uf08e"
                                color: "white"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6

                                    onClicked: {
                                        if (root.sbCurrent)
                                            Quickshell.execDetached(["xdg-open", root.sbCurrent.page])
                                    }
                                }
                            }

                            // copiar URL de la imagen
                            Text {
                                text: "\uf0c5"
                                color: "white"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6

                                    onClicked: {
                                        if (root.sbCurrent)
                                            Quickshell.execDetached(["wl-copy", root.sbCurrent.full])
                                    }
                                }
                            }
                        }
                    }
                }

                // ---------- Reproductor (Spotify) ----------
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 84
                    Layout.minimumHeight: 84

                    color: root.bgItem

                    RowLayout {
                        anchors {
                            fill: parent
                            margins: 8
                        }

                        spacing: 8

                        // portada
                        Rectangle {
                            Layout.preferredWidth: 60
                            Layout.preferredHeight: 60

                            color: "#333333"
                            clip: true

                            Image {
                                anchors.fill: parent

                                source: root.coverFile
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: root.coverFile === ""

                                text: "\uf001"
                                color: "#666666"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 22
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true

                                text: root.player
                                    ? root.player.trackTitle
                                    : "Nada reproduciendo"

                                color: "white"
                                elide: Text.ElideRight

                                font {
                                    family: root.fontFamily
                                    pixelSize: 12
                                    bold: true
                                }
                            }

                            Text {
                                Layout.fillWidth: true

                                text: root.player ? root.player.trackArtist : ""

                                color: "#aaaaaa"
                                elide: Text.ElideRight

                                font {
                                    family: root.fontFamily
                                    pixelSize: 11
                                }
                            }

                            Item { Layout.fillHeight: true }

                            // barra de progreso
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 3

                                color: "#444444"

                                Rectangle {
                                    height: parent.height
                                    color: root.accent

                                    width: (root.player && root.player.length > 0)
                                        ? parent.width * Math.min(1, root.player.position / root.player.length)
                                        : 0
                                }
                            }

                            // controles
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 14

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: "\uf048"
                                    color: "white"
                                    font.family: root.fontFamily

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        onClicked: if (root.player) root.player.previous()
                                    }
                                }

                                Text {
                                    text: (root.player && root.player.isPlaying) ? "\uf04c" : "\uf04b"
                                    color: root.accent
                                    font.family: root.fontFamily

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        onClicked: if (root.player) root.player.togglePlaying()
                                    }
                                }

                                Text {
                                    text: "\uf051"
                                    color: "white"
                                    font.family: root.fontFamily

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        onClicked: if (root.player) root.player.next()
                                    }
                                }

                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                }

                // ---------- Calendario ----------
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    Layout.minimumHeight: 196

                    color: root.bgItem

                    ColumnLayout {
                        anchors {
                            fill: parent
                            margins: 8
                        }

                        spacing: 2

                        // mes anterior / titulo / mes siguiente
                        RowLayout {
                            Layout.fillWidth: true

                            Text {
                                text: "\uf053"
                                color: "white"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: root.shiftMonth(-1)
                                }
                            }

                            Text {
                                Layout.fillWidth: true

                                text: root.monthNames[root.calMonth] + " " + root.calYear
                                color: "white"
                                horizontalAlignment: Text.AlignHCenter

                                font {
                                    family: root.fontFamily
                                    pixelSize: 12
                                    bold: true
                                }

                                // click en el titulo = volver a hoy
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.goToday()
                                }
                            }

                            Text {
                                text: "\uf054"
                                color: "white"
                                font.family: root.fontFamily

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    onClicked: root.shiftMonth(1)
                                }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            columns: 7
                            rowSpacing: 1
                            columnSpacing: 1

                            // cabecera de dias
                            Repeater {
                                model: ["L", "M", "X", "J", "V", "S", "D"]

                                Text {
                                    required property string modelData

                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 30

                                    text: modelData
                                    color: root.accent
                                    horizontalAlignment: Text.AlignHCenter

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                    }
                                }
                            }

                            // 6 semanas x 7 dias
                            Repeater {
                                model: 42

                                Rectangle {
                                    id: dayCell

                                    required property int index

                                    readonly property var cellDate: new Date(
                                        root.calYear,
                                        root.calMonth,
                                        index - root.calOffset + 1
                                    )

                                    readonly property bool inMonth:
                                        cellDate.getMonth() === root.calMonth

                                    readonly property bool isToday:
                                        cellDate.getFullYear() === clock.date.getFullYear()
                                        && cellDate.getMonth() === clock.date.getMonth()
                                        && cellDate.getDate() === clock.date.getDate()

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 30

                                    color: isToday ? root.accent : "transparent"

                                    Text {
                                        anchors.centerIn: parent

                                        text: dayCell.cellDate.getDate()

                                        color: dayCell.isToday
                                            ? root.bgSolid
                                            : (dayCell.inMonth ? "white" : "#555555")

                                        font {
                                            family: root.fontFamily
                                            pixelSize: 11
                                        }
                                    }
                                }
                            }
                        }
                    }
                }


                // ---------- Uso de hardware ----------
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 86
                    Layout.minimumHeight: 86

                    color: root.bgItem

                    ColumnLayout {
                        anchors {
                            fill: parent
                            margins: 8
                        }

                        spacing: 6

                        Repeater {
                            model: 3

                            RowLayout {
                                id: hwRow

                                required property int index

                                Layout.fillWidth: true
                                spacing: 6

                                Text {
                                    Layout.preferredWidth: 28

                                    text: root.hwLabel(hwRow.index)
                                    color: root.accent

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                        bold: true
                                    }
                                }

                                // barra
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 6

                                    color: "#444444"

                                    Rectangle {
                                        height: parent.height
                                        width: parent.width * root.hwValue(hwRow.index)

                                        color: root.hwValue(hwRow.index) > 0.85
                                            ? "#ff6b6b"
                                            : root.accent

                                        Behavior on width {
                                            NumberAnimation { duration: 300 }
                                        }
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: 82

                                    text: root.hwText(hwRow.index)
                                    color: "white"
                                    horizontalAlignment: Text.AlignRight

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                    }
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }
    }
}
