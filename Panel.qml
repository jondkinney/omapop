import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as OmarchyTheme
import qs.Ui
import "Actions.js" as Actions

// Omapop's panel: the installed extensions with their switches and options,
// the extension directory, a few maintenance actions, and the settings page.
//
// A panel entry of its own, not part of the bar icon. The shell loads it and
// hands it the service, so it works the same under Omarchy's bar and under a
// replacement bar, which gives the widgets it hosts no service at all. The
// icon (BarWidget.qml) only asks the shell to show it, and says where the
// icon is so the card can hang from it.
Item {
    id: root

    // Injected by the shell's panel loader.
    property var shell: null
    property var manifest: null
    property var service: null

    readonly property string pluginId: "io.github.jondkinney.omapop"
    readonly property bool paused: service ? service.paused : false
    readonly property bool engineReady: service ? service.engineReady : false
    readonly property var extensions: service ? service.extensions : []
    readonly property string fontFamily: Style.font.family
    readonly property color secondaryText: Qt.rgba(OmarchyTheme.Color.popups.text.r, OmarchyTheme.Color.popups.text.g, OmarchyTheme.Color.popups.text.b, OmarchyTheme.Color.popups.text.a * 0.68)
    property string expandedId: ""
    property string confirmInstallId: ""
    property bool settingsOpen: false

    // Whether the panel is showing. The shell reads this to answer
    // isPluginOpen, which is what makes a toggle close an open panel.
    property bool opened: false

    // Where the card goes. The icon sends these with each request; a request
    // from anywhere else (the popup's Settings button, a key bind) has none,
    // and the card then sits centered on the bar of the focused screen.
    property string screenName: ""
    property string barPosition: "top"
    property real barThickness: Style.bar.sizeHorizontal
    // The middle of the icon along the bar, in screen pixels; below 0 for none.
    property real iconCenter: -1

    readonly property var targetScreen: {
        var screens = Quickshell.screens
        var wanted = root.screenName || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
        for (var i = 0; i < screens.length; i++)
            if (screens[i].name === wanted) return screens[i]
        return screens.length ? screens[0] : null
    }

    // The shell calls this for every summon. The payload is whatever the
    // caller sent, so nothing in it is trusted: every field is checked or
    // clamped before it is used.
    function open(payloadJson) {
        var payload = Actions.panelRequest(payloadJson, {
            position: root.shell && root.shell.barConfig ? root.shell.barConfig.position : "",
            horizontal: Style.bar.sizeHorizontal,
            vertical: Style.bar.sizeVertical
        })
        if (payload.action === "close" || (payload.action === "toggle" && root.opened)) {
            dismiss()
            return
        }
        if (payload.action === "place") {
            // An icon saying where it is, after the panel opened without one
            // (the settings command, omarchy-shell). Only the icon on the
            // panel's own screen counts, and only while there is none yet.
            if (!root.opened) {
                dismiss()
                return
            }
            if (root.iconCenter < 0 && payload.iconCenter >= 0 && root.targetScreen && payload.screen === String(root.targetScreen.name)) {
                root.screenName = payload.screen
                root.barPosition = payload.position
                root.barThickness = payload.thickness
                root.iconCenter = payload.iconCenter
            }
            return
        }
        leave.stop()
        root.screenName = payload.screen
        root.barPosition = payload.position
        root.barThickness = payload.thickness
        root.iconCenter = payload.iconCenter
        root.settingsOpen = payload.page === "settings"
        root.opened = true
        // The surface maps after this returns, and a key reaches the panel
        // only once something inside it holds the focus.
        Qt.callLater(function () {
            if (root.opened) keys.forceActiveFocus()
        })
    }

    // The shell calls this when it hides the panel, and unloads it straight
    // after: there is no time left to fade.
    function close() {
        root.opened = false
    }

    // Closing from in here (Escape, a click outside, the icon asking): fade
    // first, then tell the shell, which unloads the panel.
    function dismiss() {
        if (!root.opened && !leave.running) {
            leave.triggered()
            return
        }
        root.opened = false
        leave.restart()
    }

    Timer {
        id: leave
        interval: Style.duration(120) + 30
        onTriggered: {
            if (root.opened)
                return
            if (root.shell && typeof root.shell.hide === "function")
                root.shell.hide(root.pluginId)
        }
    }

    function openSettings() {
        root.settingsOpen = true
    }

    component RowSeparator: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.rgba(OmarchyTheme.Color.popups.text.r, OmarchyTheme.Color.popups.text.g, OmarchyTheme.Color.popups.text.b, OmarchyTheme.Color.popups.text.a * 0.12)
    }

    component SectionHeading: RowLayout {
        id: heading
        required property string title
        property int count: -1
        Layout.fillWidth: true
        Layout.topMargin: Style.spacing.xxl
        Layout.bottomMargin: Style.spacing.xs
        spacing: Style.spacing.lg

        Text {
            Layout.fillWidth: true
            text: heading.title
            textFormat: Text.PlainText
            color: OmarchyTheme.Color.popups.text
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.weight: Font.DemiBold
        }
        Rectangle {
            visible: heading.count >= 0
            implicitWidth: countLabel.implicitWidth + Style.spacing.xxl
            implicitHeight: countLabel.implicitHeight + Style.spacing.md
            radius: height / 2
            color: Qt.rgba(OmarchyTheme.Color.popups.text.r, OmarchyTheme.Color.popups.text.g, OmarchyTheme.Color.popups.text.b, OmarchyTheme.Color.popups.text.a * 0.07)
            Text {
                id: countLabel
                anchors.centerIn: parent
                text: String(heading.count)
                textFormat: Text.PlainText
                color: root.secondaryText
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
            }
        }
    }

    // The scanner's notes are lower-case clauses ("needs macOS (...)"); start a caption with one.
    function sentence(text) {
        var s = String(text || "")
        return s ? s.charAt(0).toUpperCase() + s.slice(1) : ""
    }

    onOpenedChanged: {
        if (!opened) confirmInstallId = ""
        if (!opened && settingsOpen)
            settingsPage.finishEditing()
        // Re-read on every open: the catalogue may have been refreshed in the
        // background since last time. Keeps whatever query is already typed.
        if (opened && service && !settingsOpen)
            service.searchDirectory(service.directoryQuery)
    }

    PanelWindow {
        id: panel

        // The card, in the terms the content below sizes itself by.
        readonly property int margin: Style.gapsOut
        readonly property int gap: Style.gapsOut
        readonly property int padding: Style.spacing.popupPadding
        readonly property var borderSpec: Border.surfaceSpec("popups", "border", OmarchyTheme.Color.popups.border, Math.max(1, Style.space(2)))
        readonly property real screenW: screen ? screen.width : 0
        readonly property real screenH: screen ? screen.height : 0
        readonly property bool barIsVertical: root.barPosition === "left" || root.barPosition === "right"
        readonly property real availableCardWidth: screenW > 0
            ? Math.max(120, screenW - (barIsVertical ? root.barThickness + gap + margin : margin * 2)) : 0
        readonly property real availableCardHeight: screenH > 0
            ? Math.max(120, screenH - (barIsVertical ? margin * 2 : root.barThickness + gap + margin)) : 0
        readonly property real verticalContentInset: padding * 2 + Border.top(borderSpec) + Border.bottom(borderSpec)
        readonly property int contentWidth: fittedContentWidth(Style.space(400))
        readonly property int contentHeight: fittedContentHeight(root.settingsOpen ? settingsPage.implicitHeight : content.implicitHeight, Math.round(screenH * 0.9))

        function fittedContentWidth(width) {
            var desired = Math.max(1, Number(width) || 1)
            return Math.round(Math.min(desired, availableCardWidth > 0 ? availableCardWidth : desired))
        }

        function fittedContentHeight(implicitHeight, cap) {
            var desired = Math.max(verticalContentInset, (Number(implicitHeight) || 0) + verticalContentInset)
            var most = availableCardHeight > 0 ? availableCardHeight : desired
            if (Number(cap) > 0) most = Math.min(most, Number(cap))
            return Math.round(Math.min(desired, most))
        }

        // The card's height on screen. Rows that arrive once the panel is up
        // (the catalogue loading) grow the card toward its new height rather
        // than snapping it; just after opening it snaps, while the content
        // first measures itself.
        property real drawnHeight: contentHeight
        property bool heightLive: false
        Behavior on drawnHeight {
            enabled: panel.heightLive
            NumberAnimation { duration: Style.duration(200); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
        }
        Timer {
            id: heightSettle
            interval: 60
            onTriggered: panel.heightLive = root.opened
        }

        // Hang from the icon: against the bar's inner edge, centered on the
        // icon along the bar, and kept on the screen.
        readonly property real along: root.iconCenter >= 0 ? root.iconCenter : (barIsVertical ? screenH : screenW) / 2
        readonly property point cardOrigin: {
            var x = 0, y = 0
            if (root.barPosition === "bottom") {
                x = along - contentWidth / 2
                y = screenH - root.barThickness - drawnHeight - gap
            } else if (root.barPosition === "left") {
                x = root.barThickness + gap
                y = along - drawnHeight / 2
            } else if (root.barPosition === "right") {
                x = screenW - root.barThickness - contentWidth - gap
                y = along - drawnHeight / 2
            } else {
                x = along - contentWidth / 2
                y = root.barThickness + gap
            }
            x = Math.max(margin, Math.min(x, screenW - contentWidth - margin))
            y = Math.max(margin, Math.min(y, screenH - drawnHeight - margin))
            return Qt.point(Math.round(x), Math.round(y))
        }
        // The point on the card's bar-facing edge nearest the icon; the card
        // grows out of it.
        readonly property point growOrigin: {
            var x = Math.max(0, Math.min(along - cardOrigin.x, contentWidth))
            var y = Math.max(0, Math.min(along - cardOrigin.y, drawnHeight))
            if (root.barPosition === "bottom") return Qt.point(x, drawnHeight)
            if (root.barPosition === "left") return Qt.point(0, y)
            if (root.barPosition === "right") return Qt.point(contentWidth, y)
            return Qt.point(x, 0)
        }
        // The bar's strip of the screen, left out of this window's input so a
        // click there reaches the bar: the icon closes the panel again, and
        // another icon opens its own.
        readonly property rect barStrip: {
            var t = root.barThickness
            if (root.barPosition === "bottom") return Qt.rect(0, screenH - t, screenW, t)
            if (root.barPosition === "left") return Qt.rect(0, 0, t, screenH)
            if (root.barPosition === "right") return Qt.rect(screenW - t, 0, t, screenH)
            return Qt.rect(0, 0, screenW, t)
        }

        screen: root.targetScreen
        // Stays mapped through the fade out.
        visible: root.opened || card.opacity > 0
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }

        WlrLayershell.namespace: "omapop-panel"
        WlrLayershell.layer: WlrLayer.Overlay
        // Exclusive for a moment, then on demand. Hyprland gives a surface
        // that asks on demand the keyboard only when it first maps, not when
        // one that is still fading out is reopened, and never while another
        // window holds the pointer. Exclusive covers both, but left on it
        // would take every click on every screen.
        property bool focusPrimed: false
        WlrLayershell.keyboardFocus: root.opened
            ? (focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
            : WlrKeyboardFocus.None
        onBackingWindowVisibleChanged: if (root.opened && backingWindowVisible) focusPrime.restart()
        Timer {
            id: focusPrime
            interval: 75
            onTriggered: if (root.opened) panel.focusPrimed = true
        }
        Connections {
            target: root
            function onOpenedChanged() {
                panel.heightLive = false
                panel.focusPrimed = false
                if (root.opened) {
                    heightSettle.restart()
                    if (panel.backingWindowVisible) focusPrime.restart()
                } else {
                    focusPrime.stop()
                }
            }
        }

        mask: Region {
            width: panel.screenW
            height: panel.screenH
            Region {
                x: panel.barStrip.x
                y: panel.barStrip.y
                width: panel.barStrip.width
                height: panel.barStrip.height
                intersection: Intersection.Subtract
            }
        }

        // A click anywhere but the card closes the panel. Off during the fade
        // out, so the leaving window does not take a click meant for the app
        // behind it.
        MouseArea {
            anchors.fill: parent
            enabled: root.opened
            acceptedButtons: Qt.AllButtons
            onClicked: root.dismiss()
        }

        BorderSurface {
            id: card
            x: panel.cardOrigin.x
            y: panel.cardOrigin.y
            width: panel.contentWidth
            height: panel.drawnHeight
            clip: panel.drawnHeight < panel.contentHeight - 0.5
            color: OmarchyTheme.Color.popups.background
            borderSpec: panel.borderSpec
            padding: panel.padding
            radius: Style.cornerRadius

            // Fades in as it grows out of the bar from just under full size,
            // and goes in two thirds of the time.
            property real shown: root.opened ? 1 : 0
            Behavior on shown {
                id: showing
                NumberAnimation {
                    duration: Style.duration(showing.targetValue > 0 ? 180 : 120)
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Style.easeOut
                }
            }
            opacity: shown
            transform: Scale {
                origin.x: panel.growOrigin.x
                origin.y: panel.growOrigin.y
                xScale: 0.97 + 0.03 * card.shown
                yScale: 0.97 + 0.03 * card.shown
            }

            // Clicks on the card stay on the card.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            FocusScope {
                id: keys
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.topMargin: card.contentTopInset
                anchors.leftMargin: card.contentLeftInset
                width: panel.contentWidth - card.contentLeftInset - card.contentRightInset
                height: panel.contentHeight - card.contentTopInset - card.contentBottomInset
                focus: true
                // Right-to-left languages read the card mirrored; the card
                // itself stays where the bar puts it.
                LayoutMirroring.enabled: OmarchyTheme.I18n.rightToLeft
                LayoutMirroring.childrenInherit: true
                // The settings page takes Escape first, to go back a page.
                Keys.onEscapePressed: root.dismiss()

                // Nothing scrolls the panel as a whole: the status at the top and the
                // Reload / Open folder row at the bottom stay put, and each list scrolls
                // inside its own bounded area. Both lists fill the leftover height, so a
                // long installed list can no longer push the footer off the bottom.
                ColumnLayout {
                    id: content
                    anchors.fill: parent
                    visible: !root.settingsOpen
                    spacing: Style.space(6)

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: Style.spacing.xs
                        spacing: Style.spacing.xl

                        BarIcon {
                            Layout.preferredWidth: Math.round(Style.space(24))
                            Layout.preferredHeight: Math.round(Style.space(24))
                            color: root.paused ? root.secondaryText : OmarchyTheme.Color.accent
                            paused: root.paused
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Omapop"
                            textFormat: Text.PlainText
                            color: OmarchyTheme.Color.popups.text
                            font.family: root.fontFamily
                            font.pixelSize: Math.round(Style.font.heading * 1.25)
                            font.weight: Font.DemiBold
                        }
                        Button {
                            iconText: "\u{F0493}"
                            focusable: true
                            tooltipText: "Settings"
                            Accessible.role: Accessible.Button
                            Accessible.name: "Settings"
                            enabled: !!root.service
                            onClicked: root.openSettings()
                        }
                    }

                    Toggle {
                        Layout.fillWidth: true
                        label: "Enabled"
                        description: root.paused ? "Paused. Turn on to bring back the action bar."
                            : root.engineReady ? "Select text with the mouse to show the action bar."
                            : "Connecting to Hyprland."
                        titleSize: Style.font.bodySmall
                        fontFamily: root.fontFamily
                        foreground: OmarchyTheme.Color.popups.text
                        checked: !root.paused
                        enabled: !!root.service
                        onClicked: root.service.paused = !root.service.paused
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.service && root.service.lastError !== ""
                        text: root.service ? Actions.oneLine(root.service.lastError, 300) : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: OmarchyTheme.Color.urgent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }

                    // Only the broken case earns a place up here, and it is a warning:
                    // without a runtime, JavaScript extensions silently do nothing.
                    // Which runtime is in use is diagnostics, and sits in the footer.
                    Text {
                        Layout.fillWidth: true
                        visible: !!(root.service && root.service.runtimeProbed && root.service.runtimeName === "")
                        text: "No JavaScript runtime found. Install deno (or nodejs) to run JavaScript extensions; every other kind still works."
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: OmarchyTheme.Color.urgent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }

                    SectionHeading {
                        title: "Installed extensions"
                        count: root.extensions.length
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: root.extensions.length === 0
                        text: "Nothing installed yet. Pick one from Available extensions below, or select a #popclip snippet anywhere and click Install."
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: root.secondaryText
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }

                    ListView {
                        id: installedList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: Math.min(contentHeight, Math.round(panel.screenH * 0.40))
                        Layout.minimumHeight: count ? Math.round(Style.space(64)) : 0
                        visible: count > 0
                        clip: true
                        spacing: Style.spacing.sm
                        boundsBehavior: Flickable.StopAtBounds
                        reuseItems: true
                        interactive: contentHeight > height
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                        model: root.extensions
                        delegate: ColumnLayout {
                            id: extRow
                            required property var modelData
                            required property int index
                            width: installedList.width
                            height: implicitHeight
                            spacing: Style.spacing.sm

                            RowLayout {
                                id: extensionHeader
                                Layout.fillWidth: true
                                spacing: Style.spacing.md

                                ActionIcon {
                                    id: extensionIcon
                                    Layout.alignment: Qt.AlignVCenter
                                    size: Math.round(Style.space(20))
                                    spec: modelData.icon || ""
                                    filePath: modelData.iconPath || ""
                                    fallbackText: modelData.name || ""
                                    color: modelData.error ? OmarchyTheme.Color.urgent : OmarchyTheme.Color.popups.text
                                    background: OmarchyTheme.Color.popups.background
                                    fontFamily: root.fontFamily
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Style.spacing.xxs
                                    Text {
                                        Layout.fillWidth: true
                                        text: Actions.oneLine(modelData.name || modelData.identifier || "?", 200)
                                        textFormat: Text.PlainText
                                        wrapMode: Text.WordWrap
                                        // Unusable here (every action needs macOS): present, but dimmed.
                                        color: modelData.usable === false ? root.secondaryText : OmarchyTheme.Color.popups.text
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.body
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        visible: text !== ""
                                        text: {
                                            if (modelData.error)
                                                return "Error: " + Actions.oneLine(modelData.error, 400)
                                            var note = root.sentence(modelData.platformNote)
                                            if (modelData.usable === false)
                                                return Actions.oneLine(note || "Cannot run here", 400)
                                            var description = modelData.description || (modelData.source === "bundled" ? "Bundled example" : "")
                                            if (modelData.trustStatus === "manual")
                                                description = "Local extension: outside the reviewed catalog. Enable only after reviewing its code. " + description
                                            return Actions.oneLine(note ? (description ? description + " " : "") + note + "." : description, 400)
                                        }
                                        textFormat: Text.PlainText
                                        wrapMode: Text.WordWrap
                                        color: modelData.error ? OmarchyTheme.Color.urgent : root.secondaryText
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.caption
                                    }
                                }

                                PanelActionButton {
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: true
                                    iconText: root.expandedId === modelData.identifier ? "\u{F0143}" : "\u{F0493}"
                                    tooltipText: "Settings"
                                    onClicked: root.expandedId = root.expandedId === modelData.identifier ? "" : modelData.identifier
                                }

                                ToggleSwitch {
                                    Layout.alignment: Qt.AlignVCenter
                                    interactive: !modelData.error && modelData.usable !== false
                                    checked: !!modelData.enabled
                                    onToggled: if (root.service) root.service.setExtensionEnabled(modelData.identifier, !modelData.enabled)
                                }
                            }

                            // The options belong to this delegate and scroll with its row.
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: extensionIcon.width + extensionHeader.spacing
                                visible: root.expandedId === extRow.modelData.identifier
                                spacing: Style.spacing.sm

                                Dropdown {
                                    Layout.fillWidth: true
                                    label: "Command key"
                                    options: [{ value: "inherit", label: "Use global setting" }, { value: "ctrl", label: "Ctrl" }, { value: "super", label: "Super" }]
                                    value: extRow.modelData.commandKey || "inherit"
                                    onChanged: function (next) {
                                        if (root.service) root.service.setExtensionCommandKey(extRow.modelData.identifier, next)
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Inherit uses Omapop's global setting."
                                          + (extRow.modelData.recommendedCommandKey === "ctrl" ? " This extension uses ordinary app shortcuts; Ctrl is recommended." : "")
                                    textFormat: Text.PlainText
                                    wrapMode: Text.WordWrap
                                    color: root.secondaryText
                                    font.family: root.fontFamily
                                    font.pixelSize: Style.font.caption
                                }

                                Repeater {
                                    model: root.expandedId === extRow.modelData.identifier ? (extRow.modelData.options || []) : []
                                    delegate: ColumnLayout {
                                        required property var modelData
                                        readonly property var ext: extRow.modelData
                                        readonly property var currentValue: ext && ext.optionValues && ext.optionValues[modelData.identifier] !== undefined
                                            ? ext.optionValues[modelData.identifier] : modelData.defaultValue
                                        Layout.fillWidth: true
                                        visible: !modelData.hidden
                                        spacing: Style.spacing.xxs

                                        Text {
                                            Layout.fillWidth: true
                                            text: Actions.oneLine(modelData.label || modelData.identifier || "", 200)
                                            textFormat: Text.PlainText
                                            wrapMode: Text.WordWrap
                                            color: OmarchyTheme.Color.popups.text
                                            font.family: root.fontFamily
                                            font.pixelSize: modelData.type === "heading" ? Style.font.subtitle : Style.font.bodySmall
                                            font.bold: modelData.type === "heading"
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            visible: (modelData.description || "") !== ""
                                            text: Actions.oneLine(modelData.description || "", 400)
                                            textFormat: Text.PlainText
                                            wrapMode: Text.WordWrap
                        color: root.secondaryText
                                            font.family: root.fontFamily
                                            font.pixelSize: Style.font.caption
                                        }

                                        ToggleSwitch {
                                            visible: modelData.type === "boolean"
                                            checked: currentValue === true || currentValue === "1" || currentValue === "true"
                                            onToggled: if (root.service) root.service.setExtensionOption(ext.identifier, modelData.identifier, !checked)
                                        }

                                        Dropdown {
                                            Layout.fillWidth: true
                                            visible: modelData.type === "multiple"
                                            showLabel: false
                                            options: {
                                                var list = []
                                                var values = modelData.values || []
                                                var labels = modelData.valueLabels || []
                                                if (modelData.allowNone)
                                                    list.push({ value: "", label: "None" })
                                                for (var i = 0; i < values.length; i++)
                                                    list.push({ value: values[i], label: labels[i] || values[i] })
                                                return list
                                            }
                                            value: String(currentValue === undefined || currentValue === null ? "" : currentValue)
                                            onChanged: function (v) { if (root.service) root.service.setExtensionOption(ext.identifier, modelData.identifier, v) }
                                        }

                                        TextField {
                                            Layout.fillWidth: true
                                            visible: modelData.type === "string" || modelData.type === "secret" || modelData.type === "password"
                                            password: modelData.type === "secret" || modelData.type === "password"
                                            text: String(currentValue === undefined || currentValue === null ? "" : currentValue)
                                            placeholderText: modelData.type === "secret" ? "Secret" : ""
                                            onEditingFinished: if (root.service && text !== String(currentValue === undefined ? "" : currentValue)) root.service.setExtensionOption(ext.identifier, modelData.identifier, text)
                                        }
                                    }
                                }
                            }

                            RowSeparator { visible: extRow.index < installedList.count - 1 }
                        }
                    }

                    // Browse and install published extensions. The service shells out
                    // to bin/omapop-directory.py; this only renders what comes back.
                    SectionHeading {
                        title: "Available extensions"
                        count: root.service ? root.service.directoryTotal : -1
                    }

                    Timer {
                        id: searchDebounce
                        interval: 250
                        onTriggered: if (root.service) root.service.searchDirectory(searchField.text)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Style.spacing.md
                        TextField {
                            id: searchField
                            Layout.fillWidth: true
                            placeholderText: "Search extensions"
                            onTextChanged: searchDebounce.restart()
                        }
                        Button {
                            text: "Update"
                            tooltipText: "Re-fetch the catalogue from the directory"
                            onClicked: if (root.service) root.service.refreshDirectory(0)
                        }
                        PanelActionButton {
                            iconText: "\u{F03CC}"
                            tooltipText: "Open the extension directory in a browser"
                            onClicked: if (root.service) root.service.openDirectoryPage("https://www.popclip.app/extensions/")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Style.spacing.md
                        visible: statusText.text !== "" || macToggle.visible

                        Text {
                            id: statusText
                            Layout.fillWidth: true
                            text: {
                                if (!root.service)
                                    return ""
                                if (root.service.directoryStatus !== "")
                                    return root.service.directoryStatus
                                if (root.service.directoryBusy)
                                    return "Loading catalogue\u2026"
                                if (root.service.directoryTotal > 0) {
                                    var s = root.service.directoryResults.length + " shown"
                                    if (root.service.directoryShowMac)
                                        s += " \u00b7 unapproved included"
                                    else if (root.service.directoryHidden > 0)
                                        s += " \u00b7 " + root.service.directoryHidden + " unapproved hidden"
                                    if (root.service.directoryClassifying)
                                        s += " \u00b7 checking which need macOS\u2026"
                                    return s
                                }
                                return ""
                            }
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                        color: root.secondaryText
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                        }

                        // Extensions whose every action is AppleScript or a macOS
                        // Service are left out; this shows them, marked, for the curious.
                        Button {
                            id: macToggle
                            Layout.alignment: Qt.AlignVCenter
                            visible: !!(root.service && (root.service.directoryShowMac || root.service.directoryHidden > 0))
                            text: root.service && root.service.directoryShowMac ? "Hide unapproved" : "Show unapproved"
                            tooltipText: "Only reviewed versions can be installed from the directory"
                            onClicked: if (root.service) root.service.setDirectoryShowMac(!root.service.directoryShowMac)
                        }
                    }

                    // A ListView, not a Repeater: the catalogue is ~270 rows and only the
                    // visible handful should exist. It scrolls inside its own bounded
                    // height so the panel does not grow without limit.
                    ListView {
                        id: dirList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: Math.min(contentHeight, Math.round(panel.screenH * 0.34))
                        Layout.minimumHeight: count ? Math.round(Style.space(64)) : 0
                        visible: count > 0
                        clip: true
                        model: root.service ? root.service.directoryResults : []
                        spacing: Style.spacing.sm
                        boundsBehavior: Flickable.StopAtBounds
                        reuseItems: true
                        // Only take the wheel when there is something to scroll,
                        // so the panel behind it stays scrollable on short screens.
                        interactive: contentHeight > height
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: ColumnLayout {
                            id: dirRow
                            required property var modelData
                            required property int index
                            readonly property bool installing: !!(root.service && root.service.directoryInstalling[modelData.shortcode])
                            width: dirList.width
                            height: implicitHeight
                            spacing: Style.spacing.sm

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Style.spacing.md

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: Style.spacing.xxs
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name
                                        textFormat: Text.PlainText
                                        wrapMode: Text.WordWrap
                                        color: modelData.needsMac ? root.secondaryText : OmarchyTheme.Color.popups.text
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.body
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        visible: text !== ""
                                        text: (modelData.approved ? (modelData.isPort ? "Omapop Linux port v" : "Reviewed v") + modelData.version + ". " : "Not approved for installation. ")
                                              + (modelData.needsMac ? "Needs macOS. " : "") + modelData.description
                                        textFormat: Text.PlainText
                                        wrapMode: Text.WordWrap
                        color: root.secondaryText
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.caption
                                    }
                                }

                                PanelActionButton {
                                    Layout.alignment: Qt.AlignVCenter
                                    visible: modelData.page !== ""
                                    iconText: "\u{F03CC}"
                                    tooltipText: "Open this extension's page on popclip.app"
                                    onClicked: if (root.service) root.service.openDirectoryPage(modelData.page)
                                }

                                Button {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: dirRow.installing ? "\u2026" : root.confirmInstallId === modelData.shortcode ? "Confirm install" : "Install"
                                    enabled: !dirRow.installing && modelData.approved && !!(root.service && root.service.extensionDownloads)
                                    tooltipText: root.service && !root.service.extensionDownloads ? "Enable extension downloads in Settings"
                                                 : "Download this reviewed version. Enable it separately after installation."
                                    onClicked: {
                                        if (root.confirmInstallId !== modelData.shortcode) {
                                            root.confirmInstallId = modelData.shortcode
                                            return
                                        }
                                        root.confirmInstallId = ""
                                        if (root.service) root.service.installFromDirectory(modelData.shortcode)
                                    }
                                }
                                PanelActionButton {
                                    visible: root.confirmInstallId === modelData.shortcode
                                    iconText: "\u{F0156}"
                                    tooltipText: "Cancel installation"
                                    onClicked: root.confirmInstallId = ""
                                }
                            }

                            RowSeparator { visible: dirRow.index < dirList.count - 1 }
                        }
                    }

                    // Flow, not RowLayout: a narrow panel wraps the buttons onto a
                    // second line instead of clipping the last label.
                    Flow {
                        Layout.fillWidth: true
                        Layout.topMargin: Style.spacing.sm
                        spacing: Style.spacing.md
                        Button {
                            text: "Reload"
                            tooltipText: "Rescan the extensions folder"
                            onClicked: if (root.service) root.service.rescanExtensions()
                        }
                        Button {
                            text: "Open folder"
                            tooltipText: "Open ~/.config/omapop/extensions"
                            onClicked: if (root.service) root.service.openExtensionsFolder()
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: !!(root.service && root.service.runtimeName)
                        text: root.service ? "JavaScript extensions run under " + root.service.runtimeName + "." : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: Qt.darker(OmarchyTheme.Color.popups.text, 1.6)
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }
                }

                Settings {
                    id: settingsPage
                    anchors.fill: parent
                    visible: root.settingsOpen
                    service: root.service
                    onBackRequested: {
                        root.settingsOpen = false
                        // Off the hidden page's Back button, so Tab starts
                        // from the list that is showing.
                        content.forceActiveFocus()
                        if (root.service) root.service.searchDirectory(root.service.directoryQuery)
                    }
                }
            }
        }
    }

    // The window above spans one screen, and the compositor tests a click
    // against the screen it lands on, so it never sees a click on another
    // monitor. Each other screen gets a clear window whose only job is to
    // catch that click. They take no keyboard focus, and exist only while the
    // panel is open.
    Variants {
        model: root.opened ? Quickshell.screens : []

        delegate: Component {
            PanelWindow {
                required property var modelData

                screen: modelData
                visible: root.opened && !!panel.screen && modelData.name !== panel.screen.name
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; bottom: true; left: true; right: true }

                WlrLayershell.namespace: "omapop-panel-dismiss"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onPressed: root.dismiss()
                }
            }
        }
    }
}
