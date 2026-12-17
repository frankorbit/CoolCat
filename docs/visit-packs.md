# 串门动画包 v1（macOS）

## 使用范围

菜单栏的「试放暹罗串门动画包」从本机缓存或 App 内的示例读取动画，创建一个不录入访客本的本地访客。它不改变自己的外观选择。桌面键盘前的动作继续由本机绘制。

真实访客进门后，播放器使用原串门名片的 petSpec.id 或 petID 查找对应的资源包。无需更改串门协议。访客名片不能提供下载地址。原来没有播放器的客户端仍用经典外观。新客户端遇到缺包、网络失败或缺少个别动作时，沿用已有绘制路径。

## 生成和测试

在仓库根目录运行。导出需要本机 Swift 和 cwebp。播放不依赖外部工具。

```sh
scripts/export-siamese-pack.sh "$PWD/dist/visit-packs/v1" 1
python3 tests/visit-pack/check.py "$PWD/dist/player-frames"
tests/siamese-pet/run.sh "$PWD/dist/visitor-integration"
```

第三个参数选择皮肤，省略时沿用新版暹罗。新版三花首发用下面的命令。更新时先把线上现有的 index.json 放到目标目录，再递增三花的版本号。保留其他角色和旧文件，先上传并校验 .ccpack，最后发布合并后的索引。

```sh
scripts/export-siamese-pack.sh "$PWD/dist/static/pet-packs/v1" 1 calico-v2
```

导出器用 VectorCatRig 的绘制代码产生带透明通道的 380 × 380 帧。动作命名和播放相位见 Sources/VisitPackPlayback.swift。步态参数对应每步的画布位移。工具默认按朝右导出，左侧动作由接收端镜像。姓名、互动、举牌文字和信件单独绘制。新角色可按 tools/visit-pack/main.swift 的约定提供各动作的 PNG 序列，交给 encode.py 打包，沿用现有动作集合。新动作类型、桌面渲染逻辑和协议变更需要另行适配客户端。

独立接收端测试只编译 VisitPack.swift、VisitPackStore.swift 和测试入口，在 127.0.0.1 运行临时 PHP 服务。它使用 Resources/VisitPacks 自带的 v1 测试样本，测试并发、缓存、升级、损坏和降级，测试中生成的后续版本只改变版本号。集成测试使用实际访客窗口、名片协议和本机绘制路径。两项测试均不需要正式站账号。

## 静态托管

小聚打包时可选择设置 COOLCAT_VISIT_PACKS_DIR 为资源目录的绝对路径。示例命令只生成 ZIP。

```sh
COOLCAT_VISIT_PACKS_DIR="$PWD/Resources/VisitPacks" sh server/xiaoju/php/package.sh
```

如需发布，在现有目录的完整副本上递增 revision，保留其他品种的索引。先把 SHA-256 命名的 .ccpack 放到站点 /static/pet-packs/v1/，再原子更新同目录 index.json。旧内容至少保留一个索引缓存周期。索引建议禁用代理缓存，内容文件可长期缓存。无需更新数据库、上传 PHP 脚本或者开放第三方写入接口。

应用只从 CloudVisitClient.website 所指定的 HTTPS 站点获取目录与散列文件，不跟随重定向，不携带会话。服务器是清单的信任来源，SHA-256 用于校验内容完整性。索引在进程内缓存 15 分钟，获取失败后在后续来访时重试。包上限 16 MiB，索引上限 128 KiB。资源包前 4 字节为大端 JSON 头长度，之后是 JSON 头和按动作名排序的各帧 WebP。仅接受版本、ID、摘要、尺寸、长度和图像解码检查通过的包，不执行下载的代码。

本机存储位于 ~/Library/Caches/ai.today.coolcat/visit-packs/v1/。先写新文件再切换本地索引。损坏的更新保留旧版本。系统清空缓存后，内置示例仍可用，其余角色待下次联网来访获取。
