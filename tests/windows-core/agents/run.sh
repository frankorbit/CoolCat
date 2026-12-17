#!/usr/bin/env bash
# 第四期「陪你干活」纯逻辑 Swift ↔ C++ 对照：ClaudeHookRelay 解析、ClaudeActivityTracker（假时钟剧本）、FocusTimer、
# MeetingMonitor 判定、KickedFile / FileKickRules / FileKickOrder 两边跑同一组调用，逐行比输出（数字差 0.05 以内）；
# AgentHookInstaller 改出来的 hook 配置文件、CatStateSnapshot / AgentControlMessage / PetSpecSchema 的 JSON、
# `ctl` 命令行的输出（stdout / stderr / 退出码）逐字节比。
# 用法：bash tests/windows-core/agents/run.sh   （只能在 Mac 上跑，要 swiftc）
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
# 临时目录不能带软链接：$TMPDIR 在 /var 下（/var → /private/var），macOS 列目录给的是解析后的路径、
# standardizedFileURL 又会去掉 /private，Swift 打印的路径就和 C++ 不一样了（PetLibrary.deleteCustomPet 还会误报「非法路径」）
mkdir -p "$HOME/Library/Caches"
out="$(cd "$(mktemp -d "$HOME/Library/Caches/coolcat-agents-test.XXXXXX")" && pwd -P)"
suite="ai.today.coolcat.agents-test.$$"
cleanup() {
    defaults delete "$suite" >/dev/null 2>&1 || true
    rm -f "$HOME/Library/Preferences/$suite.plist"
    rm -rf "$out"
}
trap cleanup EXIT
[ -n "${AGENTS_KEEP:-}" ] && trap - EXIT && echo "keeping $out"

# Swift：和全部 Sources 一起编（除了 app 入口 main.swift）。下面三个文件换成 sed 过的副本：
#   ClaudeBridge.swift：放开 ClaudeActivityTracker 的 private init；中继的 stdin / 广播 / stdout / exit 换成测试桩；
#                       可执行文件路径读环境变量 COOLCAT_TEST_EXE（两边 hook 命令里的路径才一样）
#   MeetingMonitor.swift：放开 init / poll / detectMic；时钟、麦克风 / 摄像头探针、进程列表换成测试桩
#   FileKick.swift：图标蹦起来时随机的转速固定成 0.7（C++ 那边 fileKickRandom 也固定）
mkdir -p "$out/src"
perl -0pe '
    s/    private init\(\) \{\}/    init() {}/;
    s/let data = FileHandle\.standardInput\.readDataToEndOfFile\(\)/let data = AgentsTestHook.input/;
    s/DistributedNotificationCenter\.default\(\)\.postNotificationName\(\s*notificationName, object: nil, userInfo: info, deliverImmediately: true\s*\)/AgentsTestHook.posted = info/;
    s/FileHandle\.standardOutput\.write\(Data\((".*?")\.utf8\)\)/AgentsTestHook.output += $1/g;
    s/static func run\(agent: CodingAgent = \.claude, explicitEvent: String\? = nil\) -> Never \{/static func run(agent: CodingAgent = .claude, explicitEvent: String? = nil) {/;
    s/\n        exit\(0\)\n    \}\n\}/\n        return\n    }\n}/;
    s/Bundle\.main\.executableURL\?\.path \?\? CommandLine\.arguments\[0\]/getenv("COOLCAT_TEST_EXE").map { String(cString: \$0) } ?? CommandLine.arguments[0]/;
' "$root/Sources/ClaudeBridge.swift" > "$out/src/ClaudeBridge.swift"
perl -0pe '
    s/    private init\(\) \{\}/    init() {}/;
    s/private func poll\(\)/func poll()/;
    s/let now = CACurrentMediaTime\(\)/let now = MeetingTestProbe.now/;
    s/let mic = Self\.detectMic\(\)/let mic = MeetingTestProbe.mic/;
    s/let camera = Self\.cameraIsRunning\(\)/let camera = MeetingTestProbe.camera/;
    s/private static func detectMic\(\)/static func detectMic()/;
    s/AudioProcessProbe\.bundleIDs\(runningOutput: false\)/MeetingTestProbe.ids/;
' "$root/Sources/MeetingMonitor.swift" > "$out/src/MeetingMonitor.swift"
sed 's/CGFloat\.random(in: -1\.6\.\.\.1\.6)/CGFloat(0.7)/' "$root/Sources/FileKick.swift" > "$out/src/FileKick.swift"
for check in "ClaudeBridge.swift:AgentsTestHook.input" "ClaudeBridge.swift:AgentsTestHook.posted = info" \
             "ClaudeBridge.swift:AgentsTestHook.output +=" "ClaudeBridge.swift:COOLCAT_TEST_EXE" \
             "ClaudeBridge.swift:^    init() {}" "ClaudeBridge.swift:^        return$" \
             "MeetingMonitor.swift:MeetingTestProbe.now" "MeetingMonitor.swift:MeetingTestProbe.mic" \
             "MeetingMonitor.swift:MeetingTestProbe.camera" "MeetingMonitor.swift:MeetingTestProbe.ids" \
             "MeetingMonitor.swift:^    func poll()" "MeetingMonitor.swift:^    static func detectMic()" \
             "FileKick.swift:CGFloat(0.7)"; do
    grep -q -- "${check#*:}" "$out/src/${check%%:*}" || { echo "Sources/${check%%:*} 改了：更新 agents/run.sh 里的替换（${check#*:}）"; exit 1; }
done
if grep -q "exit(0)" "$out/src/ClaudeBridge.swift"; then echo "ClaudeHookRelay.run 的 exit(0) 没换掉"; exit 1; fi

sources=("$out/src/ClaudeBridge.swift" "$out/src/MeetingMonitor.swift" "$out/src/FileKick.swift")
for file in "$root"/Sources/*.swift; do
    case "$(basename "$file")" in main.swift|ClaudeBridge.swift|MeetingMonitor.swift|FileKick.swift) ;; *) sources+=("$file") ;; esac
done
swiftc -I "$root/shared/Arcade" -swift-version 5 -suppress-warnings -module-cache-path "$out/cache" "${sources[@]}" "$here/main.swift" \
    -o "$out/agents-swift" \
    -framework AppKit -framework CoreGraphics -framework QuartzCore -framework IOKit -framework CoreAudio \
    -framework CoreMediaIO -framework Accelerate -framework ApplicationServices -framework SwiftUI \
    -framework QuickLookThumbnailing
clang++ -std=c++17 -O1 -Wall -Wextra -Werror -I "$root/windows/src/core" -o "$out/agents-cpp" "$here/main.cpp"

# 两边各自一份同样的文件夹布局（FileKickRules 要真的文件）；打印出来的路径把各自的目录换成 $DIR
fixture() {
    local dir="$1"
    mkdir -p "$dir/home/sub" "$dir/home/Desktop" "$dir/home/Downloads" "$dir/home/Library" "$dir/home/.Trash" \
        "$dir/home/vol/.Trashes/501" "$dir/home/Apps/CoolCat.app/Contents"
    touch "$dir/home/a.txt" "$dir/home/sub/b.txt" "$dir/home/Desktop/note.txt" "$dir/home/.Trash/old.txt" \
        "$dir/home/vol/.Trashes/501/x.txt"
}
fixture "$out/swift"
fixture "$out/cpp"

# 纯逻辑：逐行比；JSON 文件：逐字节比
(cd "$root" && COOLCAT_DATA_DIR="$out/data" COOLCAT_DEFAULTS_SUITE="$suite" "$out/agents-swift" logic "$out/swift" > "$out/swift.txt")
(cd "$root" && COOLCAT_DATA_DIR="$out/data" "$out/agents-cpp" logic "$out/cpp" > "$out/cpp.txt")
python3 -I "$here/../roam/compare.py" "$out/swift.txt" "$out/cpp.txt"
diff -r "$out/swift/files" "$out/cpp/files"
echo "OK: $(ls "$out/swift/files" | wc -l | tr -d ' ') JSON files byte-identical"

# `ctl` 命令行：两边用同一个数据目录（先 Swift 跑完一遍，清空，再 C++ 跑一遍），比 stdout / stderr / 退出码
mkdir -p "$out/cli-in"
cat > "$out/cli-in/good.json" <<'JSON'
{"id":"mint-agent","name":"薄荷小猫","style":"bicolor","main":"#4fa69a","secondary":"#F8FAF7","accent":"#2D6B62",
 "eye":"#FFD166","eye2":"#6EC1E4","shape":{"earStyle":"folded","earSize":1.12,"fluffy":true},"whiteFace":true}
JSON
cat > "$out/cli-in/bad.json" <<'JSON'
{"id":"Bad ID","name":"","style":"tabby","main":"red","secondary":"#FFFFFF","accent":"#000","eye":"#12345G"}
JSON
printf '{"id":' > "$out/cli-in/broken.json"
printf '{"id":"x"}' > "$out/cli-in/partial.json"
ctl_cases=(
    "help"
    "--help"
    "pet schema"
    "pet get orange-tabby"
    "pet get nope"
    "pet"
    "pet bogus"
    "bogus"
    "status extra"
    "appearance"
    "appearance --scale 3"
    "appearance --scale abc"
    "appearance --bogus"
    "appearance --eye nope"
    "appearance --coat"
    "appearance --pet nope --coat siamese"
    "appearance --pet orange-tabby --coat siamese"
    "pet save $out/cli-in/missing.json"
    "pet save $out/cli-in/broken.json"
    "pet save $out/cli-in/partial.json"
    "pet save $out/cli-in/bad.json"
    "pet save $out/cli-in/good.json --target nope"
    "pet save $out/cli-in/good.json --builtin-dir /tmp"
    "pet save $out/cli-in/good.json --target builtin --select"
    "pet save $out/cli-in/good.json $out/cli-in/bad.json"
    "pet save $out/cli-in/good.json"
    "pet list"
    "pet get mint-agent"
    "pet select nope"
    "pet select classic:ORANGEWHITE"
    "pet delete orange-tabby"
    "pet delete Bad"
    "pet delete mint-agent"
    "pet delete mint-agent"
    "pet preview $out/cli-in/bad.json $out/x.png"
    "pet preview $out/cli-in/good.json"
    "pet preview $out/cli-in/good.json $out/x.png --accessory hat"
    "appearance --name 小咪 --coat siamese --eye iceCyan --accessory BELL --keyboard retroCream --scale 1.25"
    "appearance --eye warmAmber --pet orange-tabby"
    "status"
)
run_ctl() {
    local binary="$1" dest="$2"
    rm -rf "$out/cli-data" "$out/$suite.defaults.json"
    mkdir -p "$dest" "$out/cli-data"
    defaults delete "$suite" >/dev/null 2>&1 || true
    local index=0
    for args in "${ctl_cases[@]}"; do
        index=$((index + 1))
        # shellcheck disable=SC2086
        set +e
        (cd "$root" && COOLCAT_DATA_DIR="$out/cli-data" COOLCAT_DEFAULTS_SUITE="$suite" "$binary" ctl $args \
            > "$dest/$index.out" 2> "$dest/$index.err" < /dev/null)
        echo "$?" > "$dest/$index.code"
        set -e
        # 时间戳每次都不一样
        sed -i '' -E 's/"updatedAt" : "[^"]*"/"updatedAt" : "<time>"/' "$dest/$index.out"
    done
    [ -f "$out/cli-data/pets/mint-agent.json" ] && cp "$out/cli-data/pets/mint-agent.json" "$dest/saved.json" || true
}
run_ctl "$out/agents-swift" "$out/cli-swift"
run_ctl "$out/agents-cpp" "$out/cli-cpp"
diff -r "$out/cli-swift" "$out/cli-cpp"
echo "OK: ${#ctl_cases[@]} ctl commands identical (stdout, stderr, exit code)"
