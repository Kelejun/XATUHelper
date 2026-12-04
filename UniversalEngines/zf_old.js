(function (globalScope) {
    "use strict";

    const ANCHOR_RE = /^周([一二三四五六日天])第([0-9,，]+)节(?:\{([^}]*)\})?$/;

    function findTable(docs) {
        for (const doc of docs) {
            if (!doc.querySelector) continue;
            const direct = doc.querySelector("table#Table1, table.schedule, table.blacktab");
            if (direct) return { doc, table: direct };
            const tables = doc.querySelectorAll ? Array.from(doc.querySelectorAll("table")) : [];
            const fallback = tables.find((t) => /周[一二三四五六日天]第[0-9,]+节/.test(String(t.textContent || "")));
            if (fallback) return { doc, table: fallback };
        }
        return null;
    }

    function extractSemesterName(doc, C) {
        if (!doc || !doc.querySelector) return null;
        const xnd = doc.querySelector("#xnd option[selected], select[name='xnd'] option[selected], #xnd");
        const xqd = doc.querySelector("#xqd option[selected], select[name='xqd'] option[selected], #xqd");
        const y = xnd ? C.cleanText(xnd.value || xnd.textContent) : "";
        const q = xqd ? C.cleanText(xqd.textContent || xqd.value) : "";
        if (y && q) return `${y}学年 第${q}学期`.replace(/第第/g, "第").replace(/学期学期/g, "学期");
        return y || null;
    }

    function parseCellLines(html, C) {
        const courses = [];
        const lines = String(html || "")
            .replace(/<br\s*\/?>/gi, "\n")
            .split("\n")
            .map((l) => C.stripHtmlTags(l))
            .filter((l) => l && !/^&nbsp;?$/i.test(l));

        for (let i = 0; i < lines.length; i++) {
            const m = lines[i].match(ANCHOR_RE);
            if (!m) continue;
            const day = C.parseDay(`周${m[1]}`);
            const range = C.parsePeriodRange(m[2]);
            const weeks = C.parseWeeks(m[3] || "");
            if (day < 1 || day > 7 || !range || weeks.length === 0) continue;

            const name = i > 0 ? C.cleanCourseName(lines[i - 1]) : "";
            const next1 = i + 1 < lines.length && !ANCHOR_RE.test(lines[i + 1]) ? lines[i + 1] : "";
            const next2 = i + 2 < lines.length && !ANCHOR_RE.test(lines[i + 2]) ? lines[i + 2] : "";

            // Handle optional extra line like "必修" or course property
            const teacher = C.cleanTeacher(next1);
            const room = C.cleanText(next2);

            if (name) {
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

    globalScope.__XATUNE_EXTRACT__ = async function () {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const found = findTable(docs);

        if (found) {
            const courses = [];
            const rows = found.table.querySelectorAll ? Array.from(found.table.querySelectorAll("tr")) : [];
            for (const tr of rows) {
                const tds = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td")) : [];
                for (const td of tds) {
                    const html = td.innerHTML != null ? String(td.innerHTML) : String(td.textContent || "");
                    if (!/周[一二三四五六日天]第/.test(html)) continue;
                    courses.push(...parseCellLines(html, C));
                }
            }
            if (courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    semesterName: extractSemesterName(found.doc, C),
                    courses
                });
            }
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录旧版正方教务系统并进入「学生个人课表」页面后再导入。"
                : "未检测到旧版正方课表表格，请先打开「学生个人课表」页面。"
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
