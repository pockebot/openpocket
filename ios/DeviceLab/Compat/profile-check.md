# 控制版开发签名：离线预检

仅适用于已有的本地 `OpenPocket.app` 目录，使用 macOS 自带工具和已安装的 Node.js 20+。在仓库根目录通过 Bash 入口运行；不要传 IPA、账号、证书或描述文件目录。

```sh
bash ios/DeviceLab/Compat/profile-check.sh '/绝对路径/OpenPocket.app'
node --test ios/DeviceLab/Compat/profile-check.test.mjs
```

如需核对**指定**设备，请在 Bash 中私下输入已登记的 UDID（不是 CoreDevice UUID），不要粘贴到命令历史或报告：

```bash
(
  set +x
  read -r -s -p 'UDID: ' OPENPOCKET_PROFILE_DEVICE_UDID || exit 2
  export OPENPOCKET_PROFILE_DEVICE_UDID
  bash ios/DeviceLab/Compat/profile-check.sh '/绝对路径/OpenPocket.app'
)
```

- `PASS: offline-profile shared-device`：主 App 和内嵌 PocketTunnel 的开发描述文件至少有一个共同设备，**不代表手边设备在名单内**。`matched-device` 表示手动指定的 UDID 同时在两份名单中，按完整十六进制标识比较，忽略字母大小写。两者退出码均为 0。
- `FAIL`：退出码 1 表示包或指定设备未通过，2 表示调用或运行环境不正确。只报告首个失败类别，例如普通签名包缺扩展为 `tunnel`，未签名控制包缺描述文件为 `profile`。不要用标准版或诊断版代替控制版。

工具在禁网、禁写沙箱中核对两份本地签名与嵌入描述文件的团队、前缀、明确 App ID、开发权限、Packet Tunnel、允许的签名证书、日期及设备交集。它不搜索系统描述文件目录，不查询账号或连接手机，不申请、签名或安装。CMS 只检查内容签名，不建立描述文件签发者信任链，也不检查在线吊销。通过不代表团队协议或扩展用途获批、手机已开开发者模式、用户已授权或真机一定可用；后续要求见 [DeviceLab](../README.md)。
