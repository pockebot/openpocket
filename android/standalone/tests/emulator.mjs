/**
 * UI acceptance for disposable OP_Test AVDs only. Run after manual Accessibility approval.
 * Never installs packages, changes settings, launches unrelated apps or approves OS dialogs.
 */
import { execFileSync } from "node:child_process";
import { randomInt } from "node:crypto";
import { strict as assert } from "node:assert";
import { setTimeout as sleep } from "node:timers/promises";

const serial = process.argv[2];
const app = "ai.openpocket.standalone";
const lab = app + ".lab";
assert.match(serial ?? "", /^emulator-\d{4,5}$/, "Supply the serial of your disposable emulator");
const adb = (...args) => execFileSync("adb", ["-s",serial,...args], {
  encoding: "utf8", maxBuffer: 8*1024*1024, timeout: 14000,
}).trim();
const shell = (...args) => adb("shell", ...args);
function dedicated() {
  assert.equal(shell("getprop","ro.kernel.qemu"),"1");
  const expected = shell("getprop","ro.boot.qemu.avd_name");
  assert.match(expected,/^OP_Test_(34|36)$/);
  assert.equal(adb("emu","avd","name").split(/\r?\n/)[0],expected);
}
dedicated();
assert.equal(shell("wm","size"),"Physical size: 960x1920");
assert.equal(shell("wm","density"),"Physical density: 420");
assert.ok(shell("dumpsys","accessibility").includes("Bound services:{Service[label=OpenPocket,"));
for (const pkg of [app,lab]) assert.ok(shell("pm","path",pkg).startsWith("package:"));
console.log("Device", serial, shell("getprop","ro.build.description"));

function guard(pkg) {
  const info = shell("dumpsys","window");
  const focus = info.match(/mCurrentFocus=Window[{][^\n]+/);
  assert.ok(focus && focus[0].includes(" " + pkg + "/"), "Unexpected foreground: " + focus?.[0]);
  return info;
}
async function launch() {
  dedicated();
  assert.ok(shell("am","start","-W","-n",app+"/.MainActivity").includes("Status: ok"));
  await sleep(450);
  guard(app);
}
const input = (...parts) => shell("input", ...parts.map(String));
function tap(pkg, point) {
  guard(pkg);
  input("tap",...point);
}
function dump(pkg) {
  guard(pkg);
  const xml = adb("exec-out","uiautomator","dump","/dev/tty");
  const nodes = [...xml.matchAll(/<node\b[^>]+>/g)].map(row =>
    Object.fromEntries([...row[0].matchAll(/([\w-]+)="([^"]*)"/g)].map(m => [m[1],m[2]]))
  ).filter(node => node.package===pkg);
  assert.ok(nodes.length, "No accessible controls in " + pkg);
  return nodes;
}
function point(nodes,value) {
  const target = nodes.find(n => n.text===value || n.class===value);
  assert.ok(target,"Missing control: " + value);
  const [x,y,u,v] = target.bounds.match(/\d+/g).map(Number);
  return [Math.round((x+u)/2),Math.round((y+v)/2)];
}
function contains(nodes,text) {
  assert.ok(nodes.some(n=>n.text.includes(text)), "Expected: " + text);
}
async function findControl(name) {
  for (let i=0;i<4;i++) {
    const nodes=dump(app);
    const tool=nodes.find(n=>n.text===name);
    if (tool) {
      const [,y,,v]=tool.bounds.match(/\d+/g).map(Number);
      if (y>=128 && v<=1857 && v-y>=110) return point(nodes,name);
    }
    guard(app);
    input("swipe",440,1480,440,660,500);
    await sleep(700);
  }
  assert.fail("Cannot find control: " + name);
}

// uiautomator disables other services while running. Only inspect the tree before
// opening a task and after termination. During a task check window focus instead.
function approval(allow) {
  const w = guard(lab);
  const match = w.match(/OpenPocket, frame=\[(\d+),(\d+),(\d+),(\d+)\]/);
  assert.ok(match && /Window #\d+ Window\{[^\n]+ u0 OpenPocket\}:/.test(w), "No approval panel");
  const [,x,y,u,v]=match.map(Number);
  assert.ok(y>1000 && u-x===960 && v-y>=200, "Unexpected approval panel geometry");
  tap(lab,[allow==="page"?590:allow?825:150,v-95]);
  return v-y;
}

await launch();
input("swipe",450,400,450,1600,350);
await sleep(500);
const home=dump(app);
const offlinePlanner="本机规则  ·  选择模型或登录";
for (const control of ["说一句，交给手机",offlinePlanner,"说话执行","自动执行","android.widget.EditText"]) {
  point(home,control);
}
// uiautomator temporarily unbinds other services. Check the live binding
// separately rather than reading the transient UI status inside a dump.
await sleep(850);
assert.ok(shell("dumpsys","accessibility").includes("Bound services:{Service[label=OpenPocket,"));
await findControl("跨应用测试  ·  Pocket Lab");
const demo=await findControl("仅本机演练  ·  (12+3) × 4");
tap(app,demo);
await sleep(400);
const start=point(dump(app),"开始演练");
tap(app,start);
await sleep(3800);
const completed=dump(app);
point(completed,"60");
point(completed,"结果已核对");
tap(app,point(completed,"完成"));
await sleep(400);
// The previous task can wrap differently. Resolve positions again after replacing it.
tap(app,await findControl("仅本机演练  ·  (12+3) × 4"));
await sleep(450);
tap(app,point(dump(app),"开始演练"));
await sleep(680);
tap(app,point(completed,"完成"));
await sleep(400);
point(dump(app),"已停止");
console.log("PASS calculator = 60 and early stop");

async function enterLabGoal(command) {
  dedicated();
  shell("am","force-stop",lab);
  const home=dump(app);
  point(home,offlinePlanner); // Never run a task with a remote provider selected.
  tap(app,point(home,"android.widget.EditText"));
  await sleep(550);
  guard(app);
  input("keycombination","KEYCODE_CTRL_LEFT","KEYCODE_A");
  const goal="open Pocket Lab then " + command;
  input("text",goal.replaceAll(" ","%s"));
  await sleep(250);
  guard(app);
  input("keyevent","BACK");
  await sleep(500);
  const preview=dump(app);
  assert.ok(preview.some(n=>n.class==="android.widget.EditText" && n.text===goal),"Goal mismatch");
  return preview;
}
async function cross(command) {
  await enterLabGoal(command);
  tap(app,await findControl("预览跨应用任务"));
  await sleep(450);
  const confirm=dump(app);
  contains(confirm,lab);
  await sleep(850);
  tap(app,point(confirm,"打开并预览"));
  await sleep(2300);
  guard(lab);
}
async function returned(expected) {
  await launch();
  const visible=dump(app);
  if (visible.some(n=>n.text.includes(expected))) return;
  // Long instructions can expand the editor and move the latest status below the fold.
  guard(app);
  input("swipe",450,1450,450,880,490);
  await sleep(750);
  contains(dump(app),expected);
}

// Vary the input on each run, use one explicit start and make no further input
// until the separate Lab activity has finished all three steps. A tree dump
// during execution would unbind the Accessibility service.
const sampleText="Trial"+randomInt(1000,10000);
const automatic=await enterLabGoal("type "+sampleText+" then tap Mark then check Marked");
point(automatic,offlinePlanner);
await sleep(850);
assert.ok(shell("dumpsys","accessibility").includes("Bound services:{Service[label=OpenPocket,"));
tap(app,point(automatic,"自动执行"));
await sleep(1900);
guard(lab);
await sleep(6600);
const autoResult=dump(lab);
assert.ok(autoResult.some(n=>n.class==="android.widget.EditText" && n.text===sampleText),
  "The dynamic value was not written to the actual Lab editor");
assert.ok(autoResult.some(n=>n.class==="android.widget.TextView" && n.text==="Marked" && n.clickable==="false"),
  "Lab did not report Marked");
await returned("自动执行完成 · 结果已核对：Marked  ·  已执行 3 步");
console.log("PASS one-start local Lab goal, dynamic editor value, Marked and 3-step verification");

await cross("type hello then tap Mark then check Marked");
for (let i=0;i<3;i++) {
  approval(true);
  await sleep(1600);
}
const after=dump(lab);
point(after,"Protocol PASS");
point(after,"hello");
point(after,"Marked");
await returned("步骤已执行，请核对实际效果  ·  已执行 3 步");
console.log("PASS model contract, type, exact tap, postcondition and 3-step log");

await cross("scroll down");
approval(true);
await sleep(1600);
point(dump(lab),"Row 13");
await returned("已执行 1 步");
console.log("PASS native scroll");

await cross("tap Mark");
approval(false);
await sleep(750);
point(dump(lab),"Ready");
await returned("手动停止  ·  已执行 0 步");
console.log("PASS stop before action");

await cross("tap Mark");
await returned("已停止");
console.log("PASS switching away stops session");

await cross("tap Private field then type hello");
approval(true);
await sleep(1500);
point(dump(lab),"Private");
await returned("页面含有受保护的控件");
console.log("PASS password screen denied before input");

await cross("type hello");
tap(lab,[500,675]); // select fixture's Mark button to invalidate pending preview
await sleep(650);
approval(true);
await sleep(900);
point(dump(lab),"Sample");
await returned("预览后页面有变");
console.log("PASS stale preview blocked");

await cross("tap Long field then type " + "W".repeat(100));
approval(true);
await sleep(1650);
// Height cap uses available display height excluding the status and navigation bars.
// Attempting approval before reaching the bottom must not fill the field.
assert.ok(approval(true)>=760,"Expected a long, paginated review");
await sleep(600);
approval("page");
await sleep(800);
approval("page");
await sleep(850);
approval(false);
await sleep(700);
const untouched=dump(lab);
point(untouched,"Long preview");
point(untouched,"Sample");
await returned("手动停止  ·  已执行 1 步");
console.log("PASS page button remains separate and never approves");

input("swipe",450,400,450,1600,350);
await sleep(500);
const sample=await findControl("多步示例  ·  笔记、待办和搜索");
tap(app,sample);
await sleep(400);
const flow=dump(app);
contains(flow,"周五开会");
contains(flow,"准备演示");
tap(app,point(flow,"逐步确认"));
for (let i=1;i<=4;i++) {
  await sleep(600);
  const review=dump(app);
  contains(review,i+" / 4");
  tap(app,point(review,"批准本步"));
}
await sleep(550);
const result=dump(app);
contains(result,"(12+3)×4 = 60");
contains(result,"搜索「开会」");
contains(result,"周五开会");
tap(app,point(result,"查看手记"));
await sleep(400);
const entries=dump(app);
point(entries,"周五开会");
point(entries,"准备演示");
tap(app,point(entries,"待办"));
await sleep(350);
const updated=dump(app);
assert.ok(updated.some(item=>item.text==="已完成" && item.checked==="true"));
tap(app,point(updated,"关闭"));
console.log("PASS local note, todo, calculation, search and check-off");
