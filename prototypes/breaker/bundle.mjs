import { mkdirSync, readFileSync, writeFileSync } from "node:fs";

const root = new URL("./", import.meta.url);
const page = readFileSync(new URL("index.html", root), "utf8");

// 保留各脚本的执行顺序和作用域，避免两种打开方式产生差异。
const standalone = page.replace(/<script src="([^"]+)"><\/script>/g, (_, path) => {
  const source = readFileSync(new URL(path, root), "utf8");
  return "<script>\n" + source.replace(/<\/script/gi, "<\\/script") + "</script>";
});

mkdirSync(new URL("dist/", root), { recursive: true });
writeFileSync(new URL("dist/CoolCat-Breaker-5.html", root), standalone);
