# Windows 串门网络层实机测试

验证 `windows/src/win/VisitNetwork.hpp`：一台 Windows（10 1809 或更新）和一台开着 CoolCat 的 Mac 在同一个局域网里，
互相看得见、互相敲门、收发串门消息。Mac 上跑不了这个程序，只能在 Windows 上跑。

## 编译

在仓库根目录（Mac 上交叉编译，或者 Windows 上装了 MinGW-w64 的话一样的命令）：

```sh
x86_64-w64-mingw32-g++ -std=c++17 -O2 -DUNICODE -D_UNICODE -D_WIN32_WINNT=0x0A00 -I. \
  tests/windows-visit-net/main.cpp -o visit-net-test.exe \
  -static -lws2_32 -ldnsapi -liphlpapi -lshell32
```

MSVC（x64 Native Tools 命令行）：

```bat
cl /nologo /std:c++17 /O2 /EHsc /utf-8 /DUNICODE /D_UNICODE /D_WIN32_WINNT=0x0A00 /I. ^
   tests\windows-visit-net\main.cpp /Fe:visit-net-test.exe shell32.lib
```

（ws2_32 / dnsapi / iphlpapi 由头文件里的 `#pragma comment(lib, …)` 自动链接。）

## 准备

1. Windows 和 Mac 连同一个 Wi-Fi / 网段（访客网络、开了「AP 隔离」的网络互相看不见）。
2. Windows 的网络类型设成「专用」（设置 → 网络和 Internet → 属性），「公用」网络常常挡掉 mDNS。
3. 第一次运行 Windows 防火墙会弹窗，**勾上「专用网络」点允许**。点了取消的话：Mac 看得见你，但连不进来。
   （改主意了：控制面板 → Windows Defender 防火墙 → 允许应用通过防火墙，找 visit-net-test.exe。）
4. Mac 上打开 CoolCat 设置里的「串门」，门开着。

## 参数

| 参数 | 默认 | 说明 |
|---|---|---|
| `--name` | Windows 测试猫 | 登记在局域网里的名字（Mac 的串门菜单里显示这个） |
| `--door` | open | `open` / `closed` / `antisocial`，Mac 菜单里应显示对应的门 |
| `--host` | welcome | Mac 来串门时怎么回：`welcome`（10 秒后 bye 带回话送客）、`busy`（说关门了）、`answering`（先问主人，5 秒后开门） |
| `--visit` | （不去） | 看见这个名字（或编号）的同事就去敲门 |
| `--letter` | （不带） | 敲门时带一句话（信封样式） |
| `--stay` | 15 | 进门后待几秒再 recall 回家 |
| `--seconds` | 0 = 一直跑 | 跑多久退出；Ctrl+C 也会正常退出（先注销登记） |

## 测试步骤

**1. 互相发现**

```bat
visit-net-test.exe --name 窗窗
```

- Windows 这边：几秒内打印「同事列表」，里面有 Mac 的猫（名字、id、v7、门、地址）。
- Mac 这边：菜单栏 → 串门菜单里出现「窗窗」。
- 在 Mac 上改名字、关门、切「不合群」：Windows 这边 15 秒内（通常马上）列表跟着变。
- 在 Mac 上关掉串门 / 退出 CoolCat：Windows 这边很快（收到「再见」包时马上，否则最多约 30 秒）把它拿掉。
- Ctrl+C 退出测试程序：Mac 菜单里「窗窗」马上消失。
- `--door closed` / `--door antisocial` 重跑：Mac 菜单里显示关门 / 不合群。

**2. Mac 来 Windows 串门**

在 Mac 的串门菜单里点「窗窗」（可以带一句话）。Windows 应打印：

```
有人连进来了：192.168.x.x:端口
  ← 客人：knock（Mac 猫的名字，协议 v7，带话：…）
  → welcome，10 秒后送客
  ← 客人：enter
  → bye（带回话），发完就关
  客人的连接断了
```

Mac 上：猫出门 → 10 秒后回家，冒出回话「Windows 这边收到啦」。
再用 `--host busy`、`--host answering` 各试一次，看 Mac 的提示对不对。

**3. Windows 去 Mac 串门**

```bat
visit-net-test.exe --name 窗窗 --visit Mac猫的名字 --letter 你好呀
```

Windows 应打印 `← 主人：read`（Mac 拆开带话后）、`← 主人：welcome`，3 秒后 `→ enter`，Mac 屏幕上出现一只
戴围巾的经典小黑猫「窗窗」，15 秒后 `→ recall`，猫离开。Mac 关着门时会先收到 `answering`，在 Mac 上点开门后才 `welcome`。

## 出问题时

| 现象 | 查什么 |
|---|---|
| Windows 打印「⚠️ 局域网暂时用不了…」 | 后面的错误码；确认 Windows 10 1809+、网络是「专用」 |
| Windows 看不见 Mac | Mac 上 `dns-sd -B _coolcat._tcp` 看 Mac 自己登记了没有；Windows 上换一个网络试试 |
| Mac 看不见 Windows | Mac 上 `dns-sd -B _coolcat._tcp`，应该有 `CoolCat-<编号>`（编号见测试程序第一行） |
| Mac 看得见、点了没反应 | Mac 上 `dns-sd -L CoolCat-<编号> _coolcat._tcp`：端口应等于测试程序打印的监听端口（不等就是端口字节序问题，告诉 Jarvis）；再 `dns-sd -G v4 <主机名>.local` 看 Windows 有没有应答自己的主机名；最后查防火墙 |
| Windows 去 Mac 敲门一直没人开 | 同事列表里那位的地址对不对；Mac 防火墙是否允许 CoolCat 传入连接 |
| 中文名字乱码 | 记下哪一边乱、乱成什么样（TXT 编码问题） |
