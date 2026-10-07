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
    readonly property color accentText: "#1a1a1a"
    readonly property color bg: "#f01a1a1a"
    readonly property color bgBar: "#d91a1a1a"
    readonly property color surface: "#2a2a2a"
    readonly property color surfaceHi: "#383838"
    readonly property color border: "#3d3d3d"
    readonly property color textDim: "#9a9a9a"
    readonly property color danger: "#ff6b6b"
    readonly property int radius: 3
    readonly property string fontFamily: "Iosevka Nerd Font Mono"

    readonly property string home: Quickshell.env("HOME")
    readonly property string stateDir: home + "/.local/state/qs-sidebar"
    readonly property string cacheDir: home + "/.cache/qs-sidebar"
    readonly property string userAgent: "quickshell-sidebar/1.0"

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
    // ESTADO PERSISTENTE
    // Se guarda en ~/.local/state/qs-sidebar/state.json:
    // ultima imagen, tags, rating, secciones visibles, apps recientes.
    // =========================================================

    property bool showImage: true
    property bool showMedia: true
    property bool showCalendar: true
    property bool showSystem: true

    property var appUsage: ({})

    function sectionOn(key) {
        if (key === "image")
            return root.showImage

        if (key === "media")
            return root.showMedia

        if (key === "calendar")
            return root.showCalendar

        return root.showSystem
    }

    function toggleSection(key) {
        if (key === "image")
            root.showImage = !root.showImage
        else if (key === "media")
            root.showMedia = !root.showMedia
        else if (key === "calendar")
            root.showCalendar = !root.showCalendar
        else
            root.showSystem = !root.showSystem

        saveTimer.restart()
    }

    function buildState() {
        return JSON.stringify({
            post: root.sbCurrent,
            tags: root.sbTags,
            rating: root.sbRating,
            sections: {
                image: root.showImage,
                media: root.showMedia,
                calendar: root.showCalendar,
                system: root.showSystem
            },
            usage: root.appUsage
        })
    }

    function restoreState(text) {
        if (!text || text.trim() === "")
            return

        try {
            var st = JSON.parse(text)

            if (typeof st.tags === "string") {
                root.sbTags = st.tags
                tagField.text = st.tags
            }

            if (st.rating && root.sbRatings.indexOf(st.rating) >= 0)
                root.sbRating = st.rating

            if (st.sections) {
                if (st.sections.image !== undefined)
                    root.showImage = st.sections.image

                if (st.sections.media !== undefined)
                    root.showMedia = st.sections.media

                if (st.sections.calendar !== undefined)
                    root.showCalendar = st.sections.calendar

                if (st.sections.system !== undefined)
                    root.showSystem = st.sections.system
            }

            if (st.usage)
                root.appUsage = st.usage

            // ultima imagen vista: se vuelve a mostrar (desde el cache)
            if (st.post && st.post.id && st.post.image && st.post.ext
                    && root.sbPosts.length === 0) {
                root.sbPosts = [st.post]
                root.sbIndex = 0
            }
        } catch (e) {
            console.log("[qs] estado invalido, se ignora: " + e)
        }
    }

    FileView {
        id: stateFile

        path: root.stateDir + "/state.json"

        onLoaded: root.restoreState(text())
    }

    Timer {
        id: saveTimer

        interval: 500

        onTriggered: {
            if (stateWriter.running)
                return

            stateWriter.command = [
                "sh", "-c",
                'mkdir -p "$1" && printf "%s" "$2" > "$1/state.json"',
                "sh", root.stateDir, root.buildState()
            ]

            stateWriter.running = true
        }
    }

    Process {
        id: stateWriter
    }

    // limpia imagenes de mas de 30 dias del cache al iniciar
    Process {
        running: true

        command: [
            "sh", "-c",
            'find "$1" -type f -mtime +30 -delete 2>/dev/null; true',
            "sh", root.cacheDir
        ]
    }

    // =========================================================
    // ABRIR / CERRAR (atajos, botones e IPC usan lo mismo)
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

            // primera vez que se abre y no hay imagen guardada: trae una
            if (root.sbPosts.length === 0)
                root.fetchRandom()
        }
    }

    // En hyprland.lua:
    //   hl.bind("SUPER + R", hl.dsp.global("quickshell:sidebar"))
    GlobalShortcut {
        name: "launcher"
        description: "Open application launcher"

        onPressed: {
            console.log("[qs] shortcut: launcher")
            root.toggleLauncher()
        }
    }

    GlobalShortcut {
        name: "power"
        description: "Open power menu"

        onPressed: {
            console.log("[qs] shortcut: power")
            root.togglePower()
        }
    }

    GlobalShortcut {
        name: "sidebar"
        description: "Toggle right sidebar"

        onPressed: {
            console.log("[qs] shortcut: sidebar")
            root.toggleSidebar()
        }
    }

    // Alternativa por IPC (usa UNA de las dos formas, no las dos):
    //   hl.bind("SUPER + R", hl.dsp.exec_cmd("qs ipc call sidebar toggle"))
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
    // VOLUMEN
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
                        icon = "\uf026"
                    else if (percentage < 50)
                        icon = "\uf027"
                    else
                        icon = "\uf028"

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
    // BATERIA (solo se muestra si existe una)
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
    // CLIMA (wttr.in detecta la ciudad por IP; si falla, se oculta)
    // =========================================================

    property string weatherText: ""

    Process {
        id: weatherProc

        command: ["curl", "-s", "-m", "10", "https://wttr.in/?format=%C+%t"]

        stdout: StdioCollector {
            onStreamFinished: {
                var t = this.text.trim()

                if (t.length > 0 && t.length < 40
                        && t.indexOf("Unknown") < 0
                        && t.indexOf("<") < 0
                        && t.indexOf("rror") < 0)
                    root.weatherText = t
            }
        }
    }

    Timer {
        interval: 1200000
        running: true
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (!weatherProc.running)
                weatherProc.running = true
        }
    }

    // =========================================================
    // LAUNCHER: DATOS
    // =========================================================

    property var launcherApps: []
    property var filteredLauncherApps: []
    property string launcherHeader: "Applications"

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

        if (query === "") {
            // sin busqueda: las mas usadas primero ("Recent Apps")
            result.sort(function(a, b) {
                var ua = root.appUsage[a.id] || 0
                var ub = root.appUsage[b.id] || 0

                if (ua !== ub)
                    return ub - ua

                return a.name.localeCompare(b.name, undefined, { sensitivity: "base" })
            })

            root.launcherHeader = Object.keys(root.appUsage).length > 0
                ? "Recent Apps"
                : "Applications"
        } else {
            // con busqueda: las que EMPIEZAN con lo escrito primero
            result.sort(function(a, b) {
                var aStarts = a.name.toLowerCase().startsWith(query) ? 0 : 1
                var bStarts = b.name.toLowerCase().startsWith(query) ? 0 : 1

                return aStarts - bStarts
            })

            root.launcherHeader = "Results"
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
            var key = app.id ? app.id : app.name
            var usage = root.appUsage

            usage[key] = (usage[key] || 0) + 1
            root.appUsage = usage
            saveTimer.restart()

            launcherGrab.active = false
            app.execute()
            launcher.visible = false
        }
    }

    // =========================================================
    // POWER MENU: DATOS
    // =========================================================

    readonly property var powerActions: [
        { icon: "\uf011", label: "Shutdown", action: "shutdown", confirm: true,  verb: "Shutting down" },
        { icon: "\uf021", label: "Reboot",   action: "reboot",   confirm: true,  verb: "Rebooting" },
        { icon: "\uf186", label: "Suspend",  action: "suspend",  confirm: false, verb: "Suspending" },
        { icon: "\uf08b", label: "Logout",   action: "logout",   confirm: true,  verb: "Logging out" }
    ]

    readonly property int powerDelay: 5

    property int powerIndex: 0
    property string powerPending: ""
    property string powerPendingVerb: ""
    property int powerCountdown: 0

    function powerActivate(i) {
        var a = root.powerActions[i]

        if (!a)
            return

        // sin confirmacion, o segundo Enter durante la cuenta: ejecuta ya
        if (!a.confirm || root.powerPending === a.action) {
            root.runPowerAction(a.action)
            return
        }

        root.powerPending = a.action
        root.powerPendingVerb = a.verb
        root.powerCountdown = root.powerDelay
    }

    function powerCancel() {
        root.powerPending = ""
        root.powerPendingVerb = ""
        root.powerCountdown = 0
    }

    function runPowerAction(action) {
        root.powerCancel()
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

    Timer {
        interval: 1000
        repeat: true
        running: root.powerPending !== ""

        onTriggered: {
            root.powerCountdown--

            if (root.powerCountdown <= 0)
                root.runPowerAction(root.powerPending)
        }
    }

    // =========================================================
    // DANBOORU (curl + JSON; las imagenes se guardan en el cache)
    // QML solo muestra archivos locales, asi no depende de https.
    // =========================================================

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

    // cada vez que cambia la imagen actual: la descarga/muestra y guarda
    onSbCurrentChanged: {
        root.showCurrent()
        saveTimer.restart()
    }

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
        saveTimer.restart()
        root.fetchRandom()
    }

    // Solo numeros = ID de post de Danbooru. Si no, tag(s): imagen al azar.
    function searchTags(text) {
        var t = text.trim()

        if (/^[0-9]+$/.test(t)) {
            root.fetchById(t)
            return
        }

        root.sbTags = t
        root.sbPosts = []
        root.sbIndex = 0
        saveTimer.restart()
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
    // =========================================================

    // Pon false si no quieres consultar la GPU NVIDIA (en laptops con GPU
    // hibrida, consultarla puede impedir que se "duerma" y gasta bateria).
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
        running: root.sidebarOpen && root.showSystem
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
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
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
    // BARRA SUPERIOR
    // =========================================================

    PanelWindow {
        id: panel

        anchors {
            top: true
            left: true
            right: true
        }

        margins {
            top: 4
            left: 6
            right: 6
        }

        implicitHeight: 30
        color: "transparent"

        // nombre de capa: sirve para reglas de blur/animacion en Hyprland
        WlrLayershell.namespace: "qs-bar"

        // ---------------- IZQUIERDA ----------------

        RowLayout {
            anchors {
                left: parent.left
                verticalCenter: parent.verticalCenter
            }

            spacing: 6

            // Launcher
            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 28

                color: launchArea.containsMouse ? root.surfaceHi : root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    anchors.centerIn: parent
                    text: "\uf313"
                    color: root.accent

                    font {
                        family: root.fontFamily
                        pixelSize: 16
                    }
                }

                MouseArea {
                    id: launchArea

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.toggleLauncher()
                }
            }

            // Workspaces (rueda del mouse = cambiar de workspace)
            Rectangle {
                Layout.preferredHeight: 28
                Layout.preferredWidth: wsRow.implicitWidth + 12

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                RowLayout {
                    id: wsRow

                    anchors.centerIn: parent
                    spacing: 4

                    Repeater {
                        model: Hyprland.workspaces

                        Rectangle {
                            required property var modelData

                            // ignora workspaces especiales (id negativo)
                            visible: modelData.id > 0

                            Layout.preferredWidth: modelData.focused ? 30 : 20
                            Layout.preferredHeight: 20

                            radius: root.radius

                            color: modelData.focused
                                ? root.accent
                                : (wsArea.containsMouse ? root.surfaceHi : root.surface)

                            Text {
                                anchors.centerIn: parent

                                text: modelData.id
                                color: modelData.focused ? root.accentText : "white"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 12
                                }
                            }

                            MouseArea {
                                id: wsArea

                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: modelData.activate()
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton

                    onWheel: wheel => {
                        if (wheel.angleDelta.y > 0)
                            Hyprland.dispatch("workspace e-1")
                        else
                            Hyprland.dispatch("workspace e+1")
                    }
                }
            }

            // Musica: click = pausa, click derecho = siguiente
            Rectangle {
                visible: root.player !== null

                Layout.preferredHeight: 28
                Layout.preferredWidth: mediaRow.implicitWidth + 16

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                RowLayout {
                    id: mediaRow

                    anchors.centerIn: parent
                    spacing: 8

                    Text {
                        text: (root.player && root.player.identity
                               && root.player.identity.toLowerCase().includes("spotify"))
                            ? "\uf1bc"
                            : "\uf001"

                        color: root.accent

                        font {
                            family: root.fontFamily
                            pixelSize: 13
                        }
                    }

                    Text {
                        Layout.maximumWidth: 280

                        text: root.player
                            ? root.player.trackTitle + " \u2014 " + root.player.trackArtist
                            : ""

                        color: "white"
                        elide: Text.ElideRight

                        font {
                            family: root.fontFamily
                            pixelSize: 12
                        }
                    }

                    // visualizador cava
                    Item {
                        Layout.preferredWidth: 126
                        Layout.preferredHeight: 16
                        clip: true

                        Row {
                            anchors.fill: parent
                            spacing: 2

                            Repeater {
                                model: 18

                                Rectangle {
                                    required property int index

                                    width: 5

                                    height: {
                                        if (index >= root.cavaValues.length)
                                            return 2

                                        return Math.max(2, root.cavaValues[index] * parent.height)
                                    }

                                    anchors.bottom: parent.bottom

                                    color: root.accent
                                    opacity: 0.45
                                    radius: 1
                                }
                            }
                        }
                    }
                }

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
        }

        // ---------------- CENTRO ----------------

        RowLayout {
            anchors.centerIn: parent
            spacing: 6

            // Clima
            Rectangle {
                visible: root.weatherText !== ""

                Layout.preferredHeight: 28
                Layout.preferredWidth: weatherLabel.implicitWidth + 20

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    id: weatherLabel

                    anchors.centerIn: parent

                    text: "\uf0c2  " + root.weatherText
                    color: "white"

                    font {
                        family: root.fontFamily
                        pixelSize: 12
                    }
                }
            }

            // Hora
            Rectangle {
                Layout.preferredHeight: 28
                Layout.preferredWidth: clockLabel.implicitWidth + 20

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    id: clockLabel

                    anchors.centerIn: parent

                    text: Qt.formatDateTime(clock.date, "HH:mm")
                    color: root.accent

                    font {
                        family: root.fontFamily
                        pixelSize: 14
                        bold: true
                    }
                }
            }

            // Fecha
            Rectangle {
                Layout.preferredHeight: 28
                Layout.preferredWidth: dateLabel.implicitWidth + 20

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    id: dateLabel

                    anchors.centerIn: parent

                    text: Qt.formatDateTime(clock.date, "ddd d MMM")
                    color: "white"

                    font {
                        family: root.fontFamily
                        pixelSize: 12
                    }
                }
            }
        }

        // ---------------- DERECHA ----------------

        RowLayout {
            anchors {
                right: parent.right
                verticalCenter: parent.verticalCenter
            }

            spacing: 6

            // Bandeja + volumen + bateria
            Rectangle {
                Layout.preferredHeight: 28
                Layout.preferredWidth: statusRow.implicitWidth + 20

                color: root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                RowLayout {
                    id: statusRow

                    anchors.centerIn: parent
                    spacing: 12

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
                        color: root.volumeMuted ? root.textDim : "white"

                        font {
                            family: root.fontFamily
                            pixelSize: 12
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
                        color: root.batteryPercent < 20 ? root.danger : "white"

                        font {
                            family: root.fontFamily
                            pixelSize: 12
                        }
                    }
                }
            }

            // Boton sidebar
            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 28

                color: root.sidebarOpen
                    ? root.accent
                    : (sideBtnArea.containsMouse ? root.surfaceHi : root.bgBar)

                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    anchors.centerIn: parent
                    text: "\uf03e"
                    color: root.sidebarOpen ? root.accentText : "white"

                    font {
                        family: root.fontFamily
                        pixelSize: 14
                    }
                }

                MouseArea {
                    id: sideBtnArea

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.toggleSidebar()
                }
            }

            // Boton power
            Rectangle {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 28

                color: powerBtnArea.containsMouse ? root.surfaceHi : root.bgBar
                radius: root.radius
                border.width: 1
                border.color: root.border

                Text {
                    anchors.centerIn: parent
                    text: "\uf011"
                    color: root.danger

                    font {
                        family: root.fontFamily
                        pixelSize: 14
                    }
                }

                MouseArea {
                    id: powerBtnArea

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.togglePower()
                }
            }
        }
    }

    // =========================================================
    // LAUNCHER DE APLICACIONES
    // =========================================================

    PopupWindow {
        id: launcher

        anchor.window: panel

        anchor.rect.x: (panel.width - 520) / 2
        anchor.rect.y: panel.height + 8

        implicitWidth: 520
        implicitHeight: 540

        visible: false
        color: "transparent"
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: root.bg
            radius: root.radius
            border.color: root.border
            border.width: 1

            FocusScope {
                id: launcherScope

                anchors.fill: parent
                focus: true

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12

                    spacing: 10

                    TextField {
                        id: launcherSearch

                        Layout.fillWidth: true
                        Layout.preferredHeight: 40

                        placeholderText: "\uf002   Search applications..."

                        color: "white"
                        placeholderTextColor: "#888888"
                        leftPadding: 12

                        font {
                            family: root.fontFamily
                            pixelSize: 14
                        }

                        background: Rectangle {
                            color: root.surface
                            radius: root.radius
                            border.color: launcherSearch.activeFocus ? root.accent : root.border
                            border.width: 1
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

                    // encabezado de seccion con barrita de acento
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        spacing: 8

                        Rectangle {
                            Layout.preferredWidth: 3
                            Layout.preferredHeight: 14
                            color: root.accent
                            radius: 1
                        }

                        Text {
                            text: root.launcherHeader
                            color: root.accent

                            font {
                                family: root.fontFamily
                                pixelSize: 12
                                bold: true
                            }
                        }
                    }

                    ListView {
                        id: launcherList

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        clip: true
                        spacing: 2

                        model: root.filteredLauncherApps

                        currentIndex: 0

                        delegate: Rectangle {
                            id: appRow

                            required property var modelData
                            required property int index

                            readonly property bool selected:
                                index === launcherList.currentIndex

                            width: launcherList.width
                            height: 52

                            radius: root.radius
                            color: selected ? root.surfaceHi : "transparent"

                            // barrita lateral en la seleccionada
                            Rectangle {
                                visible: appRow.selected

                                anchors {
                                    left: parent.left
                                    verticalCenter: parent.verticalCenter
                                }

                                width: 3
                                height: 24
                                radius: 1
                                color: root.accent
                            }

                            Image {
                                id: appIcon

                                anchors {
                                    left: parent.left
                                    leftMargin: 14
                                    verticalCenter: parent.verticalCenter
                                }

                                width: 32
                                height: 32

                                sourceSize.width: 64
                                sourceSize.height: 64

                                source: Quickshell.iconPath(
                                    appRow.modelData.icon,
                                    "application-x-executable"
                                )
                            }

                            ColumnLayout {
                                anchors {
                                    left: appIcon.right
                                    leftMargin: 12
                                    right: parent.right
                                    rightMargin: 12
                                    verticalCenter: parent.verticalCenter
                                }

                                spacing: 1

                                Text {
                                    Layout.fillWidth: true

                                    text: appRow.modelData.name
                                    color: "white"
                                    elide: Text.ElideRight

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 13
                                        bold: true
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true

                                    visible: text !== ""

                                    text: appRow.modelData.comment
                                        ? appRow.modelData.comment
                                        : (appRow.modelData.genericName
                                            ? appRow.modelData.genericName
                                            : "")

                                    color: root.textDim
                                    elide: Text.ElideRight

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 11
                                    }
                                }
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
    // Shutdown / Reboot / Logout tienen cuenta regresiva de 5 s
    // (Enter otra vez = ahora, Esc = cancelar). Suspend es directo.
    // =========================================================

    PopupWindow {
        id: powerMenu

        anchor.window: panel

        anchor.rect.x: (panel.width - 380) / 2
        anchor.rect.y: panel.height + 8

        implicitWidth: 380
        implicitHeight: 200

        visible: false
        color: "transparent"
        grabFocus: false

        Rectangle {
            anchors.fill: parent

            color: root.bg
            radius: root.radius
            border.color: root.border
            border.width: 1

            FocusScope {
                id: powerScope

                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                        root.powerIndex = Math.min(root.powerIndex + 1, root.powerActions.length - 1)
                        event.accepted = true

                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        root.powerIndex = Math.max(root.powerIndex - 1, 0)
                        event.accepted = true

                    } else if (
                        event.key === Qt.Key_Return ||
                        event.key === Qt.Key_Enter
                    ) {
                        root.powerActivate(root.powerIndex)
                        event.accepted = true

                    } else if (event.key === Qt.Key_Escape) {
                        if (root.powerPending !== "")
                            root.powerCancel()
                        else
                            powerMenu.visible = false

                        event.accepted = true
                    }
                }

                ColumnLayout {
                    anchors {
                        fill: parent
                        margins: 14
                    }

                    spacing: 10

                    RowLayout {
                        Layout.fillWidth: true

                        Text {
                            text: "\uf011   Power"
                            color: "white"

                            font {
                                family: root.fontFamily
                                pixelSize: 14
                                bold: true
                            }
                        }

                        Item { Layout.fillWidth: true }

                        Text {
                            text: "Esc to dismiss"
                            color: root.textDim

                            font {
                                family: root.fontFamily
                                pixelSize: 11
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Repeater {
                            model: root.powerActions

                            Rectangle {
                                id: pBtn

                                required property int index
                                required property var modelData

                                readonly property bool selected: index === root.powerIndex

                                Layout.fillWidth: true
                                Layout.preferredHeight: 66

                                radius: root.radius
                                color: selected ? root.accent : root.surface

                                border.width: 1
                                border.color: selected ? root.accent : root.border

                                ColumnLayout {
                                    anchors.centerIn: parent
                                    spacing: 4

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter

                                        text: pBtn.modelData.icon
                                        color: pBtn.selected ? root.accentText : "white"

                                        font {
                                            family: root.fontFamily
                                            pixelSize: 20
                                        }
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter

                                        text: pBtn.modelData.label
                                        color: pBtn.selected ? root.accentText : root.textDim

                                        font {
                                            family: root.fontFamily
                                            pixelSize: 11
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true

                                    onEntered: root.powerIndex = pBtn.index

                                    onClicked: {
                                        root.powerIndex = pBtn.index
                                        root.powerActivate(pBtn.index)
                                    }
                                }
                            }
                        }
                    }

                    // cuenta regresiva
                    Text {
                        Layout.fillWidth: true

                        horizontalAlignment: Text.AlignHCenter

                        text: root.powerPending !== ""
                            ? root.powerPendingVerb + " in " + root.powerCountdown
                                + "s  \u2022  Enter = now  \u2022  Esc = cancel"
                            : "Enter to select"

                        color: root.powerPending !== "" ? root.danger : root.textDim

                        font {
                            family: root.fontFamily
                            pixelSize: 11
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 3

                        color: root.surface
                        radius: 1

                        Rectangle {
                            height: parent.height
                            radius: 1
                            color: root.danger

                            width: root.powerPending !== ""
                                ? parent.width * (root.powerDelay - root.powerCountdown) / root.powerDelay
                                : 0

                            Behavior on width {
                                NumberAnimation { duration: 900 }
                            }
                        }
                    }
                }
            }
        }

        onVisibleChanged: {
            if (!visible) {
                root.powerClosedAt = Date.now()
                root.powerCancel()
                powerGrab.active = false
                return
            }

            root.powerIndex = 0
            root.powerCancel()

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
    // SIDEBAR DERECHA (Super + R)
    // Imagen de Danbooru, Spotify, calendario y recursos del sistema.
    // La tira de botones de la derecha muestra u oculta cada seccion.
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

        margins {
            top: 2
            right: 6
            bottom: 6
        }

        exclusionMode: ExclusionMode.Auto
        implicitWidth: 296
        color: "transparent"

        WlrLayershell.namespace: "qs-sidebar"

        // permite escribir en el campo al hacer click en el
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        // actualiza la barra de progreso de la cancion
        Timer {
            interval: 1000
            repeat: true

            running: root.sidebarOpen
                && root.showMedia
                && root.player !== null
                && root.player.isPlaying

            onTriggered: {
                if (root.player)
                    root.player.positionChanged()
            }
        }

        Rectangle {
            anchors.fill: parent

            color: root.bg
            radius: root.radius
            border.color: root.border
            border.width: 1

            RowLayout {
                anchors {
                    fill: parent
                    margins: 8
                }

                spacing: 8

                // ================= CONTENIDO =================

                ColumnLayout {
                    id: sideCol

                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    spacing: 8

                    // ---------- Buscador (ID o tag) + rating ----------
                    RowLayout {
                        visible: root.showImage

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
                                color: root.surface
                                radius: root.radius
                                border.color: tagField.activeFocus ? root.accent : root.border
                                border.width: 1
                            }

                            onAccepted: root.searchTags(text)

                            Keys.onEscapePressed: root.sidebarOpen = false
                        }

                        Rectangle {
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 28

                            color: root.accent
                            radius: root.radius

                            Text {
                                anchors.centerIn: parent
                                text: root.sbRating
                                color: root.accentText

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
                        visible: root.showImage

                        Layout.fillWidth: true
                        Layout.preferredHeight: sideCol.width * root.sbRatio
                        Layout.minimumHeight: 120

                        color: root.surface
                        radius: root.radius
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
                                ? root.danger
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
                            radius: root.radius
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
                        visible: root.showMedia

                        Layout.fillWidth: true
                        Layout.preferredHeight: 100
                        Layout.minimumHeight: 100

                        color: root.surface
                        radius: root.radius

                        ColumnLayout {
                            anchors {
                                fill: parent
                                margins: 8
                            }

                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                // portada
                                Rectangle {
                                    Layout.preferredWidth: 50
                                    Layout.preferredHeight: 50

                                    color: "#333333"
                                    radius: root.radius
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
                                            pixelSize: 20
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        Layout.fillWidth: true

                                        text: root.player
                                            ? root.player.trackTitle
                                            : "Nothing playing"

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

                                        color: root.accent
                                        elide: Text.ElideRight

                                        font {
                                            family: root.fontFamily
                                            pixelSize: 11
                                        }
                                    }
                                }

                                Text {
                                    visible: !!(root.player !== null
                                        && root.player.identity
                                        && root.player.identity.toLowerCase().includes("spotify"))

                                    text: "\uf1bc"
                                    color: "#1db954"

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 16
                                    }
                                }
                            }

                            // barra de progreso (click = saltar a ese punto)
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 10

                                Rectangle {
                                    anchors {
                                        left: parent.left
                                        right: parent.right
                                        verticalCenter: parent.verticalCenter
                                    }

                                    height: 4
                                    radius: 2
                                    color: "#444444"

                                    Rectangle {
                                        height: parent.height
                                        radius: 2
                                        color: root.accent

                                        width: (root.player && root.player.length > 0)
                                            ? parent.width * Math.min(1, root.player.position / root.player.length)
                                            : 0
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent

                                    onClicked: mouse => {
                                        if (root.player && root.player.canSeek && root.player.length > 0)
                                            root.player.position = mouse.x / width * root.player.length
                                    }
                                }
                            }

                            // tiempo + controles
                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: root.player ? root.fmtTime(root.player.position) : "0:00"
                                    color: root.textDim

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                    }
                                }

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
                                    Layout.leftMargin: 14
                                    Layout.rightMargin: 14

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

                                Text {
                                    text: root.player ? root.fmtTime(root.player.length) : "0:00"
                                    color: root.textDim

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                    }
                                }
                            }
                        }
                    }

                    // ---------- Calendario ----------
                    Rectangle {
                        visible: root.showCalendar

                        Layout.fillWidth: true
                        Layout.preferredHeight: 232
                        Layout.minimumHeight: 232

                        color: root.surface
                        radius: root.radius

                        ColumnLayout {
                            anchors {
                                fill: parent
                                margins: 8
                            }

                            spacing: 3

                            // anio anterior, mes anterior, titulo, mes siguiente, anio siguiente
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10

                                Text {
                                    text: "\uf100"
                                    color: "white"
                                    font.family: root.fontFamily

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        onClicked: root.shiftMonth(-12)
                                    }
                                }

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
                                    color: root.accent
                                    horizontalAlignment: Text.AlignHCenter

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 12
                                        bold: true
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

                                Text {
                                    text: "\uf101"
                                    color: "white"
                                    font.family: root.fontFamily

                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        onClicked: root.shiftMonth(12)
                                    }
                                }
                            }

                            // fecha de hoy + boton Today
                            RowLayout {
                                Layout.fillWidth: true

                                Text {
                                    text: Qt.formatDate(clock.date, "ddd d MMM yyyy")
                                    color: root.textDim

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 10
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                Rectangle {
                                    Layout.preferredWidth: 44
                                    Layout.preferredHeight: 16

                                    radius: root.radius
                                    color: root.surfaceHi

                                    Text {
                                        anchors.centerIn: parent
                                        text: "Today"
                                        color: "white"

                                        font {
                                            family: root.fontFamily
                                            pixelSize: 10
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: root.goToday()
                                    }
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                columns: 7
                                rowSpacing: 2
                                columnSpacing: 2

                                // cabecera de dias
                                Repeater {
                                    model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

                                    Text {
                                        required property string modelData

                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 30

                                        text: modelData
                                        color: root.textDim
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

                                        radius: root.radius

                                        color: isToday
                                            ? root.accent
                                            : (inMonth ? root.surfaceHi : "transparent")

                                        Text {
                                            anchors.centerIn: parent

                                            text: dayCell.cellDate.getDate()

                                            color: dayCell.isToday
                                                ? root.accentText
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

                    // ---------- Recursos del sistema ----------
                    Rectangle {
                        visible: root.showSystem

                        Layout.fillWidth: true
                        Layout.preferredHeight: 100
                        Layout.minimumHeight: 100

                        color: root.surface
                        radius: root.radius

                        ColumnLayout {
                            anchors {
                                fill: parent
                                margins: 8
                            }

                            spacing: 6

                            Text {
                                text: "System Resources"
                                color: "white"

                                font {
                                    family: root.fontFamily
                                    pixelSize: 11
                                    bold: true
                                }
                            }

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
                                        radius: 3

                                        Rectangle {
                                            height: parent.height
                                            radius: 3
                                            width: parent.width * root.hwValue(hwRow.index)

                                            color: root.hwValue(hwRow.index) > 0.85
                                                ? root.danger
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

                    // el espacio sobrante queda abajo
                    Item { Layout.fillHeight: true }
                }

                // ================= TIRA DE BOTONES =================

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.fillHeight: true

                    color: root.surface
                    radius: root.radius

                    ColumnLayout {
                        anchors {
                            fill: parent
                            margins: 4
                        }

                        spacing: 4

                        Repeater {
                            model: [
                                { icon: "\uf03e", key: "image" },
                                { icon: "\uf001", key: "media" },
                                { icon: "\uf073", key: "calendar" },
                                { icon: "\uf2db", key: "system" }
                            ]

                            Rectangle {
                                id: stripBtn

                                required property var modelData

                                readonly property bool on: root.sectionOn(modelData.key)

                                Layout.fillWidth: true
                                Layout.preferredHeight: 24

                                radius: root.radius

                                color: on
                                    ? root.accent
                                    : (stripArea.containsMouse ? root.surfaceHi : "transparent")

                                Text {
                                    anchors.centerIn: parent

                                    text: stripBtn.modelData.icon
                                    color: stripBtn.on ? root.accentText : "white"

                                    font {
                                        family: root.fontFamily
                                        pixelSize: 13
                                    }
                                }

                                MouseArea {
                                    id: stripArea

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.toggleSection(stripBtn.modelData.key)
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // cerrar
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 24

                            radius: root.radius
                            color: closeArea.containsMouse ? root.surfaceHi : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "\uf00d"
                                color: root.danger

                                font {
                                    family: root.fontFamily
                                    pixelSize: 13
                                }
                            }

                            MouseArea {
                                id: closeArea

                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: root.sidebarOpen = false
                            }
                        }
                    }
                }
            }
        }
    }
}
