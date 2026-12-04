(function (globalScope) {
    "use strict";

    function detectBasePrefix() {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const m = path.match(/^(.*?\/jwapp\/sys\/[^/]+)/);
        if (m) return m[1];
        const jw = path.match(/^(.*?\/jwapp)/);
        if (jw) return jw[1] + "/sys/wdkb";
        return "/jwapp/sys/wdkb";
    }

    async function postForm(url, params) {
        const res = await globalScope.fetch(url, {
            method: "POST",
            credentials: "include",
            headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8" },
            body: new URLSearchParams(params || {}).toString()
        });
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        return res.json();
    }

    function parseWiseduRows(rows, C) {
        const courses = [];
        for (const row of Array.isArray(rows) ? rows : []) {
            if (!row) continue;
            const name = C.cleanCourseName(row.KCM || row.KCMC || "");
            const teacher = C.cleanTeacher(row.SKJS || row.JSXM || "");
            const room = C.cleanText(row.JASMC || row.JXDD || "");
            const day = C.parseDay(row.SKXQ || row.XQ);
            const startPeriod = Number(row.KSJC);
            const endPeriod = Number(row.JSJC);
            let weeks = [];
            if (row.SKZC && /^[01]{4,}$/.test(String(row.SKZC).trim())) {
                weeks = C.parseWeekBitmap(row.SKZC, false);
            } else if (row.ZCMC || row.SKZC) {
                weeks = C.parseWeeks(row.ZCMC || row.SKZC);
            }
            if (name && day >= 1 && day <= 7 && startPeriod >= 1 && endPeriod >= startPeriod && weeks.length > 0) {
                courses.push({ name, teacher, room, day, startPeriod, endPeriod, weeks });
            }
        }
        return courses;
    }

    async function fetchTermList(basePrefix, C) {
        const candidates = [
            { url: `${basePrefix}/modules/xskcb/xnxqcx.do`, key: "xnxqcx" },
            { url: `${basePrefix}/modules/xskcb/cxjcs.do`, key: "cxjcs" },
            { url: `${basePrefix}/modules/jshkcb/dqxnxq.do`, key: "dqxnxq" }
        ];
        const terms = [];
        let weekOneMonday = null;
        for (const item of candidates) {
            try {
                const payload = await postForm(item.url, {});
                const rows = payload && payload.datas && payload.datas[item.key] && payload.datas[item.key].rows;
                if (!Array.isArray(rows) || rows.length === 0) continue;
                for (const r of rows) {
                    const id = C.cleanText(r.DM || r.XNXQDM);
                    const name = C.cleanText(r.MC || r.XNXQMC || id);
                    if (!id) continue;
                    const isCurrent = String(r.SFDQXQ || r.DQXQ || "") === "1";
                    if (isCurrent && r.XQKSRQ && !weekOneMonday) {
                        weekOneMonday = C.normalizeDateKey(r.XQKSRQ);
                    }
                    if (!terms.some((t) => t.id === id)) {
                        terms.push({ id, name, isCurrent });
                    }
                }
                if (terms.length > 0) return { terms, weekOneMonday };
            } catch (_) {}
        }
        return { terms, weekOneMonday };
    }

    async function fetchCoursesByTerm(basePrefix, termId, C) {
        const endpoints = [
            { url: `${basePrefix}/modules/xskcb/xskcb.do`, key: "xskcb" },
            { url: `${basePrefix}/modules/xskcb/cxxszhxqkb.do`, key: "cxxszhxqkb" }
        ];
        for (const ep of endpoints) {
            try {
                const payload = await postForm(ep.url, { XNXQDM: termId });
                const rows = payload && payload.datas && payload.datas[ep.key] && payload.datas[ep.key].rows;
                if (Array.isArray(rows)) {
                    const courses = parseWiseduRows(rows, C);
                    if (courses.length > 0) return courses;
                }
            } catch (_) {}
        }
        return [];
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const basePrefix = detectBasePrefix();
        const requestedTermId = options && options.termId ? String(options.termId) : "";

        const { terms, weekOneMonday } = await fetchTermList(basePrefix, C);

        if (requestedTermId) {
            const courses = await fetchCoursesByTerm(basePrefix, requestedTermId, C);
            const matched = terms.find((t) => t.id === requestedTermId);
            return C.normalizeResult({
                status: courses.length > 0 ? "ok" : "error",
                message: courses.length > 0 ? "" : "该学期暂未查询到金智课表数据。",
                semesterName: matched ? matched.name : requestedTermId,
                weekOneMonday,
                terms,
                courses
            });
        }

        if (terms.length > 1 && !terms.some((t) => t.isCurrent)) {
            return C.normalizeResult({
                status: "need_term",
                message: "请选择要导入的学期。",
                terms
            });
        }

        const targetTerm = terms.find((t) => t.isCurrent) || terms[0];
        if (targetTerm) {
            const courses = await fetchCoursesByTerm(basePrefix, targetTerm.id, C);
            if (courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    semesterName: targetTerm.name,
                    weekOneMonday,
                    terms,
                    courses
                });
            }
        }

        // DOM fallback if table already rendered on page
        const docs = C.collectDocuments(globalScope);
        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先完成统一身份认证并进入「我的课表」页面后再导入。"
                : "未获取到金智教务课表数据，请确认已登录并进入课表页面。",
            terms
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
