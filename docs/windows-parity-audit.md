# CoolCat 两端功能核对

本次基于 `b0069c3` 及当前工作区核对 Mac 和 Windows 桌面端。范围包括菜单入口、设置项、运行逻辑、小聚请求、资源打包和更新校验。下列结果描述本地源码和测试包，线上旧包没有因此变化。表中的「两端已有」表示找到了对应实现，只有验证记录列出的路径做了运行测试。

## 鱼干彩票

旧 Windows 端没有向小聚声明 `lotteryVersion`，也缺少对应的票面、购票命令和开奖信入口。两端即使显示相同版本号，功能也可能不同。当前 Windows 包已补上这些部分。

- 打开小猫的「常用操作 → 鱼干彩票」或托盘的「鱼干彩票」。需要登录支持彩票的小聚。开奖信可从信箱打开，提醒开关位于「设置 → 公网社交 → 邮件」。
- 选号、机选、保留前导零、购票确认、当期票根、停售、余额不足跳转、未读标记、往期分页、跳过、重播和减少动态效果均有对应实现。开奖、扣款和奖金入账由服务端处理。Windows 按账号保存待确认订单，失去回执后先查票，重播只重绘画面。
- Mac 的 [票面与动画](../Sources/Lottery.swift) 和 [原画](../Sources/ArcadeCard.swift) 是设计依据。Windows 的 [页面](../windows/src/lottery/) 使用从原画导出的两张三倍图。面板为 356 × 456 逻辑像素，靠近猫显示，工作区不足时缩放。三位数字分别在 1.10、1.55、2.00 秒停转，落位回弹 0.21 秒，2.24 秒揭晓，中奖彩纸在 3.42 秒结束。
- [Windows 窗口](../windows/src/win/LotteryWindow.hpp) 和车库共用 [WebView2 宿主](../windows/src/win/OfflineWindow.hpp)，各自只映射对应资源目录。[购票状态](../windows/src/core/Lottery.hpp) 对接现有小聚接口。构建、归档和客户端更新校验均包含 `Lottery/index.html`。

## 本轮补齐的八项差异

| 功能 | 两端现在的行为 | 验证范围 |
|---|---|---|
| 今日击键 | [Windows](../windows/src/core/DesktopState.hpp) 按本地日期存取，跨日清零，每十次及正常退出时保存。 | 模拟重启、跨日和连续计数。强制结束进程可能丢失最后几次未保存的击键。 |
| 周冠军奖章 | [周榜和菜单](../windows/src/win/ArcadeDock.hpp) 可打开[收藏面板](../windows/src/lottery/)，有本周排名、空状态、历史收藏和返回。新奖章按账号和周提醒一次。 | 测试账号切换、去重、空面板和多枚奖章。Windows 页面使用浏览器运行。 |
| 好友带话 | 快捷串门选中好友后可直接串门或[写信、附图](../windows/src/win/VisitComposeDialog.hpp)。 | Swift 与 C++ 互发中文信和 400 KB 图片，Mac 检查访客菜单及返回。 |
| 快捷栏与战报 | 常驻邮件、八角笼、常用操作。串门、小窝、商店和车库在「快捷入口」配置。挑战和战报单独切换。 | [Windows 布局](../windows/src/core/QuickMenu.hpp) 检查 32 种组合的范围与命中，Mac 实测 96 组主题菜单。 |
| 技能演出 | [播放逻辑](../windows/src/core/ArenaPlayback.hpp) 支持按技能包显示招名、图标及播放音效。友谊赛可按技能权重分配血条，正式赛始终按战报扣血。 | 两端交换技能计划。内置包没有专属图标和音效，用测试 WebP 和 100 毫秒静音 PCM 验证解码和数据传递。未验证 Windows 扬声器输出。 |
| 会议模式 | [Windows](../windows/src/win/MeetingMonitor.hpp) 本机查询系统记录的麦克风、摄像头占用状态。开麦和开摄像头分别触发相应动作。托盘保留手动入口。 | 进入和退出延迟用模拟信号测试。未实测设备与驱动，有些应用不记录占用。 |
| 带话读屏 | [Windows 信纸](../windows/src/win/VisitNoteOverlay.hpp) 在绘制的按钮位置提供同名原生按钮，调用同一操作，关闭时同步移除。 | 跨端对照信纸绘制。原生讲述人朗读和调用需在 Windows 实测。 |
| 车库恢复 | [Windows 宿主](../windows/src/win/OfflineWindow.hpp) 对加载失败、资源缺失和 15 秒未就绪提供重试。旧页面的回调不会接管新页面。 | Mac WKWebView 实测失败恢复。WebView2 原生超时和重试需在 Windows 实测。 |

## 八角笼公平性

- 正式赛应战时，[小聚](../server/xiaoju/php/battle.php) 在同一事务内独立为双方等概率抽取流派并保存唯一战报。不能指定流派，之前的偏好、猫种、历史对手都不影响抽取。双方只看到自己的结果，观众看不到任一方。重复应战、重连、取消和回放都不能重抽。
- [公开胜率](../server/xiaoju/php/BattleRules.php) 将 16 种组合等权平均，战力与当日行为扣减相同时双方均为 50%。实际每场仍有随机克制、先手、闪避和暴击。体力只决定能否参赛和赛后消耗。
- 在隔离环境以双方战力 40、体力分别 15 和 100 连跑 40,000 场，红方赢 19,986 场，蓝方赢 20,014 场。16 种组合各出现 2,421 至 2,575 次。该样本用于检查偏差，每次运行会变化。对有效战力差 −123 至 +123 逐档校验，公开胜率随战力不下降，双方之和为 100%，更改流派不会改变公开报价。
- 局域网约架也已移除体力对胜率的影响。局域网没有选派，胜负由应战端生成，不进入正式赛周榜，不能提供服务端裁定的保障。串门时的普通打架另有规则。
- 上线顺序为先小聚，再更新两端。旧版已生成战报按原结果结算，尚未完成选派的旧场次会给双方重新抽取。只更新桌面端时，旧服务器仍可能接受定向选派。详见[服务端说明](../server/xiaoju/php/README.md)。

## 其他已核对的模块

| 范围 | 核对结果 |
|---|---|
| 桌面猫与动画 | 两端均有内置和自定义猫、互动、漫游、跳跃、饰品、亲密度和生活陪伴。Windows 完整包为 siamese-v2、calico-v2、tiger-v2 启用共享矢量实现，见 [VectorCat](../windows/src/core/VectorCat.hpp)。未逐只猫、逐动作检查实际显示。 |
| 小聚和局域网 | 两端均有登录、好友、公开目录、串门、附图回信、捉弄、飞爪、信箱和小本本。两端源码均上报 battleVersion 2、pawVersion 1、breakerVersion 1、lotteryVersion 1、adaptiveSync 1 及行为规则版本。见 [Mac 请求](../Sources/CloudVisitClient.swift)、[Windows 请求](../windows/src/main.cpp) 和 [公共同步逻辑](../windows/src/core/CloudVisitClient.hpp)。 |
| 八角笼和经济 | 两端均有挑战、应战、随机流派、观战、押注、战报、周榜、鱼干、小窝、商店、合成、升级和桌面破坏赛。 |
| 工作和音乐 | 两端均有专注、番茄钟、生活提醒、Claude Code、Codex、Antigravity、音乐识别、节拍校准和频谱。音源识别与输入采集依赖不同系统接口，仍需在对应设备上验证。 |
| 系统集成和更新 | 两端都有启动设置和自动更新。Windows 另有管理员启动、置顶、资源管理器集成，更新完整 ZIP。Mac 使用 Finder 和应用包。Windows 彩票与车库依赖 WebView2 运行时。 |

## 验证记录与边界

- `php server/xiaoju/php/test_battle.php` 和 `python3 tests/cloud-visits/server.py --http` 通过，含 41 个接口用例，覆盖非法选派、重试、迁移、隐私、结算和奖章。
- `bash tests/arena-pack/run.sh <目录>` 后运行 `bash tests/desktop-parity/run.sh <目录>/duel.json <目录>/ring.json <目录>/invite.json` 通过。覆盖击键、会议防抖、快捷栏、奖章提醒、技能资源与战报优先级。
- 两端战斗测试、动画包测试和车库回放通过。跨端渲染对照的 120 个场景在既有容差内通过，包含 32 个桌面场景、36 个侧身姿势、26 个带话场景、26 个互动及小本本场景。字体、原生窗口和系统图标仍会受平台影响。
- 跨端公共层的渲染、漫游、串门和音频对照通过。编译期间源码变更导致后两组中断，单独重跑 `tests/windows-core/agents/run.sh` 和 `tests/windows-core/visit-companion/run.sh` 均通过，含 168 份 JSON 文件、40 条命令和 920 行串门状态对照。
- `bash tests/lottery/run.sh <临时目录>` 通过，覆盖 Mac 原生票面、96 组主题菜单、输入、购票、跨日和邮件。
- `bash tests/lottery/windows.sh` 通过。在 macOS 运行 Windows C++ 公共逻辑并连接隔离的 PHP 和 MariaDB，覆盖购票丢回执、单次扣款、跨日结算、提醒、已读和历史查询。未使用生产账号。
- `node tests/lottery/windows.cjs <解压后的包根目录> --frames` 依赖 playwright-core 和 Chrome。在 macOS Chrome 用模拟 WebView2 消息运行包内页面，按 24 fps 检查 109 个采样点，包括动画结束后的停留。校验号码落定和揭晓时刻，在 75%、100%、125%、150%、200% 五种页面尺寸下检查面板边界及按钮命中，并检查连点、跳过、重播、离线、停售、切换账号等。人工对照两端关键帧，文字粗细略有差别。对照图开奖日期相差一天，来自两套测试样本。
- `bash scripts/check-windows-cloud.sh` 通过。Swift 与 C++ 客户端互访、双向附图、正式赛、飞爪、解除好友和车库邀请均有覆盖。同一场正式赛的编号、命中时间、双方血量与回放时长相符。
- Mac 通用包包含 arm64 和 x86_64，使用临时签名，解压后通过签名校验。Windows x64 完整 ZIP 已通过打包检查。重新解压后复跑页面测试，含奖章、选号、购票与开奖动画。
- 正式发布前需在 Windows 10/11 上打开完整解压的包，检查 WebView2 首次加载、中文字体、输入焦点、Esc、点击外部、双屏和 100% / 125% / 150% / 200% 缩放。交替打开车库和彩票并各自关闭，确认不相互影响。还需用测试账号检查真实托盘与信箱入口、冷启动提醒以及从旧版自动更新。此次没有 Windows 实机运行记录。
