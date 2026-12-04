(function (globalScope) {
    "use strict";

    function detectPrefix() {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const m = path.match(/^(.*?)(?:\/new\/student\/xsgrkb|\/xsgrkbcx)/);
        return m ? m[1] : "";
    }

    function parseLyRows(rows, C) {
        const courses = [];
        for (const item of Array.isArray(rows) ? rows : []) {
            if (!item) continue;
            const name = C.cleanCourseName(item.kcmc || item.kc || "");
            const teacher = C.cleanTeacher(item.teaxms || item.jsmc || item.xm || "");
            const room = C.cleanText(item.jxcdmc || item.jxcd || item.cdmc || "");
            const day = C.parseDay(item.xq != null ? item.xq : item.xqj);
            const range = C.parsePeriodRange(item.jcdm2 || item.jcdm || item.jc || "");
            const weeks = C.parseWeeks(item.zcs || item.zc || "");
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
        return courses;
    }

    async function fetchLyCourses(prefix, termId, C) {
        const modernUrl = `${prefix}/new/student/xsgrkb/getCalendarWeekDatas`;
        const classicUrls = [
            `${prefix}/xsgrkbcx!getDataList.action`,
            `${prefix}/xsgrkbcx!xsAllKbList.action`
        ];
        const attempts = [
            {
                url: modernUrl,
                body: `xnxqdm=${encodeURIComponent(termId)}`
            }
        ];
        for (const u of classicUrls) {
            attempts.push({
                url: u,
                body: `xnxqdm=${encodeURIComponent(termId)}&page=1&rows=200`
            });
        }

        for (const attempt of attempts) {
            try {
                const res = await globalScope.fetch(attempt.url, {
                    method: "POST",
                    credentials: "include",
                    headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8" },
                    body: attempt.body
                });
                if (!res.ok) continue;
                const text = await res.text();
                if (!text) continue;
                const trimmed = text.trim();
                if (trimmed[0] === "{" || trimmed[0] === "[") {
                    const json = JSON.parse(trimmed);
                    const rows = Array.isArray(json)
                        ? json
                        : (json.rows || json.data || json.list || []);
                    const courses = parseLyRows(rows, C);
                    if (courses.length > 0) return courses;
                }
            } catch (_) {}
        }
        return [];
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const prefix = detectPrefix();
        const requestedTermId = options && options.termId ? String(options.termId) : "";

        let terms = [];
        for (const doc of docs) {
            const found = C.extractTermOptions(doc, [
                "#xnxqdm option",
                'select[name="xnxqdm"] option',
                "#xnxq option"
            ]);
            if (found.length > 0) {
                terms = found;
                break;
            }
        }

        if (requestedTermId) {
            const courses = await fetchLyCourses(prefix, requestedTermId, C);
            const matched = terms.find((t) => t.id === requestedTermId);
            return C.normalizeResult({
                status: courses.length > 0 ? "ok" : "error",
                message: courses.length > 0 ? "" : "未能从联奕教务拉取到该学期课表。",
                semesterName: matched ? matched.name : requestedTermId,
                terms,
                courses
            });
        }

        if (terms.length > 1 && !terms.some((t) => t.isCurrent)) {
            return C.normalizeResult({
                status: "need_term",
                message: "请选择要导入的学年学期。",
                terms
            });
        }

        const targetTerm = terms.find((t) => t.isCurrent) || terms[0];
        if (targetTerm) {
            const courses = await fetchLyCourses(prefix, targetTerm.id, C);
            if (courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    semesterName: targetTerm.name,
                    terms,
                    courses
                });
            }
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录教务系统并进入「学生个人课表」页面后再导入。"
                : "未检测到联奕教务课表数据，请确认已进入个人课表页。",
            terms
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
