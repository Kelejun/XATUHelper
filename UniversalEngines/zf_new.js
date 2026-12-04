(function (globalScope) {
    "use strict";

    function detectBasePath(docs) {
        const path = (globalScope.location && globalScope.location.pathname) || "";
        const idx = path.indexOf("/jwglxt");
        if (idx >= 0) return path.slice(0, idx) + "/jwglxt";
        for (const doc of docs) {
            const form = doc.querySelector && doc.querySelector('form[action*="jwglxt"], script[src*="jwglxt"]');
            const ref = form ? (form.getAttribute("action") || form.getAttribute("src") || "") : "";
            const m = ref.match(/^(.*?\/jwglxt)/);
            if (m) return m[1];
        }
        return "/jwglxt";
    }

    function extractTermSelectors(docs, C) {
        const xnmOptions = [];
        const xqmOptions = [];
        for (const doc of docs) {
            if (!doc.querySelectorAll) continue;
            if (xnmOptions.length === 0) {
                for (const opt of doc.querySelectorAll("#xnm option")) {
                    const value = C.cleanText(opt.value != null ? opt.value : opt.getAttribute("value"));
                    const name = C.cleanText(opt.textContent);
                    if (value && name && !/全部/.test(name)) {
                        xnmOptions.push({ value, name, selected: Boolean(opt.selected) });
                    }
                }
            }
            if (xqmOptions.length === 0) {
                for (const opt of doc.querySelectorAll("#xqm option")) {
                    const value = C.cleanText(opt.value != null ? opt.value : opt.getAttribute("value"));
                    const name = C.cleanText(opt.textContent);
                    if (value && name && !/全部/.test(name)) {
                        xqmOptions.push({ value, name, selected: Boolean(opt.selected) });
                    }
                }
            }
        }
        const terms = [];
        for (const xnm of xnmOptions) {
            for (const xqm of xqmOptions) {
                terms.push({
                    id: `${xnm.value}|${xqm.value}`,
                    name: `${xnm.name}学年 ${xqm.name}学期`.replace(/学年学年/g, "学年").replace(/学期学期/g, "学期"),
                    isCurrent: Boolean(xnm.selected && xqm.selected)
                });
            }
        }
        return { xnmOptions, xqmOptions, terms };
    }

    function parseGridTable(doc, C) {
        const courses = [];
        const cells = doc.querySelectorAll ? doc.querySelectorAll("#kbgrid_table_0 td") : [];
        for (const td of cells) {
            const id = td.getAttribute ? (td.getAttribute("id") || "") : "";
            const day = Number(id.split("-")[0]);
            if (!Number.isInteger(day) || day < 1 || day > 7) continue;

            const cards = td.querySelectorAll ? td.querySelectorAll(".timetable_con") : [];
            for (const card of cards) {
                const fontNodes = card.querySelectorAll ? Array.from(card.querySelectorAll(".title font")) : [];
                const titleEl = card.querySelector ? card.querySelector(".title") : null;
                const rawName = fontNodes.length > 0
                    ? fontNodes.map((e) => e.textContent).join("")
                    : (titleEl ? titleEl.textContent : "");
                const name = C.cleanCourseName(rawName);
                if (!name) continue;

                const ps = card.querySelectorAll ? Array.from(card.querySelectorAll("p")) : [];
                let infoText = "";
                let room = "";
                let teacher = "";

                for (const p of ps) {
                    const txt = C.cleanText(p.textContent);
                    const fonts = p.querySelectorAll ? Array.from(p.querySelectorAll("font")) : [];
                    const joinedFonts = fonts.map((f) => C.cleanText(f.textContent)).filter(Boolean);
                    if (/\(\d+-\d+节\)|周/.test(txt) && !infoText) {
                        infoText = fonts.length >= 2 ? C.cleanText(fonts[1].textContent) : txt;
                    } else if (/教师|老师/.test(txt) || (p === ps[2] && !teacher)) {
                        const rawTeacher = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        teacher = C.cleanTeacher(rawTeacher.replace(/^教师\s*[:：]?/i, ""));
                    } else if (/地点|教室/.test(txt) || (p === ps[1] && !room)) {
                        const rawRoom = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        room = C.cleanText(rawRoom.replace(/^上课地点\s*[:：]?/i, ""));
                    }
                }

                const periodMatch = infoText.match(/\((\d+-\d+节)\)/) || infoText.match(/(\d+-\d+)节/);
                const range = periodMatch ? C.parsePeriodRange(periodMatch[1]) : null;
                const weeksPart = infoText.includes("节)") ? infoText.split("节)")[1] : infoText;
                const weeks = C.parseWeeks(weeksPart);
                if (range && weeks.length > 0) {
                    courses.push({
                        name,
                        teacher,
                        room: room.split(/\s+/).pop() || room,
                        day,
                        startPeriod: range.startPeriod,
                        endPeriod: range.endPeriod,
                        weeks
                    });
                }
            }
        }
        return courses;
    }

    function parseListTable(doc, C) {
        const courses = [];
        const tbodies = doc.querySelectorAll ? Array.from(doc.querySelectorAll("#kblist_table tbody")) : [];
        tbodies.forEach((tbody, idx) => {
            const day = idx;
            if (day < 1 || day > 7) return;
            let currentRange = null;
            const rows = tbody.querySelectorAll ? Array.from(tbody.querySelectorAll("tr")) : [];
            for (let r = 0; r < rows.length; r++) {
                const tr = rows[r];
                const tds = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td")) : [];
                if (tds.length === 0) continue;

                let contentTd = tds[0];
                if (tds.length > 1) {
                    const parsed = C.parsePeriodRange(tds[0].textContent);
                    if (parsed) currentRange = parsed;
                    contentTd = tds[1];
                }
                if (!currentRange) continue;

                const titleEl = contentTd.querySelector ? contentTd.querySelector(".title") : null;
                const name = C.cleanCourseName(titleEl ? titleEl.textContent : "");
                if (!name) continue;

                const fonts = contentTd.querySelectorAll ? Array.from(contentTd.querySelectorAll("p font")) : [];
                const weekRaw = fonts[0] ? C.cleanText(fonts[0].textContent).replace(/周数\s*[:：]?/g, "") : "";
                const roomRaw = fonts[1] ? C.cleanText(fonts[1].textContent).replace(/上课地点\s*[:：]?/g, "") : "";
                const teacherRaw = fonts[2] ? C.cleanText(fonts[2].textContent).replace(/教师\s*[:：]?/g, "") : "";
                const weeks = C.parseWeeks(weekRaw);
                if (weeks.length > 0) {
                    courses.push({
                        name,
                        teacher: C.cleanTeacher(teacherRaw),
                        room: roomRaw,
                        day,
                        startPeriod: currentRange.startPeriod,
                        endPeriod: currentRange.endPeriod,
                        weeks
                    });
                }
            }
        });
        return courses;
    }

    function parseJsonPayload(json, C) {
        const list = Array.isArray(json && json.kbList) ? json.kbList : [];
        const courses = [];
        for (const item of list) {
            if (!item) continue;
            const name = C.cleanCourseName(item.kcmc || item.kcmc_str || "");
            const teacher = C.cleanTeacher(item.xm || item.jsxm || "");
            const room = C.cleanText(item.cdmc || item.jxdd || "");
            const day = C.parseDay(item.xqj);
            const range = C.parsePeriodRange(item.jcs || item.jcor || item.jc);
            const weeks = C.parseWeeks(item.zcd || item.zc || "");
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
        const xsxx = json && json.xsxx ? json.xsxx : {};
        const semesterName = xsxx.XNMC && xsxx.XQMMC
            ? `${xsxx.XNMC}学年 第${xsxx.XQMMC}学期`
            : null;
        return { courses, semesterName };
    }

    async function fetchScheduleJson(basePath, xnm, xqm) {
        const endpoints = [
            `${basePath}/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151`,
            `${basePath}/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151`
        ];
        const body = `xnm=${encodeURIComponent(xnm)}&xqm=${encodeURIComponent(xqm)}&kzlx=ck&xsdm=`;
        for (const url of endpoints) {
            try {
                const res = await globalScope.fetch(url, {
                    method: "POST",
                    credentials: "include",
                    headers: {
                        "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8",
                        "X-Requested-With": "XMLHttpRequest"
                    },
                    body
                });
                if (!res.ok) continue;
                const text = await res.text();
                if (!text || text.trim()[0] !== "{") continue;
                const json = JSON.parse(text);
                if (json && Array.isArray(json.kbList)) return json;
            } catch (_) {}
        }
        return null;
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const { xnmOptions, xqmOptions, terms } = extractTermSelectors(docs, C);
        const basePath = detectBasePath(docs);
        const requestedTermId = options && options.termId ? String(options.termId) : "";

        if (requestedTermId && requestedTermId.includes("|")) {
            const [xnm, xqm] = requestedTermId.split("|");
            const json = await fetchScheduleJson(basePath, xnm, xqm);
            if (!json) {
                return C.normalizeResult({
                    status: "error",
                    message: "未能拉取所选学期的正方课表数据，请确认已打开课表查询页。",
                    terms
                });
            }
            const parsed = parseJsonPayload(json, C);
            const matchedTerm = terms.find((t) => t.id === requestedTermId);
            return C.normalizeResult({
                status: parsed.courses.length > 0 ? "ok" : "error",
                message: parsed.courses.length > 0 ? "" : "该学期暂无排课记录。",
                semesterName: parsed.semesterName || (matchedTerm ? matchedTerm.name : null),
                terms,
                courses: parsed.courses
            });
        }

        for (const doc of docs) {
            const gridCourses = parseGridTable(doc, C);
            const listCourses = parseListTable(doc, C);
            const merged = gridCourses.length >= listCourses.length ? gridCourses : listCourses;
            if (merged.length > 0) {
                const current = terms.find((t) => t.isCurrent);
                return C.normalizeResult({
                    status: "ok",
                    semesterName: current ? current.name : null,
                    terms,
                    courses: merged
                });
            }
        }

        if (xnmOptions.length > 0 && xqmOptions.length > 0) {
            if (terms.length > 1) {
                return C.normalizeResult({
                    status: "need_term",
                    message: "请选择要导入的学年学期。",
                    terms
                });
            }
            const [xnm, xqm] = terms[0].id.split("|");
            const json = await fetchScheduleJson(basePath, xnm, xqm);
            if (json) {
                const parsed = parseJsonPayload(json, C);
                if (parsed.courses.length > 0) {
                    return C.normalizeResult({
                        status: "ok",
                        semesterName: parsed.semesterName || terms[0].name,
                        terms,
                        courses: parsed.courses
                    });
                }
            }
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录教务系统并进入「学生个人课表」页面后再导入。"
                : "未检测到正方课表数据，请先进入「学生课表查询」页面。"
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
