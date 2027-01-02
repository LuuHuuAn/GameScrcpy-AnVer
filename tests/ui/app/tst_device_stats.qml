import QtQuick
import QtTest
import GameScrcpy.Theme
import GameScrcpy.Controls
import GameScrcpy.App

Item {
    id: root

    width: 1200
    height: 700

    Component {
        id: telemetryComponent

        PhoneTelemetry {}
    }

    TestCase {
        id: test

        name: "DeviceStatsCapsule"
        when: windowShown

        property var drawer: null
        property var telemetry: null
        property var capsule: null

        function init() {
            failOnWarning(/.?/)
            AppSettings.values = ({})
            test.telemetry = telemetryComponent.createObject(root)
            verify(test.telemetry !== null)

            const component = Qt.createComponent(Qt.resolvedUrl("../../../src/app/qml/DeviceStatsDrawer.qml"))
            compare(component.status, Component.Ready, component.errorString())
            test.drawer = component.createObject(root, {
                open: true,
                telemetry: test.telemetry,
                maxWidth: 1120,
                x: Theme.space.lg,
                y: Theme.space.sm
            })
            verify(test.drawer !== null)
            tryVerify(() => test.drawer.visible)

            const statusComponent = Qt.createComponent(Qt.resolvedUrl("../../../src/ui/controls/StatusCapsule.qml"))
            compare(statusComponent.status, Component.Ready, statusComponent.errorString())
            test.capsule = statusComponent.createObject(root, {
                framesPerSecond: 60,
                latencyMs: 14,
                transport: "USB",
                profileName: "Default"
            })
            verify(test.capsule !== null)
        }

        function cleanup() {
            if (test.capsule !== null) {
                test.capsule.destroy()
                test.capsule = null
            }
            if (test.drawer !== null) {
                test.drawer.closeMenu()
                test.drawer.destroy()
                test.drawer = null
            }
            if (test.telemetry !== null) {
                test.telemetry.destroy()
                test.telemetry = null
            }
            AppSettings.values = ({})
        }

        function collect(item, name, found) {
            if (item.objectName === name)
                found.push(item)
            for (let i = 0; i < item.children.length; ++i)
                collect(item.children[i], name, found)
            return found
        }

        function metricItems() {
            return collect(test.drawer, "statsCapsuleMetric", [])
        }

        function metricKeys() {
            return metricItems().map(item => item.metricKey)
        }

        function test_R12_rendersAsSingleHorizontalTopCapsuleAndDeduplicatesOverlaps() {
            compare(test.drawer.height, Theme.size.statsCapsuleHeight)
            compare(metricKeys(), ["fps", "battery", "latency", "temp", "cpu", "ram"])

            AppSettings.setValue("display.statsOrder", "fps latency cpu cpuFreq temp battery ram bitrate refresh net")
            const keys = metricKeys()
            verify(keys.includes("fps"))
            verify(keys.includes("cpu"))
            verify(!keys.includes("cpuFreq"))
            verify(keys.includes("refresh"))

            const items = metricItems()
            verify(items.length >= 2)
            const baseY = items[0].mapToItem(test.drawer, 0, items[0].height / 2).y
            for (let i = 1; i < items.length; ++i) {
                const centerY = items[i].mapToItem(test.drawer, 0, items[i].height / 2).y
                fuzzyCompare(centerY, baseY, 1.0)
            }

            const sameRefresh = Object.assign({}, test.telemetry.current, { refreshValue: "60", netValue: "—" })
            test.telemetry.current = sameRefresh
            const dedupedKeys = metricKeys()
            verify(!dedupedKeys.includes("refresh"))
            verify(!dedupedKeys.includes("net"))

            AppSettings.setValue("display.statsDedupe", false)
            const rawKeys = metricKeys()
            verify(rawKeys.includes("cpu"))
            verify(rawKeys.includes("cpuFreq"))
            verify(rawKeys.includes("refresh"))
            verify(rawKeys.includes("net"))
        }

        function test_R12_statsOrderTogglesVisibilityReordersManuallyAndResets() {
            const orderButton = findChild(test.drawer, "statsOrderButton")
            verify(orderButton !== null)
            mouseClick(orderButton)

            const popup = findChild(test.drawer, "statsOrderPopup")
            verify(popup !== null)
            tryVerify(() => popup.opened)

            const rows = collect(popup.contentItem, "statsOrderRow", [])
            compare(rows.length, 10)
            compare(rows[0].metricKey, "fps")
            compare(rows[1].metricKey, "battery")

            const upBtn = findChild(rows[1], "statsOrderUpButton")
            verify(upBtn !== null)
            compare(upBtn.tone, "secondary")
            mouseClick(upBtn)
            tryCompare(test.drawer, "rawOrder", "battery fps latency temp cpu ram -bitrate -refresh -net -cpuFreq")
            compare(popup.movedKey, "battery")
            compare(metricKeys()[0], "battery")
            compare(metricKeys()[1], "fps")

            const downBtn = findChild(rows[0], "statsOrderDownButton")
            verify(downBtn !== null)
            compare(downBtn.tone, "secondary")
            mouseClick(downBtn)
            tryCompare(test.drawer, "rawOrder", "fps battery latency temp cpu ram -bitrate -refresh -net -cpuFreq")

            const toggle = findChild(rows[0], "statsOrderToggle")
            verify(toggle !== null)
            mouseClick(toggle)
            verify(!metricKeys().includes("fps"))

            const resetBtn = findChild(popup.contentItem, "statsOrderResetButton")
            verify(resetBtn !== null)
            mouseClick(resetBtn)
            compare(test.drawer.rawOrder, "")
            verify(metricKeys().includes("fps"))
            compare(metricKeys()[0], "fps")
            compare(metricKeys()[1], "battery")
        }

        function test_R12_bottomEdgeDrawerOpensStatsOrderPopupAboveCapsule() {
            test.drawer.bottomEdge = true
            test.drawer.y = root.height - test.drawer.height - Theme.size.statusCapsuleBottom
            const orderButton = findChild(test.drawer, "statsOrderButton")
            verify(orderButton !== null)
            mouseClick(orderButton)

            const popup = findChild(test.drawer, "statsOrderPopup")
            verify(popup !== null)
            tryVerify(() => popup.opened)
            verify(popup.y < 0)
            test.drawer.closeMenu()
        }

        function test_R12_statusCapsuleHideRatesSuppressesDuplicateFpsAndLatency() {
            compare(test.capsule.rateText, "60 fps · 14 ms")
            test.capsule.hideRates = true
            compare(test.capsule.rateText, "")
            verify(test.capsule.summary.indexOf("USB") >= 0)
        }
    }
}
