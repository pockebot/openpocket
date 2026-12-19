# iPhone 离线诊断 · OpenPocket 0.2.4 (6)

这是同一应用标识 `ai.openpocket.mobile` 的诊断构建，不是跨应用控制版。指定运行编号后，它在 iPhone 上对合成图运行真实 Vision OCR 和计算器策略，检查策略返回的动作类型、坐标、顺序与错误起始读数，不会把点按发给任何应用。若 Apple 本机模型可用，还会用随机加法检查本机规划；不使用云端模型、真实工作区或用户截图。

**已观察的结果（iPhone 16 Pro，iOS 27.4，第 6 版）：未通过。** 设备字体渲染和随包参考图两种来源均缺少数字，未通过完整键盘检查。另对固定的参考图 `read-0.png` 探测 4 种缩放 × 2 种明暗，共 8 个变体，均未解决漏识别。系统模型返回 `deviceNotEligible`，本次未进行模型推理。这不代表所有设备的识别结果；也不能把 macOS 上的通过结果当作该 iPhone 已通过。这里的 8 个变体不是两种来源各 8 次真机点按。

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

核对 `run` 与新 UUID 相同、`source=synthetic`、`version=0.2.4`、`build=6`。每次目标由本机随机生成，`target` 不保证相同。`policy` 和 `reference` 分别报告设备渲染及随包图结果；只有 `verified` 才表示相应策略检查通过。`vision` 另列 Vision 修订版本、识别模式和 8 种图像变体诊断。`availability` 与 `model` 独立判读，模型不可用不算成功。正常启动时不传探针参数。
