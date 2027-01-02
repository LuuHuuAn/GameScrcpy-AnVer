pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import GameScrcpy.Theme
import GameScrcpy.Controls
import GameScrcpy.Icons
import GameScrcpy.App

Item {
    id: root

    property bool open: false
    property PhoneTelemetry telemetry: null
    property real maxWidth: 0
    property real maxHeight: 0
    property bool bottomEdge: false

    readonly property bool menuOpen: orderPopup.visible
    readonly property bool dedupe: AppSettings.values["display.statsDedupe"] !== false
    readonly property string rawOrder: String(AppSettings.values["display.statsOrder"] ?? "")
    readonly property var defaultOrder: [
        "fps", "battery", "latency", "temp", "cpu", "ram", "bitrate", "refresh", "net", "cpuFreq"
    ]
    readonly property var defaultHidden: ["bitrate", "refresh", "net", "cpuFreq"]
    readonly property var catalog: [
        { key: "fps", label: qsTr("Stream FPS"), icon: "gauge" },
        { key: "latency", label: qsTr("Latency"), icon: "timer" },
        { key: "cpu", label: qsTr("CPU load"), icon: "cpu" },
        { key: "cpuFreq", label: qsTr("CPU clock"), icon: "chip" },
        { key: "temp", label: qsTr("Temperature"), icon: "sun" },
        { key: "battery", label: qsTr("Battery & charge"), icon: "zap" },
        { key: "ram", label: qsTr("RAM"), icon: "sd" },
        { key: "bitrate", label: qsTr("Bitrate"), icon: "activity" },
        { key: "refresh", label: qsTr("Refresh rate"), icon: "monitor" },
        { key: "net", label: qsTr("Phone network"), icon: "wifi" }
    ]
    readonly property var orderEntries: root.parseOrder(root.rawOrder)
    readonly property var visibleMetrics: root.buildVisibleMetrics()
    readonly property var popupEntries: root.buildPopupEntries()
    readonly property real naturalWidth: Math.max(Theme.size.statsCapsuleMinWidth,
                                                  barRow.implicitWidth + 2 * Theme.size.statusPillPadding)

    signal closeRequested()
    signal popOutRequested()

    function closeMenu() {
        orderPopup.close()
    }

    function toneColor(tone: string, normalColor: color): color {
        if (tone === "danger")
            return Theme.glass.onPictureBad
        if (tone === "warning")
            return Theme.glass.onPictureWarn
        return normalColor
    }

    function catalogEntry(key: string): var {
        return root.catalog.find(item => item.key === key) ?? null
    }

    function hasValue(val: var): bool {
        if (val === undefined || val === null)
            return false
        const text = String(val)
        return text !== "" && text !== "—"
    }

    function parseOrder(raw: string): var {
        const known = root.defaultOrder
        const trimmed = raw.trim()
        if (trimmed === "")
            return known.map(key => ({ key: key, visible: !root.defaultHidden.includes(key) }))
        const parsed = []
        const seen = []
        for (const token of trimmed.split(/\s+/)) {
            if (token === "")
                continue
            const hidden = token.startsWith("-")
            const key = hidden ? token.slice(1) : token
            if (known.includes(key) && !seen.includes(key)) {
                parsed.push({ key: key, visible: !hidden })
                seen.push(key)
            }
        }
        for (const key of known) {
            if (!seen.includes(key))
                parsed.push({ key: key, visible: !root.defaultHidden.includes(key) })
        }
        return parsed
    }

    function saveOrder(entries: var) {
        const isDefault = entries.length === root.defaultOrder.length
                          && entries.every((entry, idx) => entry.key === root.defaultOrder[idx]
                                                           && entry.visible === !root.defaultHidden.includes(entry.key))
        const encoded = isDefault ? ""
                                  : entries.map(entry => (entry.visible ? entry.key : "-" + entry.key)).join(" ")
        AppSettings.setValue("display.statsOrder", encoded)
    }

    function setMetricVisible(key: string, visible: bool) {
        const next = root.orderEntries.map(entry => entry.key === key
                                                    ? ({ key: entry.key, visible: visible })
                                                    : ({ key: entry.key, visible: entry.visible }))
        root.saveOrder(next)
    }

    function moveMetric(key: string, toIndex: int) {
        const list = root.orderEntries.map(entry => ({ key: entry.key, visible: entry.visible }))
        const fromIndex = list.findIndex(entry => entry.key === key)
        if (fromIndex < 0)
            return
        const clamped = Math.max(0, Math.min(toIndex, list.length - 1))
        if (fromIndex === clamped)
            return
        const moved = list.splice(fromIndex, 1)[0]
        list.splice(clamped, 0, moved)
        root.saveOrder(list)
    }

    function resetOrder() {
        AppSettings.setValue("display.statsOrder", "")
    }

    function metricSnapshot(key: string): var {
        const snap = root.telemetry !== null ? (root.telemetry.current ?? ({})) : ({})
        const dash = "—"
        switch (key) {
        case "fps": {
            const ok = root.hasValue(snap.fpsValue)
            return {
                available: ok,
                text: ok ? qsTr("%1 fps").arg(snap.fpsValue) : qsTr("FPS %1").arg(dash),
                tip: qsTr("Stream FPS · %1").arg(snap.fpsDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        case "latency": {
            const ok = root.hasValue(snap.latencyValue)
            return {
                available: ok,
                text: ok ? qsTr("%1 ms").arg(snap.latencyValue) : qsTr("Lat %1").arg(dash),
                tip: qsTr("Latency · %1").arg(snap.latencyDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        case "bitrate": {
            const ok = root.hasValue(snap.bitrateValue)
            return {
                available: ok,
                text: ok ? qsTr("%1 Mb/s").arg(snap.bitrateValue) : qsTr("Rate %1").arg(dash),
                tip: qsTr("Bitrate · %1").arg(snap.bitrateDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        case "cpu": {
            const ok = root.hasValue(snap.cpuValue)
            return {
                available: ok,
                text: ok ? qsTr("CPU %1%").arg(snap.cpuValue) : qsTr("CPU %1").arg(dash),
                tip: qsTr("CPU load · All cores"),
                tone: String(snap.cpuTone ?? "normal"),
                charging: false
            }
        }
        case "cpuFreq": {
            const ok = root.hasValue(snap.cpuFreqValue)
            return {
                available: ok,
                text: ok ? qsTr("CPU %1 GHz").arg(snap.cpuFreqValue) : qsTr("Clk %1").arg(dash),
                tip: qsTr("CPU clock · %1").arg(snap.cpuFreqDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        case "ram": {
            const ok = root.hasValue(snap.ramValue)
            return {
                available: ok,
                text: ok ? qsTr("RAM %1%").arg(snap.ramValue) : qsTr("RAM %1").arg(dash),
                tip: qsTr("RAM · %1").arg(snap.ramDetail ?? ""),
                tone: String(snap.ramTone ?? "normal"),
                charging: false
            }
        }
        case "temp": {
            const ok = root.hasValue(snap.tempValue)
            return {
                available: ok,
                text: ok ? qsTr("%1 °C").arg(snap.tempValue) : qsTr("Temp %1").arg(dash),
                tip: qsTr("Temperature · %1").arg(snap.tempDetail ?? ""),
                tone: String(snap.tempTone ?? "normal"),
                charging: false
            }
        }
        case "battery": {
            const ok = root.hasValue(snap.batteryValue)
            return {
                available: ok,
                text: ok ? qsTr("Bat %1%").arg(snap.batteryValue) : qsTr("Bat %1").arg(dash),
                tip: qsTr("Battery & charge · %1").arg(snap.batteryDetail ?? ""),
                tone: String(snap.batteryTone ?? "normal"),
                charging: snap.batteryCharging === true
            }
        }
        case "refresh": {
            const ok = root.hasValue(snap.refreshValue)
            return {
                available: ok,
                text: ok ? qsTr("%1 Hz").arg(snap.refreshValue) : qsTr("Hz %1").arg(dash),
                tip: qsTr("Refresh rate · %1").arg(snap.refreshDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        case "net": {
            const ok = root.hasValue(snap.netValue)
            const unit = String(snap.netUnit ?? qsTr("KB/s"))
            return {
                available: ok,
                text: ok ? qsTr("%1 %2").arg(snap.netValue).arg(unit) : qsTr("Net %1").arg(dash),
                tip: qsTr("Phone network · %1").arg(snap.netDetail ?? ""),
                tone: "normal",
                charging: false
            }
        }
        }
        return { available: false, text: dash, tip: "", tone: "normal", charging: false }
    }

    function buildVisibleMetrics(): var {
        const snap = root.telemetry !== null ? (root.telemetry.current ?? ({})) : ({})
        const enabled = root.orderEntries.filter(entry => entry.visible).map(entry => entry.key)
        const mergeCpu = root.dedupe && enabled.includes("cpu") && enabled.includes("cpuFreq")
                         && root.hasValue(snap.cpuValue) && root.hasValue(snap.cpuFreqValue)
        const dropRefresh = root.dedupe && enabled.includes("fps") && enabled.includes("refresh")
                            && root.hasValue(snap.fpsValue) && root.hasValue(snap.refreshValue)
                            && String(snap.fpsValue) === String(snap.refreshValue)
        let cpuEmitted = false
        const items = []
        for (const entry of root.orderEntries) {
            if (!entry.visible)
                continue
            const key = entry.key
            if (mergeCpu && (key === "cpu" || key === "cpuFreq")) {
                if (cpuEmitted)
                    continue
                cpuEmitted = true
                items.push({
                    key: "cpu",
                    text: qsTr("CPU %1% · %2 GHz").arg(snap.cpuValue).arg(snap.cpuFreqValue),
                    tip: qsTr("CPU load & clock · All cores · %1").arg(snap.cpuFreqDetail ?? ""),
                    tone: String(snap.cpuTone ?? "normal"),
                    charging: false
                })
                continue
            }
            if (key === "refresh" && dropRefresh)
                continue
            const info = root.metricSnapshot(key)
            if (root.dedupe && !info.available)
                continue
            items.push({
                key: key,
                text: info.text,
                tip: info.tip,
                tone: info.tone,
                charging: info.charging
            })
        }
        return items
    }

    function buildPopupEntries(): var {
        const snap = root.telemetry !== null ? (root.telemetry.current ?? ({})) : ({})
        const enabled = root.orderEntries.filter(entry => entry.visible).map(entry => entry.key)
        const mergeCpu = root.dedupe && enabled.includes("cpu") && enabled.includes("cpuFreq")
                         && root.hasValue(snap.cpuValue) && root.hasValue(snap.cpuFreqValue)
        const dropRefresh = root.dedupe && enabled.includes("fps") && enabled.includes("refresh")
                            && root.hasValue(snap.fpsValue) && root.hasValue(snap.refreshValue)
                            && String(snap.fpsValue) === String(snap.refreshValue)
        let cpuFirstSeen = false
        const list = []
        for (const entry of root.orderEntries) {
            const meta = root.catalogEntry(entry.key)
            const info = root.metricSnapshot(entry.key)
            let note = ""
            if (entry.visible && mergeCpu && (entry.key === "cpu" || entry.key === "cpuFreq")) {
                if (cpuFirstSeen)
                    note = qsTr("Merged")
                cpuFirstSeen = true
            } else if (entry.visible && entry.key === "refresh" && dropRefresh) {
                note = qsTr("Same as FPS")
            } else if (entry.visible && root.dedupe && !info.available) {
                note = qsTr("Unavailable")
            }
            list.push({
                key: entry.key,
                label: meta !== null ? meta.label : entry.key,
                icon: meta !== null ? meta.icon : "activity",
                visible: entry.visible,
                preview: info.available ? info.text : "—",
                note: note
            })
        }
        return list
    }

    function showsMetric(key: string): bool {
        if (root.visibleMetrics.some(item => item.key === key))
            return true
        if (key === "cpuFreq" && root.dedupe) {
            const snap = root.telemetry !== null ? (root.telemetry.current ?? ({})) : ({})
            const enabled = root.orderEntries.filter(entry => entry.visible).map(entry => entry.key)
            return enabled.includes("cpu") && enabled.includes("cpuFreq")
                   && root.hasValue(snap.cpuValue) && root.hasValue(snap.cpuFreqValue)
        }
        return false
    }

    objectName: "deviceStatsDrawer"
    visible: root.open && root.telemetry !== null
    implicitWidth: root.maxWidth > 0 ? Math.min(root.naturalWidth, root.maxWidth) : root.naturalWidth
    implicitHeight: Theme.size.statsCapsuleHeight
    onVisibleChanged: {
        if (!root.visible && orderPopup.visible)
            orderPopup.close()
    }

    TextMetrics {
        id: logBadgeMetrics

        font: Theme.type.tinyMedium.figures
        text: root.telemetry !== null ? qsTr("REC %1").arg(root.telemetry.loggedSamples) : ""
    }

    component CapsuleIconButton: T.AbstractButton {
        id: btn

        property string iconName: ""
        property string toolTip: ""
        property bool active: false

        implicitWidth: Theme.size.statsCapsuleAction
        implicitHeight: Theme.size.statsCapsuleAction
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        Accessible.role: Accessible.Button
        Accessible.name: btn.toolTip

        background: Rectangle {
            radius: height / 2
            color: btn.active ? Theme.alpha(Theme.glass.onPictureLive, Theme.size.sparkArea)
                 : btn.down ? Theme.glass.onPictureEdge
                 : btn.hovered ? Theme.glass.chip
                 : "transparent"
        }

        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                name: btn.iconName
                size: Theme.size.iconStatus
                color: btn.active ? Theme.glass.onPictureLive
                     : btn.hovered ? Theme.glass.onPictureText
                     : Theme.alpha(Theme.glass.onPictureText, 0.72)
            }
        }

        Tooltip {
            y: root.bottomEdge ? -height - Theme.space.sm : btn.height + Theme.space.sm
            text: btn.toolTip
            wanted: btn.toolTip !== "" && btn.hovered && !btn.down
        }
    }

    Shadows {
        anchors.fill: parent
        radius: height / 2
        specs: Theme.glass.floatShadow
    }

    Frosted {
        anchors.fill: parent
        radius: height / 2
        blur: Theme.glass.statusBlur
        saturation: 1
    }

    Rectangle {
        objectName: "statsCapsuleFace"
        anchors.fill: parent
        radius: height / 2
        color: Theme.glass.statusPill
        border.width: Theme.size.stroke
        border.color: Theme.glass.onPictureEdge
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        preventStealing: true
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => event.accepted = true
    }

    Row {
        id: barRow

        x: Theme.size.statusPillPadding
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.space.xs + Theme.space.xxs

        Rectangle {
            objectName: "statsDrawerStatusDot"
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.size.statsCapsuleDot
            height: width
            radius: width / 2
            color: root.telemetry === null || !root.telemetry.online ? Theme.colors.textTertiary
                 : root.telemetry.paused ? Theme.glass.onPictureWarn
                 : Theme.glass.onPictureOk

            Tooltip {
                y: root.bottomEdge ? -height - Theme.space.sm : parent.height + Theme.space.sm
                text: root.telemetry === null || !root.telemetry.online ? qsTr("Offline")
                    : root.telemetry.paused ? qsTr("Paused") : qsTr("Live")
                detail: root.telemetry !== null && root.telemetry.foregroundApp !== ""
                        ? root.telemetry.foregroundApp
                        : (root.telemetry !== null ? root.telemetry.phoneName : "")
                wanted: statusHover.hovered
            }

            HoverHandler {
                id: statusHover
            }
        }

        Text {
            objectName: "statsDrawerLogBadge"
            anchors.verticalCenter: parent.verticalCenter
            visible: root.telemetry !== null && root.telemetry.logging
            textFormat: Text.PlainText
            text: root.telemetry !== null ? qsTr("REC %1").arg(root.telemetry.loggedSamples) : ""
            color: Theme.glass.onPictureBad
            font: Theme.type.tinyMedium.figures
        }

        Flickable {
            id: metricsFlick

            readonly property real reserved: (root.telemetry !== null && root.telemetry.logging
                                              ? logBadgeWidth + barRow.spacing : 0)
                                             + Theme.size.statsCapsuleDot + divider.width + actionsRow.implicitWidth
                                             + 3 * barRow.spacing + 2 * Theme.size.statusPillPadding
            readonly property real logBadgeWidth: root.telemetry !== null && root.telemetry.logging
                                                  ? logBadgeMetrics.advanceWidth : 0
            readonly property real maxFlickWidth: root.maxWidth > 0
                                                  ? Math.max(Theme.size.button, root.maxWidth - reserved)
                                                  : metricsRow.implicitWidth

            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(metricsRow.implicitWidth, maxFlickWidth)
            height: Theme.size.statsCapsuleHeight
            clip: true
            interactive: metricsRow.implicitWidth > width
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: metricsRow.implicitWidth
            contentHeight: height

            Row {
                id: metricsRow

                objectName: "statsCapsuleMetrics"
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.space.xs

                Text {
                    objectName: "statsCapsuleEmpty"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.visibleMetrics.length === 0
                    textFormat: Text.PlainText
                    text: root.orderEntries.some(entry => entry.visible)
                          ? (root.telemetry !== null && !root.telemetry.online ? qsTr("Offline") : qsTr("Waiting…"))
                          : qsTr("No stats shown")
                    color: Theme.alpha(Theme.glass.onPictureText, 0.72)
                    font: Theme.type.cap.font
                }

                Repeater {
                    model: root.visibleMetrics

                    delegate: Row {
                        id: metricItem

                        required property var modelData
                        required property int index
                        readonly property string metricKey: String(modelData.key ?? "")

                        objectName: "statsCapsuleMetric"
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space.xs

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: metricItem.index > 0
                            textFormat: Text.PlainText
                            text: "·"
                            color: Theme.alpha(Theme.glass.onPictureText, 0.38)
                            font: Theme.type.cap.font
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.space.xxs

                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: metricItem.modelData.charging === true
                                name: "zap"
                                size: Theme.size.iconTiny
                                color: Theme.glass.onPictureOk
                            }

                            Text {
                                objectName: "statsCapsuleMetricText"
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: String(metricItem.modelData.text ?? "")
                                color: root.toneColor(String(metricItem.modelData.tone ?? "normal"),
                                                      Theme.glass.onPictureText)
                                font: Theme.type.capMedium.figures
                            }

                            HoverHandler {
                                id: metricHover
                            }

                            Tooltip {
                                y: root.bottomEdge ? -height - Theme.space.sm : parent.height + Theme.space.sm
                                text: String(metricItem.modelData.tip ?? "")
                                wanted: metricHover.hovered
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            id: divider

            anchors.verticalCenter: parent.verticalCenter
            width: Theme.size.stroke
            height: Theme.size.statsCapsuleDividerHeight
            color: Theme.glass.onPictureEdge
        }

        Row {
            id: actionsRow

            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.space.xxs

            CapsuleIconButton {
                id: orderButton

                objectName: "statsOrderButton"
                iconName: "sliders"
                toolTip: qsTr("Stats order")
                active: orderPopup.visible
                onClicked: {
                    if (orderPopup.visible)
                        orderPopup.close()
                    else
                        orderPopup.open()
                }

                StatsOrderPopup {
                    id: orderPopup

                    x: Math.round(orderButton.width - width)
                    y: Math.round(root.bottomEdge ? -height - Theme.space.sm : orderButton.height + Theme.space.sm)
                    telemetry: root.telemetry
                    entries: root.popupEntries
                    dedupe: root.dedupe
                    onToggleMetric: (key, shown) => root.setMetricVisible(key, shown)
                    onMoveMetric: (key, toIndex) => root.moveMetric(key, toIndex)
                    onResetOrderRequested: root.resetOrder()
                    onDedupeToggled: on => AppSettings.setValue("display.statsDedupe", on)
                    onPopOutRequested: {
                        orderPopup.close()
                        root.popOutRequested()
                    }
                }
            }

            CapsuleIconButton {
                objectName: "statsDrawerPopOutButton"
                iconName: "popout"
                toolTip: qsTr("Open in window")
                onClicked: root.popOutRequested()
            }

            CapsuleIconButton {
                objectName: "statsDrawerCloseButton"
                iconName: "x"
                toolTip: qsTr("Close")
                onClicked: root.closeRequested()
            }
        }
    }
}
