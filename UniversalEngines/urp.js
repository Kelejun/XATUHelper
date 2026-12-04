(function (globalScope) {
    "use strict";

    function parseTimeSlots(doc, C) {
        const slots = [];
        const ths = doc.querySelectorAll ? Array.from(doc.querySelectorAll('th[id^="0_"]')) : [];
        for (const th of ths) {
            const idParts = String(th.getAttribute ? th.getAttribute("id") : th.id || "").split("_");
            if (idParts.length !== 2) continue;
            const period = Number(idParts[1]);
            const m = C.cleanText(th.textContent).match(/(\d{1,2}:\d{2})\s*[-–~]\s*(\d{1,2}:\d{2})/);
            if (Number.isInteger(period) && period >= 1 && m) {
                slots.push({ period, start: m[1], end: m[2] });
            }
        }
        return slots;
    }

    function parseNewUrpJson(json, C) {
        const courses = [];
        const dateList = Array.isArray(json && json.dateList) ? json.dateList : [];
        for (const group of dateList) {
            const list = Array.isArray(group && group.selectCourseList) ? group.selectCourseList : [];
            for (const c of list) {
                if (!c) continue;
                const name = C.cleanCourseName(c.courseName || c.kcm || "");
                const teacher = C.cleanTeacher(c.attendClassTeacher || c.jsxm || "");
                const tps = Array.isArray(c.timeAndPlaceList) ? c.timeAndPlaceList : [];
                for (const tp of tps) {
                    if (!tp) continue;
                    const day = C.parseDay(tp.classDay);
                    const startPeriod = Number(tp.classSessions);
                    const span = Number(tp.continuingSession || 1);
                    const endPeriod = startPeriod + Math.max(1, span) - 1;
                    const weeks = C.parseWeeks(tp.weekDescription || tp.classWeek || "");
                    const room = C.cleanText(
                        [tp.campusName, tp.teachingBuildingName, tp.classroomName].filter(Boolean).join("")
                    );
                    if (name && day >= 1 && day <= 7 && startPeriod >= 1 && endPeriod >= startPeriod && weeks.length > 0) {
                        courses.push({ name, teacher, room, day, startPeriod, endPeriod, weeks });
                    }
                }
            }
        }
        return courses;
    }

    function parseUrpDom(doc, C) {
        const timeSlots = parseTimeSlots(doc, C);
        const courses = [];

        // New URP HTML grid (<td id="day_period">)
        const cells = doc.querySelectorAll ? Array.from(doc.querySelectorAll('td[id*="_"]')) : [];
        for (const td of cells) {
            const idStr = td.getAttribute ? (td.getAttribute("id") || "") : (td.id || "");
            const m = idStr.match(/^([1-7])_(\d{1,2})$/);
            if (!m) continue;
            const day = Number(m[1]);
            const fallbackStart = Number(m[2]);
            const divs = td.querySelectorAll ? Array.from(td.querySelectorAll("div.course-item, div.kb-item, div")) : [];
            const blocks = divs.length > 0 ? divs : [td];
            for (const block of blocks) {
                const rawLines = (block.innerHTML != null ? String(block.innerHTML) : C.cleanText(block.textContent))
                    .split(/<br\s*\/?>|\n/gi)
                    .map((x) => C.stripHtmlTags(x))
                    .filter(Boolean);
                if (rawLines.length < 2) continue;
                const name = C.cleanCourseName(rawLines[0]);
                const teacher = rawLines.length >= 2 && !/周|节/.test(rawLines[1]) ? C.cleanTeacher(rawLines[1]) : "";
                const weekLine = rawLines.find((l) => /周/.test(l)) || "";
                const secLine = rawLines.find((l) => /节/.test(l)) || weekLine;
                const range = C.parsePeriodRange(secLine) || { startPeriod: fallbackStart, endPeriod: fallbackStart };
                const weeks = C.parseWeeks(weekLine);
                const room = rawLines.find((l, i) => i > 0 && l !== teacher && l !== weekLine && l !== secLine) || "";
                if (name && weeks.length > 0) {
                    courses.push({
                        name,
                        teacher,
                        room,
                        day,
                        startPeriod: range.startPeriod,
                        endPeriod: range.endPeriod,
                        weeks
                    });
                }
            }
        }

        // Old URP displayTag / table#user row-list fallback
        if (courses.length === 0 && doc.querySelectorAll) {
            const tables = Array.from(doc.querySelectorAll("table.displayTag, table#user"));
            for (const table of tables) {
                const rows = Array.from(table.querySelectorAll("tbody tr, tr"));
                for (const tr of rows) {
                    const tds = Array.from(tr.querySelectorAll("td"));
                    if (tds.length < 10) continue;
                    const name = C.cleanCourseName(tds[2] ? tds[2].textContent : "");
                    const teacher = C.cleanTeacher(tds[7] ? tds[7].textContent : "");
                    const weeks = C.parseWeeks(tds[11] ? tds[11].textContent : "");
                    const day = C.parseDay(tds[12] ? tds[12].textContent : "");
                    const range = C.parsePeriodRange(tds[13] ? tds[13].textContent : "");
                    const room = C.cleanText(
                        [tds[15] && tds[15].textContent, tds[16] && tds[16].textContent, tds[17] && tds[17].textContent]
                            .filter(Boolean).join("")
                    );
                    if (name && day >= 1 && day <= 7 && range && weeks.length > 0) {
                        courses.push({
                            name,
                            teacher,
                            room,
                            day,
                            startPeriod: range.startPeriod,
                            endPeriod: range.endPeriod,
                            weeks
                        });
                    }
                }
            }
        }

        return { courses, timeSlots };
    }

    async function fetchNewUrpJson(C) {
        const endpoints = [
            "/student/courseSelect/thisSemesterCurriculum/ajaxStudentSchedule/callback",
            "/student/courseSelect/thisSemesterCurriculum/callback"
        ];
        for (const url of endpoints) {
            try {
                const res = await globalScope.fetch(url, { credentials: "include" });
                if (!res.ok) continue;
                const json = await res.json();
                const courses = parseNewUrpJson(json, C);
                if (courses.length > 0) return courses;
            } catch (_) {}
        }
        return [];
    }

    globalScope.__XATUNE_EXTRACT__ = async function () {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);

        const apiCourses = await fetchNewUrpJson(C);
        let domSlots = [];
        for (const doc of docs) {
            const parsed = parseUrpDom(doc, C);
            if (parsed.timeSlots.length > domSlots.length) {
                domSlots = parsed.timeSlots;
            }
            if (apiCourses.length === 0 && parsed.courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    courses: parsed.courses,
                    timeSlots: parsed.timeSlots
                });
            }
        }

        if (apiCourses.length > 0) {
            return C.normalizeResult({
                status: "ok",
                courses: apiCourses,
                timeSlots: domSlots
            });
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录 URP 教务系统并进入「本学期课表」页面后再导入。"
                : "未检测到 URP 课表数据，请确认已打开「本学期课表」页面。"
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
