import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ENGINES_DIR = path.resolve(__dirname, "../UniversalEngines");

// Lightweight pure-JS DOM implementation supporting tag/class/id/attr selectors
class FakeElement {
    constructor(tagName, attrs = {}) {
        this.tagName = tagName.toUpperCase();
        this.attrs = { ...attrs };
        this.children = [];
        this.childNodes = [];
        this.parent = null;
        this._textContent = null;
        this.selected = Object.prototype.hasOwnProperty.call(attrs, "selected");
        this.value = attrs.value != null ? String(attrs.value) : "";
    }

    get id() {
        return this.attrs.id || "";
    }

    get className() {
        return this.attrs.class || "";
    }

    get innerHTML() {
        return this.childNodes.map((n) => (typeof n === "string" ? n : n.outerHTML)).join("");
    }

    get outerHTML() {
        const attrStr = Object.entries(this.attrs)
            .map(([k, v]) => (v === "" ? k : `${k}="${v}"`))
            .join(" ");
        const open = attrStr ? `<${this.tagName.toLowerCase()} ${attrStr}>` : `<${this.tagName.toLowerCase()}>`;
        if (this.tagName === "BR") return "<br>";
        return `${open}${this.innerHTML}</${this.tagName.toLowerCase()}>`;
    }

    get textContent() {
        if (this._textContent != null) return this._textContent;
        return this.childNodes
            .map((n) => (typeof n === "string" ? n : (n.tagName === "BR" ? " " : n.textContent)))
            .join("")
            .replace(/&nbsp;/gi, " ")
            .replace(/&amp;/gi, "&");
    }

    set textContent(v) {
        this._textContent = String(v);
    }

    appendChild(child) {
        child.parent = this;
        this.children.push(child);
        this.childNodes.push(child);
        return child;
    }

    appendText(text) {
        if (text) this.childNodes.push(text);
    }

    getAttribute(name) {
        return Object.prototype.hasOwnProperty.call(this.attrs, name) ? this.attrs[name] : null;
    }

    matchesSimple(sel) {
        let rest = sel.trim();
        if (!rest) return false;

        // Tag prefix
        const tagM = rest.match(/^([a-zA-Z0-9*]+)/);
        if (tagM) {
            if (tagM[1] !== "*" && this.tagName.toLowerCase() !== tagM[1].toLowerCase()) return false;
            rest = rest.slice(tagM[0].length);
        }

        while (rest.length > 0) {
            if (rest[0] === "#") {
                const m = rest.match(/^#([a-zA-Z0-9_-]+)/);
                if (!m || this.id !== m[1]) return false;
                rest = rest.slice(m[0].length);
            } else if (rest[0] === ".") {
                const m = rest.match(/^\.([a-zA-Z0-9_-]+)/);
                if (!m) return false;
                const classes = (this.attrs.class || "").split(/\s+/);
                if (!classes.includes(m[1])) return false;
                rest = rest.slice(m[0].length);
            } else if (rest[0] === "[") {
                const m = rest.match(/^\[([a-zA-Z0-9_-]+)([*^$]?=)?(?:"([^"]*)"|'([^']*)')?\]/);
                if (!m) return false;
                const attrName = m[1];
                const op = m[2];
                const expected = m[3] != null ? m[3] : m[4];
                const actual = this.getAttribute(attrName);
                if (actual == null) return false;
                if (op === "=" && actual !== expected) return false;
                if (op === "*=" && !actual.includes(expected)) return false;
                if (op === "^=" && !actual.startsWith(expected)) return false;
                if (op === "$=" && !actual.endsWith(expected)) return false;
                rest = rest.slice(m[0].length);
            } else if (rest.startsWith(":")) {
                const m = rest.match(/^:[a-zA-Z-]+(?:\([^)]*\))?/);
                rest = m ? rest.slice(m[0].length) : "";
            } else {
                return false;
            }
        }
        return true;
    }

    querySelectorAll(selectorList) {
        const parsedSelectors = selectorList
            .split(",")
            .map((s) => s.trim())
            .filter(Boolean)
            .map((s) => s.split(/\s+/).filter(Boolean));
        const results = [];

        const allNodes = [];
        const walk = (node) => {
            for (const c of node.children) {
                allNodes.push(c);
                walk(c);
            }
        };
        walk(this);

        for (const node of allNodes) {
            if (parsedSelectors.some((parts) => matchesChain(node, parts, this))) {
                results.push(node);
            }
        }
        return results;
    }

    querySelector(selectorList) {
        return this.querySelectorAll(selectorList)[0] || null;
    }
}

function matchesChain(node, parts, root) {
    if (parts.length === 0) return false;
    if (!node.matchesSimple(parts[parts.length - 1])) return false;
    if (parts.length === 1) return true;
    let cur = node.parent;
    let idx = parts.length - 2;
    while (cur && cur !== root.parent && idx >= 0) {
        if (cur.matchesSimple(parts[idx])) idx -= 1;
        cur = cur.parent;
    }
    return idx < 0;
}

function parseHTML(html) {
    const root = new FakeElement("document");
    const stack = [root];
    const voidTags = new Set(["br", "hr", "img", "input", "meta", "link"]);
    const tokenRe = /<(\/)?([a-zA-Z0-9]+)([^>]*)>|([^<]+)/g;
    let m;

    while ((m = tokenRe.exec(String(html || ""))) !== null) {
        if (m[4] != null) {
            const top = stack[stack.length - 1];
            if (top !== root) {
                top.appendText(m[4]);
            }
            continue;
        }
        const isClose = Boolean(m[1]);
        const tag = m[2].toLowerCase();
        const attrRaw = m[3] || "";

        if (isClose) {
            for (let i = stack.length - 1; i >= 1; i--) {
                if (stack[i].tagName.toLowerCase() === tag) {
                    stack.length = i;
                    break;
                }
            }
            continue;
        }

        const attrs = {};
        const attrRe = /([a-zA-Z0-9_:-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
        let am;
        while ((am = attrRe.exec(attrRaw)) !== null) {
            if (am[1] === "/") continue;
            attrs[am[1]] = am[2] != null ? am[2] : (am[3] != null ? am[3] : (am[4] != null ? am[4] : ""));
        }

        const el = new FakeElement(tag, attrs);
        stack[stack.length - 1].appendChild(el);
        const selfClosing = attrRaw.trim().endsWith("/") || voidTags.has(tag);
        if (!selfClosing) {
            stack.push(el);
        }
    }

    return root;
}

class FakeDocument {
    constructor(html) {
        this.root = parseHTML(html);
        this.body = this.root.querySelector("body") || this.root;
    }

    querySelectorAll(sel) {
        return this.root.querySelectorAll(sel);
    }

    querySelector(sel) {
        return this.root.querySelector(sel);
    }
}

class FakeDOMParser {
    parseFromString(html) {
        return new FakeDocument(html);
    }
}

function createSandbox({ html = "", pathname = "/", fetchHandler = null, frames = [] } = {}) {
    const doc = new FakeDocument(html);
    const frameWins = frames.map((fHtml) => {
        const fDoc = new FakeDocument(fHtml);
        return { document: fDoc, frames: [] };
    });

    const win = {
        document: doc,
        location: { pathname, href: `https://jw.example.edu.cn${pathname}` },
        frames: frameWins,
        DOMParser: FakeDOMParser,
        URLSearchParams,
        fetch: async (url, init = {}) => {
            if (!fetchHandler) {
                return { ok: false, status: 404, text: async () => "", json: async () => ({}) };
            }
            const res = await fetchHandler(String(url), init);
            if (!res) {
                return { ok: false, status: 404, text: async () => "", json: async () => ({}) };
            }
            const bodyText = typeof res.body === "string" ? res.body : JSON.stringify(res.body);
            return {
                ok: res.status == null ? true : res.status >= 200 && res.status < 300,
                status: res.status || 200,
                text: async () => bodyText,
                json: async () => (typeof res.body === "string" ? JSON.parse(res.body) : res.body)
            };
        }
    };
    win.window = win;
    win.globalThis = win;
    return win;
}

async function runEngine(engineName, sandbox, options = {}) {
    const commonCode = fs.readFileSync(path.join(ENGINES_DIR, "common.js"), "utf8");
    const engineCode = fs.readFileSync(path.join(ENGINES_DIR, `${engineName}.js`), "utf8");
    const ctx = vm.createContext(sandbox);
    vm.runInContext(commonCode, ctx);
    vm.runInContext(engineCode, ctx);
    const raw = await ctx.__XATUNE_EXTRACT__(options);
    return JSON.parse(JSON.stringify(raw));
}

// 1. Static security & syntax audit across all UniversalEngines/*.js
const jsFiles = fs.readdirSync(ENGINES_DIR).filter((f) => f.endsWith(".js"));
assert.equal(jsFiles.length, 12, "Expected common.js + shiguang_shim.js + 10 engine files");
for (const file of jsFiles) {
    const code = fs.readFileSync(path.join(ENGINES_DIR, file), "utf8");
    if (file !== "shiguang_shim.js") {
        assert.ok(!/\bAndroidBridge(?:Promise)?\b/.test(code), `${file} must not reference AndroidBridge`);
    }
    assert.ok(!/\beval\s*\(/.test(code), `${file} must not call eval`);
    assert.ok(!/\bnew\s+Function\b/.test(code), `${file} must not use new Function`);
    assert.ok(!/https?:\/\//.test(code), `${file} must not hardcode external URLs`);
}

// 2. common.js unit tests
{
    const sandbox = createSandbox({});
    vm.runInContext(fs.readFileSync(path.join(ENGINES_DIR, "common.js"), "utf8"), vm.createContext(sandbox));
    const C = sandbox.__XATUNE_UNIVERSAL_COMMON__;
    const toLocal = (v) => JSON.parse(JSON.stringify(v));
    assert.deepEqual(toLocal(C.parseWeeks("1-5,7-9周(单)")), [1, 3, 5, 7, 9]);
    assert.deepEqual(toLocal(C.parseWeeks("1-8周(单),9-16周")), [1, 3, 5, 7, 9, 10, 11, 12, 13, 14, 15, 16]);
    assert.deepEqual(toLocal(C.parseWeeks("1-5(单),6-10(双)")), [1, 3, 5, 6, 8, 10]);
    assert.deepEqual(toLocal(C.parseWeeks("2-6双周")), [2, 4, 6]);
    assert.deepEqual(toLocal(C.parseWeeks("１－３，５周")), [1, 2, 3, 5]);
    assert.deepEqual(toLocal(C.parseWeekBitmap("0101010", true)), [1, 3, 5]);
    assert.deepEqual(toLocal(C.parseWeekBitmap("1010", false)), [1, 3]);
    assert.deepEqual(toLocal(C.parsePeriodRange("0304")), { startPeriod: 3, endPeriod: 4 });
    assert.deepEqual(toLocal(C.parsePeriodRange("第1-2节")), { startPeriod: 1, endPeriod: 2 });
    assert.equal(C.parseDay("星期三"), 3);
    assert.equal(C.parseDay("周日"), 7);
    assert.equal(C.normalizeTime(800), "08:00");
    assert.equal(C.normalizeTime("9:05"), "09:05");
}

// 3. zf_new tests (DOM table + need_term + JSON term fetch)
{
    const domHtml = `
    <html><body>
      <select id="xnm"><option value="2026" selected>2026-2027</option></select>
      <select id="xqm"><option value="3" selected>1</option></select>
      <table id="kbgrid_table_0"><tr>
        <td id="1-1" class="td_wrap">
          <div class="timetable_con">
            <span class="title"><font>●高等数学A</font></span>
            <p><font color="blue">节次</font><font color="red">(1-2节)1-8周(单),9-16周</font></p>
            <p><font>教三 201</font></p>
            <p><font>张老师(1001)</font></p>
          </div>
        </td>
      </tr></table>
    </body></html>`;
    const res1 = await runEngine("zf_new", createSandbox({ html: domHtml, pathname: "/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(res1.status, "ok");
    assert.equal(res1.courses.length, 1);
    assert.equal(res1.courses[0].name, "高等数学A");
    assert.equal(res1.courses[0].teacher, "张老师");
    assert.equal(res1.courses[0].room, "201");
    assert.deepEqual(res1.courses[0].weeks, [1, 3, 5, 7, 9, 10, 11, 12, 13, 14, 15, 16]);

    const shellHtml = `
    <html><body>
      <select id="xnm"><option value="2026" selected>2026-2027</option><option value="2025">2025-2026</option></select>
      <select id="xqm"><option value="3" selected>1</option><option value="12">2</option></select>
    </body></html>`;
    const needTerm = await runEngine("zf_new", createSandbox({ html: shellHtml, pathname: "/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(needTerm.status, "need_term");
    assert.equal(needTerm.terms.length, 4);

    const apiSandbox = createSandbox({
        html: shellHtml,
        pathname: "/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html",
        fetchHandler: async (url) => {
            if (url.includes("xskbcx_cxXsgrkb.html")) {
                return {
                    body: {
                        xsxx: { XNMC: "2026-2027", XQMMC: "1" },
                        kbList: [{ kcmc: "操作系统", xm: "李四", cdmc: "实验楼302", xqj: "2", jcs: "3-4", zcd: "1-12周" }]
                    }
                };
            }
        }
    });
    const res2 = await runEngine("zf_new", apiSandbox, { termId: "2026|3" });
    assert.equal(res2.status, "ok");
    assert.equal(res2.courses[0].name, "操作系统");
    assert.equal(res2.semesterName, "2026-2027学年 第1学期");

    // 3b. zf_new ZCST list table (missing Monday tbody#xq_1, rowspan="2", 校区:珠海 prefix, 1-10 period)
    const zcstListHtml = `
    <html><body>
      <table id="kblist_table">
        <tbody>
          <tr class="tbody_head"><td>星期</td><td>节次</td><td>课表信息</td></tr>
        </tbody>
        <tbody id="xq_3">
          <tr><td id="xq_rowspan_3" rowspan="3"><span class="week">星期三</span></td></tr>
          <tr>
            <td id="jc_3-3-4" rowspan="2"><span class="festival">3-4</span></td>
            <td><div class="timetable_con"><span class="title"><font>匹克球▲</font></span><p><font>周数：1周</font><font>校区:珠海 上课地点：田径场旁排球场 </font><font>教师 ：孙奇</font><font>教学班：(2026-2027-1)-B3221110-06</font></p></div></td>
          </tr>
          <tr>
            <td><div class="timetable_con"><span class="title"><font>匹克球▲</font></span><p><font>周数：2-16周</font><font>校区:珠海 上课地点：田径场旁排球场 </font><font>教师 ：张家睿</font></p></div></td>
          </tr>
        </tbody>
        <tbody id="xq_6">
          <tr><td id="xq_rowspan_6" rowspan="2"><span class="week">星期六</span></td></tr>
          <tr>
            <td id="jc_6-1-10" rowspan="1"><span class="festival">1-10</span></td>
            <td><div class="timetable_con"><span class="title"><font>金工实习■</font></span><p><font>周数：1-5周,7-16周</font><font>校区:珠海 上课地点：怀德楼112 </font><font>教师 ：何鑫,刘建通</font></p></div></td>
          </tr>
        </tbody>
      </table>
    </body></html>`;
    const zcstListRes = await runEngine("zf_new", createSandbox({ html: zcstListHtml, pathname: "/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(zcstListRes.status, "ok");
    assert.equal(zcstListRes.courses.length, 3);
    assert.equal(zcstListRes.courses[0].day, 3);
    assert.equal(zcstListRes.courses[0].startPeriod, 3);
    assert.equal(zcstListRes.courses[0].endPeriod, 4);
    assert.equal(zcstListRes.courses[0].room, "田径场旁排球场");
    assert.equal(zcstListRes.courses[1].day, 3);
    assert.equal(zcstListRes.courses[1].startPeriod, 3);
    assert.equal(zcstListRes.courses[1].endPeriod, 4);
    assert.equal(zcstListRes.courses[1].teacher, "张家睿");
    assert.equal(zcstListRes.courses[2].day, 6);
    assert.equal(zcstListRes.courses[2].startPeriod, 1);
    assert.equal(zcstListRes.courses[2].endPeriod, 10);
    assert.equal(zcstListRes.courses[2].room, "怀德楼112");

    // 3c. zf_new root-path JSON fetch (no /jwglxt prefix) + xqjmc fallback
    const requestedUrls = [];
    const rootApiSandbox = createSandbox({
        html: shellHtml,
        pathname: "/kbcx/xskbcx_cxXskbcxIndex.html",
        fetchHandler: async (url) => {
            requestedUrls.push(url);
            if (url === "/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151") {
                return {
                    body: {
                        xsxx: { XNMC: "2026-2027", XQMMC: "1" },
                        kbList: [{ kcmc: "模拟电子技术", xm: "宋刚", cdmc: "六教M305", xqjmc: "星期一", jcs: "9-10", zcd: "1-5周,7-16周" }]
                    }
                };
            }
            return { status: 404, body: "" };
        }
    });
    const rootApiRes = await runEngine("zf_new", rootApiSandbox, { termId: "2026|3" });
    assert.equal(rootApiRes.status, "ok");
    assert.equal(requestedUrls[0], "/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151");
    assert.equal(requestedUrls[1], "/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151");
    assert.equal(rootApiRes.courses[0].day, 1);
    assert.equal(rootApiRes.courses[0].room, "六教M305");

    // 3d. zf_new rich single-<p> multi-<font> grid cell
    const richGridHtml = `
    <html><body>
      <table id="kbgrid_table_0"><tr>
        <td id="4-3" class="td_wrap">
          <div class="timetable_con">
            <span class="title"><font>大学物理BⅡ★</font></span>
            <p>
              <font>(3-4节)1-15周(单)</font>
              <font>校区:珠海 上课地点：博文楼阶梯E203</font>
              <font>教师 ：焦天乙</font>
              <font>教学班：(2026-2027-1)-B3221110-06</font>
              <font>课程学时组成：理论:42,实践:3</font>
            </p>
          </div>
        </td>
      </tr></table>
    </body></html>`;
    const richGridRes = await runEngine("zf_new", createSandbox({ html: richGridHtml, pathname: "/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(richGridRes.status, "ok");
    assert.equal(richGridRes.courses.length, 1);
    assert.equal(richGridRes.courses[0].name, "大学物理BⅡ");
    assert.equal(richGridRes.courses[0].day, 4);
    assert.equal(richGridRes.courses[0].startPeriod, 3);
    assert.equal(richGridRes.courses[0].endPeriod, 4);
    assert.equal(richGridRes.courses[0].room, "博文楼阶梯E203");
    assert.equal(richGridRes.courses[0].teacher, "焦天乙");
    assert.deepEqual(richGridRes.courses[0].weeks, [1, 3, 5, 7, 9, 11, 13, 15]);

    // 3e. zf_new prefers full JSON over partial DOM when on schedule page with selected term
    const partialDomWithJson = createSandbox({
        html: `
        <html><body>
          <select id="xnm"><option value="2026" selected>2026-2027</option><option value="2025">2025-2026</option></select>
          <select id="xqm"><option value="3" selected>1</option><option value="12">2</option></select>
          <table id="kbgrid_table_0"><tr>
            <td id="1-1"><div class="timetable_con"><span class="title">局部课A</span><p><font>(1-2节)1-8周</font></p></div></td>
          </tr></table>
        </body></html>`,
        pathname: "/kbcx/xskbcx_cxXskbcxIndex.html",
        fetchHandler: async (url) => {
            if (url === "/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151") {
                return {
                    body: {
                        xsxx: { XNMC: "2026-2027", XQMMC: "1" },
                        kbList: [
                            { kcmc: "完整课A", xm: "甲", cdmc: "明德楼101", xqj: "1", jcs: "1-2", zcd: "1-16周" },
                            { kcmc: "完整课B", xm: "乙", cdmc: "明德楼202", xqj: "3", jcs: "5", zcd: "1-16周" }
                        ]
                    }
                };
            }
            return { status: 404, body: "" };
        }
    });
    const preferJsonRes = await runEngine("zf_new", partialDomWithJson);
    assert.equal(preferJsonRes.status, "ok");
    assert.equal(preferJsonRes.courses.length, 2);
    assert.equal(preferJsonRes.courses[0].name, "完整课A");
    assert.equal(preferJsonRes.courses[1].startPeriod, 5);
    assert.equal(preferJsonRes.courses[1].endPeriod, 5);

    // 3f. zf_new grid single period + td rowspan fallback + 节/周 & 第x周(全)
    const edgeGridHtml = `
    <html><body>
      <table id="kbgrid_table_0"><tr>
        <td id="2-3" rowspan="2">
          <div class="timetable_con">
            <span class="title">形势与政策</span>
            <p><font>节/周：第1-14周(全)</font><font>上课地点：知行楼102</font><font>教师：李老师</font></p>
          </div>
        </td>
        <td id="5-5" rowspan="1">
          <div class="timetable_con">
            <span class="title">劳动教育</span>
            <p><font>(5节)1-8周</font><font>上课地点：至善楼201</font><font>教师：王老师</font></p>
          </div>
        </td>
      </tr></table>
    </body></html>`;
    const edgeGridRes = await runEngine("zf_new", createSandbox({ html: edgeGridHtml, pathname: "/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(edgeGridRes.status, "ok");
    assert.equal(edgeGridRes.courses.length, 2);
    assert.equal(edgeGridRes.courses[0].day, 2);
    assert.equal(edgeGridRes.courses[0].startPeriod, 3);
    assert.equal(edgeGridRes.courses[0].endPeriod, 4);
    assert.equal(edgeGridRes.courses[1].day, 5);
    assert.equal(edgeGridRes.courses[1].startPeriod, 5);
    assert.equal(edgeGridRes.courses[1].endPeriod, 5);

    // 3g. zf_new list table 3-column first row + single period jc_1-5
    const threeColListHtml = `
    <html><body>
      <table id="kblist_table">
        <tbody id="xq_1">
          <tr>
            <td><span class="week">星期一</span></td>
            <td id="jc_1-5">5</td>
            <td><div class="timetable_con"><span class="title">三列首行课</span><p><font>周数：1-12周</font><font>上课地点：一教101</font><font>教师：赵老师</font></p></div></td>
          </tr>
        </tbody>
      </table>
    </body></html>`;
    const threeColRes = await runEngine("zf_new", createSandbox({ html: threeColListHtml, pathname: "/kbcx/xskbcx_cxXskbcxIndex.html" }));
    assert.equal(threeColRes.status, "ok");
    assert.equal(threeColRes.courses.length, 1);
    assert.equal(threeColRes.courses[0].name, "三列首行课");
    assert.equal(threeColRes.courses[0].startPeriod, 5);
    assert.equal(threeColRes.courses[0].endPeriod, 5);
}

// 4. qiangzhi tests (DOM + timeSlots + term fetch)
{
    const qzHtml = `
    <html><body>
      <select id="xnxq01id">
        <option value="2026-2027-1" selected>2026-2027-1</option>
        <option value="2025-2026-2">2025-2026-2</option>
      </select>
      <table id="kbtable">
        <tr><th>第1-2节 08:00-09:40</th>
          <td><div class="kbcontent">大学物理<br><font title="老师">王教授</font><br><font title="周次(节次)">1-16(周)[01-02节]</font><br><font title="教室">理学楼101</font></div></td>
          <td></td><td></td><td></td><td></td><td></td><td></td>
        </tr>
      </table>
    </body></html>`;
    const res = await runEngine("qiangzhi", createSandbox({ html: qzHtml }));
    assert.equal(res.status, "ok");
    assert.equal(res.courses.length, 1);
    assert.equal(res.courses[0].day, 1);
    assert.equal(res.courses[0].startPeriod, 1);
    assert.equal(res.courses[0].endPeriod, 2);
    assert.equal(res.timeSlots.length, 1);
    assert.equal(res.timeSlots[0].start, "08:00");

    const timeOnlyQzHtml = `
    <html><body>
      <select id="xnxq01id"><option value="2026-2027-1" selected>2026-2027-1</option></select>
      <table id="kbtable">
        <tr><th></th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
        <tr><th>08:20-<br>09:00</th><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
        <tr><th>09:05-<br>09:45</th>
          <td><div class="kbcontent">机电产品三维设计<br><font title="老师">叶俊敏</font><br><font title="周次(节次)">16(周)[02-03节]</font><br><font title="教室">工业自动化编程实训室（S2-407）</font></div></td>
          <td></td><td></td>
          <td><div class="kbcontent">机电产品三维设计<br><font title="老师">叶俊敏</font><br><font title="周次(节次)">2,4,6,8(周)[02-03节]</font><br><font title="教室">工程CAD实训室（5-205）</font></div></td>
          <td></td><td></td><td></td>
        </tr>
        <tr><th>09:55-<br>10:35</th>
          <td><div class="kbcontent">机电产品三维设计<br><font title="老师">叶俊敏</font><br><font title="周次(节次)">16(周)[02-03节]</font><br><font title="教室">工业自动化编程实训室（S2-407）</font></div></td>
          <td></td><td></td><td></td><td></td><td></td><td></td>
        </tr>
        <tr><th>10:45-<br>11:25</th><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
        <tr><th>11:30-<br>12:10</th><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
        <tr><th>14:20-<br>15:00</th><td></td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
      </table>
    </body></html>`;
    const timeOnlyRes = await runEngine("qiangzhi", createSandbox({ html: timeOnlyQzHtml }));
    assert.equal(timeOnlyRes.status, "ok");
    assert.equal(timeOnlyRes.timeSlots.length, 6);
    assert.deepEqual(
        JSON.parse(JSON.stringify(timeOnlyRes.timeSlots.map((s) => s.period))),
        [1, 2, 3, 4, 5, 6]
    );
    assert.equal(timeOnlyRes.timeSlots[2].start, "09:55");
    assert.equal(timeOnlyRes.timeSlots[2].end, "10:35");
    assert.equal(timeOnlyRes.courses.length, 2);
    assert.equal(timeOnlyRes.courses[0].startPeriod, 2);
    assert.equal(timeOnlyRes.courses[0].endPeriod, 3);
}

// 5. wisedu tests
{
    const sb = createSandbox({
        pathname: "/jwapp/sys/wdkb/modules/index.do",
        fetchHandler: async (url) => {
            if (url.includes("xnxqcx.do")) {
                return { body: { datas: { xnxqcx: { rows: [{ DM: "2026-2027-1", MC: "2026-2027学年1学期", SFDQXQ: "1", XQKSRQ: "2026-09-07" }] } } } };
            }
            if (url.includes("xskcb.do")) {
                return { body: { datas: { xskcb: { rows: [{ KCM: "数据结构", SKXQ: 3, KSJC: 5, JSJC: 6, SKZC: "11101", SKJS: "赵老师", JASMC: "A101" }] } } } };
            }
        }
    });
    const res = await runEngine("wisedu", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.weekOneMonday, "2026-09-07");
    assert.deepEqual(res.courses[0].weeks, [1, 2, 3, 5]);
}

// 6. eams_old tests
{
    const eamsHtml = `
    <html><body>
      <script>
        var table0 = new CourseTable(2026, 12);
        activity = new TaskActivity("101", "陈老师", "CS101", "编译原理(CS101)", "201", "一教201", "011110000");
        index = 2 * unitCount + 0;
        table0.marshalTable(index);
        index = 2 * unitCount + 1;
        table0.marshalTable(index);
      </script>
    </body></html>`;
    const res = await runEngine("eams_old", createSandbox({ html: eamsHtml }));
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].name, "编译原理");
    assert.equal(res.courses[0].day, 3);
    assert.equal(res.courses[0].startPeriod, 1);
    assert.equal(res.courses[0].endPeriod, 2);
    assert.deepEqual(res.courses[0].weeks, [1, 2, 3, 4]);
}

// 7. eams_new tests
{
    const html = `<html><body><script>var stdPersonId = 98765; var semesterId = 123;</script></body></html>`;
    const sb = createSandbox({
        html,
        pathname: "/student/for-std/course-table",
        fetchHandler: async (url) => {
            if (url.includes("course-table/get-data")) {
                return { body: { lessonIds: [11], timeTableLayoutId: 7 } };
            }
            if (url.includes("schedule-table/datum")) {
                return {
                    body: {
                        result: {
                            lessonList: [{ id: 11, course: { nameZh: "人工智能" }, teacherAssignmentList: [{ name: "周老师" }] }],
                            scheduleList: [
                                { lessonId: 11, weekday: 4, startUnit: 7, endUnit: 8, weekIndex: 1, room: { nameZh: "信工楼501" } },
                                { lessonId: 11, weekday: 4, startUnit: 7, endUnit: 8, weekIndex: 2, room: { nameZh: "信工楼501" } }
                            ]
                        }
                    }
                };
            }
            if (url.includes("timetable-layout")) {
                return { body: { result: { courseUnitList: [{ indexNo: 1, startTime: 800, endTime: 845 }] } } };
            }
        }
    });
    const res = await runEngine("eams_new", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].name, "人工智能");
    assert.deepEqual(res.courses[0].weeks, [1, 2]);
    assert.equal(res.timeSlots[0].start, "08:00");
}

// 8. ly tests
{
    const html = `<html><body><select id="xnxqdm"><option value="202601" selected>2026秋</option></select></body></html>`;
    const sb = createSandbox({
        html,
        pathname: "/new/student/xsgrkb/week.page",
        fetchHandler: async (url) => {
            if (url.includes("getCalendarWeekDatas")) {
                return { body: [{ kcmc: "线性代数", teaxms: "吴老师", jxcdmc: "B204", xq: "5", jcdm2: "03,04", zcs: "1-12" }] };
            }
        }
    });
    const res = await runEngine("ly", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].startPeriod, 3);
    assert.equal(res.courses[0].endPeriod, 4);
}

// 9. urp tests (JSON + timeSlots DOM)
{
    const html = `<html><body><table><tr><th id="0_1">08:00-08:45</th></tr></table></body></html>`;
    const sb = createSandbox({
        html,
        fetchHandler: async (url) => {
            if (url.includes("thisSemesterCurriculum")) {
                return {
                    body: {
                        dateList: [{
                            selectCourseList: [{
                                courseName: "计算机网络",
                                attendClassTeacher: "孙老师*",
                                timeAndPlaceList: [{
                                    campusName: "主校区",
                                    teachingBuildingName: "3号楼",
                                    classroomName: "305",
                                    classDay: 2,
                                    classSessions: 1,
                                    continuingSession: 2,
                                    weekDescription: "1-16周"
                                }]
                            }]
                        }]
                    }
                };
            }
        }
    });
    const res = await runEngine("urp", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].room, "主校区3号楼305");
    assert.equal(res.courses[0].teacher, "孙老师");
    assert.equal(res.timeSlots[0].start, "08:00");
}

// 10. kingosoft tests (iframe + column offset)
{
    const frameHtml = `
    <html><body><table>
      <tr><th>节次</th><th>星期一</th><th>星期二</th><th>星期三</th><th>星期四</th><th>星期五</th><th>星期六</th><th>星期日</th></tr>
      <tr><th>1-2</th><td>离散数学<br>刘老师<br>1-16[1-2]<br>南楼402</td><td></td><td></td><td></td><td></td><td></td><td></td></tr>
    </table></body></html>`;
    const res = await runEngine("kingosoft", createSandbox({ html: "<html><body></body></html>", frames: [frameHtml] }));
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].name, "离散数学");
    assert.equal(res.courses[0].day, 1);
    assert.equal(res.courses[0].room, "南楼402");
}

// 11. chaoxing tests
{
    const sb = createSandbox({
        pathname: "/admin/pkgl/xskb/index",
        fetchHandler: async (url) => {
            if (url.includes("getXqList")) {
                return { body: { data: [{ xnxq: "2026-2027-1", xnxqmc: "2026秋", dqxq: 1 }] } };
            }
            if (url.includes("queryKbForXsd")) {
                return {
                    body: {
                        zclist: [{ zc: 1, rq: "2026-09-07" }],
                        data: [{ kcmc: "<a>软件工程</a>", jsxm: "黄老师(02)", croommc: "线上直播", xq: 4, ksjc: 5, jsjc: 6, zcs: "1,2,3,4" }]
                    }
                };
            }
        }
    });
    const res = await runEngine("chaoxing", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.courses[0].name, "软件工程");
    assert.equal(res.courses[0].teacher, "黄老师");
    assert.equal(res.weekOneMonday, "2026-09-07");
}

// 12. zf_old tests
{
    const zfOldHtml = `
    <html><body>
      <select id="xnd"><option value="2026-2027" selected>2026-2027</option></select>
      <select id="xqd"><option value="1" selected>1</option></select>
      <table id="Table1">
        <tr><td>大学英语<br>周一第3,4节{第1-16周|单周}<br>赵老师<br>外语楼102<br>概率论<br>周一第3,4节{第2-16周|双周}<br>钱老师<br>北楼201</td></tr>
      </table>
    </body></html>`;
    const res = await runEngine("zf_old", createSandbox({ html: zfOldHtml }));
    assert.equal(res.status, "ok");
    assert.equal(res.courses.length, 2);
    assert.equal(res.semesterName, "2026-2027学年 第1学期");
    assert.deepEqual(res.courses[0].weeks, [1, 3, 5, 7, 9, 11, 13, 15]);
    assert.deepEqual(res.courses[1].weeks, [2, 4, 6, 8, 10, 12, 14, 16]);
}

// 13. Login-page graceful error test across engines
for (const eng of ["zf_new", "qiangzhi", "wisedu", "eams_old", "eams_new", "ly", "urp", "kingosoft", "chaoxing", "zf_old"]) {
    const loginHtml = `<html><body><form><input type="text"><input type="password"></form></body></html>`;
    const res = await runEngine(eng, createSandbox({ html: loginHtml }));
    assert.equal(res.status, "error", `${eng} should return error on login page`);
    assert.ok(res.message.length > 0, `${eng} should return helpful error message`);
}

// 14. zf_new root-path detection must ignore /js/.../jwglxt-common_zh_CN.js static script
{
    const requestedUrls = [];
    const htmlWithStaticJwglxt = `
    <html>
      <head>
        <script src="/js/globalweb/comp/i18n/jwglxt-common_zh_CN.js"></script>
      </head>
      <body>
        <form id="ajaxForm" action="/kbcx/xskbcx_cxXskbcxIndex.html">
          <select id="xnm"><option value="2026" selected>2026-2027</option></select>
          <select id="xqm"><option value="3" selected>1</option></select>
        </form>
        <table id="kbgrid_table_1"></table>
      </body>
    </html>`;
    const sb = createSandbox({
        html: htmlWithStaticJwglxt,
        pathname: "/xtgl/index_initMenu.html",
        fetchHandler: async (url) => {
            requestedUrls.push(url);
            if (url.startsWith("/kbcx/xskbcx_cxXsgrkb.html")) {
                return {
                    status: 200,
                    body: {
                        kbList: [
                            { kcmc: "数字信号处理", xm: "陈老师", cdmc: "明德楼B107", xqj: "2", jcs: "3-4", zcd: "1-16周" }
                        ]
                    }
                };
            }
            return { status: 404, body: "" };
        }
    });
    sb._path = "";
    const res = await runEngine("zf_new", sb);
    assert.equal(res.status, "ok");
    assert.equal(res.courses.length, 1);
    assert.equal(res.courses[0].name, "数字信号处理");
    assert.ok(requestedUrls[0].startsWith("/kbcx/xskbcx_cxXsgrkb.html"), `expected root-path request, got ${requestedUrls[0]}`);
}

console.log("universal-engines JS tests passed (all 10 engines + common)");
