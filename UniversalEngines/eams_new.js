(function (globalScope) {
    "use strict";

    function detectStudentBase() {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const m = path.match(/^(.*?\/student)\b/);
        return m ? m[1] : "/student";
    }

    function parseDatumResult(datumResult, C) {
        const lessonList = Array.isArray(datumResult && datumResult.lessonList) ? datumResult.lessonList : [];
        const scheduleList = Array.isArray(datumResult && datumResult.scheduleList) ? datumResult.scheduleList : [];
        const lessonMap = new Map();
        for (const lesson of lessonList) {
            if (lesson && lesson.id != null) {
                lessonMap.set(String(lesson.id), lesson);
            }
        }

        // Group sessions with identical (lessonId, day, startPeriod, endPeriod, room, teacher) across weekIndex
        const grouped = new Map();
        for (const item of scheduleList) {
            if (!item) continue;
            const lesson = lessonMap.get(String(item.lessonId)) || {};
            const name = C.cleanCourseName(
                item.courseName ||
                (lesson.course && (lesson.course.nameZh || lesson.course.name)) ||
                lesson.courseName ||
                ""
            );
            if (!name) continue;

            const teacherNames = Array.isArray(item.teacherAssignmentList)
                ? item.teacherAssignmentList.map((t) => t && (t.name || t.personName)).filter(Boolean)
                : Array.isArray(lesson.teacherAssignmentList)
                ? lesson.teacherAssignmentList.map((t) => t && (t.name || t.personName)).filter(Boolean)
                : [];
            const teacher = C.cleanTeacher(
                item.teacherName || item.personName || teacherNames.join(" ") || ""
            );
            const room = C.cleanText(
                (item.room && (item.room.nameZh || item.room.name)) ||
                item.roomName ||
                ""
            );
            const day = C.parseDay(item.weekday);
            const startPeriod = Number(item.startUnit);
            const endPeriod = Number(item.endUnit);
            const week = Number(item.weekIndex);

            if (day < 1 || day > 7 || !Number.isInteger(startPeriod) || !Number.isInteger(endPeriod)) continue;
            if (startPeriod < 1 || endPeriod < startPeriod || !Number.isInteger(week) || week < 1 || week > 30) continue;

            const key = `${String(item.lessonId || name)}|${name}|${teacher}|${room}|${day}|${startPeriod}|${endPeriod}`;
            if (!grouped.has(key)) {
                grouped.set(key, {
                    name,
                    teacher,
                    room,
                    day,
                    startPeriod,
                    endPeriod,
                    weeks: new Set()
                });
            }
            grouped.get(key).weeks.add(week);
        }

        const courses = [];
        for (const entry of grouped.values()) {
            courses.push({
                name: entry.name,
                teacher: entry.teacher,
                room: entry.room,
                day: entry.day,
                startPeriod: entry.startPeriod,
                endPeriod: entry.endPeriod,
                weeks: Array.from(entry.weeks).sort((a, b) => a - b)
            });
        }
        return courses;
    }

    function parseCourseUnitSlots(unitList, C) {
        const slots = [];
        for (const unit of Array.isArray(unitList) ? unitList : []) {
            if (!unit) continue;
            const period = Number(unit.indexNo != null ? unit.indexNo : unit.unitIndex);
            const start = C.normalizeTime(unit.startTime);
            const end = C.normalizeTime(unit.endTime);
            if (Number.isInteger(period) && period >= 1 && start && end) {
                slots.push({ period, start, end });
            }
        }
        return slots;
    }

    function extractEmbeddedConfig(docs) {
        let personId = null;
        let bizTypeId = "2";
        let semesterId = null;
        const terms = [];
        const seenTerms = new Set();

        for (const doc of docs) {
            if (doc.querySelectorAll) {
                for (const opt of doc.querySelectorAll('select[name*="semester"] option, #semester option, .semester-select option')) {
                    const id = String(opt.value || "").trim();
                    const name = String(opt.textContent || "").trim();
                    if (id && name && !seenTerms.has(id)) {
                        seenTerms.add(id);
                        terms.push({ id, name, isCurrent: Boolean(opt.selected) });
                    }
                }
            }
            const scripts = doc.querySelectorAll ? Array.from(doc.querySelectorAll("script")) : [];
            for (const s of scripts) {
                const code = s.textContent || "";
                const pM = code.match(/stdPersonId\s*["'\]]*\s*=\s*["']?(\d+)/) ||
                    code.match(/\bdataId\s*=\s*["']?(\d+)/);
                if (pM && !personId) personId = Number(pM[1]);

                const bM = code.match(/bizTypeId\s*[:=]\s*["']?(\d+)/);
                if (bM) bizTypeId = bM[1];

                const semM = code.match(/semesterId\s*[:=]\s*["']?(\d+)/);
                if (semM && !semesterId) semesterId = semM[1];

                const allSemMatch = code.match(/allSemesters\s*[:=]\s*(\[[\s\S]*?\])\s*[;,]/);
                if (allSemMatch) {
                    try {
                        const arr = JSON.parse(allSemMatch[1]);
                        for (const t of arr) {
                            if (!t || t.id == null) continue;
                            const id = String(t.id);
                            const name = String(t.nameZh || t.name || id);
                            if (!seenTerms.has(id)) {
                                seenTerms.add(id);
                                terms.push({ id, name, isCurrent: Boolean(t.current || id === semesterId) });
                            }
                        }
                    } catch (_) {}
                }
            }
        }
        return { personId, bizTypeId, semesterId, terms };
    }

    async function fetchJson(url, init) {
        const res = await globalScope.fetch(url, Object.assign({ credentials: "include" }, init || {}));
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.json();
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const studentBase = detectStudentBase();
        const cfg = extractEmbeddedConfig(docs);
        const requestedTermId = options && options.termId ? String(options.termId) : "";

        // If runtime page already exposed datum result globally
        if (!requestedTermId && globalScope.__XATUNE_EAMS_NEW_DATUM__) {
            const datum = globalScope.__XATUNE_EAMS_NEW_DATUM__;
            const courses = parseDatumResult(datum, C);
            if (courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    terms: cfg.terms,
                    courses
                });
            }
        }

        if (!requestedTermId && cfg.terms.length > 1 && !cfg.terms.some((t) => t.isCurrent)) {
            return C.normalizeResult({
                status: "need_term",
                message: "请选择要导入的学期。",
                terms: cfg.terms
            });
        }

        const targetSemId = requestedTermId ||
            (cfg.terms.find((t) => t.isCurrent) && cfg.terms.find((t) => t.isCurrent).id) ||
            cfg.semesterId ||
            (cfg.terms[0] && cfg.terms[0].id) ||
            "";

        if (targetSemId && cfg.personId) {
            try {
                const dataUrl = `${studentBase}/for-std/course-table/get-data?bizTypeId=${encodeURIComponent(cfg.bizTypeId)}&semesterId=${encodeURIComponent(targetSemId)}&dataId=${encodeURIComponent(cfg.personId)}`;
                const courseData = await fetchJson(dataUrl);
                const lessonIds = Array.isArray(courseData && courseData.lessonIds) ? courseData.lessonIds : [];
                if (lessonIds.length > 0) {
                    const datum = await fetchJson(`${studentBase}/ws/schedule-table/datum`, {
                        method: "POST",
                        headers: { "Content-Type": "application/json;charset=UTF-8" },
                        body: JSON.stringify({
                            lessonIds,
                            studentId: null,
                            stdPersonId: cfg.personId,
                            weekIndex: null
                        })
                    });
                    const courses = parseDatumResult(datum && datum.result ? datum.result : datum, C);
                    let timeSlots = [];
                    const layoutId = courseData.timeTableLayoutId;
                    if (layoutId) {
                        try {
                            const layout = await fetchJson(`${studentBase}/ws/schedule-table/timetable-layout`, {
                                method: "POST",
                                headers: { "Content-Type": "application/json;charset=UTF-8" },
                                body: JSON.stringify({ timeTableLayoutId: layoutId })
                            });
                            const unitList = layout && layout.result && layout.result.courseUnitList;
                            timeSlots = parseCourseUnitSlots(unitList, C);
                        } catch (_) {}
                    }
                    if (courses.length > 0) {
                        const matched = cfg.terms.find((t) => t.id === targetSemId);
                        return C.normalizeResult({
                            status: "ok",
                            semesterName: matched ? matched.name : null,
                            terms: cfg.terms,
                            courses,
                            timeSlots
                        });
                    }
                }
            } catch (_) {}
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录树维教务系统并进入「我的课表」页面后再导入。"
                : "未检测到新树维课表数据，请确认已进入个人课表页。",
            terms: cfg.terms
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
