(function (globalScope) {
    "use strict";

    function detectBasePrefix() {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const m = path.match(/^(.*?\/eams)\b/i);
        return m ? m[1] : "/eams";
    }

    function parseTaskActivityScript(scriptText, C) {
        if (!scriptText || !scriptText.includes("TaskActivity")) return [];
        const courses = [];
        const lines = String(scriptText).split(/\r?\n/);
        let current = null;
        let currentIndices = [];

        const actRegex = /new\s+TaskActivity\s*\(([^;]+)\)/;
        const idxRegex = /index\s*=\s*(\d+)\s*\*\s*unitCount\s*\+\s*(\d+)/;
        const unitCountMatch = scriptText.match(/new\s+CourseTable\s*\([^,]+,\s*(\d+)/);
        const maxPeriods = unitCountMatch ? Number(unitCountMatch[1]) : 16;

        function flushCurrent() {
            if (!current || currentIndices.length === 0) return;
            const byDay = new Map();
            for (const pair of currentIndices) {
                const day = pair.day + 1;
                const period = pair.period + 1;
                if (day < 1 || day > 7 || period < 1 || period > maxPeriods) continue;
                if (!byDay.has(day)) byDay.set(day, new Set());
                byDay.get(day).add(period);
            }
            for (const [day, pSet] of byDay.entries()) {
                const sorted = Array.from(pSet).sort((a, b) => a - b);
                let runStart = sorted[0];
                let runEnd = sorted[0];
                for (let i = 1; i < sorted.length; i++) {
                    if (sorted[i] === runEnd + 1) {
                        runEnd = sorted[i];
                    } else {
                        courses.push({
                            name: current.name,
                            teacher: current.teacher,
                            room: current.room,
                            day,
                            startPeriod: runStart,
                            endPeriod: runEnd,
                            weeks: current.weeks
                        });
                        runStart = sorted[i];
                        runEnd = sorted[i];
                    }
                }
                courses.push({
                    name: current.name,
                    teacher: current.teacher,
                    room: current.room,
                    day,
                    startPeriod: runStart,
                    endPeriod: runEnd,
                    weeks: current.weeks
                });
            }
        }

        function parseArgs(argListStr) {
            const args = [];
            const re = /"((?:\\.|[^"\\])*)"|'((?:\\.|[^'\\])*)'/g;
            let m;
            while ((m = re.exec(argListStr)) !== null) {
                args.push(m[1] != null ? m[1] : m[2]);
            }
            return args;
        }

        for (const rawLine of lines) {
            const line = rawLine.trim();
            const actM = line.match(actRegex);
            if (actM) {
                flushCurrent();
                currentIndices = [];
                const args = parseArgs(actM[1]);
                // TaskActivity(teacherId, teacherName, courseId, courseName, roomId, roomName, validWeeks, ...)
                const teacher = C.cleanTeacher(args[1] || "");
                const rawName = (args[3] || "").replace(/\([^()]*\)$/, "");
                const name = C.cleanCourseName(rawName);
                const room = C.cleanText(args[5] || "");
                const validWeeks = args[6] || "";
                // EAMS validWeeks is 1-based with index 0 unused leading '0'
                const weeks = C.parseWeekBitmap(validWeeks, true);
                current = name && weeks.length > 0 ? { name, teacher, room, weeks } : null;
                continue;
            }
            const idxM = line.match(idxRegex);
            if (idxM && current) {
                currentIndices.push({ day: Number(idxM[1]), period: Number(idxM[2]) });
            }
        }
        flushCurrent();
        return courses;
    }

    function extractScriptsCourses(doc, C) {
        const scripts = doc.querySelectorAll ? Array.from(doc.querySelectorAll("script")) : [];
        const allCourses = [];
        for (const s of scripts) {
            const content = s.textContent || "";
            if (content.includes("TaskActivity")) {
                allCourses.push(...parseTaskActivityScript(content, C));
            }
        }
        return allCourses;
    }

    function parseSemesterOptionsFromHtml(html, C) {
        const terms = [];
        const seen = new Set();
        const re = /\{id\s*:\s*(\d+)\s*,\s*schoolYear\s*:\s*"([^"]+)"\s*,\s*name\s*:\s*"([^"]+)"/g;
        let m;
        while ((m = re.exec(String(html || ""))) !== null) {
            const id = m[1];
            const name = `${m[2]}学年 ${m[3]}学期`;
            if (!seen.has(id)) {
                seen.add(id);
                terms.push({ id, name, isCurrent: false });
            }
        }
        return terms;
    }

    async function fetchText(url, init) {
        const res = await globalScope.fetch(url, Object.assign({ credentials: "include" }, init || {}));
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.text();
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const basePrefix = detectBasePrefix();
        const requestedTermId = options && options.termId ? String(options.termId) : "";

        let terms = [];
        for (const doc of docs) {
            const found = C.extractTermOptions(doc, ['select[name="semester.id"] option', ".semesterSelect option"]);
            if (found.length > 0) {
                terms = found;
                break;
            }
        }

        if (!requestedTermId) {
            for (const doc of docs) {
                const courses = extractScriptsCourses(doc, C);
                if (courses.length > 0) {
                    const current = terms.find((t) => t.isCurrent);
                    return C.normalizeResult({
                        status: "ok",
                        semesterName: current ? current.name : null,
                        terms,
                        courses
                    });
                }
            }
        }

        try {
            const stdHtml = await fetchText(`${basePrefix}/courseTableForStd.action`);
            const idsMatch = stdHtml.match(/bg\.form\.addInput\(form,\s*["']ids["'],\s*["'](\d+)["']\)/);
            const ids = idsMatch ? idsMatch[1] : "";
            const tagMatch = stdHtml.match(/id=["'](semesterBar\d+Semester)["']/);

            if (terms.length === 0 && tagMatch) {
                try {
                    const semBody = `tagId=${encodeURIComponent(tagMatch[1])}&dataType=semesterCalendar&empty=false`;
                    const semResp = await fetchText(`${basePrefix}/dataQuery.action`, {
                        method: "POST",
                        headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8" },
                        body: semBody
                    });
                    terms = parseSemesterOptionsFromHtml(semResp, C);
                } catch (_) {}
            }

            if (!requestedTermId && terms.length > 1) {
                return C.normalizeResult({
                    status: "need_term",
                    message: "请选择要导入的学期。",
                    terms
                });
            }

            const semIdMatch = stdHtml.match(/semester\.id=(\d+)/) || stdHtml.match(/value="(\d+)"[^>]*selected/);
            const targetSemId = requestedTermId || (terms[0] && terms[0].id) || (semIdMatch ? semIdMatch[1] : "");
            if (ids && targetSemId) {
                const courseHtml = await fetchText(`${basePrefix}/courseTableForStd!courseTable.action`, {
                    method: "POST",
                    headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8" },
                    body: `ignoreHead=1&setting.kind=std&startWeek=1&project.id=1&semester.id=${encodeURIComponent(targetSemId)}&ids=${encodeURIComponent(ids)}`
                });
                const courses = parseTaskActivityScript(courseHtml, C);
                if (courses.length > 0) {
                    const matched = terms.find((t) => t.id === targetSemId);
                    return C.normalizeResult({
                        status: "ok",
                        semesterName: matched ? matched.name : null,
                        terms,
                        courses
                    });
                }
            }
        } catch (_) {}

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录树维教务系统并进入「我的课表」页面后再导入。"
                : "未检测到树维课表数据，请先打开「我的课表」页面。",
            terms
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
