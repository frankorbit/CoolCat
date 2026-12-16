# Windows 动画与打包

Windows 使用 C++ 选择动作、计算播放时刻，并按身体、键盘、前爪及伤饰的位置合成图层。仅新版暹罗启用桌面分层资源。经典暹罗仍由原有画法绘制。

## 生成与复测

在 Mac 的项目根目录运行以下命令。导出工具需要 Swift、Homebrew 的 webp 和 Python 3。仅改动 C++ 播放器时可以沿用仓库内的动画资源。

```sh
bash tools/windows-pack/build.sh Resources/Windows
bash tests/windows-pack/run.sh /tmp/coolcat-win-frames
bash scripts/check-windows-core.sh
bash scripts/check-windows-combat.sh
bash scripts/check-windows-cloud.sh
bash scripts/package-windows.sh dist
```

发布脚本使用 Zig 0.13.0 交叉编译 x64，支持用 ZIG 指定可执行文件，用 LIBWEBP_ARCHIVE 指定本机 libwebp 1.6.0 的源码压缩包。通过 SHA-256 校验后静态链接解码器。版本信息取自 Resources/Info.plist 和 Windows 入口。Windows 端请解压完整目录，保留 CoolCat.exe 同级的 Resources 和许可证。传统 build.bat、CMake 和旧版 CI 单文件产物没有启用 COOLCAT_WEBP，请使用上面的发布脚本生成完整包。

## 数据范围

- Resources/Windows/Siamese.ccpack 为本地分层资源，包含 540 × 480 的透明 WebP、每帧的关节变换和绘制顺序。此文件随应用更新。
- Resources/VisitPacks 和 Resources/ArenaPacks 共用 Mac 的公开索引格式。1.2.4 仅自动拉取 siamese-v2。启用串门后，Windows 在后台检查小聚的静态目录，不带登录凭据。更新校验长度、摘要、角色、版本、各帧和技能元数据，成功后缓存到用户本机。新对局使用新技能，已在播放的对局保留当前资源。
- 排位战报决定动作、命中时间和结果。自定义技能音频、图标和本地伤害权重分配没有在 Windows 播放器中启用。测试用的替代技能不会写回发行包。
- Windows 公共绘制测试在 macOS 使用 CoreGraphics 画布，不能覆盖 GDI+ 窗口、实际输入监听和 WinHTTP。发版前仍需在 Windows 上实测。
