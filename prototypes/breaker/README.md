# CoolCat 桌面破坏赛 V5

直接用 Chrome 打开 [index.html](index.html) 即可离线试玩。保留同目录的 `simulation`、`render` 和 `garage` 文件夹。这是独立网页原型，对手来自预设或本地导入的蓝图，尚未接入 macOS 客户端的串门功能。

橙孔安装武器，蓝孔安装装置，紫孔通用。拖到已有配件上即可替换。自由改装可以关闭孔位吸附，两个模式都只能在原有轮轴上换轮。竞技模式的「对阵图鉴」可以查看预设战绩和底盘对比。

## 打包和测试

在本目录使用 Node.js 运行以下命令，无需安装第三方依赖。

```sh
node bundle.mjs
node --test tests/*.test.mjs
```

打包生成 `dist/CoolCat-Breaker-5.html`，可以单独复制到其他设备。浏览器可能按文件地址隔离存档，切换文件前可先在车库导出蓝图。

## 源码布局

- `simulation/` 负责装配规则、刚体碰撞、武器和竞技结算。轮轴在 `axles.js`，安装孔在 `mounts.js`。
- `render/` 负责绘制车身、配件、猫咪和破坏效果。
- `garage/` 负责改装交互、蓝图、对阵图鉴和回放。`scout.js` 里的战绩是 V5 在 Chrome 中的实测快照。修改底盘、配件或物理规则后，需要重新实测才可更新图鉴。

## 桌面客户端

键盘旁的战车图标和右键菜单「桌面破坏赛」会打开独立窗口。再次点图标即可收起。窗口保留车库、零件架、试驾、对阵图鉴和蓝图导入导出。点击「好友对战」展开左侧小聚面板，选在线好友，用通过竞技检查的当前车辆下战书。观众可以免费预约观战、押注或查看近期回放。

- 原始网页和 `node bundle.mjs` 继续离线运行。客户端由 `tools/bundle-breaker.py` 打包同一页面，再注入 `online.js` 和 `online.css`。账号认证与商店保留在原生层。
- Mac 使用 WKWebView。运行 `bash tests/breaker/run.sh` 检查真实窗口、改装台、战书、押注消息和离线切换。测试使用模拟的小聚数据。
- Windows x64 使用 WebView2。构建需要 Python 3，首次构建自动获取并校验固定版本的微软 SDK。离线构建可用 `WEBVIEW2_ARCHIVE` 指向 Microsoft.Web.WebView2 1.0.2903.40 的 nupkg。发布时保留同目录的 WebView2Loader.dll、WebView2 声明文件和 Breaker/index.html。客户端需安装 Edge WebView2 Runtime。
- 小聚服务端安装说明见 [PHP README](../../server/xiaoju/php/README.md)。旧版服务端连接后可继续单机游玩。
