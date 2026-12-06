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
        // 支持无 /jwglxt 前缀、直接挂载在站点根路径的正方教务部署（如珠海科技学院 /xtgl/login_slogin.html）
        const rootModuleMatch = path.match(/^(.*?)\/(?:kbcx|xtgl|cjcx|kwgl|xsxxxggl|jxzxjhgl)\//i);
        if (rootModuleMatch) return rootModuleMatch[1];
        for (const doc of docs) {
            const el = doc.querySelector && doc.querySelector(
                'form[action*="/kbcx/"], form[action*="/xtgl/"], script[src*="/kbcx/"], script[src*="/xtgl/"]'
            );
            const ref = el ? (el.getAttribute("action") || el.getAttribute("src") || "") : "";
            const m = ref.match(/^(.*?)\/(?:kbcx|xtgl)\//i);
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

    function cleanRoomLabel(raw, C) {
        let s = C.cleanText(raw);
        if (!s) return "";
        // 兼容「校区:珠海 上课地点：明德楼阶梯B107」这类同一节点内拼接校区与地点的写法
        const locIdx = s.search(/上课地点\s*[:：]/);
        if (locIdx >= 0) {
            s = s.slice(locIdx).replace(/^上课地点\s*[:：]\s*/, "");
        } else {
            s = s.replace(/^校区\s*[:：]\s*\S+\s*/i, "").replace(/^(?:上课地点|地点|教室)\s*[:：]\s*/i, "");
        }
        return C.cleanText(s);
    }

    function looksLikeLocation(text) {
        return /(?:楼|教|室|馆|场|厅|机房|实验室|中心|校区|阶梯)/.test(text || "");
    }

    function looksLikeStrictWeeks(text) {
        if (!text || !/周/.test(text)) return false;
        let body = String(text).trim();
        for (let i = 0; i < 8; i++) {
            const open = body.search(/[（(]/);
            if (open < 0) break;
            const closeRel = body.slice(open).search(/[）)]/);
            if (closeRel < 0) break;
            const close = open + closeRel;
            const inner = body.slice(open + 1, close);
            let repl = "";
            if (inner.includes("节") || inner.includes("单") || inner.includes("双")) repl = "";
            else repl = inner.includes("周") ? inner : `${inner}周`;
            body = (body.slice(0, open) + repl + body.slice(close + 1)).trim();
        }
        const stripped = body.replace(/[周单双\s]/g, "");
        if (!stripped) return false;
        const parts = stripped.split(/[,，;；、]+/).filter(Boolean);
        if (parts.length === 0) return false;
        return parts.every((p) => {
            const m = p.match(/^(\d{1,2})(?:-(\d{1,2}))?$/);
            if (!m) return false;
            const a = Number(m[1]);
            const b = m[2] ? Number(m[2]) : a;
            return a >= 1 && b >= a && b <= 30;
        });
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

                // 兼容单 <p> 多 <font>（如珠海科技学院富单元格）与多 <p> 两种 DOM 结构
                const segments = [];
                if (ps.length === 1) {
                    const pFonts = ps[0].querySelectorAll ? Array.from(ps[0].querySelectorAll("font")) : [];
                    if (pFonts.length > 1) {
                        for (const f of pFonts) {
                            const t = C.cleanText(f.textContent);
                            if (t) segments.push({ text: t, fonts: [t] });
                        }
                    } else {
                        const t = C.cleanText(ps[0].textContent);
                        if (t) segments.push({ text: t, fonts: [t] });
                    }
                } else {
                    for (const p of ps) {
                        const txt = C.cleanText(p.textContent);
                        const fonts = p.querySelectorAll ? Array.from(p.querySelectorAll("font")) : [];
                        const joinedFonts = fonts.map((f) => C.cleanText(f.textContent)).filter(Boolean);
                        if (txt) segments.push({ text: txt, fonts: joinedFonts });
                    }
                }

                for (let idx = 0; idx < segments.length; idx++) {
                    const seg = segments[idx];
                    const txt = seg.text;
                    const joinedFonts = seg.fonts;
                    const weekCandidate = joinedFonts.find((f) => /\(\d+-\d+节\)|周/.test(f) && looksLikeStrictWeeks(f.replace(/^周数\s*[:：]?/, "")));
                    if (!infoText && (weekCandidate || (/\(\d+-\d+节\)/.test(txt) && /周/.test(txt)) || looksLikeStrictWeeks(txt.replace(/^周数\s*[:：]?/, "")))) {
                        infoText = weekCandidate || (joinedFonts.length >= 2 && /\(\d+-\d+节\)|周/.test(joinedFonts[1]) ? joinedFonts[1] : txt);
                        continue;
                    }
                    if (!room && (/上课地点|地点|教室/.test(txt) || looksLikeLocation(txt))) {
                        const rawRoom = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        room = cleanRoomLabel(rawRoom, C);
                        continue;
                    }
                    if (!teacher && (/教师|老师/.test(txt) || (idx >= 2 && room && !/教学班|考核|学时|学分|备注|\d{4}-\d{4}/.test(txt)))) {
                        const rawTeacher = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        teacher = C.cleanTeacher(rawTeacher.replace(/^教师\s*[:：]?/i, ""));
                        continue;
                    }
                    if (!room && idx === 1) {
                        const rawRoom = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        room = cleanRoomLabel(rawRoom, C);
                    } else if (!teacher && idx === 2) {
                        const rawTeacher = joinedFonts.length ? joinedFonts.join(" ") : txt;
                        teacher = C.cleanTeacher(rawTeacher.replace(/^教师\s*[:：]?/i, ""));
                    }
                }

                const periodMatch = infoText.match(/\((\d+-\d+节)\)/) || infoText.match(/(\d+-\d+)节/);
                const range = periodMatch ? C.parsePeriodRange(periodMatch[1]) : null;
                const weeksPart = infoText.includes("节)")
                    ? infoText.split("节)")[1]
                    : infoText.replace(/^周数\s*[:：]?/, "");
                const weeks = looksLikeStrictWeeks(weeksPart) ? C.parseWeeks(weeksPart) : [];
                if (range && weeks.length > 0) {
                    courses.push({
                        name,
                        teacher,
                        room: room.includes(" ") && /^[\u4e00-\u9fa5]{2,4}\s+/.test(room) ? room.replace(/^[\u4e00-\u9fa5]{2,4}\s+/, "") : room,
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
            const tbodyId = tbody.getAttribute ? (tbody.getAttribute("id") || "") : "";
            const idMatch = tbodyId.match(/^xq_([1-7])$/i);
            let day = idMatch ? Number(idMatch[1]) : 0;
            if (!day) {
                const weekEl = tbody.querySelector && tbody.querySelector(".week");
                day = weekEl ? C.parseDay(weekEl.textContent) : 0;
            }
            if (!day && !tbodyId && idx >= 1 && idx <= 7) {
                day = idx;
            }
            if (day < 1 || day > 7) return;

            let currentRange = null;
            const rows = tbody.querySelectorAll ? Array.from(tbody.querySelectorAll("tr")) : [];
            for (let r = 0; r < rows.length; r++) {
                const tr = rows[r];
                const tds = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td")) : [];
                if (tds.length === 0) continue;

                let contentTd = tds[0];
                if (tds.length > 1) {
                    const jcId = tds[0].getAttribute ? (tds[0].getAttribute("id") || "") : "";
                    const jcMatch = jcId.match(/^jc_\d+-(\d+-\d+)$/);
                    const parsed = C.parsePeriodRange(jcMatch ? jcMatch[1] : tds[0].textContent);
                    if (parsed) currentRange = parsed;
                    contentTd = tds[1];
                }
                if (!currentRange) continue;

                const blocks = contentTd.querySelectorAll ? Array.from(contentTd.querySelectorAll(".timetable_con")) : [];
                const targets = blocks.length > 0 ? blocks : [contentTd];
                for (const block of targets) {
                    const titleEl = block.querySelector ? block.querySelector(".title") : null;
                    const name = C.cleanCourseName(titleEl ? titleEl.textContent : "");
                    if (!name) continue;

                    const fonts = block.querySelectorAll ? Array.from(block.querySelectorAll("p font")) : [];
                    const fontTexts = fonts.map((f) => C.cleanText(f.textContent)).filter(Boolean);

                    let weekRaw = "";
                    let roomRaw = "";
                    let teacherRaw = "";
                    for (const t of fontTexts) {
                        if (!weekRaw && /周数\s*[:：]/.test(t)) {
                            weekRaw = t.replace(/^.*?周数\s*[:：]\s*/, "");
                        } else if (!roomRaw && /上课地点\s*[:：]/.test(t)) {
                            roomRaw = cleanRoomLabel(t, C);
                        } else if (!teacherRaw && /教师\s*[:：]/.test(t)) {
                            teacherRaw = t.replace(/^.*?教师\s*[:：]\s*/, "");
                        }
                    }
                    // 兜底：若页面不含中文标签，仍回退按索引取前 3 项
                    if (!weekRaw && fontTexts[0]) weekRaw = fontTexts[0].replace(/周数\s*[:：]?/g, "");
                    if (!roomRaw && fontTexts[1]) roomRaw = cleanRoomLabel(fontTexts[1], C);
                    if (!teacherRaw && fontTexts[2]) teacherRaw = fontTexts[2].replace(/教师\s*[:：]?/g, "");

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
            const day = C.parseDay(item.xqj || item.xqjmc);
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
        const prefixes = basePath === "/jwglxt" ? ["/jwglxt", ""] : [basePath, "/jwglxt"];
        const endpoints = [];
        const seen = new Set();
        for (const p of prefixes) {
            for (const suffix of [
                "/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151",
                "/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151"
            ]) {
                const url = `${p}${suffix}`;
                if (!seen.has(url)) {
                    seen.add(url);
                    endpoints.push(url);
                }
            }
        }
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
