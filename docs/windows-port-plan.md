# Windows 版复刻计划

目标：把 macOS 版 CoolCat 的全部功能复刻到 Windows（`windows/`），两边的猫长得一样、行为一样，而且 Mac 和 Windows 的同事可以互相串门。

## 已定的决策

| 问题 | 决定 | 原因 |
|---|---|---|
| 怎么移植 | 原生 C++17 + Win32 + GDI+，分期做，一期一个 PR | 沿用现有 Windows 版的写法；不动 macOS 代码 |
| 最低系统 | Windows 10 1809（build 17763） | 局域网发现（DNS-SD API）、系统声音频谱（WASAPI loopback）、正在播放的歌（SMTC）都要它 |
| 怎么验证 | Mac 上像素对比 + CI 编译 + Yi 在 Windows 上实测 | 开发机是 Mac，跑不了 Windows 版 |
| 渲染器 | 把 `Sources/CatRenderer.swift` 逐函数翻译成 C++，替换掉 Windows 现有的旧渲染器 | 旧渲染器是上游 KuroCat 1.3.5，和现在的 Swift 版差太远，打补丁追不上 |

## 代码结构

```
windows/src/
  core/        和平台无关的 C++17：不 include <windows.h>，Mac 上也能编
    Geometry.hpp     Pt / Rect / 仿射变换
    Canvas.hpp       画布接口，一一对应 CoreGraphics 的用法（存取状态、变换、路径、填充描边、裁剪、渐变、文字）
    Color.hpp        颜色、hex 解析、混色
    ...              之后各期：物理、品种数据、溜达、串门协议……
  win/         Windows 专用：GDI+ 画布、窗口、托盘、注册表设置、输入
  main.cpp     入口
tests/windows-core/
  CGCanvas.hpp     同一个画布接口的 CoreGraphics 实现（只在 Mac 上编）
  main.cpp         测试：C++ 渲染器和 Swift 渲染器画同一组姿势，逐像素比
```

画布语义跟 CoreGraphics 一致：路径上的点在添加时就按当前变换换算到设备坐标，描边线宽按描边时的变换缩放。这样 Swift 代码能几乎一行对一行地翻译，GDI+ 那边在实现里处理差异。

## 分期

每期结束的标准：CI 的 Windows 构建通过；能在 Mac 上验证的部分（像素对比、协议、纯逻辑）有测试；Yi 在 Windows 上实测过。

### 第一期：桌面猫补齐

- **1a 地基**：`core/` 和 `win/` 分层；画布接口 + GDI+ 实现 + Mac 上的 CoreGraphics 测试实现；Windows 最低版本升到 10 1809；CI 在 macOS 上跑 `tests/windows-core`。
- **1b 渲染器**：翻译 `CatRenderer.swift` 的桌面猫部分（键盘、鼠标、尾巴、身体轮廓、毛色花纹、耳朵、眼睛、萌系脸、胡须、前爪、悬浮键帽、闪光），连同它读的 `CatPhysics` 状态；和 Swift 版逐像素对比。
- **1c 品种**：`PetSpec`、内置 9 只猫（`Resources/pets/*.json`，打进 exe 资源）、自定义 JSON 猫、名字牌。
- **1d 装扮与亲密度**：`CatAccessories`、`CatBond`（亲密度等级、解锁装扮、每日问候、礼物、蹭蹭）、喂小鱼干。
- **1e 生活小事**：`LifeCompanion`（睡帽、早上咖啡、电量情绪、休息提醒）、`CatProps`、`KeyHabits`、`Holiday`（圣诞帽、雪、礼物）。
- **1f 设置窗口**：对齐 `SettingsWindow.swift` 里桌面猫相关的选项。

### 第二期：满屏溜达

`CatRoam`、`CatWalker`（Q 版 3/4 侧脸）、`RoamWindow`、`Trinkets`、`Snowpack`、`CatPlay`：跳下桌面满屏跑、跳上窗口顶（`EnumWindows` + DWM 可见区域）、爬窗框、追鼠标、叼小玩意、窗口顶积雪。

### 第三期：Mac ↔ Windows 串门

`VisitProtocol`（v7，逐字段对齐 JSON）、`VisitNetwork`（Bonjour → `DnsServiceRegister` / `DnsServiceBrowse`，TCP 一行一条 JSON）、`VisitCompanion*`、带话三种样式 + 附图、敲门、捉弄、拴绳、打架和伤、小本本、串门日记。协议部分在 Mac 上和 Swift 版互相收发做测试。

### 第四期：陪你干活

`ClaudeBridge` / `AgentControl`（Claude Code、Codex 的 hook 和状态气泡、举牌）、`FocusTimer` / `FocusCompanion`（番茄钟、专注模式）、`MeetingMonitor`（Teams / Zoom / 腾讯会议在开会时安静）、`FileKick`（资源管理器里选中的文件踢进回收站）。

### 第五期：音乐

`MusicMonitor`（SMTC 认出在放歌的播放器）、`AudioSpectrumAnalyzer`（WASAPI loopback + FFT）、`BeatCalibration`、`Choreography`（戴耳机跟鼓点跳）、频谱墙。

### 不移植

`ShowcaseArt*`、`FightPreview`、`NotebookArt` 的 README 出图、`--render-*` 调试出图、`LegacyMigration`（Mac 专用）。

## 对照：macOS → Windows

| macOS | Windows |
|---|---|
| CoreGraphics / AppKit 绘制 | GDI+（经 `Canvas`） |
| NSPanel 透明置顶窗口 | 分层窗口 `WS_EX_LAYERED` + `UpdateLayeredWindow` |
| UserDefaults | 注册表 `HKCU\Software\CoolCat` |
| Bonjour（Network.framework） | `DnsServiceRegister` / `DnsServiceBrowse`（Win10 1809+） |
| NWConnection | Winsock TCP |
| ScreenCaptureKit / CoreAudio tap | WASAPI loopback |
| MediaRemote / AppleScript 查播放器 | `GlobalSystemMediaTransportControlsSessionManager`（C++/WinRT） |
| Finder 选中的文件 | Shell `IShellWindows` + `IFolderView2` |
| 菜单栏图标 | 托盘图标 |
| SwiftUI 设置窗口 | Win32 对话框 |
