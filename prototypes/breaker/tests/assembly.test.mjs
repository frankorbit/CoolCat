import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { createContext, runInContext } from "node:vm";

const root = new URL("../", import.meta.url);
const html = readFileSync(new URL("index.html", root), "utf8");
const context = createContext();

// 与浏览器按相同顺序加载核心逻辑，无需启动页面或读写玩家的存档。
for (const [, path] of html.matchAll(/<script src="(simulation\/[^"]+)">/g)) {
  runInContext(readFileSync(new URL(path, root), "utf8"), context, { filename: path });
}
const {
  blueprints, build, frameset, mounts, parts, wheelSlots,
  eligibility, wheelLayoutOK, remount, alignMounts, mountFault, Round,
} = runInContext('({blueprints, build, frameset, mounts, parts, wheelSlots, eligibility, wheelLayoutOK, remount, alignMounts, mountFault, Round})', context);
const types = Object.keys(frameset);

test("每款底盘都有独立的孔位，预设换底盘后仍满足安装规则", () => {
  assert.equal(types.length, 24);
  assert.equal(new Set(types.map(type => JSON.stringify(mounts[type]))).size, types.length);
  assert.equal(blueprints.length, 33);
  for (const [i, { body, name }] of blueprints.entries()) {
    const original = build(i);
    assert.ok(eligibility(original, body).ok, name);
    for (const type of types) {
      const next = remount(alignMounts(original, type), type);
      assert.ok(wheelLayoutOK(next, type), type);
      assert.equal(mountFault(next, type), undefined, type);
    }
  }
});

test("安装孔拒绝重复占用、错误类别和偏移的支点", () => {
  for (const type of types) {
    for (const { kind, x, y } of mounts[type]) {
      for (const [k, part] of Object.entries(parts)) {
        if (part.r) continue;
        const item = { k, x, y, a: 0 };
        const required = part.group === "装置" ? "D" : "W";
        const allowed = kind === "U" || kind === required;
        assert.equal(!mountFault([item], type), allowed, type + " / " + k);
        assert.ok(mountFault([item, { ...item }], type));
        assert.ok(mountFault([{ ...item, x: x + 1 }], type));
      }
    }
  }
});

test("两种模式均拒绝额外车轮，旧蓝图可恢复固定轮位", () => {
  for (const type of types) {
    const wheels = wheelSlots[type];
    assert.equal(wheels.length, type === "bus" ? 3 : 2);
    const stacked = [...wheels, { k: "snow", x: 0, y: 0, a: 0 }];
    assert.ok(!wheelLayoutOK(stacked, type));
    for (const ranked of [false, true]) {
      assert.throws(() => new Round(stacked, wheels, type, type, ranked), /轮位/);
    }
    const repaired = remount(stacked, type);
    assert.ok(wheelLayoutOK(repaired, type));
    assert.equal(repaired.length, wheels.length);
  }
});

test("竞技模式复查双方的安装孔，自由模式允许移动武器", () => {
  const type = blueprints[0].body;
  const free = build(0);
  free.find(p => !parts[p.k].r).x -= 1;
  assert.ok(!eligibility(free, type).ok);
  assert.throws(() => new Round(free, build(0), type, type, true), /竞技/);
  assert.throws(() => new Round(build(0), free, type, type, true), /竞技/);
  assert.doesNotThrow(() => new Round(free, build(0), type, type, false));
});

test("竞技模式同车镜像平局，交换左右后胜负不变", () => {
  function play(i, j) {
    const round = new Round(build(i), build(j), blueprints[i].body, blueprints[j].body, true);
    while (!Number.isFinite(round.endAt)) {
      round.update();
      assert.ok(round.step <= 3241);
    }
    return round;
  }
  const a = play(0, 1);
  const b = play(1, 0);
  assert.ok(a.winner === -b.winner);
  assert.equal(a.t, b.t);
  assert.equal(a.cars[0].hp, b.cars[1].hp);
  assert.equal(a.cars[1].hp, b.cars[0].hp);
  assert.equal(play(0, 0).winner, 0);
});
