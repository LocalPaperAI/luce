    /* === GEN5W_AMBIENT_SYNC_BRIDGE_START === */
    Item {
        id: ambientSyncBridge
        visible: false

        property int lastSeq: -1
        property int lastFixOemSeq: 0
        property string lastAppliedZone: ""
        property int sentSingle: -1
        property int sentUpper: -1
        property int sentLower: -1
        property int sentBright: -1
        property string ackProp: ""
        property int ackVal: -1
        property double ackDeadlineMs: 0
        property bool initialReported: false
        property bool inFlight: false
        property int staleTicks: 0
        property int reportTick: 0
        property double lastWriteMs: 0
        property double timerHoldSinceMs: 0
        property var opQueue: []

        function isCustomMoodIndex(mc) {
            if (mc < 0) return true
            if (typeof AppSetting_Enum !== "undefined") {
                if (mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_RADIO_BTN ||
                    mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_COLOR ||
                    mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_RADIO_BTN_DUAL ||
                    mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_COLOR_DUAL ||
                    mc === AppSetting_Enum.IDXU_COLOR_HMC_CUSTOM_RADIO_BTN ||
                    mc === AppSetting_Enum.IDXU_COLOR_HMC_CUSTOM_COLOR ||
                    mc === AppSetting_Enum.HMC_IDXU_COLOR_CUSTOM_RADIO_BTN_DUAL ||
                    mc === AppSetting_Enum.HMC_IDXU_COLOR_CUSTOM_COLOR_DUAL) {
                    return true
                }
                return false
            }
            return (mc === 7 || mc === 8 || mc === 9 || mc === 20)
        }

        function isSingleCustomMoodIndex(mc) {
            if (typeof AppSetting_Enum !== "undefined") {
                return (mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_RADIO_BTN ||
                        mc === AppSetting_Enum.IDXU_COLOR_CUSTOM_COLOR ||
                        mc === AppSetting_Enum.IDXU_COLOR_HMC_CUSTOM_RADIO_BTN ||
                        mc === AppSetting_Enum.IDXU_COLOR_HMC_CUSTOM_COLOR)
            }
            return (mc === 7 || mc === 8)
        }

        function isSetupUiOpen() {
            try {
                if (typeof AppSettingModel !== "undefined" && AppSettingModel !== null) {
                    return (AppSettingModel.isSetupShowed && !AppSettingModel.hideWindow) ? 1 : 0
                }
            } catch (e) {}
            return 0
        }

        function detectWheelMode(tbl) {
            /* Match AppSetup's exact CAN TX assembly (mmusSetUSMCANMicomRecv3DHigh @ 0x548386):
             *   - If currentBuyer != E_BUYER_KMC (!AppSettingModel.isKMC, i.e. Hyundai IONIQ 6),
             *     CAN TX unconditionally indexes 0x9f3ca0 / 0x9f42a0 (LUT_NEW_HMC_64 -> mode 1),
             *     regardless of usmLightAmbientLightColorMode!
             *   - Only on Kia (AppSettingModel.isKMC === true) does CAN TX switch between
             *     LUT_NEW_HMC_64 (1) and LUT_LEGACY_64 (0). */
            try {
                if (typeof AppSettingModel !== "undefined" && AppSettingModel !== null) {
                    if (!AppSettingModel.isKMC) return 1
                }
            } catch (e0) {}
            try {
                if (tbl && tbl.length >= 64 && tbl[0] && tbl[0].length >= 3) {
                    return (tbl[0][1] > 150) ? 1 : 0
                }
            } catch (e1) {}
            return -1
        }

        function isKiaVehicle() {
            try {
                if (typeof AppSettingModel !== "undefined" && AppSettingModel !== null) {
                    return (AppSettingModel.isKMC === true) ? 1 : 0
                }
            } catch (e) {}
            return 0
        }

        function supportsDualZone() {
            try {
                if (typeof modelUsm === "undefined" || modelUsm === null) return 0
                if (typeof modelUsm.usmLightsCustomColorUpper === "undefined") return 0
                var lst = modelUsm.listLightsColor
                if (lst && typeof lst.length === "number" && lst.length > 0 && typeof AppSetting_Enum !== "undefined") {
                    var isKia = isKiaVehicle()
                    var singleIdx = isKia
                        ? AppSetting_Enum.IDXU_COLOR_CUSTOM_RADIO_BTN
                        : AppSetting_Enum.IDXU_COLOR_HMC_CUSTOM_RADIO_BTN
                    var dualIdx = isKia
                        ? AppSetting_Enum.IDXU_COLOR_CUSTOM_RADIO_BTN_DUAL
                        : AppSetting_Enum.HMC_IDXU_COLOR_CUSTOM_RADIO_BTN_DUAL
                    var hasSingle = false
                    var hasDual = false
                    if (typeof singleIdx === "number" && singleIdx >= 0 && singleIdx < lst.length &&
                        lst[singleIdx] && lst[singleIdx].itemVisible === true) {
                        hasSingle = true
                    }
                    if (typeof dualIdx === "number" && dualIdx >= 0 && dualIdx < lst.length &&
                        lst[dualIdx] && lst[dualIdx].itemVisible === true) {
                        hasDual = true
                    }
                    if (hasDual) return 1
                    if (hasSingle) return 0
                    /* Neither custom item is visible yet (e.g. before BCM USM options arrive); keep default dual. */
                    return 1
                }
                return 1
            } catch (e) {}
            return 0
        }

        function reportState(onDone) {
            if (typeof modelUsm === "undefined" || modelUsm === null) return
            try {
                var hasDual = supportsDualZone()
                var isKia = isKiaVehicle()
                var u = hasDual ? modelUsm.usmLightsCustomColorUpper : modelUsm.usmLightsCustomColor
                var l = hasDual ? modelUsm.usmLightsCustomColorBottom : modelUsm.usmLightsCustomColor
                var s = modelUsm.usmLightsCustomColor
                var mc = modelUsm.usmLightIndoorMoodColor
                var b = modelUsm.usmLightIndoorMoodBrightness
                var dl = modelUsm.usmLightsLinkDriveMode ? 1 : 0
                var sl = modelUsm.usmLightsSyncLightWithSpeed ? 1 : 0
                var cm = detectWheelMode(modelUsm.usmLightsSingleCustomColorTable)
                var dcm = hasDual ? detectWheelMode(modelUsm.usmLightsDualCustomColorTable) : cm
                var busy = isSetupUiOpen()
                var url = "http://127.0.0.1:8790/report?upper=" + u +
                          "&lower=" + l +
                          "&single=" + s +
                          "&mood_color=" + mc +
                          "&bright=" + b +
                          "&drive_link=" + dl +
                          "&speed_link=" + sl +
                          "&busy=" + busy +
                          "&has_dual=" + hasDual +
                          "&is_kia=" + isKia
                if (cm >= 0) url += "&color_mode=" + cm
                if (dcm >= 0) url += "&dual_color_mode=" + dcm

                var xhr = new XMLHttpRequest()
                xhr.onreadystatechange = function() {
                    if (xhr.readyState === 4) {
                        initialReported = true
                        if (typeof onDone === "function") onDone()
                    }
                }
                xhr.open("GET", url, true)
                xhr.send()
            } catch (e) {}
        }

        function enqueueColorWrite(propName, targetVal, lastSentVal, mustForce) {
            if (targetVal < 0 || targetVal > 63) return
            var cur = modelUsm[propName]
            /* Skip if already sent or already active on BCM (unless forced by mode/zone/preset switch) */
            if (!mustForce && (targetVal === lastSentVal || cur === targetVal)) return

            /* AppSetup C++ setters early-return with zero CAN TX if newVal == cachedVal.
             * When forced and cachedVal already matches targetVal, pre-nudge by 1 neighbor index. */
            if (mustForce && cur === targetVal) {
                var nudge = (targetVal >= 63) ? 62 : (targetVal + 1)
                opQueue.push({ prop: propName, val: nudge, waitAck: true })
            }
            opQueue.push({ prop: propName, val: targetVal, waitAck: true })
        }

        function enqueueCmd(cmd) {
            if (typeof modelUsm === "undefined" || modelUsm === null) return

            if (cmd.fix_oem_seq && cmd.fix_oem_seq > lastFixOemSeq) {
                lastFixOemSeq = cmd.fix_oem_seq
                opQueue = []
                if (modelUsm.usmLightsLinkDriveMode) {
                    opQueue.push({ prop: "usmLightsLinkDriveMode", val: false, waitAck: false })
                }
                if (modelUsm.usmLightsSyncLightWithSpeed) {
                    opQueue.push({ prop: "usmLightsSyncLightWithSpeed", val: false, waitAck: false })
                }
            }

            if (!cmd.active && !cmd.restore) return

            var kept = []
            for (var i = 0; i < opQueue.length; i++) {
                if (opQueue[i].prop === "usmLightsLinkDriveMode" ||
                    opQueue[i].prop === "usmLightsSyncLightWithSpeed") {
                    kept.push(opQueue[i])
                }
            }
            opQueue = kept

            if (cmd.restore) {
                lastAppliedZone = ""
                sentSingle = -1; sentUpper = -1; sentLower = -1; sentBright = -1
                var mc = (typeof cmd.mood_color === "number") ? cmd.mood_color : -1
                if (mc >= 0 && !isCustomMoodIndex(mc)) {
                    /* Restore exact OEM Preset (e.g. Polar White / Ocean Blue) */
                    if (modelUsm.usmLightIndoorMoodColor === mc) {
                        enqueueColorWrite("usmLightsCustomColor", (cmd.single >= 0 && cmd.single < 64) ? cmd.single : 8, -1, true)
                    }
                    opQueue.push({ prop: "usmLightIndoorMoodColor", val: mc, waitAck: false })
                } else if (!supportsDualZone() || (mc >= 0 && isSingleCustomMoodIndex(mc))) {
                    var rs = (typeof cmd.single === "number" && cmd.single >= 0 && cmd.single < 64) ? cmd.single : cmd.upper
                    enqueueColorWrite("usmLightsCustomColor", rs, -1, true)
                } else {
                    enqueueColorWrite("usmLightsCustomColorUpper", cmd.upper, -1, true)
                    enqueueColorWrite("usmLightsCustomColorBottom", cmd.lower, -1, true)
                }
                if (cmd.brightness >= 1 && cmd.brightness <= 10) {
                    opQueue.push({ prop: "usmLightIndoorMoodBrightness", val: cmd.brightness, waitAck: false })
                }
                return
            }

            var curMc = modelUsm.usmLightIndoorMoodColor
            var onPreset = !isCustomMoodIndex(curMc)
            var effZone = (cmd.zone === "single" || !supportsDualZone()) ? "single" : "dual"
            var zoneSwitch = (lastAppliedZone !== effZone)
            var mustForce = (!!cmd.force) || zoneSwitch || onPreset

            if (effZone === "single") {
                enqueueColorWrite("usmLightsCustomColor", cmd.upper, sentSingle, mustForce)
                sentSingle = cmd.upper
                lastAppliedZone = "single"
            } else {
                enqueueColorWrite("usmLightsCustomColorUpper", cmd.upper, sentUpper, mustForce)
                enqueueColorWrite("usmLightsCustomColorBottom", cmd.lower, sentLower, mustForce)
                sentUpper = cmd.upper
                sentLower = cmd.lower
                lastAppliedZone = "dual"
            }

            if (cmd.apply_bright && cmd.brightness >= 1 && cmd.brightness <= 10) {
                if (mustForce || (cmd.brightness !== sentBright && modelUsm.usmLightIndoorMoodBrightness !== cmd.brightness)) {
                    opQueue.push({ prop: "usmLightIndoorMoodBrightness", val: cmd.brightness, waitAck: false })
                    sentBright = cmd.brightness
                }
            }
        }

        function applyOnePending() {
            if (typeof modelUsm === "undefined" || modelUsm === null) return
            if (opQueue.length === 0) return
            if (isSetupUiOpen() === 1) return

            var now = Date.now()
            /* AppSetup dual-zone setters send BOTH 0x4AD and 0x05F using cached partner member
             * (updated only when BCM 0x455/0x3FD feedback arrives on can0, ~250-500ms).
             * Waiting for modelUsm[ackProp] === ackVal (up to 780ms fallback) ensures Upper
             * and Lower NEVER clobber each other back to stale colors! */
            if ((now - lastWriteMs) < 320) return

            if (ackProp.length > 0 && now < ackDeadlineMs) {
                try {
                    if (modelUsm[ackProp] !== ackVal) return
                } catch (e0) {}
            }
            ackProp = ""

            try {
                if (typeof modelUsm.isSettingTimerRunning === "function" && modelUsm.isSettingTimerRunning()) {
                    if (timerHoldSinceMs === 0) timerHoldSinceMs = now
                    if ((now - timerHoldSinceMs) < 900) return
                }
            } catch (e) {}
            timerHoldSinceMs = 0

            var op = opQueue.shift()
            lastWriteMs = now
            if (op.waitAck) {
                ackProp = op.prop
                ackVal = op.val
                ackDeadlineMs = now + 780
            }
            try {
                modelUsm[op.prop] = op.val
            } catch (e2) {}

            if (op.prop === "usmLightsLinkDriveMode" || op.prop === "usmLightsSyncLightWithSpeed") {
                reportTick = 1
            }
        }

        function pollDaemon() {
            if (inFlight) {
                staleTicks++
                if (staleTicks > 20) {
                    inFlight = false
                    staleTicks = 0
                }
                return
            }
            inFlight = true
            staleTicks = 0
            try {
                var xhr = new XMLHttpRequest()
                xhr.onreadystatechange = function() {
                    if (xhr.readyState !== 4) return
                    inFlight = false
                    if (xhr.status !== 200 || !xhr.responseText) return
                    try {
                        var cmd = JSON.parse(xhr.responseText)
                        var hasNewCmd = (cmd.seq !== lastSeq)
                        var hasNewFix = (cmd.fix_oem_seq && cmd.fix_oem_seq > lastFixOemSeq)
                        if (!hasNewCmd && !hasNewFix) return
                        lastSeq = cmd.seq
                        enqueueCmd(cmd)
                        /* Dispatch first pending op immediately on XHR arrival (~10ms latency!) */
                        applyOnePending()
                    } catch (e) {}
                }
                xhr.open("GET", "http://127.0.0.1:8790/cmd", true)
                xhr.send()
            } catch (e) {
                inFlight = false
            }
        }

        Timer {
            id: ambientSyncTimer
            interval: 100
            repeat: true
            running: true
            onTriggered: {
                if (!ambientSyncBridge.initialReported) {
                    if ((ambientSyncBridge.reportTick % 5) === 0) {
                        ambientSyncBridge.reportState(function() { ambientSyncBridge.pollDaemon() })
                    }
                    ambientSyncBridge.reportTick++
                    return
                }
                if ((ambientSyncBridge.reportTick % 25) === 0) {
                    ambientSyncBridge.reportState()
                }
                ambientSyncBridge.reportTick++
                ambientSyncBridge.applyOnePending()
                ambientSyncBridge.pollDaemon()
            }
        }
    }
    /* === GEN5W_AMBIENT_SYNC_BRIDGE_END === */
