(function (globalScope) {
    "use strict";

    function extractTimeSlots(table, C) {
        const slots = [];
        const rows = table.querySelectorAll ? Array.from(table.querySelectorAll("tr")) : [];
        let fallbackPeriod = 0;
        for (const tr of rows) {
            const tds = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td")) : [];
            const headerCell = (tr.querySelector ? tr.querySelector("th") : null) || (tds.length > 7 ? tds[0] : null);
            if (!headerCell) continue;
            const txt = C.cleanText(headerCell.textContent);
            const timeMatch = txt.match(/(\d{1,2}:\d{2})\s*[-–~]\s*(\d{1,2}:\d{2})/) ||
                txt.match(/(\d{1,2}:\d{2})\s+(\d{1,2}:\d{2})/);
            if (!timeMatch) continue;
            fallbackPeriod += 1;
            const withoutTime = txt.replace(timeMatch[0], " ");
            const periodMatch = withoutTime.match(/(\d{1,2})/);
            const period = periodMatch ? Number(periodMatch[1]) : fallbackPeriod;
            if (period >= 1 && period <= 20) {
                slots.push({ period, start: timeMatch[1], end: timeMatch[2] });
            }
        }
        return slots;
    }

    function parseKbContentDiv(div, day, fallbackRange, C) {
        const out = [];
        const html = div.innerHTML != null ? String(div.innerHTML) : C.cleanText(div.textContent);
        const segments = html.split(/-{5,}/g);

        for (const seg of segments) {
            const plain = C.stripHtmlTags(seg);
            if (!plain || /^&nbsp;?$/i.test(plain)) continue;

            const tempDoc = C.parseHtmlDocument(`<div>${seg}</div>`);
            const root = tempDoc && tempDoc.querySelector ? tempDoc.querySelector("div") : null;

            let name = "";
            let teacher = "";
            let room = "";
            let weekStr = "";
            let range = fallbackRange;

            if (root && root.querySelectorAll) {
                const teacherEl = root.querySelector('font[title="老师"], font[title="教师"], span[title="老师"], span[title="教师"]');
                const weekEl = root.querySelector('font[title="周次(节次)"], font[title="周次"], span[title="周次(节次)"], span[title="周次"]');
                const roomEl = root.querySelector('font[title="教室"], font[title="上课地点"], span[title="教室"], span[title="上课地点"]');

                if (teacherEl) teacher = C.cleanTeacher(teacherEl.textContent);
                if (roomEl) room = C.cleanText(roomEl.textContent);
                if (weekEl) {
                    const wtxt = C.cleanText(weekEl.textContent);
                    const bracket = wtxt.match(/\[([^\]]+)\]/);
                    if (bracket) {
                        const parsed = C.parsePeriodRange(bracket[1]);
                        if (parsed) range = parsed;
                        weekStr = wtxt.slice(0, bracket.index);
                    } else {
                        weekStr = wtxt;
                    }
                }

                // Course name is usually the leading text node(s) before first font/br
                const lines = seg
                    .split(/<br\s*\/?>/gi)
                    .map((line) => C.stripHtmlTags(line))
                    .filter(Boolean);
                if (lines.length > 0) {
                    name = C.cleanCourseName(lines[0]);
                }
                if (!weekStr) {
                    const weekLine = lines.find((l) => /\d+.*周|\[.*节\]/.test(l));
                    if (weekLine) {
                        const bracket = weekLine.match(/\[([^\]]+)\]/);
                        if (bracket) {
                            const parsed = C.parsePeriodRange(bracket[1]);
                            if (parsed) range = parsed;
                            weekStr = weekLine.slice(0, bracket.index);
                        } else {
                            weekStr = weekLine;
                        }
                    }
                }
                if (!teacher && lines.length >= 2 && lines[1] !== weekStr) {
                    teacher = C.cleanTeacher(lines[1]);
                }
                if (!room && lines.length >= 3) {
                    const candidate = lines.find((l, idx) => idx > 0 && l !== teacher && !/\d+\s*-\s*\d+|周/.test(l));
                    if (candidate) room = candidate;
                }
            } else {
                const lines = seg.split(/<br\s*\/?>|\n/gi).map((l) => C.stripHtmlTags(l)).filter(Boolean);
                if (lines.length > 0) name = C.cleanCourseName(lines[0]);
                const wLine = lines.find((l) => /周|\[/.test(l)) || "";
                const bracket = wLine.match(/\[([^\]]+)\]/);
                if (bracket) {
                    const parsed = C.parsePeriodRange(bracket[1]);
                    if (parsed) range = parsed;
                }
                weekStr = wLine.replace(/\[[^\]]+\]/g, "");
            }

            const weeks = C.parseWeeks(weekStr);
            if (name && range && weeks.length > 0) {
                out.push({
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
        return out;
    }

    function parseDocumentTable(doc, C) {
        const table = doc.querySelector
            ? (doc.querySelector("#kbtable") ||
               doc.querySelector("table.kbtable") ||
               Array.from(doc.querySelectorAll("table")).find((t) => t.querySelector && t.querySelector(".kbcontent, .kbcontent1")))
            : null;
        if (!table) return null;

        const courses = [];
        const timeSlots = extractTimeSlots(table, C);
        const rows = table.querySelectorAll ? Array.from(table.querySelectorAll("tr")) : [];
        let rowPeriod = 0;

        for (const tr of rows) {
            const tds = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td")) : [];
            if (tds.length < 5) continue;
            const th = tr.querySelector ? tr.querySelector("th") : null;
            const headerWithoutTime = th
                ? C.cleanText(th.textContent)
                    .replace(/\d{1,2}:\d{2}\s*[-–~]\s*\d{1,2}:\d{2}/g, " ")
                    .replace(/\d{1,2}:\d{2}/g, " ")
                : "";
            const headerRange = headerWithoutTime ? C.parsePeriodRange(headerWithoutTime) : null;
            rowPeriod += 1;
            const fallbackRange = headerRange || { startPeriod: rowPeriod * 2 - 1, endPeriod: rowPeriod * 2 };

            const colOffset = tds.length > 7 ? tds.length - 7 : 0;
            for (let i = colOffset; i < tds.length; i++) {
                const day = i - colOffset + 1;
                if (day < 1 || day > 7) continue;
                const td = tds[i];
                const divs = td.querySelectorAll
                    ? Array.from(td.querySelectorAll("div.kbcontent, div.kbcontent1"))
                    : [];
                const targets = divs.length > 0 ? divs : [td];
                for (const block of targets) {
                    if (block.getAttribute && block.getAttribute("style") && /display\s*:\s*none/i.test(block.getAttribute("style"))) {
                        continue;
                    }
                    courses.push(...parseKbContentDiv(block, day, fallbackRange, C));
                }
            }
        }
        return { courses, timeSlots };
    }

    async function fetchTermPage(termId, docs) {
        const path = (globalScope.location && globalScope.location.pathname) || "/jsxsd/xskb/xskb_list.do";
        const target = path.includes("xskb") ? path : "/jsxsd/xskb/xskb_list.do";
        const body = `xnxq01id=${encodeURIComponent(termId)}`;
        try {
            const res = await globalScope.fetch(target, {
                method: "POST",
                credentials: "include",
                headers: { "Content-Type": "application/x-www-form-urlencoded;charset=UTF-8" },
                body
            });
            if (!res.ok) return null;
            return await res.text();
        } catch (_) {
            return null;
        }
    }

    globalScope.__XATUNE_EXTRACT__ = async function (options = {}) {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);

        let terms = [];
        for (const doc of docs) {
            const found = C.extractTermOptions(doc, ["#xnxq01id option", 'select[name="xnxq01id"] option']);
            if (found.length > 0) {
                terms = found;
                break;
            }
        }

        const requestedTermId = options && options.termId ? String(options.termId) : "";
        if (requestedTermId) {
            const html = await fetchTermPage(requestedTermId, docs);
            const parsedDoc = html ? C.parseHtmlDocument(html) : null;
            const res = parsedDoc ? parseDocumentTable(parsedDoc, C) : null;
            if (!res || res.courses.length === 0) {
                return C.normalizeResult({
                    status: "error",
                    message: "未获取到所选学期的强智课表数据。",
                    terms
                });
            }
            const matched = terms.find((t) => t.id === requestedTermId);
            return C.normalizeResult({
                status: "ok",
                semesterName: matched ? matched.name : requestedTermId,
                terms,
                courses: res.courses,
                timeSlots: res.timeSlots
            });
        }

        for (const doc of docs) {
            const res = parseDocumentTable(doc, C);
            if (res && res.courses.length > 0) {
                const current = terms.find((t) => t.isCurrent);
                return C.normalizeResult({
                    status: "ok",
                    semesterName: current ? current.name : null,
                    terms,
                    courses: res.courses,
                    timeSlots: res.timeSlots
                });
            }
        }

        if (terms.length > 1) {
            return C.normalizeResult({
                status: "need_term",
                message: "请选择要导入的学期。",
                terms
            });
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录强智教务系统并打开「学期理论课表」页面。"
                : "未检测到强智课表表格，请先进入课表查看页面。"
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
