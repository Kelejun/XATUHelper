(function (globalScope) {
    "use strict";

    const DAY_CHAR_MAP = {
        "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "日": 7, "天": 7, "七": 7,
        "1": 1, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6, "7": 7
    };

    function toHalfWidth(str) {
        return String(str == null ? "" : str)
            .replace(/[\uFF01-\uFF5E]/g, (ch) => String.fromCharCode(ch.charCodeAt(0) - 0xFEE0))
            .replace(/\u3000/g, " ");
    }

    function cleanText(raw) {
        return toHalfWidth(raw)
            .replace(/\u00A0/g, " ")
            .replace(/[\r\n\t]+/g, " ")
            .replace(/\s{2,}/g, " ")
            .trim();
    }

    function stripHtmlTags(raw) {
        return cleanText(
            String(raw == null ? "" : raw)
                .replace(/<br\s*\/?>/gi, " ")
                .replace(/<[^>]+>/g, " ")
                .replace(/&nbsp;/gi, " ")
                .replace(/&amp;/gi, "&")
                .replace(/&lt;/gi, "<")
                .replace(/&gt;/gi, ">")
                .replace(/&quot;/gi, '"')
                .replace(/&#39;/g, "'")
                .replace(/&#(\d+);/g, (_, n) => {
                    const code = Number(n);
                    return Number.isFinite(code) ? String.fromCodePoint(code) : "";
                })
        );
    }

    function cleanCourseName(raw) {
        return cleanText(raw)
            .replace(/[●★○◆◇■□▲△▼▽]/g, "")
            .replace(/\s{2,}/g, " ")
            .trim();
    }

    function cleanTeacher(raw) {
        return cleanText(raw)
            .replace(/\*/g, "")
            .replace(/\([^)]*\)/g, "")
            .replace(/\s{2,}/g, " ")
            .trim();
    }

    function parseDay(raw) {
        if (typeof raw === "number" && Number.isInteger(raw) && raw >= 1 && raw <= 7) {
            return raw;
        }
        const s = cleanText(raw);
        if (!s) return 0;
        if (/^[1-7]$/.test(s)) return Number(s);
        const m = s.match(/(?:星期|周)([一二三四五六日天七1-7])/);
        if (m && DAY_CHAR_MAP[m[1]]) return DAY_CHAR_MAP[m[1]];
        const ch = DAY_CHAR_MAP[s];
        return ch || 0;
    }

    function parseWeekBitmap(bitmap, oneBasedLeadingZero) {
        const s = cleanText(bitmap).replace(/\s+/g, "");
        if (!/^[01]{2,}$/.test(s)) return [];
        const weeks = [];
        const startIdx = oneBasedLeadingZero ? 1 : 0;
        for (let i = startIdx; i < s.length; i++) {
            if (s[i] === "1") {
                const week = oneBasedLeadingZero ? i : i + 1;
                if (week >= 1 && week <= 30) weeks.push(week);
            }
        }
        return weeks;
    }

    function parseWeeks(raw) {
        if (Array.isArray(raw)) {
            const set = new Set();
            for (const item of raw) {
                const n = Number(item);
                if (Number.isInteger(n) && n >= 1 && n <= 30) set.add(n);
            }
            return Array.from(set).sort((a, b) => a - b);
        }
        const s = cleanText(raw);
        if (!s) return [];
        if (/^[01]{6,}$/.test(s)) {
            return parseWeekBitmap(s, false);
        }

        const normalized = s
            .replace(/[，、；;]/g, ",")
            .replace(/[－—–~～至]/g, "-")
            .replace(/第/g, "");

        // Split into clauses ending with `周` (plus optional trailing `(单)`/`(双)`/`|单周`)
        // so that `"1-8周(单),9-16周"` keeps `(单)` scoped to `"1-8周"`, while `"1-5,7-9周(单)"` applies `(单)` to both `"1-5"` and `"7-9"`.
        const clauses = [];
        const clauseRe = /[^周]*周(?:\s*(?:\([单双]周?\)|\|[单双]周?|[单双]))?/g;
        let lastIndex = 0;
        let cm;
        while ((cm = clauseRe.exec(normalized)) !== null) {
            if (cm[0]) clauses.push(cm[0]);
            lastIndex = clauseRe.lastIndex;
        }
        if (lastIndex < normalized.length) {
            const tail = normalized.slice(lastIndex).trim();
            if (tail) clauses.push(tail);
        }
        if (clauses.length === 0) clauses.push(normalized);

        const set = new Set();
        for (const clause of clauses) {
            const hasClauseMarker = /(?:周\s*(?:\([单双]周?\)|\|[单双]周?|[单双])|\([单双]周?\)|\|[单双]周?)/.test(clause);
            const subParts = clause.replace(/周/g, "").split(",").map((p) => p.trim()).filter(Boolean);
            const partsWithOwnMarker = subParts.filter((p) => /[单双]/.test(p)).length;
            const clauseOdd = hasClauseMarker && partsWithOwnMarker <= 1 && /单/.test(clause) && !/双/.test(clause);
            const clauseEven = hasClauseMarker && partsWithOwnMarker <= 1 && /双/.test(clause) && !/单/.test(clause);

            for (const part of subParts) {
                const segOdd = /单/.test(part) || (clauseOdd && !/双/.test(part));
                const segEven = /双/.test(part) || (clauseEven && !/单/.test(part));
                const cleaned = part.replace(/[\(\)（）\[\]\{\}\|单双全全部]/g, "").trim();
                if (!cleaned) continue;

                const rangeMatch = cleaned.match(/^(\d{1,2})-(\d{1,2})$/);
                if (rangeMatch) {
                    const a = Number(rangeMatch[1]);
                    const b = Number(rangeMatch[2]);
                    const lo = Math.min(a, b);
                    const hi = Math.max(a, b);
                    for (let w = Math.max(1, lo); w <= Math.min(30, hi); w++) {
                        if (segOdd && w % 2 === 0) continue;
                        if (segEven && w % 2 !== 0) continue;
                        set.add(w);
                    }
                    continue;
                }

                const numMatches = cleaned.match(/\d{1,2}/g);
                if (numMatches) {
                    for (const tok of numMatches) {
                        const w = Number(tok);
                        if (w >= 1 && w <= 30) {
                            if (segOdd && w % 2 === 0) continue;
                            if (segEven && w % 2 !== 0) continue;
                            set.add(w);
                        }
                    }
                }
            }
        }
        return Array.from(set).sort((a, b) => a - b);
    }

    function parsePeriodRange(raw) {
        const s = cleanText(raw)
            .replace(/[－—–~～至]/g, "-")
            .replace(/[，、]/g, ",");
        if (!s) return null;

        // Compact 4-digit format like "0102" or "0910" (common in LY)
        if (/^\d{4}$/.test(s)) {
            const a = Number(s.slice(0, 2));
            const b = Number(s.slice(2, 4));
            if (a >= 1 && b >= a && b <= 20) return { startPeriod: a, endPeriod: b };
        }
        // Compact 2-digit chunks like "01,02" or "010203"
        if (/^(?:\d{2})+$/.test(s) && s.length >= 4 && s.length <= 12 && s.length % 2 === 0) {
            const nums = [];
            for (let i = 0; i < s.length; i += 2) {
                const n = Number(s.slice(i, i + 2));
                if (n >= 1 && n <= 20) nums.push(n);
            }
            if (nums.length > 0 && nums.every((v, idx) => idx === 0 || v > nums[idx - 1])) {
                return { startPeriod: nums[0], endPeriod: nums[nums.length - 1] };
            }
        }

        const rangeMatch = s.match(/(\d{1,2})\s*-\s*(\d{1,2})/);
        if (rangeMatch) {
            const a = Number(rangeMatch[1]);
            const b = Number(rangeMatch[2]);
            if (a >= 1 && b >= 1) {
                return { startPeriod: Math.min(a, b), endPeriod: Math.max(a, b) };
            }
        }

        const listMatch = s.match(/\d{1,2}(?:\s*,\s*\d{1,2})+/);
        if (listMatch) {
            const nums = listMatch[0].split(",").map((x) => Number(x.trim())).filter((n) => n >= 1 && n <= 20);
            if (nums.length > 0) {
                return { startPeriod: Math.min(...nums), endPeriod: Math.max(...nums) };
            }
        }

        const singleMatch = s.match(/(\d{1,2})/);
        if (singleMatch) {
            const n = Number(singleMatch[1]);
            if (n >= 1 && n <= 20) return { startPeriod: n, endPeriod: n };
        }
        return null;
    }

    function normalizeTime(raw) {
        if (typeof raw === "number" && Number.isFinite(raw)) {
            const intVal = Math.trunc(raw);
            if (intVal >= 0 && intVal <= 2359) {
                const h = Math.floor(intVal / 100);
                const m = intVal % 100;
                if (h <= 23 && m <= 59) {
                    return `${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`;
                }
            }
        }
        const s = cleanText(raw);
        const m = s.match(/(\d{1,2})\s*[:：]\s*(\d{2})/);
        if (!m) return null;
        const h = Number(m[1]);
        const min = Number(m[2]);
        if (h < 0 || h > 23 || min < 0 || min > 59) return null;
        return `${String(h).padStart(2, "0")}:${String(min).padStart(2, "0")}`;
    }

    function normalizeDateKey(raw) {
        const s = cleanText(raw);
        const m = s.match(/(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})/);
        if (!m) return null;
        const y = Number(m[1]);
        const mo = Number(m[2]);
        const d = Number(m[3]);
        if (y < 2000 || y > 2100 || mo < 1 || mo > 12 || d < 1 || d > 31) return null;
        return `${y}-${String(mo).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
    }

    function collectDocuments(win) {
        const docs = [];
        const visited = new Set();
        function visit(currentWin) {
            if (!currentWin || visited.has(currentWin)) return;
            visited.add(currentWin);
            try {
                if (currentWin.document) docs.push(currentWin.document);
            } catch (_) {
                return;
            }
            try {
                const doc = currentWin.document;
                if (doc && typeof doc.querySelectorAll === "function") {
                    const frames = doc.querySelectorAll("iframe, frame");
                    for (const frame of frames) {
                        try {
                            if (frame.contentWindow) visit(frame.contentWindow);
                        } catch (_) {}
                    }
                }
                if (currentWin.frames && currentWin.frames.length) {
                    for (let i = 0; i < currentWin.frames.length; i++) {
                        try {
                            visit(currentWin.frames[i]);
                        } catch (_) {}
                    }
                }
            } catch (_) {}
        }
        visit(win || globalScope);
        return docs;
    }

    function extractTermOptions(doc, selectors) {
        const terms = [];
        const seen = new Set();
        for (const selector of selectors || []) {
            let options = [];
            try {
                options = Array.from(doc.querySelectorAll(selector));
            } catch (_) {
                options = [];
            }
            for (const opt of options) {
                const id = cleanText(opt.value != null ? opt.value : opt.getAttribute && opt.getAttribute("value"));
                const name = cleanText(opt.textContent);
                if (!id || !name || seen.has(id) || /请选择|全部/.test(name)) continue;
                seen.add(id);
                terms.push({ id, name, isCurrent: Boolean(opt.selected) });
            }
            if (terms.length > 0) break;
        }
        return terms;
    }

    function parseHtmlDocument(html) {
        if (typeof DOMParser !== "undefined") {
            return new DOMParser().parseFromString(String(html || ""), "text/html");
        }
        return null;
    }

    function looksLikeLoginPage(doc) {
        if (!doc) return false;
        const text = cleanText(doc.body ? doc.body.textContent : "");
        const hasPassword = Boolean(doc.querySelector && doc.querySelector('input[type="password"]'));
        if (hasPassword) return true;
        return /(?:统一身份认证|账号登录|用户登录|忘记密码)/.test(text) && text.length < 1200;
    }

    function normalizeResult(payload) {
        const src = payload || {};
        const status = src.status === "ok" || src.status === "need_term" || src.status === "error"
            ? src.status
            : "error";

        const terms = [];
        const termSeen = new Set();
        for (const t of Array.isArray(src.terms) ? src.terms : []) {
            if (!t) continue;
            const id = cleanText(t.id);
            const name = cleanText(t.name);
            if (!id || !name || termSeen.has(id)) continue;
            termSeen.add(id);
            terms.push({ id, name, isCurrent: Boolean(t.isCurrent) });
        }

        const courses = [];
        const courseSeen = new Set();
        for (const c of Array.isArray(src.courses) ? src.courses : []) {
            if (!c) continue;
            const name = cleanCourseName(c.name);
            const teacher = cleanTeacher(c.teacher || "");
            const room = cleanText(c.room || c.position || "");
            const day = parseDay(c.day);
            const startPeriod = Number(c.startPeriod != null ? c.startPeriod : c.startSection);
            const endPeriod = Number(c.endPeriod != null ? c.endPeriod : c.endSection);
            const weeks = parseWeeks(c.weeks);

            if (!name || day < 1 || day > 7) continue;
            if (!Number.isInteger(startPeriod) || !Number.isInteger(endPeriod)) continue;
            if (startPeriod < 1 || endPeriod < startPeriod || endPeriod > 20) continue;
            if (weeks.length === 0) continue;

            const key = `${name}|${teacher}|${room}|${day}|${startPeriod}|${endPeriod}|${weeks.join(",")}`;
            if (courseSeen.has(key)) continue;
            courseSeen.add(key);

            courses.push({ name, teacher, room, day, startPeriod, endPeriod, weeks });
        }

        courses.sort((a, b) =>
            a.day - b.day ||
            a.startPeriod - b.startPeriod ||
            a.endPeriod - b.endPeriod ||
            a.name.localeCompare(b.name, "zh-Hans-CN")
        );

        const timeSlots = [];
        const slotSeen = new Set();
        for (const s of Array.isArray(src.timeSlots) ? src.timeSlots : []) {
            if (!s) continue;
            const period = Number(s.period != null ? s.period : s.number);
            const start = normalizeTime(s.start != null ? s.start : s.startTime);
            const end = normalizeTime(s.end != null ? s.end : s.endTime);
            if (!Number.isInteger(period) || period < 1 || period > 20 || !start || !end) continue;
            if (start >= end || slotSeen.has(period)) continue;
            slotSeen.add(period);
            timeSlots.push({ period, start, end });
        }
        timeSlots.sort((a, b) => a.period - b.period);

        const semesterName = src.semesterName ? cleanText(src.semesterName) : null;
        const weekOneMonday = src.weekOneMonday ? normalizeDateKey(src.weekOneMonday) : null;

        return {
            status,
            message: cleanText(src.message || ""),
            semesterName: semesterName || null,
            weekOneMonday,
            terms,
            courses,
            timeSlots
        };
    }

    globalScope.__XATUNE_UNIVERSAL_COMMON__ = {
        toHalfWidth,
        cleanText,
        stripHtmlTags,
        cleanCourseName,
        cleanTeacher,
        parseDay,
        parseWeekBitmap,
        parseWeeks,
        parsePeriodRange,
        normalizeTime,
        normalizeDateKey,
        collectDocuments,
        extractTermOptions,
        parseHtmlDocument,
        looksLikeLoginPage,
        normalizeResult
    };
})(typeof window !== "undefined" ? window : globalThis);
