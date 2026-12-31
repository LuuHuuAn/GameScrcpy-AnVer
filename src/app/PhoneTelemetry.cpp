#include "PhoneTelemetry.h"

#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <QStringConverter>
#include <QStringList>
#include <QUrl>

#include <algorithm>
#include <cmath>
#include <utility>

namespace gs::app {

namespace {

const QString kDash = QStringLiteral("—");
const QString kCsvHeader = QStringLiteral(
    "timestamp_iso,elapsed_s,online,foreground_app,is_game,stream_fps,repeated_fps,bitrate_mbps,"
    "latency_ms,encode_ms,decode_ms,network_ms,rtt_ms,refresh_hz,peak_refresh_hz,"
    "cpu_pct,cpu_max_ghz,cpu_avg_ghz,ram_pct,ram_used_mb,ram_total_mb,"
    "battery_pct,charging,battery_current_ma,battery_voltage_mv,battery_power_w,"
    "bat_temp_c,cpu_temp_c,gpu_temp_c,skin_temp_c,net_rx_bps,net_tx_bps");

QString toneName(const char* value)
{
    return QString::fromLatin1(value);
}

std::optional<int> knownTemp(std::int16_t deciC)
{
    if (deciC == protocol::DeviceTelemetry::kUnknownTemperature) {
        return std::nullopt;
    }
    return deciC;
}

QString optNumber(const std::optional<double>& value, int precision)
{
    if (!value || !std::isfinite(*value)) {
        return QString();
    }
    return QString::number(*value, 'f', precision);
}

QString optTemp(const std::optional<int>& deciC)
{
    if (!deciC) {
        return QString();
    }
    return QString::number(*deciC / 10.0, 'f', 1);
}

QString fallbackLogDirectory()
{
    const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (!appData.isEmpty()) {
        return QDir(appData).filePath(QStringLiteral("telemetry-logs"));
    }
    return QDir::current().filePath(QStringLiteral("telemetry-logs"));
}

}

PhoneTelemetry::PhoneTelemetry(QString serial, QString phoneName, QString logDirectory, QObject* parent)
    : QObject(parent)
    , m_serial(std::move(serial))
    , m_logDirectory(logDirectory.isEmpty() ? fallbackLogDirectory() : std::move(logDirectory))
    , m_phoneName(std::move(phoneName))
{
}

PhoneTelemetry::~PhoneTelemetry()
{
    stopLogging();
}

void PhoneTelemetry::pushSample(std::deque<double>& ring, double value)
{
    if (!std::isfinite(value)) {
        return;
    }
    ring.push_back(value);
    if (ring.size() > kMaxSamples) {
        ring.pop_front();
    }
}

QVariantList PhoneTelemetry::toVariantList(const std::deque<double>& ring)
{
    QVariantList list;
    list.reserve(static_cast<qsizetype>(ring.size()));
    for (double value : ring) {
        list.append(value);
    }
    return list;
}

QString PhoneTelemetry::formatBytesPerSec(double bytesPerSec)
{
    if (!std::isfinite(bytesPerSec) || bytesPerSec < 0) {
        return kDash;
    }
    if (bytesPerSec >= 1024.0 * 1024.0) {
        return QStringLiteral("%1 MB/s").arg(bytesPerSec / (1024.0 * 1024.0), 0, 'f', 1);
    }
    if (bytesPerSec >= 1024.0) {
        return QStringLiteral("%1 KB/s").arg(bytesPerSec / 1024.0, 0, 'f', 0);
    }
    return QStringLiteral("%1 B/s").arg(std::llround(bytesPerSec));
}

QString PhoneTelemetry::formatRamMb(double usedMb, double totalMb)
{
    if (!std::isfinite(usedMb) || !std::isfinite(totalMb) || totalMb <= 0) {
        return kDash;
    }
    if (totalMb >= 1024.0) {
        return QStringLiteral("%1 / %2 GB").arg(usedMb / 1024.0, 0, 'f', 1).arg(totalMb / 1024.0, 0, 'f', 1);
    }
    return QStringLiteral("%1 / %2 MB").arg(std::llround(usedMb)).arg(std::llround(totalMb));
}

QString PhoneTelemetry::formatTempDeciC(int deciC)
{
    return QStringLiteral("%1 °C").arg(deciC / 10.0, 0, 'f', 1);
}

QString PhoneTelemetry::formatCurrentMa(std::int64_t currentMicroA)
{
    if (currentMicroA == protocol::DeviceTelemetry::kUnknownCurrent) {
        return kDash;
    }
    const double ma = std::abs(static_cast<double>(currentMicroA)) / 1000.0;
    return QString::number(ma, 'f', 1);
}

QString PhoneTelemetry::formatPowerWatts(std::int64_t currentMicroA, std::uint32_t voltageMv)
{
    if (currentMicroA == protocol::DeviceTelemetry::kUnknownCurrent ||
        voltageMv == protocol::DeviceTelemetry::kUnknownVoltage) {
        return kDash;
    }
    const double watts = std::abs(static_cast<double>(currentMicroA)) * static_cast<double>(voltageMv) / 1.0e9;
    return QStringLiteral("%1 W").arg(watts, 0, 'f', 1);
}

QString PhoneTelemetry::batteryTone(int percent, bool charging) noexcept
{
    if (charging || percent < 0) {
        return toneName("normal");
    }
    if (percent < 15) {
        return toneName("danger");
    }
    if (percent < 25) {
        return toneName("warning");
    }
    return toneName("normal");
}

QString PhoneTelemetry::tempTone(std::optional<int> batteryDeciC, std::optional<int> cpuDeciC,
                                 std::optional<int> gpuDeciC, std::optional<int> skinDeciC) noexcept
{
    const bool danger = (batteryDeciC && *batteryDeciC >= 450) || (skinDeciC && *skinDeciC >= 460) ||
                        (cpuDeciC && *cpuDeciC >= 850) || (gpuDeciC && *gpuDeciC >= 850);
    if (danger) {
        return toneName("danger");
    }
    const bool warning = (batteryDeciC && *batteryDeciC >= 400) || (skinDeciC && *skinDeciC >= 420) ||
                         (cpuDeciC && *cpuDeciC >= 750) || (gpuDeciC && *gpuDeciC >= 750);
    return toneName(warning ? "warning" : "normal");
}

QString PhoneTelemetry::loadTone(double percent, double warnAt, double dangerAt) noexcept
{
    if (!std::isfinite(percent)) {
        return toneName("normal");
    }
    if (percent >= dangerAt) {
        return toneName("danger");
    }
    if (percent >= warnAt) {
        return toneName("warning");
    }
    return toneName("normal");
}

void PhoneTelemetry::record(const TelemetryInput& input)
{
    m_phoneName = input.phoneName;
    m_foregroundApp = input.foregroundApp;
    m_foregroundGame = input.foregroundGame;
    m_online = input.online;
    m_hasTelemetry = input.hasTelemetry;

    if (m_paused) {
        emit changed();
        return;
    }

    QVariantMap snap;

    const double fps = std::max(0.0, input.streamFps);
    const double bitrate = std::max(0.0, input.bitrateMbps);
    snap.insert(QStringLiteral("fpsValue"), QString::number(std::llround(fps)));
    snap.insert(QStringLiteral("fpsDetail"),
                input.repeatedFps >= 0.5 ? tr("Repeated %1 fps").arg(std::llround(input.repeatedFps))
                                         : tr("Stream frame rate"));
    pushSample(m_fps, fps);

    snap.insert(QStringLiteral("bitrateValue"), QString::number(bitrate, 'f', 1));
    snap.insert(QStringLiteral("bitrateDetail"), tr("Video stream"));
    pushSample(m_bitrate, bitrate);

    const std::optional<double> primaryLatency = input.latencyMs;
    if (primaryLatency && std::isfinite(*primaryLatency)) {
        snap.insert(QStringLiteral("latencyValue"), QString::number(std::llround(*primaryLatency)));
        pushSample(m_latency, *primaryLatency);
    } else {
        snap.insert(QStringLiteral("latencyValue"), kDash);
    }
    QStringList latencyParts;
    if (input.encodeMs) {
        latencyParts.append(tr("Enc %1").arg(*input.encodeMs, 0, 'f', 1));
    }
    if (input.decodeMs) {
        latencyParts.append(tr("Dec %1").arg(*input.decodeMs, 0, 'f', 1));
    }
    if (input.networkMs) {
        latencyParts.append(tr("Net %1").arg(*input.networkMs, 0, 'f', 1));
    }
    if (input.roundTripMs) {
        latencyParts.append(tr("RTT %1").arg(*input.roundTripMs, 0, 'f', 1));
    }
    snap.insert(QStringLiteral("latencyDetail"),
                latencyParts.isEmpty() ? tr("Capture to display (ms)") : latencyParts.join(QStringLiteral(" · ")));

    double shownRefresh = input.refreshHz;
    std::optional<double> peakRefresh;
    if (input.device) {
        const auto& dev = *input.device;
        if (dev.peakRefreshMilliHz > 0) {
            peakRefresh = static_cast<double>(dev.peakRefreshMilliHz) / 1000.0;
            if (shownRefresh <= 0) {
                shownRefresh = *peakRefresh;
            }
        }
    }
    if (shownRefresh > 0) {
        snap.insert(QStringLiteral("refreshValue"), QString::number(std::llround(shownRefresh)));
        pushSample(m_refresh, shownRefresh);
    } else {
        snap.insert(QStringLiteral("refreshValue"), kDash);
    }
    snap.insert(QStringLiteral("refreshDetail"),
                peakRefresh ? tr("Peak %1 Hz").arg(std::llround(*peakRefresh)) : tr("Display refresh"));

    using protocol::DeviceTelemetry;
    if (input.device) {
        const auto& dev = *input.device;

        if (dev.cpuPermille != DeviceTelemetry::kUnknownCpu) {
            const double cpuPct = std::min<int>(dev.cpuPermille, DeviceTelemetry::kMaxCpu) / 10.0;
            snap.insert(QStringLiteral("cpuValue"), QString::number(std::llround(cpuPct)));
            snap.insert(QStringLiteral("cpuTone"), loadTone(cpuPct, 75.0, 90.0));
            pushSample(m_cpu, cpuPct);
        } else {
            snap.insert(QStringLiteral("cpuValue"), kDash);
            snap.insert(QStringLiteral("cpuTone"), toneName("normal"));
        }

        if (dev.cpuFreqKhz > 0) {
            const double maxGhz = static_cast<double>(dev.cpuFreqKhz) / 1'000'000.0;
            const double avgGhz = static_cast<double>(dev.cpuAvgFreqKhz) / 1'000'000.0;
            snap.insert(QStringLiteral("cpuFreqValue"), QString::number(maxGhz, 'f', 2));
            snap.insert(QStringLiteral("cpuFreqDetail"),
                        dev.cpuAvgFreqKhz > 0 ? tr("Avg %1 GHz").arg(avgGhz, 0, 'f', 2) : tr("Peak core clock"));
            pushSample(m_cpuFreq, maxGhz);
        } else {
            snap.insert(QStringLiteral("cpuFreqValue"), kDash);
            snap.insert(QStringLiteral("cpuFreqDetail"), tr("Unavailable on this phone"));
        }

        if (dev.ramTotalKb > 0) {
            const double usedMb = static_cast<double>(dev.ramUsedKb) / 1024.0;
            const double totalMb = static_cast<double>(dev.ramTotalKb) / 1024.0;
            const double ramPct = std::clamp(usedMb * 100.0 / totalMb, 0.0, 100.0);
            snap.insert(QStringLiteral("ramValue"), QString::number(std::llround(ramPct)));
            snap.insert(QStringLiteral("ramDetail"), formatRamMb(usedMb, totalMb));
            snap.insert(QStringLiteral("ramTone"), loadTone(ramPct, 80.0, 90.0));
            pushSample(m_ram, ramPct);
        } else {
            snap.insert(QStringLiteral("ramValue"), kDash);
            snap.insert(QStringLiteral("ramDetail"), tr("Unavailable on this phone"));
            snap.insert(QStringLiteral("ramTone"), toneName("normal"));
        }

        if (dev.batteryPercent != DeviceTelemetry::kUnknownBattery) {
            const int pct = std::min<int>(dev.batteryPercent, DeviceTelemetry::kMaxBattery);
            snap.insert(QStringLiteral("batteryValue"), QString::number(pct));
            snap.insert(QStringLiteral("batteryTone"), batteryTone(pct, dev.charging));
            pushSample(m_battery, pct);
        } else {
            snap.insert(QStringLiteral("batteryValue"), kDash);
            snap.insert(QStringLiteral("batteryTone"), toneName("normal"));
        }
        snap.insert(QStringLiteral("batteryCharging"), dev.charging);
        QStringList powerParts;
        if (dev.charging) {
            powerParts.append(tr("Charging"));
        }
        if (dev.batteryCurrentMicroA != DeviceTelemetry::kUnknownCurrent) {
            powerParts.append(tr("%1 mA").arg(formatCurrentMa(dev.batteryCurrentMicroA)));
        }
        if (dev.batteryVoltageMv != DeviceTelemetry::kUnknownVoltage) {
            powerParts.append(tr("%1 mV").arg(dev.batteryVoltageMv));
        }
        const QString watts = formatPowerWatts(dev.batteryCurrentMicroA, dev.batteryVoltageMv);
        if (watts != kDash) {
            powerParts.append(watts);
        }
        snap.insert(QStringLiteral("batteryDetail"),
                    powerParts.isEmpty() ? tr("Battery level") : powerParts.join(QStringLiteral(" · ")));

        const std::optional<int> batTemp = knownTemp(dev.batteryTempDeciC);
        const std::optional<int> cpuTemp = knownTemp(dev.cpuTempDeciC);
        const std::optional<int> gpuTemp = knownTemp(dev.gpuTempDeciC);
        const std::optional<int> skinTemp = knownTemp(dev.skinTempDeciC);
        const std::optional<int> headlineTemp = batTemp ? batTemp : (skinTemp ? skinTemp : (cpuTemp ? cpuTemp : gpuTemp));
        if (headlineTemp) {
            snap.insert(QStringLiteral("tempValue"), QString::number(*headlineTemp / 10.0, 'f', 1));
            pushSample(m_temp, *headlineTemp / 10.0);
        } else {
            snap.insert(QStringLiteral("tempValue"), kDash);
        }
        snap.insert(QStringLiteral("tempTone"), tempTone(batTemp, cpuTemp, gpuTemp, skinTemp));
        QStringList tempParts;
        if (batTemp) {
            tempParts.append(tr("Bat %1").arg(formatTempDeciC(*batTemp)));
        }
        if (cpuTemp) {
            tempParts.append(tr("CPU %1").arg(formatTempDeciC(*cpuTemp)));
        }
        if (gpuTemp) {
            tempParts.append(tr("GPU %1").arg(formatTempDeciC(*gpuTemp)));
        }
        if (skinTemp) {
            tempParts.append(tr("Skin %1").arg(formatTempDeciC(*skinTemp)));
        }
        snap.insert(QStringLiteral("tempDetail"),
                    tempParts.isEmpty() ? tr("Battery / CPU / GPU / Skin") : tempParts.join(QStringLiteral(" · ")));

        const bool rxKnown = dev.netRxBytesPerSec != DeviceTelemetry::kUnknownNetRate;
        const bool txKnown = dev.netTxBytesPerSec != DeviceTelemetry::kUnknownNetRate;
        if (rxKnown || txKnown) {
            const double rx = rxKnown ? static_cast<double>(dev.netRxBytesPerSec) : 0.0;
            const double tx = txKnown ? static_cast<double>(dev.netTxBytesPerSec) : 0.0;
            const double totalKbs = (rx + tx) / 1024.0;
            snap.insert(QStringLiteral("netValue"),
                        totalKbs >= 1024.0 ? QString::number(totalKbs / 1024.0, 'f', 1)
                                           : QString::number(std::llround(totalKbs)));
            snap.insert(QStringLiteral("netUnit"), totalKbs >= 1024.0 ? tr("MB/s") : tr("KB/s"));
            snap.insert(QStringLiteral("netDetail"),
                        tr("↓ %1 · ↑ %2").arg(rxKnown ? formatBytesPerSec(rx) : kDash,
                                              txKnown ? formatBytesPerSec(tx) : kDash));
            pushSample(m_net, totalKbs);
        } else {
            snap.insert(QStringLiteral("netValue"), kDash);
            snap.insert(QStringLiteral("netUnit"), tr("KB/s"));
            snap.insert(QStringLiteral("netDetail"), tr("Waiting for next sample"));
        }
    } else {
        snap.insert(QStringLiteral("cpuValue"), kDash);
        snap.insert(QStringLiteral("cpuTone"), toneName("normal"));
        snap.insert(QStringLiteral("cpuFreqValue"), kDash);
        snap.insert(QStringLiteral("cpuFreqDetail"), input.hasTelemetry ? tr("Waiting for device") : tr("Unavailable"));
        snap.insert(QStringLiteral("ramValue"), kDash);
        snap.insert(QStringLiteral("ramDetail"), input.hasTelemetry ? tr("Waiting for device") : tr("Unavailable"));
        snap.insert(QStringLiteral("ramTone"), toneName("normal"));
        snap.insert(QStringLiteral("batteryValue"), kDash);
        snap.insert(QStringLiteral("batteryTone"), toneName("normal"));
        snap.insert(QStringLiteral("batteryCharging"), false);
        snap.insert(QStringLiteral("batteryDetail"), input.hasTelemetry ? tr("Waiting for device") : tr("Unavailable"));
        snap.insert(QStringLiteral("tempValue"), kDash);
        snap.insert(QStringLiteral("tempTone"), toneName("normal"));
        snap.insert(QStringLiteral("tempDetail"), input.hasTelemetry ? tr("Waiting for device") : tr("Unavailable"));
        snap.insert(QStringLiteral("netValue"), kDash);
        snap.insert(QStringLiteral("netUnit"), tr("KB/s"));
        snap.insert(QStringLiteral("netDetail"), input.hasTelemetry ? tr("Waiting for device") : tr("Unavailable"));
    }

    m_current = std::move(snap);
    m_sampleCount = std::min(m_sampleCount + 1, static_cast<int>(kMaxSamples));
    if (m_logging) {
        writeLogRow(input);
    }
    emit changed();
}

void PhoneTelemetry::togglePaused()
{
    setPaused(!m_paused);
}

void PhoneTelemetry::setPaused(bool paused)
{
    if (m_paused == paused) {
        return;
    }
    m_paused = paused;
    emit pausedChanged();
}

void PhoneTelemetry::setAlwaysOnTop(bool on)
{
    if (m_alwaysOnTop == on) {
        return;
    }
    m_alwaysOnTop = on;
    emit alwaysOnTopChanged();
}

QString PhoneTelemetry::sanitizeFilePart(const QString& value)
{
    QString out;
    out.reserve(value.size());
    bool lastUnderscore = false;
    for (const QChar ch : value) {
        const bool ok = (ch >= u'a' && ch <= u'z') || (ch >= u'A' && ch <= u'Z') ||
                        (ch >= u'0' && ch <= u'9') || ch == u'-';
        if (ok) {
            out.append(ch);
            lastUnderscore = false;
        } else if (!out.isEmpty() && !lastUnderscore) {
            out.append(u'_');
            lastUnderscore = true;
        }
        if (out.size() >= 48) {
            break;
        }
    }
    while (out.endsWith(u'_')) {
        out.chop(1);
    }
    return out.isEmpty() ? QStringLiteral("phone") : out;
}

QString PhoneTelemetry::csvEscape(const QString& value)
{
    if (!value.contains(u',') && !value.contains(u'"') && !value.contains(u'\n') && !value.contains(u'\r')) {
        return value;
    }
    QString escaped = value;
    escaped.replace(u'"', QStringLiteral("\"\""));
    return QStringLiteral("\"%1\"").arg(escaped);
}

QString PhoneTelemetry::buildLogFilePath(const QString& directory, const QString& label)
{
    const QString base = QStringLiteral("telemetry_%1_%2")
                             .arg(sanitizeFilePart(label),
                                  QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss")));
    const QDir dir(directory);
    QString candidate = dir.filePath(base + QStringLiteral(".csv"));
    int suffix = 1;
    while (QFileInfo::exists(candidate)) {
        candidate = dir.filePath(QStringLiteral("%1-%2.csv").arg(base).arg(suffix));
        ++suffix;
    }
    return candidate;
}

bool PhoneTelemetry::startLogging(const QString& directory)
{
    if (m_logging) {
        return true;
    }
    const QString targetDir = directory.trimmed().isEmpty() ? m_logDirectory : directory.trimmed();
    if (!QDir().mkpath(targetDir)) {
        m_logError = tr("Cannot create log folder");
        emit loggingChanged();
        return false;
    }
    const QString label = m_phoneName.isEmpty() ? m_serial : m_phoneName;
    const QString path = buildLogFilePath(targetDir, label);
    m_logFile.setFileName(path);
    if (!m_logFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        m_logError = tr("Cannot open log file");
        m_logFile.setFileName(QString());
        emit loggingChanged();
        return false;
    }
    m_logStream.setDevice(&m_logFile);
    m_logStream.setEncoding(QStringConverter::Utf8);
    m_logStream << kCsvHeader << '\n';
    m_logStream.flush();
    if (m_logFile.error() != QFileDevice::NoError) {
        m_logError = tr("Cannot write log file");
        m_logStream.setDevice(nullptr);
        m_logFile.close();
        emit loggingChanged();
        return false;
    }
    m_logFilePath = QDir::toNativeSeparators(path);
    m_logError.clear();
    m_loggedSamples = 0;
    m_logging = true;
    m_logTimer.start();
    emit loggingChanged();
    return true;
}

void PhoneTelemetry::stopLogging()
{
    if (!m_logging && !m_logFile.isOpen()) {
        return;
    }
    if (m_logFile.isOpen()) {
        m_logStream.flush();
        m_logStream.setDevice(nullptr);
        m_logFile.close();
    }
    m_logging = false;
    emit loggingChanged();
}

void PhoneTelemetry::toggleLogging()
{
    if (m_logging) {
        stopLogging();
    } else {
        startLogging();
    }
}

void PhoneTelemetry::openLogFolder() const
{
    const QString target = !m_logFilePath.isEmpty() ? QFileInfo(m_logFilePath).absolutePath() : m_logDirectory;
    if (target.isEmpty()) {
        return;
    }
    QDir().mkpath(target);
    QDesktopServices::openUrl(QUrl::fromLocalFile(target));
}

void PhoneTelemetry::writeLogRow(const TelemetryInput& input)
{
    using protocol::DeviceTelemetry;

    QString refreshText;
    QString peakRefreshText;
    double shownRefresh = input.refreshHz;
    if (input.device && input.device->peakRefreshMilliHz > 0) {
        const double peak = static_cast<double>(input.device->peakRefreshMilliHz) / 1000.0;
        peakRefreshText = QString::number(peak, 'f', 1);
        if (shownRefresh <= 0) {
            shownRefresh = peak;
        }
    }
    if (shownRefresh > 0) {
        refreshText = QString::number(shownRefresh, 'f', 1);
    }

    QString cpuPct;
    QString cpuMaxGhz;
    QString cpuAvgGhz;
    QString ramPct;
    QString ramUsedMb;
    QString ramTotalMb;
    QString batteryPct;
    QString charging;
    QString currentMa;
    QString voltageMv;
    QString powerW;
    QString batTemp;
    QString cpuTemp;
    QString gpuTemp;
    QString skinTemp;
    QString netRx;
    QString netTx;

    if (input.device) {
        const auto& dev = *input.device;
        if (dev.cpuPermille != DeviceTelemetry::kUnknownCpu) {
            cpuPct = QString::number(std::min<int>(dev.cpuPermille, DeviceTelemetry::kMaxCpu) / 10.0, 'f', 1);
        }
        if (dev.cpuFreqKhz > 0) {
            cpuMaxGhz = QString::number(static_cast<double>(dev.cpuFreqKhz) / 1'000'000.0, 'f', 3);
        }
        if (dev.cpuAvgFreqKhz > 0) {
            cpuAvgGhz = QString::number(static_cast<double>(dev.cpuAvgFreqKhz) / 1'000'000.0, 'f', 3);
        }
        if (dev.ramTotalKb > 0) {
            const double used = static_cast<double>(dev.ramUsedKb) / 1024.0;
            const double total = static_cast<double>(dev.ramTotalKb) / 1024.0;
            ramPct = QString::number(std::clamp(used * 100.0 / total, 0.0, 100.0), 'f', 1);
            ramUsedMb = QString::number(used, 'f', 1);
            ramTotalMb = QString::number(total, 'f', 1);
        }
        if (dev.batteryPercent != DeviceTelemetry::kUnknownBattery) {
            batteryPct = QString::number(std::min<int>(dev.batteryPercent, DeviceTelemetry::kMaxBattery));
        }
        charging = dev.charging ? QStringLiteral("1") : QStringLiteral("0");
        if (dev.batteryCurrentMicroA != DeviceTelemetry::kUnknownCurrent) {
            currentMa = QString::number(static_cast<double>(dev.batteryCurrentMicroA) / 1000.0, 'f', 3);
        }
        if (dev.batteryVoltageMv != DeviceTelemetry::kUnknownVoltage) {
            voltageMv = QString::number(dev.batteryVoltageMv);
        }
        if (dev.batteryCurrentMicroA != DeviceTelemetry::kUnknownCurrent &&
            dev.batteryVoltageMv != DeviceTelemetry::kUnknownVoltage) {
            const double watts = static_cast<double>(dev.batteryCurrentMicroA) *
                                 static_cast<double>(dev.batteryVoltageMv) / 1.0e9;
            powerW = QString::number(watts, 'f', 3);
        }
        batTemp = optTemp(knownTemp(dev.batteryTempDeciC));
        cpuTemp = optTemp(knownTemp(dev.cpuTempDeciC));
        gpuTemp = optTemp(knownTemp(dev.gpuTempDeciC));
        skinTemp = optTemp(knownTemp(dev.skinTempDeciC));
        if (dev.netRxBytesPerSec != DeviceTelemetry::kUnknownNetRate) {
            netRx = QString::number(dev.netRxBytesPerSec);
        }
        if (dev.netTxBytesPerSec != DeviceTelemetry::kUnknownNetRate) {
            netTx = QString::number(dev.netTxBytesPerSec);
        }
    }

    const QStringList fields = {
        QDateTime::currentDateTime().toString(Qt::ISODateWithMs),
        QString::number(m_logTimer.elapsed() / 1000.0, 'f', 2),
        input.online ? QStringLiteral("1") : QStringLiteral("0"),
        csvEscape(input.foregroundApp),
        input.foregroundGame ? QStringLiteral("1") : QStringLiteral("0"),
        QString::number(std::max(0.0, input.streamFps), 'f', 2),
        QString::number(std::max(0.0, input.repeatedFps), 'f', 2),
        QString::number(std::max(0.0, input.bitrateMbps), 'f', 3),
        optNumber(input.latencyMs, 2),
        optNumber(input.encodeMs, 2),
        optNumber(input.decodeMs, 2),
        optNumber(input.networkMs, 2),
        optNumber(input.roundTripMs, 2),
        refreshText,
        peakRefreshText,
        cpuPct,
        cpuMaxGhz,
        cpuAvgGhz,
        ramPct,
        ramUsedMb,
        ramTotalMb,
        batteryPct,
        charging,
        currentMa,
        voltageMv,
        powerW,
        batTemp,
        cpuTemp,
        gpuTemp,
        skinTemp,
        netRx,
        netTx,
    };
    m_logStream << fields.join(u',') << '\n';
    ++m_loggedSamples;
    if (m_loggedSamples % kFlushEverySamples == 0) {
        m_logStream.flush();
    }
    if (m_logFile.error() != QFileDevice::NoError) {
        m_logError = tr("Stopped logging after a write error");
        stopLogging();
        return;
    }
    emit loggingChanged();
}

void PhoneTelemetry::clearHistory()
{
    m_fps.clear();
    m_bitrate.clear();
    m_latency.clear();
    m_cpu.clear();
    m_cpuFreq.clear();
    m_ram.clear();
    m_battery.clear();
    m_temp.clear();
    m_refresh.clear();
    m_net.clear();
    m_sampleCount = 0;
    emit changed();
}

}
