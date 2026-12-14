# 小聚 PHP 服务

此目录复用上一级的 templates/index.html 与 static。服务端要求 PHP 8.3、pdo_mysql、mbstring、MariaDB 10.11 或兼容 MySQL，Web 服务器须将 /api/* 和 /healthz 内部转到 index.php，并保留 Authorization。Apache 规则见 public/.htaccess。客户端仍发送 X-Chat-Request 和 Bearer，网页使用 7 天的 HTTPS 会话。

## 线上入口与回退

网页和 CoolCat 统一使用 https://mingbai.ggff.net 。Cloudflare Worker `coolcat-xiaoju-proxy` 通过 `mingbai.ggff.net/*` 将请求转发给 https://mingbai.lxi.be 。Worker 校验网页 POST 的来源后将 Origin 改为上游地址，PHP 的 `origin` 保持为 `https://mingbai.lxi.be`。两个域名使用同一数据库，网页 Cookie 按域名隔离。切换时已迁移业务数据，旧会话和设备令牌需重新登录获取。

切换版本为 `130b5bc1`，原 PythonAnywhere 版本为 `d6446184`。旧库与新库不自动同步。回退前应暂停写入并核对切换后新增的数据，避免回退后看不到新消息和好友变更。

## 部署

1. 建立独立空库，限定应用的数据库权限。首次请求需要建表和索引权限。配置中的 origin 应与实际 HTTPS 域名一致且结尾不带斜杠。
2. 运行 sh package.sh，检查列出的 ZIP。在站点主目录解压。若面板自动创建带 ZIP 名的子目录，将其中的 xiaoju 移到主目录，再将 public_html 内的三项（包括隐藏的 .htaccess）复制到正式 public_html。只有 public_html 对外开放，xiaoju 与它同级。先备份同名文件，避免覆盖已有网站。不要将配置、数据库、测试代码或 ZIP 放入 public_html。
3. 在站点主目录的 xiaoju/config.php 参考 config.example.php 设置连接参数，权限仅授予运行 PHP 的用户。邀请码使用随机值，仅把其 SHA-256 十六进制摘要写进配置，明文由管理员私下保管。
4. 访问 /healthz 检查建表与连接，然后验证未登录 /api/me 返回 401 和主页静态资源。保留旧站，切换客户端时按域名隔离钥匙串凭证。新库不包含旧聊天记录。旧库密码兼容 Werkzeug PBKDF2-SHA256 600000 轮。迁移历史账号前先备份两端并核对重复账号和 ID，勿直接覆盖已启用的新库。
5. 停用时还原原站入口文件并保留数据库和私有目录。数据库备份至少包含 users、messages、chat_reads、cat_profiles 和 cat_friends。会话、设备与临时转发队列不应跨站复制。

## 本地测试

在仓库根目录运行以下命令。需要 Python 3、zip、PHP、MariaDB 及其命令行工具。客户端测试还需要 macOS 的 Xcode 命令行工具，跨端测试需要 libcurl。

```sh
python3 tests/cloud-visits/server.py --http
bash scripts/check-cloud-visits.sh
bash scripts/check-windows-cloud.sh
```

每条命令都会创建临时目录、一次性 MariaDB 实例和独立的 xiaoju_test 库，通过回环地址的随机端口提供打包后的 PHP 服务。只在该临时环境中运行 test_http.py，它会清空测试库的小聚表。客户端测试用临时账号，不读写正式凭证。

另可运行 `bash scripts/check-lan-cloud.sh` 检查真实 Bonjour 发现与公网中继共存，需要允许本地网络访问。
