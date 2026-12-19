# iStore 管家（iOS）

一款用 Flutter 开发的 iStoreOS / OpenWrt 路由器与盒子（如 N1）管理 App。通过 LuCI 内置的 `/ubus` JSON-RPC **账号密码直连**，无需在路由器安装任何脚本。

## 功能

- **系统概览**：CPU、内存、磁盘、实时网速、负载、运行时间、主板信息，3 秒自动刷新。
- **工具箱**：一键重启系统 / 重启网络；已连接设备（DHCP）、进程列表、系统日志。
- **SSH 终端**：内置命令行，复用 root 密码连接，支持历史命令（需盒子开启 SSH）。
- **文件管理**：SFTP 浏览、删除、读取文件（需盒子开启 SSH/SFTP）。
- **容器管理**：Docker 容器列表与启动/停止（需盒子安装 Docker 且 ACL 允许执行命令）。

## 连接方式

- 主连接：`http://<管理地址>/ubus`，`session.login` 登录拿 sid，自动续期。
- 终端 / 文件：SSH（默认 22 端口），复用同一套 root 账号密码。

> 用户名一般为 `root`，密码就是网页管理密码。若某些精简固件缺少 rpcd ACL，部分功能（进程、日志、Docker）可能不可用，需在路由器上执行一次授权。

## 构建

GitHub Actions `workflow_dispatch` 触发，产出未签名 IPA：

```
Actions → Build iOS IPA → Run workflow
```

构建产物在对应 run 的 `ios-unsigned` artifact 中。
