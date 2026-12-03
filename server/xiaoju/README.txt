小聚 — 朋友间的一对一聊天

运行：Python 3.12，pip install -r requirements.txt，然后 python app.py。
默认只监听 127.0.0.1:25787。使用 Cloudflare Tunnel 将域名映射到 http://127.0.0.1:25787。
正式启用：将隧道 token 写入 data/tunnel-token.txt（不要公开），把 Nodaroo 的 App py file 改为 launch.py 并重启。
launch.py 会从 Cloudflare 官方 GitHub 发布下载 cloudflared，只转发面板配置的目标。

在 config.json 设置 public_origin（当前 https://mingbai.ggff.net），浏览器端必须使用 HTTPS。
首次启动自动生成邀请码，保存于 data/invitation.txt。把网址和邀请码私下给朋友，每人注册自己的账号。

支持：邀请码注册、登录、朋友列表、一对一私聊、在线状态、未读计数、聊天记录、旧消息分页、发送重试去重、手机布局。
消息每 2.5 秒刷新一次，打开页面才接收更新；不支持推送通知、附件、语音视频或自助密码找回。
会话 7 天有效。密码 PBKDF2-SHA256 哈希；会话 HttpOnly / Secure / SameSite=Lax。
消息存储于 data/chat.sqlite3，仅对话参与者可通过接口访问；服务器管理员可读，不是端到端加密。
不要删除 data 目录。备份时先停止服务器，再备份整个 data 目录（包括 sqlite WAL 文件）。
请妥善保管 Nodaroo 和 Cloudflare 账号。

程序默认最多 200 个账号；注册每 IP 每小时最多 8 次；登录和发消息均有限流。
小规模朋友试用版，尚未经第三方安全审计或大规模压力测试。
