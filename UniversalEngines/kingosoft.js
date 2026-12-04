(function (globalScope) {
    "use strict";

    function findScheduleTable(docs) {
        for (const doc of docs) {
            const tables = doc.querySelectorAll ? Array.from(doc.querySelectorAll("table")) : [];
            const match = tables.find((t) => {
                const txt = String(t.textContent || "");
                return (txt.includes("星期一") || txt.includes("周一")) &&
                    (/\[[^\]]+\]/.test(txt) || /第?\d+-\d+节/.test(txt));
            });
            if (match) return match;
        }
        return null;
    }

    function parseCellBlocks(rawText, day, fallbackRange, C) {
        const courses = [];
        const lines = String(rawText || "")
            .split(/\r?\n/)
            .map((l) => C.cleanText(l))
            .filter(Boolean);

        // Pattern 1: "1-16[1-2]" or "1-8,10-16[3-4]节"
        const bracketRe = /([\d,\-]+)\[(\d+)-(\d+)\]节?/;
        let usedIndices = new Set();

        lines.forEach((line, idx) => {
            const m = line.match(bracketRe);
            if (!m) return;
            const weeks = C.parseWeeks(m[1]);
            const startPeriod = Number(m[2]);
            const endPeriod = Number(m[3]);
            if (weeks.length === 0 || !Number.isInteger(startPeriod) || !Number.isInteger(endPeriod)) return;

            let name = "";
            let teacher = "";
            if (idx >= 2 && !usedIndices.has(idx - 2) && !bracketRe.test(lines[idx - 2])) {
                name = lines[idx - 2];
                teacher = !bracketRe.test(lines[idx - 1]) ? lines[idx - 1] : "";
                usedIndices.add(idx - 2);
                usedIndices.add(idx - 1);
            } else if (idx >= 1 && !bracketRe.test(lines[idx - 1])) {
                name = lines[idx - 1];
                usedIndices.add(idx - 1);
            }
            const room = (idx + 1 < lines.length && !bracketRe.test(lines[idx + 1])) ? lines[idx + 1] : "";
            if (room) usedIndices.add(idx + 1);
            usedIndices.add(idx);

            if (name) {
                courses.push({ name, teacher, room, day, startPeriod, endPeriod, weeks });
            }
        });

        // Pattern 2 fallback: "<name> ... <weeks>周 <room>" inside structured div.div1 / p blocks
        if (courses.length === 0 && lines.length >= 2 && fallbackRange) {
            const weekLine = lines.find((l) => /周/.test(l));
            const weeks = weekLine ? C.parseWeeks(weekLine) : [];
            if (weeks.length > 0) {
                const name = C.cleanCourseName(lines[0]);
                const teacher = lines.find((l, i) => i > 0 && l !== weekLine && !/室|楼|场|区/.test(l)) || "";
                const room = lines.find((l, i) => i > 0 && l !== weekLine && l !== teacher) || "";
                if (name) {
                    courses.push({
                        name,
                        teacher,
                        room,
                        day,
                        startPeriod: fallbackRange.startPeriod,
                        endPeriod: fallbackRange.endPeriod,
                        weeks
                    });
                }
            }
        }

        return courses;
    }

    globalScope.__XATUNE_EXTRACT__ = async function () {
        const C = globalScope.__XATUNE_UNIVERSAL_COMMON__;
        const docs = C.collectDocuments(globalScope);
        const table = findScheduleTable(docs);

        if (table) {
            const courses = [];
            const rows = table.querySelectorAll ? Array.from(table.querySelectorAll("tr")) : [];
            let rowIdx = 0;

            for (const tr of rows) {
                const cells = tr.querySelectorAll ? Array.from(tr.querySelectorAll("td, th")) : [];
                if (cells.length < 7) continue;
                const headerTxt = C.cleanText(cells[0].textContent);
                if (headerTxt.includes("星期一") || headerTxt.includes("周一")) continue;

                const rowRange = C.parsePeriodRange(headerTxt) ||
                    { startPeriod: rowIdx * 2 + 1, endPeriod: rowIdx * 2 + 2 };
                rowIdx += 1;

                // Right-aligned column mapping avoids left rowspan header shifts
                for (let col = 0; col < cells.length; col++) {
                    const distFromRight = cells.length - 1 - col;
                    if (distFromRight > 6) continue;
                    const day = 7 - distFromRight;
                    const cell = cells[col];
                    const cellHtml = cell.innerHTML != null
                        ? String(cell.innerHTML).replace(/<br\s*\/?>/gi, "\n").replace(/<\/div>|<\/p>/gi, "\n")
                        : String(cell.textContent || "");
                    const plain = cellHtml.replace(/<[^>]+>/g, " ").replace(/&nbsp;/gi, " ");
                    if (!plain.trim()) continue;
                    courses.push(...parseCellBlocks(plain, day, rowRange, C));
                }
            }

            if (courses.length > 0) {
                return C.normalizeResult({
                    status: "ok",
                    courses
                });
            }
        }

        const isLogin = docs.some((d) => C.looksLikeLoginPage(d));
        return C.normalizeResult({
            status: "error",
            message: isLogin
                ? "请先登录青果教务系统并进入「我的课表」页面后再导入。"
                : "未检测到青果课表表格，请展开「学生个人课表」后再点导入。"
        });
    };
})(typeof window !== "undefined" ? window : globalThis);
