import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as OmarchyTheme
import qs.Ui

// Bar icon for Omapop. Left click shows or hides the Omapop panel; right
// click pauses or resumes the selection bar.
//
// The panel is not built in here. It is a panel entry of its own (Panel.qml)
// that the shell loads and hands the service. A bar other than Omarchy's own
// gives the widgets it hosts no service, so a panel inside this widget opened
// empty under one. All a widget needs to show its plugin's panel is to ask
// the shell, and every bar lets a widget do that for its own plugin.
BarWidget {
    id: root
    moduleName: "io.github.jondkinney.omapop"

    readonly property string pluginId: "io.github.jondkinney.omapop"
    // Omarchy's bar hands the widget its service; a replacement bar does not.
    // Only the icon's look and the settings below use it, and both do without.
    readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function" ? bar.shell.serviceFor(pluginId) : null
    readonly property bool paused: service ? service.paused : false
    // With no service there is no way to tell, so the icon reads as ready.
    readonly property bool engineReady: service ? service.engineReady : true
    readonly property bool showIcon: service ? service.setting("showBarIcon", true) !== false : setting("showBarIcon", true) !== false
    readonly property color barForeground: bar ? bar.barForeground : OmarchyTheme.Color.foreground

    // The service prefers the widget's live settings entry to the shell's
    // snapshot of the bar, which can trail a change by a moment.
    function syncServiceSettings() {
        if (service) service.widgetSettings = settings
    }
    onSettingsChanged: syncServiceSettings()
    onServiceChanged: syncServiceSettings()

    // Whether the panel is showing, as the shell reports it.
    function panelShowing() {
        var shell = bar ? bar.shell : null
        return !!(shell && typeof shell.isPluginOpen === "function" && shell.isPluginOpen(pluginId))
    }

    // Where the icon is, so the panel's card can hang from it. The bar's
    // window spans the screen along the bar, so the icon's place in the window
    // is its place on the screen in that direction.
    function placement() {
        var window = button.QsWindow.window
        var origin = window && window.contentItem ? button.mapToItem(window.contentItem, 0, 0) : Qt.point(0, 0)
        var position = bar && bar.position ? String(bar.position) : "top"
        var vertical = position === "left" || position === "right"
        var screen = window && window.screen ? String(window.screen.name) : ""
        var thickness = bar && typeof bar.barSizeFor === "function" && screen ? bar.barSizeFor(screen) : root.barSize
        var request = { screen: screen, bar: { position: position, thickness: Number(thickness) || 0 } }
        if (window && window.contentItem)
            request.iconCenter = vertical ? origin.y + button.height / 2 : origin.x + button.width / 2
        return request
    }

    function ask(request) {
        var payload = JSON.stringify(request)
        var shell = bar ? bar.shell : null
        if (shell && typeof shell.summon === "function" && shell.summon(pluginId, payload))
            return
        // A bar with no shell to offer: the same request, over the shell's IPC.
        Quickshell.execDetached(["omarchy-shell", "shell", "summon", pluginId, payload])
    }

    // The panel takes its turn among the bar's panels: opening it closes the
    // one that is open, and the bar calls close() here when another opens.
    function takeTurn() {
        if (!bar || typeof bar.requestPopout !== "function")
            return
        bar.requestPopout(root)
        // The bar remembers where the last panel's card stood, for the next
        // panel to grow from. That card is gone, and ours is drawn elsewhere,
        // so the next one should start fresh.
        if (typeof bar.notePopoutCard === "function")
            bar.notePopoutCard(null)
    }

    function togglePanel() {
        var request = placement()
        request.action = "toggle"
        if (!panelShowing())
            takeTurn()
        ask(request)
    }

    // True while the panel is up, however it came to be: this icon, the
    // settings command, or omarchy-shell.
    readonly property bool panelOpen: panelShowing()
    onPanelOpenChanged: if (panelOpen) Qt.callLater(root.adoptPanel)

    // A panel opened without an icon being clicked has no icon to hang from
    // and no turn among the bar's panels. The icon on the screen in use gives
    // it both. This runs a moment after the panel opens, never from inside
    // that change: the shell is still handing the panel its first request
    // then, and would hand it over a second time.
    function adoptPanel() {
        if (!showIcon || !bar || !panelShowing())
            return
        // One icon per screen, and the bar keeps a single turn for them all.
        // Taking it from another Omapop icon would close the panel.
        var holder = bar.activePopout
        if (holder && holder.pluginId === pluginId)
            return
        var window = button.QsWindow.window
        var focused = Hyprland.focusedMonitor
        if (focused && window && window.screen && String(focused.name) !== String(window.screen.name))
            return
        takeTurn()
        var request = placement()
        request.action = "place"
        ask(request)
    }

    function close() {
        if (panelShowing())
            ask({ action: "close" })
    }

    // Let go of that turn once the panel is closed by its own means (Escape,
    // a click outside), so the bar stops drawing the icon as open.
    Timer {
        interval: 300
        repeat: true
        running: !!(root.bar && root.bar.activePopout === root)
        onTriggered: {
            if (!root.panelShowing() && root.bar && typeof root.bar.releasePopout === "function")
                root.bar.releasePopout(root)
        }
    }

    function togglePaused() {
        if (service)
            service.paused = !service.paused
        else
            Quickshell.execDetached(["omarchy-shell", pluginId, "toggle"])
    }

    visible: showIcon
    implicitWidth: showIcon ? button.implicitWidth : 0
    implicitHeight: button.implicitHeight

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        iconComponent: Component {
            // No size or anchors here: the bar loads this into an unsized
            // Loader and hands a bare icon its own canvas, then measures what
            // was painted to scale and center it. Anchoring to that Loader
            // collapses the icon to nothing.
            BarIcon {
                color: button.foreground
                paused: root.paused
            }
        }
        foreground: root.paused || !root.engineReady ? Qt.darker(root.barForeground, 1.55) : root.barForeground
        tooltipText: (root.paused ? "Omapop is paused" : root.engineReady ? "Omapop: select text to act on it" : "Omapop: waiting for Hyprland")
            + "\nClick for extensions and settings, right click to "
            + (!root.service ? "pause or resume" : root.paused ? "resume" : "pause")
        onPressed: function (button) {
            if (button === Qt.LeftButton)
                root.togglePanel()
            else if (button === Qt.RightButton)
                root.togglePaused()
        }
    }
}
