# 小黑与新版暹罗八角笼回归

在项目根目录运行以下命令。需要带 Metal 的 Mac、Xcode 和 PHP CLI。

```sh
out="$(mktemp -d)"
tests/duel/run.sh "$out"
```

测试使用本地 BattleRules 生成对局，走 RankedArena.resolve、ArenaScript、ArenaPlayback 和 ArenaView。覆盖双方和围观视角、反向名片、击倒、血量判定、加赛、局域网种子、两种小黑 ID、逐段扣血、连击重置、关节连续性、晚入场和拖回同一时间。另有窗口宽度断言和十个招式名的逐字取样。输出目录包含实战战报、关键帧和 title-技能序号-字序号.png。技能序号与 Resources/ArenaTitles 一致，从 0 开始。

完成正式构建后，可在已安装客户端中打开只读的本地战报对战窗口。下面依次是小黑、暹罗和围观加赛，结束后命令自动退出。回放不连接账号，不上报胜负，不发放奖励。

```sh
app=/Applications/CoolCat.app/Contents/MacOS/CoolCat
"$app" --replay-duel "$out/showcase.json" 1
"$app" --replay-duel "$out/showcase.json" 2
"$app" --replay-duel "$out/decider.json" 99
```

如需核对所有帧，测试程序支持将 showcase 的 60 Hz 画面输出到标准输出，另写出 cues.txt，首行记录击倒、结算、结束时间，后续行记录各次声音的秒数、文件编号和音量。以下命令导出无声视频。

```sh
"$out/check" "$out" movie | ffmpeg -f rawvideo -framerate 60 -video_size 1200x674 -pix_fmt rgba -i - -pix_fmt yuv420p -c:v libx264 "$out/arena.mp4"
```

配对识别只针对 xiaohei-vector 或 luo-xiaohei 与 siamese-v2 的组合。其他搭配和 Metal 初始化失败的场景使用原生八角笼绘制。规则时间、奖励和体力由原有战报系统管理。
