# OpenPocket mobile · 内部候选包验收

2026-12-20，验收记录更新至 iOS 单包控制版第 12 版。Android 第 5 版实测一次启动的计算器操作，iOS 标准版实测端内自检，**不等同于双端真机闭环、全量桌面能力迁移或上架验收**。安装及共同测试用例见[移动端说明](mobile.md)，早期里程碑见[版本沿革](mobile-history.md)。本地签名产物和设备记录位于 `output/mobile/`，不进 Git。

| 范围 | 已留证 | 仍需独立确认 |
|---|---|---|
| Android 新候选包（版本提交 `cd35202`），0.3.2 (7) | 八组禁网测试通过；APK 签名、`zipalign` 和交付校验通过，签名证书与第 5 版一致。新增模型计划核对、受限中文分组题、语音回调检查和按来源区分的回执 | **未装机**。未实测跨应用、语音、真实登录或模型推理；不能借用第 5 版的回执 |
| Android 登录更新候选包（版本提交 `af14ac5`），0.3.1 (6) | 禁网构建、签名 v3 和 ZIP 对齐检查通过；API lint 无问题；核心 154、目标解析 541、逐步核对 247 个断言和技能测试通过。编译类变化限于 ChatAuth、ChatLogin 及其内部类 | **未安装到设备**；授权码失效处理、真实登录、模型推理、跨应用控制均待实测 |
| Android 顶层交付包（版本提交 `f7e1d91`），0.3.0 (5) | **Pixel 10 Pro / Android 16 真机**：本机规则启动一次，Google 计算器 `36+28=` 共 6 步，读回最终结果 64，无逐步审批、无云端请求；安装文件与交付包哈希一致 | 真实账户登录、在线推理、语音、独立 Lab 自动任务、断开 USB 后复测 |
| Android 历史版 `4e8fecf`，0.2.1 (4) | **Pixel 10 Pro / Android 16 真机**：Google 系统计算器 9.3 响应四次本机无障碍控件点按，7 + 8 = 15；另一个独立 UID 测试包输入、点按、检查三步，取消零步，协议与离线传输 10/10。154 项核心断言、技能验证、API lint、v3 验签及设备包哈希一致 | 其他系统、厂商限制和第三方交接，语音、真实模型推理，断开 USB 后独立复测 |
| Android 历史版 `2ca6d70`，0.2.0 (3) | **Android 14 模拟器跨应用通过**：独立 UID 的 Pocket Lab 中输入、点按、检查、滚动；9 组 UI 回归、首屏和拒绝授权、136 项核心断言、技能测试、10 组离线模型请求、v3 验签及安装包哈希一致 | 不能将旧版模拟器覆盖计入新包真机实测 |
| iPhone 标准版（自检入口 `1a56e1c`），0.2.3 (2) | **iPhone 16 Pro / iOS 27.4 真机**曾安装标准版签名包、回读版本、冷启动自检 9/9、正常启动；Xcode 26.6 / iOS 26.5 模拟器 10 项 XCUITest 同批通过，0 跳过；9 项自检和 13 项 WebKit 检查通过；开发签名、IPA 解包比对通过 | 控制版另列；真机语音、端侧/云端模型与系统交接尚未验证 |
| iPhone 诊断版 0.2.4 (6–9) | 各版均有九项自检和合成图回执。仅第 8 版随包图通过；第 9 版补测目标 32，两个图源分别在第 0、1 步失败 | 双图源从未同时通过；本机模型不可用。诊断版无法向其他应用发送输入 |
| iOS 27 单包控制版 0.3.1 (11) | iPhone 16 Pro / iOS 27.4：验证主 App 和 Packet Tunnel 签名、描述文件与设备覆盖；装机版本回读和启动自检 9/9。第 10 版已配对，真机已建立开发者连接并取得服务目录 | 第 11 版保留原配对，换为 27C47 镜像后真机已收到输入就绪和连续画面事件。拔线后首帧校验失败，1 次观察、0 次输入。无模型调用或画面上传 |
| iOS 27 单包控制版 0.3.1 (12) | 双签名、设备覆盖、安装回读、启动自检 9/9 通过。Mac 本地首帧验证、8 项顶部检查和 64 项运行时测试通过 | 拔线后未通过：1 次观察、0 次点按，回执阶段为 `display`，用户确认数字没有变化；无模型调用或画面上传 |
| iPhone · [Mac 辅助 XCUITest 对照](../ios/DeviceLab/DeviceCheck/README.md) | 已在同一台 iPhone 安装独立测试运行器；第 9 版离线选择器通过。苹果系统计算器启动时为 0，Mac 端选取随机目标 25，连续读到 2、25；第 10 版配对预检通过。每项测试成功回执附件 0。已卸载临时运行器 | 只证明受监督的电脑端测试能操作手机；不算单包配对、输入或模型验收 |
| 桌面衔接 | TypeScript 构建与检查、58 项相关 Node 测试、10 组双端规划对照；从显式移动元数据导出模板 | 不自动迁移插件、脚本或个人配置 |

Android 系统计算器和独立测试包分开验证；后者使用另一个进程的无网络夹具；真实控件执行和模型协议的离线响应分开测试。Android 16（API 36.1）临时模拟器按本地镜像修正 AVD 目标后启用硬件加速：旧版 0.2.0 (3) 通过冷启动、四步本地任务、拒绝与启用无障碍、独立 UID 的三步操作和批准前停止；不是 Android 14 的九组全量复跑。记录：`output/mobile/android/Build3/Api36Acceptance/README.md`。最低 Android 11 的四类 API 静态检查通过，未在 Android 11 设备运行。iOS 标准版的网页输入和点击仅针对内置测试页；该版截图识别使用合成图，外部页面用静态 HTML 测试。iOS 另有 60 项真实会话与离线模型联合断言。两端未使用真实付费 API，未上传用户图像。

## 真机回执对应哪个版本

Pixel 真机由本人开启无障碍。第 5 版在 OpenPocket 输入 `36＋28`，点一次「自动执行」。前台包为 `com.google.android.calculator`，由应用内 `TaskService` 操作目标控件，结果从 `result_final` 复核，不取 `result_preview`。手机端报告已核对 64、已执行 6 步。原始记录：`output/mobile/android/Acceptance/pixel-10-pro.json`。另一次 `7+8=15` 经逐步批准共 4 步，属于第 4 版，历史记录位于 `output/mobile/android/Build4/Acceptance/`。

Android 三份 APK 使用同一签名证书，按 SHA-256 区分。以下路径相对 `output/mobile/`：

| 版本 | 文件 | SHA-256 |
|---|---|---|
| 0.3.0 (5) | `OpenPocket-Android.apk` | `c54eaf4862f2cc737fe8e65f4091e08729b774e3ed9917b805c9da9a649d3eb0` |
| 0.3.1 (6) | `android/Build6/OpenPocket-Android.apk` | `99d5a7be568cc660056a70dc963c1db8fad3ee61bf38b2f1eda9e9c4f6e4dc9d` |
| 0.3.2 (7) | `android/Build7/OpenPocket-Android.apk` | `bf54a06bc63852b34c3198a43a990ce2a682843eb494dfed12736a8cdc36045e` |

第 5、6 版内嵌 DEX 与各自编译产物一致。第 6 版的登录更新及 `InvalidGrant` 处理差别来自编译产物对比，不是版本提交 `af14ac5` 新增的源码功能，详见 `output/mobile/android/Build6/README.md`。第 7 版新增的“已验证”只统计连续读回成功的步骤，不能用第 5 版的“已执行”数代替。三版均未通过真实账户或模型推理验收。

2026-12-19 13:23（上海），安装交付目录中的 `ios/Payload/OpenPocket.app`，在已配对测试机上按准确包名 `ai.openpocket.mobile` 查询，返回 0.2.3 (2)。使用 `node ios/check-installed.mjs --device '<CoreDevice UUID>'` 启动专用入口，用本次随机编号从 OpenPocket 自身缓存中取回九项合成用例结果，随后正常启动应用。原始回执保存在本机 `output/mobile/ios/Acceptance/iphone-27.4-self-test.json`。不读取个人记录，不使用 VPN、其他 App、真实模型或云端账户。这个结果不覆盖单独的 DeviceLab 实验目标。

## iOS 27.4 复验：单包控制未通过

### iPhone 16 Pro 上的诊断版 0.2.4

16:49（上海）电脑端设备支持更新后，已确认开发者磁盘服务、同标识签名安装和启动正常。下列[诊断构建](../ios/DeviceLab/OnPhone/README.md)不包含隧道或输入驱动。两种图源都是**合成的计算器画面**，不是系统计算器的截图。目标是每次诊断随机生成的两位数。

| 构建号及源码节点 | 目标 | 手机渲染图 `policy` | 随包参考图 `reference` | 其他证据 |
|---|---|---|---|---|
| 6 · `e06ddf2` | 30 | 第 0 步键盘不完整 | 第 0 步键盘不完整 | 自检 9/9；参考图 4 种缩放 × 2 种明暗均漏数字；本机模型 `deviceNotEligible` |
| 7 · `56d4ef5` | 42 | 第 0 步 `layout` | 第 0 步 `layout` | 自检 9/9；按列、按行诊断均未恢复完整键盘；本机模型不可用 |
| 8 · `10602b6` | 48 | 第 0 步 `labels` | `verified` | 自检 9/9；仅参考图通过，本机模型不可用 |
| 9 · `b539694` | 32 | 第 0 步 `labels` | 第 1 步 `labels` | 前两次未取得完整回执；后续补测取得本版 JSON，自检 9/9，本机模型不可用 |

第 9 版补测回执在 `output/mobile/ios-probe/Build9/Acceptance/`。目标由 26 + 6 生成，策略检查的是合成读数序列 `0 → 3 → 32`，不是输入算式。初始读数的设备渲染图在宽度 1080 时只匹配三个数字键；缩放到 810、540 后局部复核一致，不代表整条任务通过。此次未进行模型推理，没有观察或操作系统计算器。前两次缺失回执的原因未定。

### 单包控制版 0.3.1：安装和控制分开验收

控制版的「视觉模型」与「离线诊断」是两条独立路径，和上面的普通签名诊断包也不同。新版本已把[视觉入口](../ios/DeviceLab/Host/DeviceLabView.swift)接到 ARM64 主程序，单包中包含 Packet Tunnel 扩展。以下证据不可互相替代：

- **单张真实截图**：用户提供的一张系统计算器截图在禁网环境通过[画面筛选和坐标限制](../ios/DeviceLab/Visual/VisualFrame.swift)。[测试程序](../ios/DeviceLab/VisualTests/VisualAgentTests.swift)传入 10 个数字、4 个运算符及等号的候选中心，15/15 均在允许范围。没有用模型定位，没有读出结果、上传图片或发送点按。画面匹配不能证明前台应用身份。
- **离线模型替身**：548 项目标与期望读数检查、32 项 Realtime 协议场景通过，另测了图像遮挡、过期与重放拒绝。主决策路径不走 OCR：[VisualGoal](../ios/DeviceLab/Visual/VisualGoal.swift) 约束任务，[VisualAgent](../ios/DeviceLab/Visual/VisualAgent.swift) 校验模型回复中的键、位置和当前读数，最后一帧请求不提供预期答案。真实调用需用户允许发送每步当前画面和任务文字，并另行提供 API 凭据，未实测。
- **Mac 禁网运行时**：[64 项联测](../ios/DeviceLab/RuntimeTests/README.md)通过。新增 HEVC 编解码和视频帧会话校验，见[视频测试](../ios/DeviceLab/RuntimeTests/LiveCodecTests.swift)。新增视觉用例用合成的 `9−4=` 画面、模拟回复和内存输入接收端，检查四个动作、五帧读回以及决策时画面变化立即停止。它验证了输入适配器，不证明系统计算器收到点按。
- **历史离线路径**：0.3.0 (3) 的同帧字形核对见 `9709b48`。当时 Mac 合成图 70 个允许的两位数目标通过，另外 20 个在输入前拒绝。此前的 61 项运行时、22 项 cell-use 基础、55 项 Rust 库及 3 项头文件检查不重复计入新模式。

早期 `PLA Update available` 阻塞已解除。团队确认测试用途后，主 App 与扩展取得开发描述文件和签名。[离线签名预检](../ios/DeviceLab/Compat/profile-check.md)在打包时指定设备核验两份描述文件；离线验包仅证明存在共同设备，不表示开发者服务或点按可用。

第 6 版用短名称和配对阶段区分本轮服务。第 7 版先配对后启用隧道；第 8 版复用已发布的端口并提前申请后台时间。第 7、8 版均只看到监听及广播发布，未观察到连接成功或出码事件。第 9 版只解析本机已发布的服务，核对名称和端口；结果一致不表示 Settings 已连入。只在明确的系统配对码页面等待 App 出码，见[分步说明](../ios/DeviceLab/README.md)。

**第 10 版配对确认**：用户确认此前把系统的设备密码提示当成了配对码提示。完成前者后才收到后者，手机显示已配对、等待启用隧道。没有证据表明必须换端口、换身份或重签名。保留成功记录，后续使用「检查本机配对」续用；不需要再次配对。

**会话故障**：第 10 版实机回调确认配对验证成功、建立隧道、收到服务目录、进入开发者准备阶段，随后 `developer_image_incompatible`。未进入打开输入阶段，未发送点按。固定版本离线模式要求 Universal HID、Indigo 和设备控制服务全部可用，错误证明至少缺一项，不能断定具体缺项。`17F113` 对 CoreDevice 通用用途可用，不等于具备手机控制服务。更换兼容的官方开发镜像后按[只读检查与复测](../ios/DeviceLab/README.md)重新验收。

**连接复验通过**：App Store Xcode 27.3（27C47）完成首次启动后，只读查询 iPhone 实际挂载版本为 `27C47`。未更换第 11 版或重配。真机进入打开输入阶段，随后报告 `InputReady`、连续 `ScreenshotPng` 和 `DisplayGeometry` 事件；用户确认应用出现画面与输入就绪。只记录事件种类，未导出画面。这次 USB 诊断不算独立操作验收。

本机 `output/mobile/ios-control/Build11/OpenPocket-iOS-Control.ipa` 的 SHA-256 为 `b459050576034ed09612697fe9c09acc246f1a8fa3a00f2f6fbf42ec25f698f5`。同目录 `Acceptance/self-test-11.json` 是启动自检，不是操作回执。只有[离线执行回执](../ios/DeviceLab/Compat/offline-receipt.mjs)核对本次版本、时间、三次观察与两次输入，并获真机独立读数确认后，才认定该次离线任务通过。

**第 12 版**：第 11 版拔线后只观察了一帧、未收到点按请求，旧回执没有记录具体识别阶段。在 Mac 用同一张已授权的原始 PNG 对照：先遮挡顶部 20% 时通过，未遮挡时在顶部文字检查被拒。此现象不能倒推出第 11 版真机的具体拒绝位置。第 12 版在前台预热字形库，检查深色布局和按键后，独立校验状态栏和工具栏区域，再将顶部 13% 排除出文字识别。异常覆盖、读数或按键冲突仍停止；仅失败时可附带枚举阶段，不记录图片、坐标或识别文字。两种首帧回放均通过，不能替代实机测试。

`output/mobile/ios-control/Build12/OpenPocket-iOS-Control.ipa` SHA-256：`cec6599b601cca2406b9477b2f04717102044c4dc6198b9b01d5db525b8b3078`。

## 无设备复验

在已装好工程依赖的开发 Mac 上运行（Android 授权测试还需已有的 `sandbox-exec` 与 SDK Command-line Tools 内置 Gson 2.x）；下列命令不安装软件、不操作设备：

```sh
npm run check
npm run build
node --test --test-concurrency=2 test/actions.test.mjs test/mobile-template.test.mjs test/skills-loader.test.mjs test/skills-loader-strict-mode.test.mjs test/auto-skill-refiner.test.mjs test/cli-skills.test.mjs test/cli-skills-validate.test.mjs test/skills-spec-validator.test.mjs test/config-skills-spec-mode.test.mjs test/prompts.test.mjs test/workspace-templates.test.mjs test/workspace.test.mjs
bash android/standalone/test-core.sh
bash android/standalone/test-skills.sh
bash android/standalone/test-goal.sh
bash android/standalone/test-autocheck.sh
bash android/standalone/test-voice.sh
bash android/standalone/test-receipt.sh
bash android/standalone/test-model-binding.sh
bash android/standalone/test-chat-auth.sh
node --test ios/DeviceLab/OnPhone/verify.test.mjs ios/DeviceLab/Compat/profile-check.test.mjs ios/DeviceLab/Compat/offline-receipt.test.mjs ios/DeviceLab/Compat/check-ddi.test.mjs
bash ios/DeviceLab/Tests/test-pairing-endpoint.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/test-core.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer node scripts/test-mobile-plans.mjs
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/DeviceLab/VisualTests/test-visual.sh ios/DeviceLab/.build/cell-use
bash scripts/verify-mobile.sh
```

视觉测试要求已存在的固定版本 cell-use 源码，不传截图路径时仅用合成图和内存回复。最后一步的[验包脚本](../scripts/verify-mobile.sh)要求本地原始交付目录。它对顶层 Android 第 4、5 版分别核对对应回执，本次顶层是第 5 版；检查 iOS 标准包，并在归档存在或交付报告列出时检查 Android 候选包、iOS 诊断包及已签名控制包（第 4–12 版）。它不验证未签名控制版、不查询当前装机状态，也不重演真机操作。新构建须另存并重新验收，不能覆盖旧哈希。模拟器专用 UI 脚本不可用于真机。

### 诊断包：回执完整不等于通过

[诊断校验器](../ios/DeviceLab/OnPhone/verify.mjs)按构建号核对 `self-test-N.json` 和至少一份同版 `probe-<大写 UUID>.json`。[探针导出](../ios/DeviceLab/OnPhone/README.md)的 `OpenPocket-Probe-<UUID>.json` 归档时只改文件名，保持内部 `run` 与文件名一致。第 6 版使用原目录，第 7、8、9 版各用 `BuildN/Acceptance/`。后续包尚无回执时，验包脚本只能核对包，不能声称设备诊断通过。

```sh
node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Acceptance
node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Build7/Acceptance
node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Build8/Acceptance
node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Build9/Acceptance
```

默认模式核对九项自检、版本、随机算式、状态与诊断变体，允许如实记录失败。分别在上面任一命令末尾加 `--require-vision` 或 `--require-ready`：前者要求每份匹配记录的 `policy` 和 `reference` 都为 `verified`，后者还要求 `model` 为 `verified`。**第 6–9 版的两种严格检查均应返回非零**，即使第 8 版的参考图已经通过。
