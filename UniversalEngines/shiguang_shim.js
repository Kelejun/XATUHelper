// XATune ShiGuang / AndroidBridge compatibility shim (cross-platform iOS & Android)
// Translates shiguang_warehouse school-specific adapter scripts to XATune's standard result format.
(function (global) {
    "use strict";

    function safeJsonParse(input) {
        if (input == null) return null;
        if (typeof input === "object") return input;
        if (typeof input !== "string") return null;
        try {
            return JSON.parse(input);
        } catch (_) {
            return null;
        }
    }

    function pad2(n) {
        return n < 10 ? "0" + n : String(n);
    }

    function normalizeTimeText(raw) {
        const s = String(raw || "").trim().replace("：", ":");
        const m = s.match(/^(\d{1,2}):(\d{1,2})/);
        if (!m) return "";
        const h = parseInt(m[1], 10);
        const min = parseInt(m[2], 10);
        if (Number.isNaN(h) || Number.isNaN(min) || h < 0 || h > 23 || min < 0 || min > 59) return "";
        return pad2(h) + ":" + pad2(min);
    }

    function timeToMinutes(hhmm) {
        const norm = normalizeTimeText(hhmm);
        if (!norm) return -1;
        const parts = norm.split(":");
        return parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
    }

    function todayYMD() {
        const d = new Date();
        return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate());
    }

    function normalizeDateYMD(raw) {
        if (!raw) return null;
        const s = String(raw).trim().replace(/[./年]/g, "-").replace(/月/g, "-").replace(/日/g, "");
        const m = s.match(/(\d{4})-(\d{1,2})-(\d{1,2})/);
        if (!m) return null;
        const y = parseInt(m[1], 10);
        const mo = parseInt(m[2], 10);
        const da = parseInt(m[3], 10);
        if (y < 2000 || y > 2100 || mo < 1 || mo > 12 || da < 1 || da > 31) return null;
        return y + "-" + pad2(mo) + "-" + pad2(da);
    }

    function normalizeTimeSlots(presetRaw, comboRaw) {
        const byPeriod = new Map();

        function applyList(list) {
            if (!Array.isArray(list)) return;
            for (let i = 0; i < list.length; i++) {
                const item = list[i];
                if (!item || typeof item !== "object") continue;
                const period = parseInt(item.number ?? item.period ?? item.section ?? (i + 1), 10);
                const start = normalizeTimeText(item.startTime ?? item.start);
                const end = normalizeTimeText(item.endTime ?? item.end);
                if (!Number.isNaN(period) && period >= 1 && period <= 16 && start && end) {
                    byPeriod.set(period, { period, start, end });
                }
            }
        }

        applyList(presetRaw);

        if (comboRaw && typeof comboRaw === "object") {
            const schedules = Array.isArray(comboRaw.publicSchedules)
                ? comboRaw.publicSchedules
                : (Array.isArray(comboRaw.schedules) ? comboRaw.schedules : []);
            const today = todayYMD();
            let matched = null;
            for (const sch of schedules) {
                if (!sch || typeof sch !== "object") continue;
                const sDate = normalizeDateYMD(sch.startDate);
                const eDate = normalizeDateYMD(sch.endDate);
                if (sDate && eDate && today >= sDate && today <= eDate) {
                    matched = sch;
                    break;
                }
            }
            if (matched && Array.isArray(matched.timeSlots)) {
                applyList(matched.timeSlots);
            }
        }

        return Array.from(byPeriod.values()).sort((a, b) => a.period - b.period);
    }

    function mapCustomTimeToPeriods(startStr, endStr, timeSlots) {
        const sMin = timeToMinutes(startStr);
        const eMin = timeToMinutes(endStr);
        if (sMin < 0 || eMin < 0 || !Array.isArray(timeSlots) || timeSlots.length === 0) {
            return null;
        }
        let bestStart = timeSlots[0].period;
        let bestStartDiff = Infinity;
        let bestEnd = timeSlots[0].period;
        let bestEndDiff = Infinity;

        for (const slot of timeSlots) {
            const ss = timeToMinutes(slot.start);
            const se = timeToMinutes(slot.end);
            if (ss >= 0) {
                const diff = Math.abs(ss - sMin);
                if (diff < bestStartDiff) {
                    bestStartDiff = diff;
                    bestStart = slot.period;
                }
            }
            if (se >= 0) {
                const diff = Math.abs(se - eMin);
                if (diff < bestEndDiff) {
                    bestEndDiff = diff;
                    bestEnd = slot.period;
                }
            }
        }
        if (bestEnd < bestStart) bestEnd = bestStart;
        return { startPeriod: bestStart, endPeriod: bestEnd };
    }

    function normalizeWeeks(rawWeeks) {
        if (Array.isArray(rawWeeks)) {
            const set = new Set();
            for (const w of rawWeeks) {
                const n = parseInt(w, 10);
                if (!Number.isNaN(n) && n >= 1 && n <= 30) set.add(n);
            }
            return Array.from(set).sort((a, b) => a - b);
        }
        if (typeof rawWeeks === "string" && global.__XATUNE_COMMON__ && typeof global.__XATUNE_COMMON__.parseWeeks === "function") {
            return global.__XATUNE_COMMON__.parseWeeks(rawWeeks);
        }
        return [];
    }

    function normalizeCourses(rawCourses, timeSlots) {
        if (!Array.isArray(rawCourses)) return [];
        const out = [];
        const seen = new Set();

        for (const item of rawCourses) {
            if (!item || typeof item !== "object") continue;
            const name = String(item.name ?? item.courseName ?? "").trim();
            if (!name) continue;
            const teacher = String(item.teacher ?? "").trim();
            const room = String(item.position ?? item.room ?? item.location ?? "").trim();
            const day = parseInt(item.day ?? item.dayOfWeek, 10);
            if (Number.isNaN(day) || day < 1 || day > 7) continue;

            let startPeriod = parseInt(item.startSection ?? item.startPeriod ?? item.sectionStart, 10);
            let endPeriod = parseInt(item.endSection ?? item.endPeriod ?? item.sectionEnd, 10);

            if ((Number.isNaN(startPeriod) || startPeriod < 1) && Array.isArray(item.sections) && item.sections.length > 0) {
                const nums = item.sections.map((x) => parseInt(x, 10)).filter((x) => !Number.isNaN(x) && x >= 1);
                if (nums.length > 0) {
                    startPeriod = Math.min(...nums);
                    endPeriod = Math.max(...nums);
                }
            }

            if ((Number.isNaN(startPeriod) || startPeriod < 1) && (item.isCustomTime || item.customStartTime)) {
                const mapped = mapCustomTimeToPeriods(item.customStartTime, item.customEndTime, timeSlots);
                if (mapped) {
                    startPeriod = mapped.startPeriod;
                    endPeriod = mapped.endPeriod;
                }
            }

            if (Number.isNaN(startPeriod) || startPeriod < 1) continue;
            if (Number.isNaN(endPeriod) || endPeriod < startPeriod) endPeriod = startPeriod;
            if (startPeriod > 16) continue;
            if (endPeriod > 16) endPeriod = 16;

            const weeks = normalizeWeeks(item.weeks);
            if (weeks.length === 0) continue;

            const key = `${name}|${teacher}|${room}|${day}|${startPeriod}|${endPeriod}|${weeks.join(",")}`;
            if (seen.has(key)) continue;
            seen.add(key);

            out.push({
                name,
                teacher,
                room,
                day,
                startPeriod,
                endPeriod,
                weeks,
            });
        }
        return out;
    }

    function postNativeMessage(payload) {
        // 1. Optional test mock (Node.js verification)
        if (global.__XATUNE_SHIGUANG_MOCK__ && typeof global.__XATUNE_SHIGUANG_MOCK__.handle === "function") {
            return Promise.resolve(global.__XATUNE_SHIGUANG_MOCK__.handle(payload));
        }
        // 2. iOS WKScriptMessageHandlerWithReply
        const wkHandler = global.webkit && global.webkit.messageHandlers && global.webkit.messageHandlers.xatuneBridge;
        if (wkHandler && typeof wkHandler.postMessage === "function") {
            return Promise.resolve(wkHandler.postMessage(payload));
        }
        // 3. Cross-platform Android hook
        if (global.__XATUNE_NATIVE_BRIDGE__ && typeof global.__XATUNE_NATIVE_BRIDGE__.postMessage === "function") {
            return Promise.resolve(global.__XATUNE_NATIVE_BRIDGE__.postMessage(payload));
        }
        // Fallback when no native UI handler is attached
        if (payload.type === "alert") return Promise.resolve(true);
        if (payload.type === "singleSelection") {
            const idx = typeof payload.defaultIndex === "number" ? payload.defaultIndex : 0;
            return Promise.resolve(idx);
        }
        if (payload.type === "prompt") return Promise.resolve(payload.defaultText ?? "");
        return Promise.resolve(null);
    }

    function looksLikeTerminalErrorToast(msg) {
        const text = String(msg || "");
        if (!text) return false;
        // Progress toasts should not trigger early termination
        if (/正在|请稍|开始导入|成功/.test(text) && !/失败|错误|异常|取消/.test(text)) {
            return false;
        }
        return /失败|错误|异常|未登录|请先登录|登录超时|登录已过期|未找到|没有找到|为空|无课程|暂无课程|已取消|用户取消|无效/.test(text);
    }

    function looksLikeSemesterSelection(title, selectedText) {
        const t = String(title || "");
        const s = String(selectedText || "");
        if (/学期|学年/.test(t)) return true;
        if (/20\d{2}\s*[-–]\s*20\d{2}/.test(s) || /第[一二三123]学期/.test(s)) return true;
        return false;
    }

    global.__XATUNE_SHIGUANG_RUN__ = function runShiguangAdapter(runSchoolScript) {
        return new Promise((resolve) => {
            let settled = false;
            let inFlightDialogs = 0;
            let inFlightNetwork = 0;
            let userCancelled = false;
            let lastToast = "";
            let inferredSemesterName = null;
            let savedCoursesRaw = null;
            let savedPresetTimeSlotsRaw = null;
            let savedComboScheduleRaw = null;
            let savedCourseConfigRaw = null;

            let settleTimer = null;
            let idleTimer = null;
            let hardTimer = null;

            const origFetch = global.fetch;
            const origXhrSend = global.XMLHttpRequest && global.XMLHttpRequest.prototype && global.XMLHttpRequest.prototype.send;
            const prevShiguangBridge = global.shiguangBridge;
            const prevShiguangBridgePromise = global.shiguangBridgePromise;
            const prevAndroidBridge = global.AndroidBridge;
            const prevAndroidBridgePromise = global.AndroidBridgePromise;

            function clearTimers() {
                if (settleTimer) { clearTimeout(settleTimer); settleTimer = null; }
                if (idleTimer) { clearTimeout(idleTimer); idleTimer = null; }
                if (hardTimer) { clearTimeout(hardTimer); hardTimer = null; }
            }

            function cleanup() {
                clearTimers();
                if (origFetch) global.fetch = origFetch;
                if (origXhrSend && global.XMLHttpRequest && global.XMLHttpRequest.prototype) {
                    global.XMLHttpRequest.prototype.send = origXhrSend;
                }
                global.shiguangBridge = prevShiguangBridge;
                global.shiguangBridgePromise = prevShiguangBridgePromise;
                global.AndroidBridge = prevAndroidBridge;
                global.AndroidBridgePromise = prevAndroidBridgePromise;
            }

            function buildResult(forcedErrorMessage) {
                const timeSlots = normalizeTimeSlots(savedPresetTimeSlotsRaw, savedComboScheduleRaw);
                const courses = normalizeCourses(savedCoursesRaw, timeSlots);
                const weekOneMonday = savedCourseConfigRaw
                    ? normalizeDateYMD(savedCourseConfigRaw.semesterStartDate)
                    : null;

                if (forcedErrorMessage) {
                    return {
                        status: "error",
                        message: forcedErrorMessage,
                        semesterName: inferredSemesterName,
                        weekOneMonday,
                        terms: [],
                        courses: [],
                        timeSlots: [],
                    };
                }

                if (courses.length > 0) {
                    return {
                        status: "ok",
                        message: lastToast || `已识别 ${courses.length} 门课程`,
                        semesterName: inferredSemesterName,
                        weekOneMonday,
                        terms: [],
                        courses,
                        timeSlots,
                    };
                }

                return {
                    status: "error",
                    message: lastToast || (userCancelled ? "已取消导入" : "未识别到课程数据，请确认已登录教务系统并进入课表页。"),
                    semesterName: inferredSemesterName,
                    weekOneMonday,
                    terms: [],
                    courses: [],
                    timeSlots: [],
                };
            }

            function finish(forcedErrorMessage) {
                if (settled) return;
                settled = true;
                cleanup();
                resolve(buildResult(forcedErrorMessage));
            }

            function bumpIdleTimer() {
                if (settled) return;
                if (idleTimer) clearTimeout(idleTimer);
                if (inFlightDialogs > 0 || inFlightNetwork > 0) return;
                idleTimer = setTimeout(() => {
                    if (settled || inFlightDialogs > 0 || inFlightNetwork > 0) return;
                    finish(null);
                }, savedCoursesRaw && savedCoursesRaw.length > 0 ? 1800 : 8000);
            }

            function scheduleQuickSettle(delayMs) {
                if (settled) return;
                if (settleTimer) clearTimeout(settleTimer);
                settleTimer = setTimeout(() => {
                    if (settled || inFlightDialogs > 0 || inFlightNetwork > 0) return;
                    finish(null);
                }, delayMs);
            }

            function resetHardTimer() {
                if (hardTimer) clearTimeout(hardTimer);
                if (inFlightDialogs > 0) return;
                hardTimer = setTimeout(() => {
                    if (settled || inFlightDialogs > 0) return;
                    finish(lastToast || "专属脚本执行超时，请确认已登录教务系统或在右上角菜单切换通用引擎重试。");
                }, 45000);
            }

            // Track in-flight network requests so we never time out during slow campus portals
            if (typeof origFetch === "function") {
                global.fetch = function wrappedFetch() {
                    inFlightNetwork++;
                    if (settleTimer) { clearTimeout(settleTimer); settleTimer = null; }
                    if (idleTimer) { clearTimeout(idleTimer); idleTimer = null; }
                    return origFetch.apply(this, arguments).finally(() => {
                        inFlightNetwork = Math.max(0, inFlightNetwork - 1);
                        bumpIdleTimer();
                    });
                };
            }

            if (typeof origXhrSend === "function") {
                global.XMLHttpRequest.prototype.send = function wrappedXhrSend() {
                    inFlightNetwork++;
                    if (settleTimer) { clearTimeout(settleTimer); settleTimer = null; }
                    if (idleTimer) { clearTimeout(idleTimer); idleTimer = null; }
                    let decremented = false;
                    const done = () => {
                        if (decremented) return;
                        decremented = true;
                        inFlightNetwork = Math.max(0, inFlightNetwork - 1);
                        bumpIdleTimer();
                    };
                    this.addEventListener("loadend", done, { once: true });
                    try {
                        return origXhrSend.apply(this, arguments);
                    } catch (err) {
                        done();
                        throw err;
                    }
                };
            }

            const syncBridge = {
                showToast(message) {
                    const text = String(message ?? "").trim();
                    if (text) {
                        lastToast = text;
                        postNativeMessage({ type: "toast", message: text }).catch(() => {});
                    }
                    if (looksLikeTerminalErrorToast(text) && inFlightDialogs === 0 && inFlightNetwork === 0) {
                        scheduleQuickSettle(650);
                    } else {
                        bumpIdleTimer();
                    }
                },
                notifyTaskCompletion() {
                    finish(null);
                },
            };

            const asyncBridge = {
                async showAlert(title, content, confirmText) {
                    inFlightDialogs++;
                    clearTimers();
                    try {
                        const res = await postNativeMessage({
                            type: "alert",
                            title: String(title ?? "提示"),
                            content: String(content ?? ""),
                            confirmText: String(confirmText ?? "确定"),
                        });
                        const ok = res === true || res === "true" || res === 1;
                        if (!ok) {
                            userCancelled = true;
                            scheduleQuickSettle(400);
                        }
                        return ok;
                    } finally {
                        inFlightDialogs = Math.max(0, inFlightDialogs - 1);
                        resetHardTimer();
                        bumpIdleTimer();
                    }
                },

                async showSingleSelection(title, itemsJson, defaultIndex) {
                    const parsed = safeJsonParse(itemsJson);
                    const items = Array.isArray(parsed) ? parsed.map((x) => String(x)) : [];
                    const defIdx = typeof defaultIndex === "number" && !Number.isNaN(defaultIndex) ? defaultIndex : 0;

                    inFlightDialogs++;
                    clearTimers();
                    try {
                        const res = await postNativeMessage({
                            type: "singleSelection",
                            title: String(title ?? "请选择"),
                            items,
                            defaultIndex: defIdx,
                        });
                        if (res === null || res === undefined || res === -1 || res === "") {
                            userCancelled = true;
                            scheduleQuickSettle(400);
                            return null;
                        }
                        const idx = typeof res === "number" ? res : parseInt(String(res), 10);
                        if (Number.isNaN(idx) || idx < 0 || idx >= items.length) {
                            userCancelled = true;
                            scheduleQuickSettle(400);
                            return null;
                        }
                        if (looksLikeSemesterSelection(title, items[idx])) {
                            inferredSemesterName = items[idx];
                        }
                        return idx;
                    } finally {
                        inFlightDialogs = Math.max(0, inFlightDialogs - 1);
                        resetHardTimer();
                        bumpIdleTimer();
                    }
                },

                async showPrompt(title, tip, defaultText, validatorFnName) {
                    inFlightDialogs++;
                    clearTimers();
                    try {
                        const res = await postNativeMessage({
                            type: "prompt",
                            title: String(title ?? "请输入"),
                            tip: String(tip ?? ""),
                            defaultText: String(defaultText ?? ""),
                            validatorFnName: validatorFnName ? String(validatorFnName) : "",
                        });
                        if (res === null || res === undefined) {
                            userCancelled = true;
                            scheduleQuickSettle(400);
                            return null;
                        }
                        return String(res);
                    } finally {
                        inFlightDialogs = Math.max(0, inFlightDialogs - 1);
                        resetHardTimer();
                        bumpIdleTimer();
                    }
                },

                async saveImportedCourses(coursesJson) {
                    const parsed = safeJsonParse(coursesJson);
                    if (Array.isArray(parsed)) {
                        savedCoursesRaw = parsed;
                        bumpIdleTimer();
                        return true;
                    }
                    return false;
                },

                async savePresetTimeSlots(timeSlotsJson) {
                    const parsed = safeJsonParse(timeSlotsJson);
                    if (Array.isArray(parsed)) {
                        savedPresetTimeSlotsRaw = parsed;
                        bumpIdleTimer();
                        return true;
                    }
                    return false;
                },

                async saveComboSchedule(comboJson) {
                    const parsed = safeJsonParse(comboJson);
                    if (parsed && typeof parsed === "object") {
                        savedComboScheduleRaw = parsed;
                        bumpIdleTimer();
                        return true;
                    }
                    return false;
                },

                async saveCourseConfig(configJson) {
                    const parsed = safeJsonParse(configJson);
                    if (parsed && typeof parsed === "object") {
                        savedCourseConfigRaw = parsed;
                        bumpIdleTimer();
                        return true;
                    }
                    return false;
                },
            };

            global.shiguangBridge = syncBridge;
            global.shiguangBridgePromise = asyncBridge;
            global.AndroidBridge = syncBridge;
            global.AndroidBridgePromise = asyncBridge;

            resetHardTimer();

            try {
                const maybePromise = runSchoolScript();
                if (maybePromise && typeof maybePromise.then === "function") {
                    maybePromise.then(
                        () => {
                            if (!settled && inFlightDialogs === 0 && inFlightNetwork === 0) {
                                scheduleQuickSettle(350);
                            }
                        },
                        (err) => {
                            finish(err && err.message ? String(err.message) : String(err));
                        }
                    );
                } else {
                    bumpIdleTimer();
                }
            } catch (err) {
                finish(err && err.message ? String(err.message) : String(err));
            }
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
