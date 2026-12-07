# CoolCat Agent 指南

## 生成或定制猫咪形象（PetSpec）

收到「生成 / 定制一只新猫形象」类需求时，优先使用 `PetSpec` JSON 工作流，不改 Swift 绘制代码（除非用户明确要求新增 `PetSpec` 无法表达的渲染能力）。

### 1. 先让用户选择保存位置

除非用户已明确说明，保存前先给出两个选项并推荐本地：

| 目标 | 参数 | 写入路径 | 生效方式 | 适用场景 |
| --- | --- | --- | --- | --- |
| 本地 PetSpec（默认推荐） | `--target local --select` | `~/Library/Application Support/CoolCat/pets/<id>.json` | 运行中的 CoolCat 立即热重载，不改仓库 | 个人日常使用、快速试错 |
| 项目默认内置猫 | `--target builtin` | `Resources/pets/<id>.json` | 需运行 `./build.sh` 重新构建后生效 | 纳入仓库、分享给所有用户 |

### 2. 标准步骤

```bash
CAT=/Applications/CoolCat.app/Contents/MacOS/CoolCat   # 或本仓构建出的 ./CoolCat.app/Contents/MacOS/CoolCat
$CAT ctl pet schema                                    # 读取最新字段、枚举与范围约束
$CAT ctl pet preview /tmp/<id>.json /tmp/<id>.png      # 离屏渲染预览图，确认外观
# 按用户选择保存：
$CAT ctl pet save /tmp/<id>.json --target local --select
# 或写入项目默认内置猫：
$CAT ctl pet save /tmp/<id>.json --target builtin
```

- `--target builtin` 不能同时带 `--select`（需先 `./build.sh` 把 `Resources/pets/*.json` 打包进 `CoolCat.app/Contents/Resources/pets/`）。
- 不在仓根目录运行时，可用 `--builtin-dir <path>` 显式指定 `Resources/pets` 目录。
- 所有 `PetSpec` 猫（内置与本地）在串门名片中都会携带 `petSpec`，对方版本支持 `petSpec` 解码时即可原样绘制。

## 构建与校验

- 构建 macOS App：`./build.sh`（自动将 `Resources/pets/*.json` 复制到 `CoolCat.app/Contents/Resources/pets/`）
- 串门回归校验：`scripts/check-visit-spacing.sh`
- 机械飞爪（飞爪动作、被拎着的漫游、分身图鉴、grab 协议）校验：`scripts/check-claw.sh [输出飞爪预览图的目录]`
