# 擂台动态资源包（macOS）

擂台与串门共用 VisitPackStore 的下载、校验和原子缓存，分别维护索引。新版暹罗的示例在 Resources/ArenaPacks，角色 ID 为 siamese-v2。客户端第一次需要更新到含擂台播放器的版本。已有串门播放器的旧版仍然只能绘制它认识的擂台动作。

## 生成和验收

在 CoolCat 根目录执行。导出器需要 Swift、Python 3 和 cwebp，本机测试还需要 PHP。播放器使用系统 WebP 解码器。

```sh
scripts/export-arena-pack.sh "$PWD/dist/arena-packs/v1" 2
tests/arena-pack/run.sh "$PWD/dist/arena-receivers" --movie
tests/siamese-arena/run.sh "$PWD/dist/arena-native"
bash scripts/check-combat.sh
python3 tests/visit-pack/check.py
```

第三个参数选择皮肤，省略时沿用新版暹罗。新版三花首发用下面的命令。更新时先把线上现有的 index.json 放到目标目录，再递增三花的版本号。保留其他角色和旧文件，先上传并校验 .ccpack，最后发布合并后的索引。

```sh
scripts/export-arena-pack.sh "$PWD/dist/static/arena-packs/v1" 1 calico-v2
```

导出器直接使用 Swift 原画，按种子 52 的五次动作生成 1200 × 840 的透明 WebP。导出器输出的动画中没有对手、血条、押注和技能名。前层包含施法者和接触特效，后层放残影等被对手遮挡的部分。画布横向 600、纵向 420 个单位，脚底中心在 (300,348)，朝右，反向由播放器镜像。首帧和末帧要与站位衔接。标题单独渲染。

测试启动 127.0.0.1 临时 PHP 静态站，分别创建应战方、发起方、围观方的空缓存。用实际 VisitMessage 编解码，以本地文件传递消息，逐端生成 ArenaView 关键帧，不登录或写入玩家战绩。--movie 额外输出发起方 30 帧每秒的完整重放。测试使用内置版本号加一的临时包，复用月牙突袭动画，插入一个应用没有内置的技能 ID，验证版本锁定、音频解码和伤害权重。它不会写回内置包。

## 新版暹罗的装扮与伤势

内置 revision 2 保留五个技能的中性原画。每个技能的可选 anchors 数组与 front 帧逐一对应，按同一进度舍入取帧。每行依次为头部、后胯、近侧前腕和肘部的 x、y，最后是比例和俯仰角。坐标原点为脚底中心，横向向右、纵向向下，单位为画布单位的十分之一。比例为千分数，角度为毫弧度。每行恰好 10 个整数，绝对值不超过 16000，比例为 1 到 1200。导出器自动生成这些数据，播放器拒绝畸形或缺帧的数组。

播放器按参赛猫的名片叠加装扮、伤势和圣诞帽，围观者使用场上两只猫的名片。睡帽、皇冠和听歌状态由客户端本地触发。无 anchors 的旧技能包仍可播放，技能特写中不叠加装扮。发布新技能时应提供匹配每一帧的定位数据。只更新远端资源包无法让没有此绘制能力的旧播放器显示新增效果。

## 后续增加技能

可以从 tools/arena-pack/main.swift 导出，或准备包含 skills.json 和各动作子目录的目录。每个子目录放等尺寸、文件名按顺序排列的透明 PNG 序列。以下是一项普通攻击的示例。

```json
[
  {
    "id": "moon",
    "title": "月牙突袭",
    "slot": "attack",
    "front": "moon",
    "back": "moon-back",
    "contact": 12,
    "chance": 100,
    "damageWeight": 100
  }
]
```

- 每个包有 1 到 20 个唯一技能 ID。技能名不超过 30 个 UTF-8 字节。
- slot 可选 opening（对峙闪避，无伤害）、attack（普通攻击）、finish（最后一击）。按列表顺序轮换。超过三个普通技能时或同类开场、终结技能有多个时，由种子决定轮换起点。counter 为 true 时使用反击的对手位移。
- front 是必需的前层目录。back 可省略。前后层帧数一致，contact 是从 0 开始的命中帧，前后各至少一帧。播放器分别缩放前摇和收招时间。
- chance 范围 0 到 100，未触发使用普通动作。damageWeight 范围 25 到 400，100 保持现有伤害。只重新分配本场既有的扣血总量，不变更最终血量、胜负、战斗力和押注结算。
- 可选 icon 为 64 × 64 WebP 的 Base64，最多 8192 字节。可选 pcm 为 16 kHz 单声道、有符号 16 位小端原始采样的 Base64，最长半秒。仅可见窗口在命中时播放。内置五招沿用星形徽标，无音频。
- 保留目录 stage、entrance、victory、defeat 分别用于全场背景、入场、胜利、落败。入场和胜负画面替换该猫对应时段的原生形象。双方都有背景时优先发起方。没有这些目录时保留原生表现。
- 单包最多 16 MiB、40 个目录、600 帧，每目录最多 100 帧，每帧最多 512 KiB。文件头为大端四字节长度和不超过 64 KiB 的 JSON，format 为 2。禁止可执行脚本，新增战斗规则需升级客户端。

```sh
python3 tools/visit-pack/encode.py "$PWD/frames" "$PWD/dist/arena-packs/v1" siamese-v2 3 --arena
COOLCAT_ARENA_PACKS_DIR="$PWD/dist/arena-packs/v1" sh server/xiaoju/php/package.sh
```

打包仅生成 ZIP。可同时指定 COOLCAT_VISIT_PACKS_DIR 保留串门资源。发布前在完整目录副本上递增 revision，先上传摘要命名的 .ccpack，再更新 /static/arena-packs/v1/index.json。回滚使用更高的版本号和上次通过验证的内容。不要复用旧版本号。正式地址沿用 CloudVisitClient.website，回环测试独立注入地址。

## 同步边界

开启串门时启动预热，挑战、应战和收到围观邀请时按名片预取。目录缓存 15 分钟，新版本提示可提前刷新，每分钟最多一次。仅向配置站点下载，不使用对端提供的 URL。缓存位于 ~/Library/Caches/ai.today.coolcat/arena-packs/v1/。下载成功且 SHA-256、元数据和每帧解码均通过后替换缓存。

应战方把每个包的版本、摘要、技能 ID、出招方和命中时间加入 duel。围观邀请只携带资源引用，押注截止才由 ringResult 揭晓技能和种子。接收端依据相同版本和原剧本验证出招表。找不到一致的资源时本场使用基础攻击，下次再试。旧协议消息缺省字段走原生播放。局域网支持围观，小聚公网沿用原有对战转发。
