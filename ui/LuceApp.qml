import QtQuick 2.3
import HMIEVENTS 1.0

/*
 * LuceApp.qml — Native OOTB Hyundai Gen5W eco3.0 app for luce (1920x720, Qt 5.4).
 * Matches Hyundai's stock Settings/EV & IoniqControlApp design language:
 *   - Auto-adapts live to Day (#GUI_DAY) and Night (#GUI_NIGHT) themes
 *   - Uses genuine Hyundai fonts (HKMC_FONT_R / HKMC_FONT_B) and OEM beep feedback
 *   - Authentic 90px OEM Title Bar (y: 90..180) + 380px Left Category Rail + Split View
 *   - Controls luced over localhost HTTP (http://127.0.0.1:8790)
 * Pure QtQuick 2.3 + ES5 JavaScript.
 */
Rectangle {
    id: appRoot
    width: 1920
    height: 720

    // Live Day / Night detection straight from AppHomeModel
    property bool isDay: (typeof AppHomeModel !== "undefined" && AppHomeModel.dayLightSuffix === "#GUI_DAY")

    // Language ("it" | "en")
    property string appLang: "it"
    function tr(itText, enText) {
        return appLang === "en" ? enText : itText;
    }

    // Authentic Hyundai Gen5W eco3.0 Day & Night Color Tokens
    property string cBg:            isDay ? "#F1F3F5" : "#14191F"
    property string cTitleBg:       isDay ? "#EAECEF" : "#1B222A"
    property string cRailBg:        isDay ? "#ECEFF2" : "#171D24"
    property string cRailActiveBg:  isDay ? "#E2F2F8" : "#162A36"
    property string cRowPressed:    isDay ? "#DCEEF6" : "#1C3240"
    property string cCardBg:        isDay ? "#F8FAFB" : "#1C242D"
    property string cDivider:       isDay ? "#CFD6DC" : "#2B3540"
    property string cDividerStrong: isDay ? "#BFC8D0" : "#34414F"
    property string cBtnBg:         isDay ? "#F4F6F8" : "#222B35"
    property string cBtnBorder:     isDay ? "#BDC6CE" : "#3C4B5B"
    property string cBtnPressed:    isDay ? "#D9EEF7" : "#1A3E52"
    property string cText:          isDay ? "#49565E" : "#E8EEF2"
    property string cTextStrong:    isDay ? "#333F47" : "#FFFFFF"
    property string cTextSub:       isDay ? "#738088" : "#8FA0AE"
    property string cAccent:        isDay ? "#00A4E4" : "#22B8EB"
    property string cTeal:          isDay ? "#00B59A" : "#14D4B6"
    property string cWarn:          isDay ? "#D97706" : "#F59E0B"
    property string cDanger:        isDay ? "#C93B3B" : "#EF5350"
    property string cSwitchOff:     isDay ? "#C4CDD4" : "#3A4652"
    property string cToastBg:       isDay ? "#34414A" : "#243240"
    property string cToastErrBg:    isDay ? "#9B2C2C" : "#7F1D1D"

    color: cBg
    signal closeRequested()

    property string apiBase: "http://127.0.0.1:8790"
    property int currentTab: 0 // 0=Modes, 1=Alerts & Effects, 2=BCM Safety, 3=Telemetry & Test, 4=Settings
    property bool backendOnline: false
    property bool isDestroyed: false
    property bool statusInFlight: false
    property var statusXhr: null
    property string toastText: ""
    property bool toastIsError: false

    // Live daemon telemetry
    property string curMode: "dual"
    property string curProfile: "safe"
    property bool eepromSafe: true
    property int minIntervalMs: 2000
    property bool brightSync: false
    property bool autoCharge: true
    property bool regenOverlay: true
    property bool alertTurn: true
    property bool alertBsm: true
    property bool alertDoor: true

    property real speedKmh: 0.0
    property string speedSource: "none"
    property bool audioActive: false
    property real audioEnergy: 0.0
    property real audioBass: 0.0
    property real audioMid: 0.0
    property real audioHigh: 0.0
    property bool audioBeat: false

    property real evSoc: -1.0
    property bool evCharging: false
    property bool evDcCharging: false
    property real evChargeKw: 0.0
    property int evPowerKw: 0
    property bool evPowerValid: false

    property string activeAlert: "none"
    property bool turnLeft: false
    property bool turnRight: false
    property bool bsmWarn: false
    property bool doorOpen: false

    property int upperIdx: 8
    property string upperHex: "#00b4ff"
    property int lowerIdx: 15
    property string lowerHex: "#003eff"
    property int curBright: 6
    property bool bridgeConnected: false
    property bool driveLink: false

    property int txUpper: 0
    property int txLower: 0
    property int txBright: 0
    property int txLastHour: 0
    property int maxTxPerHour: 1800
    property int txRateLimited: 0

    // Block clicks from falling through to Home grid underneath
    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    function playBeep() {
        if (typeof QML_Handler !== "undefined") {
            QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_HOME_SOUND_BEEP_PLAY);
        }
    }

    function showToast(msg, isErr) {
        toastText = msg || "";
        toastIsError = !!isErr;
        toastTimer.restart();
    }

    function modeDisplayName(m) {
        if (m === "dual") return "Dual";
        if (m === "speed") return tr("Velocità", "Speed");
        if (m === "music") return tr("Musica", "Music");
        if (m === "charge") return tr("Ricarica", "Charge");
        if (m === "regen") return "Regen/Accel";
        return "Off";
    }

    function applyStatus(d) {
        if (!d) return;
        backendOnline = true;
        if (d.lang === "en" || d.lang === "it") appLang = d.lang;
        if (d.mode !== undefined) curMode = d.mode;
        if (d.profile !== undefined) curProfile = d.profile;
        if (d.eeprom_safe !== undefined) eepromSafe = !!d.eeprom_safe;
        if (d.min_interval_ms !== undefined) minIntervalMs = d.min_interval_ms;
        if (d.bright_sync !== undefined) brightSync = !!d.bright_sync;
        if (d.auto_charge !== undefined) autoCharge = !!d.auto_charge;
        if (d.regen_overlay !== undefined) regenOverlay = !!d.regen_overlay;
        if (d.alert_turn !== undefined) alertTurn = !!d.alert_turn;
        if (d.alert_bsm !== undefined) alertBsm = !!d.alert_bsm;
        if (d.alert_door !== undefined) alertDoor = !!d.alert_door;

        if (d.speed_kmh !== undefined) speedKmh = d.speed_kmh;
        if (d.speed_source !== undefined) speedSource = d.speed_source;
        if (d.audio_active !== undefined) audioActive = !!d.audio_active;
        if (d.audio_energy !== undefined) audioEnergy = d.audio_energy;
        if (d.audio_bass !== undefined) audioBass = d.audio_bass;
        if (d.audio_mid !== undefined) audioMid = d.audio_mid;
        if (d.audio_high !== undefined) audioHigh = d.audio_high;
        if (d.beat !== undefined) audioBeat = !!d.beat;

        if (d.ev_soc !== undefined) evSoc = d.ev_soc;
        if (d.ev_charging !== undefined) evCharging = !!d.ev_charging;
        if (d.ev_dc_charging !== undefined) evDcCharging = !!d.ev_dc_charging;
        if (d.ev_charge_kw !== undefined) evChargeKw = d.ev_charge_kw;
        if (d.ev_power_kw !== undefined) evPowerKw = d.ev_power_kw;
        if (d.ev_power_valid !== undefined) evPowerValid = !!d.ev_power_valid;

        if (d.active_alert !== undefined) activeAlert = d.active_alert;
        if (d.turn_left !== undefined) turnLeft = !!d.turn_left;
        if (d.turn_right !== undefined) turnRight = !!d.turn_right;
        if (d.bsm_warn !== undefined) bsmWarn = !!d.bsm_warn;
        if (d.door_open !== undefined) doorOpen = !!d.door_open;

        if (d.upper_idx !== undefined) upperIdx = d.upper_idx;
        if (d.upper_hex !== undefined) upperHex = d.upper_hex;
        if (d.lower_idx !== undefined) lowerIdx = d.lower_idx;
        if (d.lower_hex !== undefined) lowerHex = d.lower_hex;
        if (d.brightness !== undefined) curBright = d.brightness;
        if (d.bridge_connected !== undefined) bridgeConnected = !!d.bridge_connected;
        if (d.drive_link !== undefined) driveLink = !!d.drive_link;

        if (d.tx_count_upper !== undefined) txUpper = d.tx_count_upper;
        if (d.tx_count_lower !== undefined) txLower = d.tx_count_lower;
        if (d.tx_count_bright !== undefined) txBright = d.tx_count_bright;
        if (d.tx_last_hour !== undefined) txLastHour = d.tx_last_hour;
        if (d.max_tx_per_hour !== undefined) maxTxPerHour = d.max_tx_per_hour;
        if (d.tx_rate_limited !== undefined) txRateLimited = d.tx_rate_limited;
    }

    function fetchStatus() {
        if (isDestroyed || statusInFlight) return;
        statusInFlight = true;
        var xhr = new XMLHttpRequest();
        statusXhr = xhr;
        statusWatchdog.restart();
        xhr.onreadystatechange = function() {
            if (isDestroyed) return;
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            statusWatchdog.stop();
            statusXhr = null;
            statusInFlight = false;
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    applyStatus(JSON.parse(xhr.responseText));
                } catch (e) {
                    backendOnline = false;
                }
            } else {
                backendOnline = false;
            }
        };
        xhr.open("GET", apiBase + "/status");
        xhr.send();
    }

    function sendCmd(path, okToast) {
        if (isDestroyed) return;
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (isDestroyed) return;
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status === 200) {
                if (okToast) showToast(okToast, false);
                fetchStatus();
            } else {
                showToast(tr("luced non raggiungibile", "luced unreachable"), true);
            }
        };
        xhr.open("GET", apiBase + path);
        xhr.send();
    }

    function setLanguage(langCode) {
        if (langCode !== "it" && langCode !== "en") return;
        appLang = langCode;
        sendCmd("/settings?lang=" + langCode,
                langCode === "en" ? "Language set to English." : "Lingua impostata su Italiano.");
    }

    Timer {
        id: statusWatchdog
        interval: 2500
        repeat: false
        onTriggered: {
            if (statusXhr) { try { statusXhr.abort(); } catch (e) {} statusXhr = null; }
            statusInFlight = false;
            backendOnline = false;
        }
    }

    Timer {
        id: pollTimer
        interval: 600
        repeat: true
        running: appRoot.visible && !(typeof AppHomeModel !== "undefined" && AppHomeModel.isAtOtherApp)
        onTriggered: fetchStatus()
    }

    Timer {
        id: toastTimer
        interval: 2600
        repeat: false
        onTriggered: toastText = ""
    }

    Component.onCompleted: fetchStatus()
    Component.onDestruction: {
        isDestroyed = true;
        pollTimer.stop();
        statusWatchdog.stop();
        if (statusXhr) { try { statusXhr.abort(); } catch (e) {} statusXhr = null; }
    }

    // =========================================================================
    // OEM TITLE BAR (y: 90..180, height: 90px)
    // =========================================================================
    Rectangle {
        id: titleBar
        x: 0; y: 90; width: 1920; height: 90
        color: cTitleBg
        z: 10

        Rectangle {
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 1; color: cDivider
        }

        // Left OEM Back + Language Toggle
        Row {
            anchors.left: parent.left; anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Rectangle {
                width: 174; height: 68; radius: 14
                color: backMa.pressed ? cBtnPressed : cBtnBg
                border.color: backMa.pressed ? cAccent : cBtnBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "<  Home"
                    color: backMa.pressed ? cAccent : cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: 32
                }
                MouseArea {
                    id: backMa; anchors.fill: parent
                    onClicked: { playBeep(); appRoot.closeRequested(); }
                }
            }

            Rectangle {
                width: 104; height: 68; radius: 14
                color: langMa.pressed ? cBtnPressed : cBtnBg
                border.color: langMa.pressed ? cAccent : cBtnBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: appLang === "it" ? "IT" : "EN"
                    color: langMa.pressed ? cAccent : cText
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: 28
                }
                MouseArea {
                    id: langMa; anchors.fill: parent
                    onClicked: {
                        playBeep();
                        setLanguage(appLang === "it" ? "en" : "it");
                    }
                }
            }
        }

        // Centered OEM Title
        Text {
            anchors.centerIn: parent
            text: "luce"
            color: cTextStrong
            font.family: "HKMC_FONT_B"
            font.pixelSize: 44
        }

        // Right Status Pill (live mode + connection + dual dots)
        Row {
            anchors.right: parent.right; anchors.rightMargin: 28
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Rectangle {
                width: 18; height: 18; radius: 9
                anchors.verticalCenter: parent.verticalCenter
                color: backendOnline ? upperHex : cDanger
                border.color: isDay ? "#40000000" : "#60FFFFFF"
                border.width: 1
            }
            Rectangle {
                width: 18; height: 18; radius: 9
                anchors.verticalCenter: parent.verticalCenter
                color: backendOnline ? lowerHex : cDanger
                border.color: isDay ? "#40000000" : "#60FFFFFF"
                border.width: 1
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: !backendOnline
                      ? tr("luced offline", "luced offline")
                      : (modeDisplayName(curMode) + " · " + curProfile + (bridgeConnected ? "" : " · bridge?"))
                color: !backendOnline ? cDanger : cTextSub
                font.family: "HKMC_FONT_R"
                font.pixelSize: 28
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            height: 2; color: cDividerStrong
        }
        Rectangle {
            x: 0; y: 90; width: 1920; height: 8
            gradient: Gradient {
                GradientStop { position: 0.0; color: isDay ? "#18000000" : "#40000000" }
                GradientStop { position: 1.0; color: "#00000000" }
            }
        }
    }

    // =========================================================================
    // LEFT CATEGORY RAIL (x: 0..380, y: 180..720) — 5 Hyundai eco3.0 Tabs
    // =========================================================================
    Rectangle {
        id: leftRail
        x: 0; y: 180; width: 380; height: 540
        color: cRailBg

        Column {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right

            Repeater {
                model: [
                    { title: tr("Modalità", "Modes"), sub: tr("Dual, velocità, musica, EV", "Dual, speed, music, EV") },
                    { title: tr("Avvisi & Effetti", "Alerts & Effects"), sub: tr("Ricarica, regen, BSM, porte", "Charge, regen, BSM, doors") },
                    { title: tr("Protezione BCM", "BCM Safety"), sub: tr("Profilo EEPROM e limiti TX", "EEPROM wear & TX budget") },
                    { title: tr("Telemetria & Test", "Telemetry & Test"), sub: tr("Dati live CAN/DSP e test", "Live CAN/DSP & bench test") },
                    { title: tr("Impostazioni", "Settings"), sub: tr("Lingua e info app", "Language & app info") }
                ]
                delegate: Rectangle {
                    width: 378
                    height: 108
                    property bool active: appRoot.currentTab === index
                    color: tabMa.pressed ? cRowPressed : (active ? cRailActiveBg : "transparent")

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 30
                        anchors.right: parent.right; anchors.rightMargin: 20
                        spacing: 3

                        Text {
                            text: modelData.title
                            color: parent.parent.active ? cAccent : cText
                            font.family: parent.parent.active ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 31
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: modelData.sub
                            color: parent.parent.active ? cAccent : cTextSub
                            opacity: parent.parent.active ? 0.85 : 1.0
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 20
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left; anchors.right: parent.right
                        height: parent.active ? 3 : 1
                        color: parent.active ? cAccent : cDivider
                    }

                    MouseArea {
                        id: tabMa
                        anchors.fill: parent
                        onClicked: {
                            playBeep();
                            appRoot.currentTab = index;
                        }
                    }
                }
            }
        }

        // Right rail divider
        Rectangle {
            anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right
            width: 2; color: cDividerStrong
        }
    }

    // =========================================================================
    // RIGHT CONTENT AREA (x: 380..1920, y: 180..720)
    // =========================================================================
    Item {
        id: rightPane
        x: 380; y: 180; width: 1540; height: 540

        // Reusable OEM Toggle Row component inline helper via Loader-free Item
        // ---------------- TAB 0: MODES & LIVE DUAL-ZONE PREVIEW ----------------
        Item {
            anchors.fill: parent
            anchors.margins: 28
            visible: currentTab === 0

            // Top Live Dual-Zone LED Strip Preview Card
            Rectangle {
                id: liveStripCard
                x: 0; y: 0; width: parent.width; height: 136; radius: 16
                color: isDay ? "#18202B" : "#0D1219"
                border.color: cDividerStrong
                border.width: 1

                Column {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12

                    // Upper strip row
                    Row {
                        width: parent.width
                        spacing: 18
                        Text {
                            width: 165
                            text: "UPPER (0x4AD)"
                            color: "#94A3B8"
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 22
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: parent.width - 370
                            height: 22; radius: 11
                            color: upperHex
                            anchors.verticalCenter: parent.verticalCenter
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                height: 5; radius: 3
                                color: "#88FFFFFF"
                            }
                        }
                        Text {
                            width: 170
                            horizontalAlignment: Text.AlignRight
                            text: "#" + upperIdx + "  " + upperHex.toUpperCase()
                            color: "#E2E8F0"
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // Lower strip row
                    Row {
                        width: parent.width
                        spacing: 18
                        Text {
                            width: 165
                            text: "LOWER (0x05F)"
                            color: "#94A3B8"
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 22
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: parent.width - 370
                            height: 22; radius: 11
                            color: lowerHex
                            anchors.verticalCenter: parent.verticalCenter
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left; anchors.right: parent.right
                                anchors.leftMargin: 12; anchors.rightMargin: 12
                                height: 5; radius: 3
                                color: "#88FFFFFF"
                            }
                        }
                        Text {
                            width: 170
                            horizontalAlignment: Text.AlignRight
                            text: "#" + lowerIdx + "  " + lowerHex.toUpperCase()
                            color: "#E2E8F0"
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    // Live telemetry micro-bar
                    Text {
                        width: parent.width
                        color: "#CBD5E1"
                        font.family: "HKMC_FONT_R"
                        font.pixelSize: 21
                        text: tr("Velocità: ", "Speed: ") + Math.round(speedKmh) + " km/h   |   "
                            + "Audio: " + (audioActive ? tr("ATTIVO", "LIVE") : tr("silenzio", "idle"))
                            + (evSoc >= 0 ? ("   |   SoC: " + evSoc.toFixed(0) + "%" + (evCharging ? (evDcCharging ? " (DC)" : " (AC)") : "")) : "")
                            + (evPowerValid ? ("   |   " + (evPowerKw > 0 ? "+" : "") + evPowerKw + " kW") : "")
                            + (activeAlert !== "none" ? ("   |   ALERT: " + activeAlert.toUpperCase()) : "")
                    }
                }
            }

            // Drive-mode link warning banner if enabled in OEM setup
            Rectangle {
                id: driveWarnBanner
                visible: driveLink
                x: 0; y: 146; width: parent.width; height: 42; radius: 10
                color: isDay ? "#FEF3C7" : "#3B2806"
                border.color: cWarn; border.width: 1
                Text {
                    anchors.centerIn: parent
                    color: cWarn
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: 21
                    text: tr("Attenzione: 'Collega a modalità di guida' è attivo nelle impostazioni OEM e può sovrascrivere i colori.",
                             "Warning: OEM 'Link to drive mode' is ON and may override custom ambient colors.")
                }
            }

            // 3x2 Mode Selector Grid
            Grid {
                x: 0
                y: driveLink ? 198 : 156
                width: parent.width
                columns: 3
                columnSpacing: 18
                rowSpacing: 18

                Repeater {
                    model: [
                        { id: "dual",   title: "Dual-Zone",   desc: tr("Superiore = Velocità · Inferiore = Musica", "Upper = Speed · Lower = Music"), accent: "#00B4FF" },
                        { id: "speed",  title: tr("Velocità", "Speed"), desc: tr("Gradiente 0 → 165 km/h", "Smooth 0 → 165 km/h gradient"), accent: "#8F00FF" },
                        { id: "music",  title: tr("Musica", "Music"),   desc: tr("Reattivo a bassi, medi e alti ALSA", "3-band ALSA PCM beat & mood"), accent: "#E800FE" },
                        { id: "charge", title: tr("Ricarica EV", "EV Charge"), desc: tr("Rosso → Ambra → Ciano → Verde per SoC%", "Red → Amber → Cyan → Green by SoC%"), accent: "#14D4B6" },
                        { id: "regen",  title: "Regen / Accel", desc: tr("Verde in regen · Rosso in spinta (kW)", "Green on regen · Red on hard pull (kW)"), accent: "#3AFFC6" },
                        { id: "off",    title: tr("Spento (OEM)", "Off (Restore)"), desc: tr("Ripristina il colore originale salvato", "Restore your saved stock color"), accent: "#94A3B8" }
                    ]
                    delegate: Rectangle {
                        property bool selected: appRoot.curMode === modelData.id
                        width: (rightPane.width - 56 - 36) / 3
                        height: driveLink ? 132 : 152
                        radius: 16
                        color: mMa.pressed ? cBtnPressed : (selected ? cRailActiveBg : cCardBg)
                        border.color: selected ? cAccent : cBtnBorder
                        border.width: selected ? 3 : 1

                        // Top color indicator pill
                        Rectangle {
                            x: 22; y: 20; width: 44; height: 8; radius: 4
                            color: modelData.accent
                        }

                        // Active checkmark pill
                        Rectangle {
                            visible: selected
                            anchors.top: parent.top; anchors.topMargin: 16
                            anchors.right: parent.right; anchors.rightMargin: 18
                            width: 92; height: 32; radius: 16
                            color: cAccent
                            Text {
                                anchors.centerIn: parent
                                text: tr("ATTIVO", "ACTIVE")
                                color: "#FFFFFF"
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 18
                            }
                        }

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 22
                            anchors.right: parent.right; anchors.rightMargin: 20
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                            spacing: 6

                            Text {
                                text: modelData.title
                                color: selected ? cAccent : cTextStrong
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 32
                                elide: Text.ElideRight
                                width: parent.width
                            }
                            Text {
                                text: modelData.desc
                                color: cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 21
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        MouseArea {
                            id: mMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                sendCmd("/mode?set=" + modelData.id, tr("Modalità: ", "Mode: ") + modelData.title);
                            }
                        }
                    }
                }
            }
        }

        // ---------------- TAB 1: ALERTS & EFFECTS TOGGLES ----------------
        Item {
            anchors.fill: parent
            anchors.margins: 28
            visible: currentTab === 1

            Column {
                anchors.fill: parent
                spacing: 12

                Repeater {
                    model: [
                        { key: "auto_charge",   val: autoCharge,   title: tr("Glow automatico in ricarica AC/DC", "Auto Charging Progress Glow"), sub: tr("Mostra il colore SoC% mentre l'auto è in carica (override automatico)", "Auto-show SoC% glow while plugged in & charging") },
                        { key: "regen_overlay", val: regenOverlay, title: tr("Overlay Regen / Accelerazione", "Regen / Acceleration Overlay"), sub: tr("Fascia superiore verde in regen forte, rossa su spinta intensa (MG1+MG2 kW)", "Shift upper strip green on heavy regen, red on hard acceleration") },
                        { key: "alert_turn",    val: alertTurn,    title: tr("Flash Quattro Frecce (Ambra)", "Hazard Accent Flash (Amber)"), sub: tr("Accento ambra su emergenza/hazard (can1 0x413; frecce L/R solo su C-CAN)", "Amber accent flash on hazard switch (can1 0x413; L/R blinkers stay on C-CAN)") },
                        { key: "alert_bsm",     val: alertBsm,     title: tr("Allerta Blind-Spot (BCW/BCA)", "Blind-Spot Warning Flash (BCW)"), sub: tr("Flash rosso ad alta visibilità su avviso angolo cieco", "High-visibility red flash during blind-spot warnings") },
                        { key: "alert_door",    val: alertDoor,    title: tr("Luce Welcome Porta Aperta", "Door-Open Welcome Glow"), sub: tr("Illuminazione chiara di benvenuto all'apertura di una portiera", "Bright welcome glow whenever a door opens") },
                        { key: "bright_sync",   val: brightSync,   title: tr("Sincronizza Luminosità (3–10)", "Dynamic Brightness Sync (3–10)"), sub: tr("Scala la luminosità ambientale con velocità ed energia audio", "Modulate ambient brightness with vehicle speed & music energy") }
                    ]
                    delegate: Rectangle {
                        width: parent.width
                        height: 70
                        radius: 14
                        color: rowMa.pressed ? cRowPressed : cCardBg
                        border.color: cDivider
                        border.width: 1

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 24
                            anchors.right: swPill.left; anchors.rightMargin: 20
                            spacing: 2
                            Text {
                                text: modelData.title
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 26
                                elide: Text.ElideRight
                                width: parent.width
                            }
                            Text {
                                text: modelData.sub
                                color: cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 19
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        // Native Hyundai Switch Pill
                        Rectangle {
                            id: swPill
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right; anchors.rightMargin: 24
                            width: 96; height: 44; radius: 22
                            color: modelData.val ? cAccent : cSwitchOff
                            Rectangle {
                                width: 36; height: 36; radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                x: modelData.val ? (parent.width - width - 4) : 4
                                color: "#FFFFFF"
                            }
                        }

                        MouseArea {
                            id: rowMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                var nextVal = modelData.val ? 0 : 1;
                                sendCmd("/mode?" + modelData.key + "=" + nextVal,
                                        modelData.title + (nextVal ? ": ON" : ": OFF"));
                            }
                        }
                    }
                }
            }
        }

        // ---------------- TAB 2: BCM EEPROM WEAR PROTECTION ----------------
        Item {
            anchors.fill: parent
            anchors.margins: 28
            visible: currentTab === 2

            Column {
                anchors.fill: parent
                spacing: 20

                Text {
                    text: tr("Profilo di protezione EEPROM BCM", "BCM EEPROM Wear Profile")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: 30
                }

                Row {
                    width: parent.width
                    spacing: 18

                    Repeater {
                        model: [
                            { id: "safe",     title: "Safe (2.0 s)",     sub: tr("≤ 0.5 Hz · max 1.800 TX/ora\nConsigliato per uso quotidiano", "≤ 0.5 Hz · max 1,800 TX/hr\nRecommended for daily driving"), badge: tr("SICURO", "SAFE"), col: cTeal },
                            { id: "balanced", title: "Balanced (1.0 s)", sub: tr("≤ 1.0 Hz · max 3.600 TX/ora\nTransizioni musicali morbide", "≤ 1.0 Hz · max 3,600 TX/hr\nSmooth phrase transitions"), badge: tr("MEDIO", "BALANCED"), col: cAccent },
                            { id: "pulse",    title: "Pulse (0.4 s)",    sub: tr("≤ 2.5 Hz · max 7.200 TX/ora\nSolo demo brevi (più scritture)", "≤ 2.5 Hz · max 7,200 TX/hr\nShort demos only (higher wear)"), badge: "DEMO", col: cWarn }
                        ]
                        delegate: Rectangle {
                            property bool sel: appRoot.curProfile === modelData.id
                            width: (rightPane.width - 56 - 36) / 3
                            height: 175; radius: 16
                            color: pMa.pressed ? cBtnPressed : (sel ? cRailActiveBg : cCardBg)
                            border.color: sel ? modelData.col : cBtnBorder
                            border.width: sel ? 3 : 1

                            Rectangle {
                                anchors.top: parent.top; anchors.topMargin: 18
                                anchors.right: parent.right; anchors.rightMargin: 18
                                width: 112; height: 32; radius: 16
                                color: sel ? modelData.col : cBtnBg
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.badge
                                    color: sel ? "#FFFFFF" : cTextSub
                                    font.family: "HKMC_FONT_B"
                                    font.pixelSize: 18
                                }
                            }

                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 22
                                anchors.right: parent.right; anchors.rightMargin: 22
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                                spacing: 10
                                Text {
                                    text: modelData.title
                                    color: sel ? modelData.col : cTextStrong
                                    font.family: "HKMC_FONT_B"
                                    font.pixelSize: 30
                                }
                                Text {
                                    text: modelData.sub
                                    color: cTextSub
                                    font.family: "HKMC_FONT_R"
                                    font.pixelSize: 21
                                    wrapMode: Text.WordWrap
                                    width: parent.width
                                }
                            }

                            MouseArea {
                                id: pMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    sendCmd("/mode?profile=" + modelData.id, tr("Profilo: ", "Profile: ") + modelData.title);
                                }
                            }
                        }
                    }
                }

                // Live TX / Wear Telemetry Card
                Rectangle {
                    width: parent.width; height: 220; radius: 16
                    color: cCardBg
                    border.color: cDivider; border.width: 1

                    Column {
                        anchors.fill: parent; anchors.margins: 24
                        spacing: 16

                        Row {
                            width: parent.width
                            Text {
                                width: parent.width * 0.55
                                text: tr("Budget TX ultimi 60 minuti", "Rolling 60-Minute TX Budget")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 26
                            }
                            Text {
                                width: parent.width * 0.45
                                horizontalAlignment: Text.AlignRight
                                text: txLastHour + " / " + maxTxPerHour + "  (" + minIntervalMs + " ms cooldown)"
                                color: eepromSafe ? cTeal : cWarn
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 25
                            }
                        }

                        // Progress bar
                        Rectangle {
                            width: parent.width; height: 18; radius: 9
                            color: cSwitchOff
                            Rectangle {
                                width: Math.min(parent.width, Math.max(8, parent.width * (txLastHour / Math.max(1, maxTxPerHour))))
                                height: parent.height; radius: 9
                                color: eepromSafe ? cTeal : cWarn
                            }
                        }

                        Row {
                            width: parent.width
                            spacing: 28
                            Text {
                                text: "Upper TX: " + txUpper
                                color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                            Text {
                                text: "Lower TX: " + txLower
                                color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                            Text {
                                text: "Bright TX: " + txBright
                                color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                            Text {
                                text: tr("Filtrati: ", "Rate-limited: ") + txRateLimited
                                color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                        }

                        Text {
                            width: parent.width
                            color: bridgeConnected ? cTeal : cDanger
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                            text: bridgeConnected
                                  ? tr("Bridge AppSetup QML connesso · CAN 0x4AD / 0x05F gestiti nativamente con idle-reset 120 ms.",
                                       "AppSetup QML bridge connected · Native CAN 0x4AD / 0x05F with 120 ms idle-reset.")
                                  : tr("Bridge AppSetup non connesso: riavvia AppSetup o l'unità per caricare il bridge QML.",
                                       "AppSetup bridge not connected: restart AppSetup or reboot to load the QML bridge.")
                        }
                    }
                }
            }
        }

        // ---------------- TAB 3: LIVE TELEMETRY & BENCH TEST ----------------
        Item {
            anchors.fill: parent
            anchors.margins: 28
            visible: currentTab === 3

            Column {
                anchors.fill: parent
                spacing: 18

                // Live Signal Cards Row
                Row {
                    width: parent.width; spacing: 18

                    // Vehicle Telemetry Card
                    Rectangle {
                        width: (parent.width - 18) * 0.52; height: 260; radius: 16
                        color: cCardBg; border.color: cDivider; border.width: 1
                        Column {
                            anchors.fill: parent; anchors.margins: 22; spacing: 12
                            Text { text: tr("Telemetria CAN / D-Bus", "Vehicle CAN / D-Bus Telemetry"); color: cTextStrong; font.family: "HKMC_FONT_B"; font.pixelSize: 26 }
                            Text { text: tr("Velocità: ", "Speed: ") + speedKmh.toFixed(1) + " km/h  (" + speedSource + ")"; color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 24 }
                            Text { text: "EV SoC: " + (evSoc >= 0 ? (evSoc.toFixed(1) + "%") : "--") + (evCharging ? (evDcCharging ? ("  · DC " + evChargeKw.toFixed(0) + " kW") : ("  · AC " + evChargeKw.toFixed(1) + " kW")) : tr("  · Non in carica", "  · Not charging")); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 24 }
                            Text { text: tr("Potenza motori: ", "Drivetrain power: ") + (evPowerValid ? ((evPowerKw > 0 ? "+" : "") + evPowerKw + " kW") : "--"); color: evPowerValid ? (evPowerKw < -15 ? cTeal : (evPowerKw > 100 ? cDanger : cAccent)) : cTextSub; font.family: "HKMC_FONT_B"; font.pixelSize: 24 }
                            Text { text: tr("Avvisi: ", "Signals: ") + "Turn=" + (turnLeft ? "L" : (turnRight ? "R" : "-")) + "  BSM=" + (bsmWarn ? "ON" : "off") + "  Door=" + (doorOpen ? "OPEN" : "closed"); color: activeAlert !== "none" ? cWarn : cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 22 }
                        }
                    }

                    // Audio DSP Spectrum Card
                    Rectangle {
                        width: (parent.width - 18) * 0.48; height: 260; radius: 16
                        color: cCardBg; border.color: cDivider; border.width: 1
                        Column {
                            anchors.fill: parent; anchors.margins: 22; spacing: 14
                            Row {
                                width: parent.width
                                Text { width: parent.width * 0.65; text: "ALSA PCM DSP"; color: cTextStrong; font.family: "HKMC_FONT_B"; font.pixelSize: 26 }
                                Text { width: parent.width * 0.35; horizontalAlignment: Text.AlignRight; text: audioActive ? (audioBeat ? "BEAT!" : "LIVE") : tr("SILENZIO", "IDLE"); color: audioActive ? cTeal : cTextSub; font.family: "HKMC_FONT_B"; font.pixelSize: 24 }
                            }
                            Repeater {
                                model: [
                                    { lbl: "Bass",   v: audioBass,   col: "#E800FE" },
                                    { lbl: "Mid",    v: audioMid,    col: "#00B4FF" },
                                    { lbl: "High",   v: audioHigh,   col: "#14D4B6" },
                                    { lbl: "Energy", v: audioEnergy, col: "#F59E0B" }
                                ]
                                delegate: Row {
                                    width: parent.width; spacing: 14
                                    Text { width: 92; text: modelData.lbl; color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 22; anchors.verticalCenter: parent.verticalCenter }
                                    Rectangle {
                                        width: parent.width - 106; height: 20; radius: 10
                                        color: cSwitchOff; anchors.verticalCenter: parent.verticalCenter
                                        Rectangle {
                                            width: Math.max(6, parent.width * Math.min(1.0, Math.max(0.0, modelData.v)))
                                            height: parent.height; radius: 10
                                            color: modelData.col
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Quick Bench / Demo Simulation Bar
                Text {
                    text: tr("Test rapido (simulazione da fermo)", "Quick Demo / Bench Simulation")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: 26
                }

                Row {
                    width: parent.width; spacing: 14
                    Repeater {
                        model: [
                            { label: "0 km/h",    q: "/sim?speed=0" },
                            { label: "60 km/h",   q: "/sim?speed=60" },
                            { label: "130 km/h",  q: "/sim?speed=130" },
                            { label: "Charge 35%", q: "/sim?charging=1&soc=35" },
                            { label: "Regen -75kW", q: "/sim?power=-75" },
                            { label: "BSM Flash", q: "/sim?bsm=1" },
                            { label: tr("Reset Sim", "Clear Sim"), q: "/sim?clear=1" }
                        ]
                        delegate: Rectangle {
                            width: (rightPane.width - 56 - 14 * 6) / 7
                            height: 74; radius: 14
                            color: sMa.pressed ? cBtnPressed : cBtnBg
                            border.color: sMa.pressed ? cAccent : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: sMa.pressed ? cAccent : cTextStrong
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 22
                            }
                            MouseArea {
                                id: sMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    sendCmd(modelData.q, modelData.label);
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---------------- TAB 4: SETTINGS (PERSISTENT LANGUAGE + APP INFO) ----------------
        Item {
            anchors.fill: parent
            anchors.margins: 28
            visible: currentTab === 4

            Column {
                anchors.fill: parent
                spacing: 0

                Item {
                    width: parent.width; height: 64
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: tr("Lingua interfaccia", "Interface Language")
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 30
                    }
                }

                Rectangle {
                    width: parent.width; height: 112; radius: 14
                    property bool selected: appLang === "it"
                    color: langItMa.pressed ? cRowPressed : (selected ? cRailActiveBg : cCardBg)
                    border.color: selected ? cAccent : cDivider
                    border.width: selected ? 2 : 1

                    Rectangle {
                        id: radioIt
                        anchors.left: parent.left; anchors.leftMargin: 32
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 40; radius: 20
                        color: "transparent"
                        border.color: parent.selected ? cAccent : cBtnBorder
                        border.width: parent.selected ? 3 : 2
                        Rectangle {
                            visible: parent.parent.selected
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: cAccent
                        }
                    }

                    Column {
                        anchors.left: radioIt.right; anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: "Italiano"
                            color: parent.parent.selected ? cAccent : cTextStrong
                            font.family: parent.parent.selected ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 34
                        }
                        Text {
                            text: "Italian"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }

                    MouseArea {
                        id: langItMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("it"); }
                    }
                }

                Item { width: 1; height: 14 }

                Rectangle {
                    width: parent.width; height: 112; radius: 14
                    property bool selected: appLang === "en"
                    color: langEnMa.pressed ? cRowPressed : (selected ? cRailActiveBg : cCardBg)
                    border.color: selected ? cAccent : cDivider
                    border.width: selected ? 2 : 1

                    Rectangle {
                        id: radioEn
                        anchors.left: parent.left; anchors.leftMargin: 32
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 40; radius: 20
                        color: "transparent"
                        border.color: parent.selected ? cAccent : cBtnBorder
                        border.width: parent.selected ? 3 : 2
                        Rectangle {
                            visible: parent.parent.selected
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: cAccent
                        }
                    }

                    Column {
                        anchors.left: radioEn.right; anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: "English"
                            color: parent.parent.selected ? cAccent : cTextStrong
                            font.family: parent.parent.selected ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 34
                        }
                        Text {
                            text: "Inglese"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }

                    MouseArea {
                        id: langEnMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("en"); }
                    }
                }

                Item { width: 1; height: 26 }

                Rectangle {
                    width: parent.width; height: 146; radius: 14
                    color: cCardBg
                    border.color: cDivider; border.width: 1

                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 28
                        anchors.right: parent.right; anchors.rightMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Text {
                            text: tr("Informazioni app", "App Information")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 28
                        }
                        Text {
                            text: "luce v0.2  ·  Hyundai IONIQ 6 Gen5W_L 260128  ·  GPL-3.0"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                        Text {
                            text: tr("Lingua, modalità, profilo BCM e avvisi vengono salvati automaticamente in /rw_data/luce/settings.conf.",
                                     "Language, mode, BCM profile, and alert toggles are persisted automatically in /rw_data/luce/settings.conf.")
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 20
                            wrapMode: Text.WordWrap
                            width: parent.width
                        }
                    }
                }
            }
        }
    }

    // Bottom floating toast
    Rectangle {
        visible: toastText.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 24
        height: 58; radius: 29
        width: Math.min(1200, toastLbl.implicitWidth + 64)
        color: toastIsError ? cToastErrBg : cToastBg
        z: 50
        Text {
            id: toastLbl
            anchors.centerIn: parent
            text: toastText
            color: "#FFFFFF"
            font.family: "HKMC_FONT_R"
            font.pixelSize: 26
        }
    }
}
