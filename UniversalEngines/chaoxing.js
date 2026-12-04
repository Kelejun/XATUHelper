(function (globalScope) {
    "use strict";

    function detectBasePath() {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const idx = path.indexOf("/admin/");
        return idx > 0 ? path.slice(0, idx) : "";
    }

    async function fetchJson(url) {
        const res = await globalScope.fetch(url, { credentials: "include" });
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.json();
    }

    function parseChaoxingRows(rows, C) {
        const courses = [];
        for (const item of Array.isArray(rows) ? rows : []) {
            if (!item) continue;
            const name = C.cleanCourseName(C.stripHtmlTags(item.kcmc || item.courseName || ""));
            const teacher = C.cleanTeacher(C.stripHtmlTags(item.jsxm || item.teacherName || ""));
            const room = C.cleanText(C.stripHtmlTags(item.croommc || item.jxcdmc || item.jsmc || ""));
            const day = C.parseDay(item.xq != null ? item.xq : item.xqj);
            const range = item.ksjc != null && item.jsjc != null
                ? { startPeriod: Number(item.ksjc), endPeriod: Number(item.jsjc) }
                : C.parsePeriodRange(item.jc || item.jcs || "");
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

    function extractWeekOneMonday(zclist, C) {
        if (!Array.isArray(zclist) || zclist.length === 0) return null;
        const week1 = zclist.find((z) => Number(z && (z.zc || z.week)) === 1) || zclist[0];
        if (!week1) return null;
        return C.normalizeDateKey(week1.rq || week1.startDate || week1.monday || "");
    }

    async function fetchTerms(basePath, C) {
        try {
            const payload = await fetchJson(`${basePath}/admin/api/jcsj/xqsj/getXqList`);
            const list = Array.isArray(payload) ? payload : (payload && (payload.data || payload.list || []));
            const terms = [];
            for (const t of Array.isArray(list) ? list : []) {
                const id = C.cleanText(t.xnxq || t.id || t.dm);
                const name = C.cleanText(t.xnxqmc || t.name || t.mc || id);
                if (!id) continue;
                terms.push({
                    id,
                    name,
                    isCurrent: Boolean(t.dqxq === 1 || t.dqxq === "1" || t.sfdqxq === 1 || t.isCurrent)
                });
            }
            return terms;
        } catch (_) {
            return [];
        }
    }

    async function fetchScheduleByTerm(basePath, xnxq, C) {
        const endpoints = [
            `${basePath}/admin/pkgl/xskb/queryKbForXsd?xnxq=${encodeURIComponent(xnxq)}`,
            `${basePath}/admin/xsd/pkgl/xskb/sdpkkbList?xnxq=${encodeURIComponent(xnxq)}`
        ];
        for (const url of endpoints) {
            try {
                const payload = await fetchJson(url);
                const rows = Array.isArray(payload)
                    ? payload
                    : (payload && (payload.data || payload.rows || (payload.result && payload.result.list) || []));
                const courses = parseChaoxingRows(rows, C);
                if (courses.length > 0) {
                    const weekOneMonday = extractWeekOneMonday(payload && payload.zclist, C);
                    return { courses, weekOneMonday };
                }
            } catch (_) {}
        }
        return null;
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const basePath = detectBasePath();
        const requestedTermId = options && options.termId ? String(options.termId) : "";
        const terms = await fetchTerms(basePath, C);

        if (requestedTermId) {
            const fetched = await fetchScheduleByTerm(basePath, requestedTermId, C);
            const matched = terms.find((t) => t.id === requestedTermId);
            if (fetched && fetched.courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    semesterName: matched ? matched.name : requestedTermId,
                    weekOneMonday: fetched.weekOneMonday,
                    terms,
                    courses: fetched.courses
                });
            }
            return C.normalizeResult({
                status: "error",
                message: "未获取到所选学期的超星课表数据。",
                terms
            });
        }

        if (terms.length > 1 && !terms.some((t) => t.isCurrent)) {
            return C.normalizeResult({
                status: "need_term",
                message: "请选择要导入的学年学期。",
                terms
            });
        }

        const currentTerm = terms.find((t) => t.isCurrent) || terms[0];
        if (currentTerm) {
            const fetched = await fetchScheduleByTerm(basePath, currentTerm.id, C);
            if (fetched && fetched.courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    semesterName: currentTerm.name,
                    weekOneMonday: fetched.weekOneMonday,
                    terms,
                    courses: fetched.courses
                });
            }
        }

        const docs = C.collectDocuments(globalScope);
        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录超星教务系统并进入「学生课表」页面后再导入。"
                : "未检测到超星教务课表数据，请确认已打开「我的课表」页面。",
            terms
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
