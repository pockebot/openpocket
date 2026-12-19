# iPhone 离线诊断 · OpenPocket 0.2.4

这是同一应用标识 `ai.openpocket.mobile` 的诊断构建，不是跨应用控制版。指定运行编号后，它在 iPhone 上对合成图运行真实 Vision OCR 和计算器策略，检查策略返回的动作类型、坐标、顺序与错误起始读数，不会把点按发给任何应用。若 Apple 本机模型可用，还会用随机加法检查本机规划；不使用云端模型、真实工作区或用户截图。

**最新真机回执是第 9 版，未通过。** 在 iPhone 16 Pro、iOS 27.4 上，第 6–9 版均通过应用内部九项自检，但没有一版同时通过两种合成图检查，本机模型均不可用。仅第 8 版的随包图通过。第 9 版前两次没有完整回执，补测目标为 32，合成读数序列是 `0 → 3 → 32`，设备渲染图和随包图分别在第 0、1 步失败。详见[逐版验收记录](../../../docs/mobile-acceptance.md)。这条诊断路径不验证[控制版](../README.md)的实时视频、云端模型或系统点按。

**源码第 10 版没有装机结果。** 新增中断进度与拒绝帧的原始尺寸、75% 缩放诊断。局部匹配、进度记录甚至 `state=saved` 都不是通过依据，不能用它们替代最终回执。

## 只构建，不装机

要求已安装的 Xcode（此次环境为 26.6）、XcodeGen、已有本机开发签名身份和适用的描述文件，以及已审阅的本地 cell-use 0.1.0-alpha.2 源码。脚本要求固定提交 `e2e9b7aab1d84741396a11d5ec0a1c218f222e8c` 且跟踪文件无修改。以下命令在仓库根目录运行，替换已有团队 ID 和绝对路径：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CELL_USE_ROOT=/absolute/path/to/cell-use \
bash ios/DeviceLab/OnPhone/build.sh '<已有的十位团队 ID>'
```

`Probe.yml` 直接编译四个固定的上游 Swift 源文件，静态链接 `CellUse` 和 `PhoneProbeCore`，不引入设备传输、私有会话或隧道。脚本生成 `OnPhone/OpenPocketProbe.xcodeproj`，在 `ios/DeviceLab/.build/probe` 渲染 37 张参考图、构建 Release，并核验应用标识、版本、签名团队、无扩展或 VPN 权限，以及随包参考图逐文件一致。输出为 `ios/DeviceLab/.build/probe/dd/Build/Products/Release-iphoneos/OpenPocket.app`。脚本不下载依赖、不注册设备、不自动更新描述文件、不安装或启动应用。

## 仅在已获许可且已装有该诊断版本的设备上复测

本构建与标准版共用包名。不要把下列命令用于其他版本；安装替换、签名变更或新增设备均不在此流程内。明确指定已授权设备的 CoreDevice 标识，不自动选择第一台。为本次运行新建一个 UUID，和设备标识分开；保留同一终端中的变量。启动会终止该包已有进程，先确认应用中没有待保存任务。

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
probe_device='<已授权设备的 CoreDevice 标识>'
probe_run=$(uuidgen)
probe_output=$(mktemp -d /private/tmp/openpocket-probe.XXXXXXXX)
xcrun devicectl device process launch --device "$probe_device" --timeout 15 \
  --terminate-existing ai.openpocket.mobile --openpocket-offline-probe "$probe_run"
```

保持设备解锁、应用在前台，等待诊断页出现模型和两种图源的最终状态。仅复制该应用缓存中**本次 UUID 对应的 JSON**，不复制整个容器。若退到后台、缓存被清理或没有生成对应文件，不得以旧结果代替。

```sh
probe_file="OpenPocket-Probe-$probe_run.json"
xcrun devicectl device copy from --device "$probe_device" --timeout 15 \
  --domain-type appDataContainer --domain-identifier ai.openpocket.mobile \
  --source "Library/Caches/$probe_file" --destination "$probe_output/$probe_file"
plutil -p "$probe_output/$probe_file"
```

核对 `run` 与新 UUID 相同、`source=synthetic`、`version=0.2.4`、`build` 与实际构建号相符。每次目标由本机随机生成，`target` 不保证相同。`policy` 和 `reference` 分别报告设备渲染及随包图结果；只有 `verified` 才表示相应策略检查通过。`vision` 另列 Vision 修订版本、识别模式和 8 种图像变体诊断。第 9、10 版还要求两种图源各 4 个缩放结果。`availability` 与 `model` 独立判读，模型不可用不算成功。正常启动时不传探针参数。

## 校验已归档的回执

归档时将完整回执命名为 `probe-<大写 UUID>.json`，与同版本的 `self-test-N.json` 放入 `BuildN/Acceptance/`；第 6 版沿用 `ios-probe/Acceptance/`。不要混入 `OpenPocket-ProbeProgress-*.json`。以下命令只读本地归档，不启动应用：

```sh
node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Build9/Acceptance
```

默认只检查证据是否完整，第 9 版应返回 0。加 `--require-vision` 要求每份回执的两种图源均通过；加 `--require-ready` 则还要求本机模型通过。第 6–9 版在两种严格模式下都应返回非零。
