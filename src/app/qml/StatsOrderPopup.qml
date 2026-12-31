pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import GameScrcpy.Theme
import GameScrcpy.Controls
import GameScrcpy.Icons
import GameScrcpy.App

T.Popup {
    id: popup

    property PhoneTelemetry telemetry: null
    property var entries: []
    property bool dedupe: true
    property string draggedKey: ""

    readonly property PopupFollower follower: PopupFollower {
        target: popup
        dismissible: true
        pressOutside: PopupFollower.Closes
    }
    readonly property real roomWidth: T.Overlay.overlay
                                     ? Math.max(Theme.size.statsDrawerMinWidth,
                                                T.Overlay.overlay.width - 2 * Theme.space.sm)
                                     : Theme.size.statsOrderWidth
    readonly property real maxPopupHeight: T.Overlay.overlay
                                           ? Math.max(Theme.size.statsDrawerMinHeight,
                                                      Math.min(Theme.size.statsOrderMaxHeight,
                                                               T.Overlay.overlay.height - 2 * Theme.space.xxl))
                                           : Theme.size.statsOrderMaxHeight

    signal toggleMetric(string key, bool shown)
    signal moveMetric(string key, int toIndex)
    signal resetOrderRequested()
    signal dedupeToggled(bool enabled)
    signal popOutRequested()

    function labelOf(key: string): string {
        const found = popup.entries.find(entry => entry.key === key) ?? null
        return found !== null ? String(found.label) : key
    }

    function iconOf(key: string): string {
        const found = popup.entries.find(entry => entry.key === key) ?? null
        return found !== null ? String(found.icon) : "activity"
    }

    objectName: "statsOrderPopup"
    width: Math.min(Theme.size.statsOrderWidth, popup.roomWidth)
    implicitWidth: Theme.size.statsOrderWidth
    implicitHeight: Math.min(popup.maxPopupHeight, implicitContentHeight + topPadding + bottomPadding)
    padding: Theme.space.md
    margins: Theme.space.sm
    focus: true
    modal: !popup.follower.passesInput
    dim: false
    closePolicy: T.Popup.CloseOnEscape
    onClosed: popup.draggedKey = ""

    enter: Transition {
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                from: 0
                to: 1
                duration: Theme.motion.snappy
            }
            NumberAnimation {
                property: "scale"
                from: Theme.motion.dialogScale
                to: 1
                duration: Theme.motion.bouncy
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.motion.spring
            }
        }
    }

    exit: Transition {
        ParallelAnimation {
            NumberAnimation {
                property: "opacity"
                to: 0
                duration: Theme.motion.fast
            }
            NumberAnimation {
                property: "scale"
                to: Theme.motion.dialogScale
                duration: Theme.motion.fast
            }
        }
    }

    background: PopupSurface {
        radius: Theme.radius.lg
    }

    contentItem: ColumnLayout {
        id: rootCol

        spacing: Theme.space.sm

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space.xs

            Text {
                objectName: "statsOrderTitle"
                textFormat: Text.PlainText
                text: qsTr("Stats order")
                color: Theme.colors.textPrimary
                font: Theme.type.head.font
                elide: Text.ElideRight
            }

            StatusPill {
                text: popup.telemetry === null || !popup.telemetry.online ? qsTr("Offline")
                      : popup.telemetry.paused ? qsTr("Paused") : qsTr("Live")
                tone: popup.telemetry === null || !popup.telemetry.online ? "idle"
                      : popup.telemetry.paused ? "warn" : "ok"
            }

            Item {
                Layout.fillWidth: true
            }

            Button {
                objectName: "statsOrderResetButton"
                tiny: true
                tone: "ghost"
                iconName: "reset"
                text: qsTr("Default")
                onClicked: popup.resetOrderRequested()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space.sm

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.space.xxs

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: qsTr("Filter duplicate stats")
                    color: Theme.colors.textPrimary
                    font: Theme.type.small.font
                    elide: Text.ElideRight
                }

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: qsTr("Hide unavailable items and avoid duplicate overlays")
                    color: Theme.colors.textTertiary
                    font: Theme.type.tiny.font
                    wrapMode: Text.Wrap
                }
            }

            Switch {
                objectName: "statsDedupeSwitch"
                checked: popup.dedupe
                onToggled: on => popup.dedupeToggled(on)
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.size.stroke
            color: Theme.glass.divider
        }

        Flickable {
            id: listFlick

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: listCol.implicitHeight
            clip: true
            contentWidth: width
            contentHeight: listCol.implicitHeight
            interactive: contentHeight > height && popup.draggedKey === ""
            boundsBehavior: Flickable.StopAtBounds

            T.ScrollBar.vertical: ScrollBar {}

            Column {
                id: listCol

                width: listFlick.width
                spacing: Theme.space.xxs

                Repeater {
                    model: popup.entries

                    delegate: Rectangle {
                        id: row

                        required property var modelData
                        required property int index
                        readonly property string metricKey: String(modelData.key ?? "")
                        readonly property bool shown: modelData.visible === true

                        objectName: "statsOrderRow"
                        width: listCol.width
                        height: Theme.size.statsOrderRowHeight
                        radius: Theme.radius.sm
                        color: dropArea.containsDrag ? Theme.colors.accentSubtle
                             : rowHover.hovered ? Theme.glass.cardHover
                             : Theme.glass.card
                        border.width: dropArea.containsDrag ? Theme.size.strokeBold : Theme.size.stroke
                        border.color: dropArea.containsDrag ? Theme.colors.accentLine : Theme.colors.strokeSubtle
                        opacity: popup.draggedKey === row.metricKey ? Theme.disabledOpacity : 1

                        HoverHandler {
                            id: rowHover
                        }

                        DropArea {
                            id: dropArea

                            anchors.fill: parent
                            keys: ["gs-stats-row"]
                            onDropped: drop => {
                                drop.accept()
                                popup.moveMetric(popup.draggedKey, row.index)
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.space.xs
                            anchors.rightMargin: Theme.space.xs
                            spacing: Theme.space.xs

                            Item {
                                id: gripHandle

                                Layout.preferredWidth: Theme.size.buttonTiny
                                Layout.preferredHeight: Theme.size.buttonTiny

                                Icon {
                                    anchors.centerIn: parent
                                    name: "grip"
                                    size: Theme.size.iconStatus
                                    color: Theme.colors.textTertiary
                                }

                                DragHandler {
                                    target: ghost
                                    cursorShape: Qt.ClosedHandCursor
                                    onActiveChanged: {
                                        if (active) {
                                            const pos = row.mapToItem(ghost.parent, 0, 0)
                                            ghost.x = pos.x
                                            ghost.y = pos.y
                                            ghost.key = row.metricKey
                                            popup.draggedKey = row.metricKey
                                        } else {
                                            ghost.Drag.drop()
                                            popup.draggedKey = ""
                                        }
                                    }
                                }
                            }

                            Icon {
                                name: String(row.modelData.icon ?? "activity")
                                size: Theme.size.iconStatus
                                color: row.shown ? Theme.colors.textSecondary : Theme.colors.textDisabled
                            }

                            Text {
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(row.modelData.label ?? "")
                                color: row.shown ? Theme.colors.textPrimary : Theme.colors.textTertiary
                                font: Theme.type.small.font
                                elide: Text.ElideRight
                            }

                            Text {
                                visible: text !== ""
                                textFormat: Text.PlainText
                                text: String(row.modelData.note ?? "") !== ""
                                      ? String(row.modelData.note ?? "")
                                      : String(row.modelData.preview ?? "")
                                color: String(row.modelData.note ?? "") !== ""
                                       ? Theme.colors.warningText
                                       : Theme.colors.textTertiary
                                font: Theme.type.tinyMedium.figures
                            }

                            Button {
                                objectName: "statsOrderUpButton"
                                tiny: true
                                tone: "ghost"
                                iconName: "cu"
                                enabled: row.index > 0
                                description: qsTr("Move up")
                                toolTip: qsTr("Move up")
                                onClicked: popup.moveMetric(row.metricKey, row.index - 1)
                            }

                            Button {
                                objectName: "statsOrderDownButton"
                                tiny: true
                                tone: "ghost"
                                iconName: "cd"
                                enabled: row.index < popup.entries.length - 1
                                description: qsTr("Move down")
                                toolTip: qsTr("Move down")
                                onClicked: popup.moveMetric(row.metricKey, row.index + 1)
                            }

                            Switch {
                                objectName: "statsOrderToggle"
                                checked: row.shown
                                onToggled: on => popup.toggleMetric(row.metricKey, on)
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: ghost

                property string key: ""

                visible: popup.draggedKey !== ""
                width: listFlick.width
                height: Theme.size.statsOrderRowHeight
                radius: Theme.radius.sm
                color: Theme.glass.thick
                border.width: Theme.size.strokeBold
                border.color: Theme.colors.accent
                Drag.active: popup.draggedKey !== ""
                Drag.keys: ["gs-stats-row"]
                Drag.hotSpot.x: width / 2
                Drag.hotSpot.y: height / 2

                Shadows {
                    z: -1
                    anchors.fill: parent
                    radius: ghost.radius
                    specs: Theme.glass.floatShadow
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.space.sm
                    anchors.rightMargin: Theme.space.sm
                    spacing: Theme.space.xs

                    Icon {
                        name: popup.iconOf(ghost.key)
                        size: Theme.size.iconStatus
                        color: Theme.colors.accentText
                    }

                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: popup.labelOf(ghost.key)
                        color: Theme.colors.textPrimary
                        font: Theme.type.smallMedium.font
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.size.stroke
            color: Theme.glass.divider
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space.xs

            Button {
                objectName: "statsDrawerLogButton"
                Layout.fillWidth: true
                tiny: true
                tone: popup.telemetry !== null && popup.telemetry.logging ? "danger" : "secondary"
                iconName: popup.telemetry !== null && popup.telemetry.logging ? "stop" : "record"
                text: popup.telemetry !== null && popup.telemetry.logging ? qsTr("Stop log") : qsTr("Start log")
                onClicked: if (popup.telemetry !== null) popup.telemetry.toggleLogging()
            }

            Button {
                objectName: "statsDrawerPauseButton"
                tiny: true
                selected: popup.telemetry !== null && popup.telemetry.paused
                iconName: popup.telemetry !== null && popup.telemetry.paused ? "play" : "pause"
                toolTip: popup.telemetry !== null && popup.telemetry.paused ? qsTr("Resume") : qsTr("Pause")
                onClicked: if (popup.telemetry !== null) popup.telemetry.togglePaused()
            }

            Button {
                objectName: "statsDrawerClearButton"
                tiny: true
                tone: "ghost"
                iconName: "trash"
                toolTip: qsTr("Clear")
                onClicked: if (popup.telemetry !== null) popup.telemetry.clearHistory()
            }

            Button {
                objectName: "statsDrawerFolderButton"
                tiny: true
                tone: "ghost"
                iconName: "folder"
                toolTip: qsTr("Open log folder")
                onClicked: if (popup.telemetry !== null) popup.telemetry.openLogFolder()
            }

            Button {
                objectName: "statsOrderPopOutButton"
                tiny: true
                tone: "ghost"
                iconName: "popout"
                toolTip: qsTr("Open in window")
                onClicked: popup.popOutRequested()
            }
        }

        Text {
            Layout.fillWidth: true
            visible: popup.telemetry !== null
                     && (popup.telemetry.logging || popup.telemetry.logFilePath !== ""
                         || popup.telemetry.logError !== "")
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            color: popup.telemetry !== null && popup.telemetry.logError !== ""
                   ? Theme.colors.dangerText : Theme.colors.textTertiary
            font: Theme.type.tiny.figures
            text: popup.telemetry === null ? ""
                  : popup.telemetry.logError !== "" ? popup.telemetry.logError
                  : popup.telemetry.logging
                    ? qsTr("Recording CSV (%1 rows): %2").arg(popup.telemetry.loggedSamples).arg(popup.telemetry.logFilePath)
                    : qsTr("Saved CSV (%1 rows): %2").arg(popup.telemetry.loggedSamples).arg(popup.telemetry.logFilePath)
        }
    }
}
