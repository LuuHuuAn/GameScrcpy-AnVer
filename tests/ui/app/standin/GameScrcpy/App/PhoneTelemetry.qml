import QtQuick

QtObject {
    property string serial: "ABC"
    property string phoneName: "Pixel 9"
    property string foregroundApp: "com.example.game"
    property bool foregroundGame: true
    property bool online: true
    property bool hasTelemetry: true
    property bool paused: false
    property bool alwaysOnTop: false
    property bool logging: false
    property string logFilePath: ""
    property string logDirectory: ""
    property int loggedSamples: 0
    property string logError: ""
    property int sampleCount: 1
    property var current: ({
        fpsValue: "60",
        fpsDetail: "Stream frame rate",
        bitrateValue: "12.5",
        bitrateDetail: "Video stream",
        latencyValue: "14",
        latencyDetail: "Enc 6.0 · Dec 3.0",
        cpuValue: "42",
        cpuTone: "normal",
        cpuFreqValue: "2.80",
        cpuFreqDetail: "Avg 1.75 GHz",
        ramValue: "50",
        ramDetail: "6.0 / 12.0 GB",
        ramTone: "normal",
        batteryValue: "84",
        batteryTone: "normal",
        batteryCharging: true,
        batteryDetail: "Charging · 4.8 W",
        tempValue: "36.5",
        tempTone: "normal",
        tempDetail: "Bat 36.5 °C",
        refreshValue: "120",
        refreshDetail: "Peak 120 Hz",
        netValue: "512",
        netUnit: "KB/s",
        netDetail: "↓ 400 KB/s · ↑ 112 KB/s"
    })
    property var fpsSeries: []
    property var bitrateSeries: []
    property var latencySeries: []
    property var cpuSeries: []
    property var cpuFreqSeries: []
    property var ramSeries: []
    property var batterySeries: []
    property var tempSeries: []
    property var refreshSeries: []
    property var netSeries: []

    property int pauseCalls: 0
    property int logCalls: 0
    property int clearCalls: 0
    property int folderCalls: 0

    function togglePaused() {
        paused = !paused
        pauseCalls += 1
    }

    function setPaused(on) {
        paused = on
    }

    function setAlwaysOnTop(on) {
        alwaysOnTop = on
    }

    function startLogging(directory) {
        logging = true
        return true
    }

    function stopLogging() {
        logging = false
    }

    function toggleLogging() {
        logging = !logging
        logCalls += 1
    }

    function openLogFolder() {
        folderCalls += 1
    }

    function clearHistory() {
        clearCalls += 1
    }
}
