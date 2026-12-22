# Windows 实时绘制与打包

新版暹罗、三花和小老虎的桌面、漫游、受伤及装扮共用 Mac 的 VectorCatRig 和 VectorCatSkin。构建时 prepare.py 在临时目录适配平台接口，保留 Sources 里的动作曲线和造型。Windows 通过 VectorFields.inc 传入物理状态，VectorCanvas.inc 把路径和渐变交给 GDI+。每个 CatPhysics 实例持有自己的动作状态。经典猫仍走原来的 C++ 画法。

## 构建与复测

完整发布在 Mac 上使用 Swift.org 6.2.3 工具链（含 Embedded Swift）、Xcode clang、Zig 0.13.0 和 Python 3。测试另需 Homebrew webp。若 Xcode 自带 swift-frontend 缺少 embedded/Swift.swiftmodule，请将 SWIFT_FRONTEND 指向独立工具链的 usr/bin/swift-frontend。可用 ZIG 指定 Zig 路径，用 LIBWEBP_ARCHIVE 指定本机 libwebp 1.6.0 源码包。

```sh
bash tests/windows-pack/run.sh /tmp/coolcat-win-frames
bash scripts/package-windows.sh dist
```

build.sh 从 freestanding x64 Swift 模块生成 LLVM IR，再由 clang 按 Windows x64 调用约定生成 COFF。跨语言接口只传指针、双精度数和 32 位整数。更新编译器时请同时验证静态链接、对齐分配与释放、随机数和三套皮肤。图形指令编号和操作数分别在 Graphics.swift 与 VectorCanvas.inc 定义，变更需同步。

如需单独供 Windows 本机开发使用，在 Mac 上执行 `bash tools/vector-cat/build.sh /tmp/coolcat-obj`，把生成的 VectorCat.obj 放到 windows/，再运行 build.bat 或重新配置 CMake。这两个开发入口缺少该文件时仍可构建经典猫，缺少完整的 WebP 支持。修改绘制源或接口后要重新生成此文件。发布和分发请使用上面的完整打包命令，解压整个 ZIP 后运行 CoolCat.exe。测试者无需安装 Swift。

## 资源与验证范围

- 桌面和本地主动漫游无需旧的 Resources/Windows/Siamese.ccpack 或 Calico.ccpack。旧导出器仅供历史对照，发布脚本不运行它。
- 串门的普通访客和擂台技能保留与 Mac 共用的 VisitPacks、ArenaPacks。启用串门后仍检查小聚站点的两只猫索引，校验版本、长度、摘要和帧数据。实时交互和转身优先走骨骼绘制。擂台的装扮和受伤跟随帧锚点。
- 本机测试以 CoreGraphics 承接 Windows 绘图指令。还需 Windows 真机检查 GDI+ 的裁剪、文字、按键光晕、帧率、输入监听和 WinHTTP。光晕用多层描边近似，键帽使用 Windows 字体。
- 小老虎（tiger-v2）不依赖下载的擂台包。无包时，ArenaPlayback 按对战事件调度五招，VectorFrame 模式 4 使用 Mac 的动作骨架、命中时钟和前后景特效。开场闪避使用升台镜头。测试覆盖双方换位和排位事件，需启用 COOLCAT_VECTOR。
- 排位战报决定技能时点和结果。两端可播放技能包音效并显示招名和图标。伤害权重只调整本地演出的分段血条，不改写正式赛扣血与胜负。
