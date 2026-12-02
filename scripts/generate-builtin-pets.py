#!/usr/bin/env python3
"""Resources/pets/*.json（macOS 版的内置品种猫）→ windows/src/core/BuiltInPets.hpp（编进 Windows 版）。

两边用同一份 JSON：改了 Resources/pets 之后重新跑一遍；--check 只检查生成文件是不是最新（CI 用）。
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "windows/src/core/BuiltInPets.hpp"


def render() -> str:
    lines = [
        "// 由 scripts/generate-builtin-pets.py 从 Resources/pets/*.json 生成，别手改。",
        "#pragma once",
        "#include <string>",
        "#include <utility>",
        "#include <vector>",
        "",
        "namespace coolcat {",
        "",
        "/// 内置品种猫的 JSON 原文（文件名去掉 .json 当 id）",
        "inline const std::vector<std::pair<std::string, std::string>>& builtInPetJSON() {",
        "    static const std::vector<std::pair<std::string, std::string>> pets = {",
    ]
    for path in sorted((ROOT / "Resources/pets").glob("*.json")):
        text = path.read_text(encoding="utf-8")
        json.loads(text)  # 坏 JSON 直接在生成时报错
        if ')PETJSON"' in text:
            raise SystemExit(f"{path.name} 里有原始字符串的结束标记")
        lines.append(f'        {{"{path.stem}", R"PETJSON({text})PETJSON"}},')
    lines += ["    };", "    return pets;", "}", "", "}  // namespace coolcat", ""]
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    content = render()
    if args.check:
        if not OUT.exists() or OUT.read_text(encoding="utf-8") != content:
            raise SystemExit("windows/src/core/BuiltInPets.hpp 过期了：跑一下 scripts/generate-builtin-pets.py")
        print("Built-in pets are consistent")
        return
    OUT.write_text(content, encoding="utf-8")
    print(f"Generated {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
