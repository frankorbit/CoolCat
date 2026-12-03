CoolCat Windows 公网社交

功能与 macOS 公网社交版共用 https://mingbai.ggff.net 的账号、好友和串门协议。
设置侧栏新增「公网社交」，可登录、退出、切换公开/私密、按账号添加好友、同意/拒绝申请、取消申请、解除好友，以及搜索公开用户。
默认私密。公开仅用于发现，成为好友之后才可公网串门。私密设置不改变原有局域网发现。
互动页与小猫菜单会合并局域网同伴和在线公网好友。同一 peer ID 去重，已有局域网连接优先。
密码不写入注册表或磁盘；登录令牌使用当前 Windows 用户的凭据管理器保存。退出登录会删除令牌。
公网传输使用系统 WinHTTP HTTPS，拒绝重定向，保留系统证书校验；数据由小聚服务转发，并非端到端加密。

构建
1. Windows：在 x64 Native Tools Command Prompt 中运行 windows\build.bat（MSVC），或使用已安装 windres 的 MinGW。
2. CMake：cmake -S windows -B build/windows，然后 cmake --build build/windows --config Release。
3. macOS/Linux 交叉编译：下载官方 LLVM-MinGW，将 LLVM_MINGW_DIR 指向解压目录，执行 scripts/build-windows-cross.sh。
本次构建工具链：llvm-mingw-20261202-ucrt-macos-universal；x64，静态 C++ 运行库，内嵌 app.manifest。
工具链下载：https://github.com/mstorsjo/llvm-mingw/releases/tag/20261202
压缩包 SHA256：cbf33e0d169989c45f250c01e22f6db85471def1c53474a9b408419de2f2e4fa

校验
macOS 上安装 Xcode CLI tools、libcurl、Flask、waitress，执行：
  COOLCAT_TEST_PYTHON=/path/to/python scripts/check-windows-cloud.sh
测试启动回环地址临时服务器和临时账号，不使用生产用户或生产数据库。
它编译真正的 Windows C++ 公网状态机/消息协议与 macOS Swift 公网客户端；测试端以 curl 替换 WinHTTP 发送 HTTP。
覆盖登录失败、凭据恢复、账号互踢、退出、公开私密持久化、用户发现、好友申请/拒绝/同意/解除；
双向串门、双方各 400 KB 附件、中文带话、敲门/进门/已读/互动/打架/回话，以及解除好友后双方连接关闭。
另外运行 tests/cloud-visits/test_*.py 服务端测试和 scripts/check-visit-spacing.sh。

仍需 Windows 实机验收
本次在 macOS 交叉编译，没有 Windows VM/Wine。未运行 Windows 界面，也未实测 WinHTTP、Windows 凭据管理器、系统代理和防火墙交互。
实机检查：
- 打开设置的独立公网社交页，确认中文、密码掩码、滚动和不同 DPI 布局。
- 各用一个账号登录 Windows 和 macOS，切换可见性，在广场互相发现后申请/同意好友。
- 双方开启「互动→串门」，开门，互相串门/带话/传图，再解除好友，检查双方及时结束串门。
- 重启 Windows 程序应恢复账号；退出后再次启动应保持退出。
- 断网后好友不可继续串门，恢复网络后自动恢复在线状态；在另一台 CoolCat 登录同账号应退出旧设备。
- 局域网发现与已有串门行为仍正常。
