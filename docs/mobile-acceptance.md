# OpenPocket mobile · 内部候选包验收

2026-12-19，开发基线 `80ad444`。两个基础版达到内部试装条件，**不等同于双端真机闭环、全量桌面能力迁移或上架验收**。安装及共同测试用例见 [移动端说明](mobile.md)。本地签名产物、设备记录和截图位于 `output/mobile/`，不进 Git。

| 范围 | 已留证 | 仍需独立确认 |
|---|---|---|
| Android 登录更新候选包 `af14ac5`，0.3.1 (6) | 禁网构建、签名 v3 和 ZIP 对齐检查通过；API lint 无问题；核心 154、目标解析 541、逐步核对 247 个断言和技能测试通过。编译类变化限于 ChatAuth、ChatLogin 及其内部类 | **未安装到设备**；授权码失效处理、真实登录、模型推理、跨应用控制均待实测 |
| Android 顶层交付包，0.3.0 (5) | **Pixel 10 Pro / Android 16 真机**：本机规则启动一次，Google 计算器 `36+28=` 共 6 步，读回最终结果 64，无逐步审批、无云端请求；安装文件与交付包哈希一致 | 真实账户登录、在线推理、语音、独立 Lab 自动任务、断开 USB 后复测 |
| Android 历史版 `4e8fecf`，0.2.1 (4) | **Pixel 10 Pro / Android 16 真机**：Google 系统计算器 9.3 响应四次本机无障碍控件点按，7 + 8 = 15；另一个独立 UID 测试包输入、点按、检查三步，取消零步，协议与离线传输 10/10。154 项核心断言、技能验证、API lint、v3 验签及设备包哈希一致 | 其他系统、厂商限制和第三方交接，语音、真实模型推理，断开 USB 后独立复测 |
| Android 历史版 `2ca6d70`，0.2.0 (3) | **Android 14 模拟器跨应用通过**：独立 UID 的 Pocket Lab 中输入、点按、检查、滚动；9 组 UI 回归、首屏和拒绝授权、136 项核心断言、技能测试、10 组离线模型请求、v3 验签及安装包哈希一致 | 不能将旧版模拟器覆盖计入新包真机实测 |
| iPhone 标准应用源码 `1a56e1c`，0.2.3 (2) | **iPhone 16 Pro / iOS 27.4 真机**已安装最终签名包、回读版本、冷启动自检 9/9、正常启动；Xcode 26.6 / iOS 26.5 模拟器 10 项 XCUITest 同批通过，0 跳过；9 项自检和 13 项 WebKit 检查通过；开发签名、IPA 解包比对通过 | 控制版另列；真机语音、端侧/云端模型与系统交接尚未验证 |
| iOS 27 单包控制版 `5d666a6`，0.3.0 (3) | Xcode 26.6 / SDK 26.5 适配构建，真实 ARM64 主程序、DeviceHub 原生输入与画面桥接、内嵌 Packet Tunnel；61 个运行时测试方法（参数展开 86 例），另合成图 70 组通过、20 组因中间读数不可靠在输入前禁用，22 项 cell-use 基础测试，55 项 Rust 库测试和 3 项头文件检查 | 团队持有人处理新版开发协议、主程序和扩展描述文件与签名、安装、本人配对和 VPN 同意、系统计算器实测。未使用 Xcode 27 原始清单编译，iOS 27.4 的真实系统接口未验证 |
| 桌面衔接 | TypeScript 构建与检查、58 项相关 Node 测试、10 组双端规划对照；从显式移动元数据导出模板 | 不自动迁移插件、脚本或个人配置 |

Android 系统计算器和独立测试包分开验证；后者使用另一个进程的无网络夹具；真实控件执行和模型协议的离线响应分开测试。Android 16（API 36.1）临时模拟器按本地镜像修正 AVD 目标后启用硬件加速：旧版 0.2.0 (3) 通过冷启动、四步本地任务、拒绝与启用无障碍、独立 UID 的三步操作和批准前停止；不是 Android 14 的九组全量复跑。记录：`output/mobile/android/Build3/Api36Acceptance/README.md`。最低 Android 11 的四类 API 静态检查通过，未在 Android 11 设备运行。iOS 的网页输入和点击仅针对内置测试页；截图识别使用合成图，外部页面用静态 HTML 测试。iOS 另有 60 项真实会话与离线模型联合断言。两端未使用真实付费 API，未上传用户图像。

### 标准版真机复核

Pixel 真机由本人开启无障碍。第 5 版在 OpenPocket 输入 `36＋28`，点一次「自动执行」。前台包为 `com.google.android.calculator`，由应用内 `TaskService` 操作目标控件，结果从 `result_final` 复核，不取 `result_preview`。手机端报告已核对 64、已执行 6 步。原始记录：`output/mobile/android/Acceptance/pixel-10-pro.json`。另一次 `7+8=15` 经逐步批准共 4 步，属于第 4 版，历史记录位于 `output/mobile/android/Build4/Acceptance/`。

Android 两份验收对象不能混用。第 5 版 `output/mobile/OpenPocket-Android.apk` 的 SHA-256 是 `c54eaf4862f2cc737fe8e65f4091e08729b774e3ed9917b805c9da9a649d3eb0`。第 6 版 `output/mobile/android/Build6/OpenPocket-Android.apk` 的 SHA-256 是 `99d5a7be568cc660056a70dc963c1db8fad3ee61bf38b2f1eda9e9c4f6e4dc9d`。两份 APK 证书相同，各自内嵌 DEX 与对应的编译产物一致。第 6 版包含更新的登录源码及 `InvalidGrant` 处理，但不能以此证明登录可用；两版都未完成真实账户或模型推理验收。细节见 `output/mobile/android/Build6/README.md`。

2026-12-19 13:23（上海），安装交付目录中的 `ios/Payload/OpenPocket.app`，在已配对测试机上按准确包名 `ai.openpocket.mobile` 查询，返回 0.2.3 (2)。使用 `node ios/check-installed.mjs --device '<CoreDevice UUID>'` 启动专用入口，用本次随机编号从 OpenPocket 自身缓存中取回九项合成用例结果，随后正常启动应用。原始回执保存在本机 `output/mobile/ios/Acceptance/iphone-27.4-self-test.json`。不读取个人记录，不使用 VPN、其他 App、真实模型或云端账户。这个结果不覆盖单独的 DeviceLab 实验目标。

### iOS 27.4 复验：单包控制未通过

16:49（上海）电脑端设备支持更新后，已确认开发者磁盘服务、同标识签名安装和启动正常。现在安装的是 [0.2.4 (6) 诊断构建](../ios/DeviceLab/OnPhone/README.md)，不是控制版。系统模型报告 `deviceNotEligible`，没有推理。随机目标 30 的两组图源在第一帧都没有识别出完整键盘，参考图八种变体仍缺数字；策略拒绝发送动作。运行 `node ios/DeviceLab/OnPhone/verify.mjs output/mobile/ios-probe/Acceptance --require-ready` 返回非零。未观察或操作系统计算器。

单包 0.3.0 (3) 追加了中英文两位数输入和复核目标（`be7a47f`、`6e906ae`），离线编译产物在 `output/mobile/ios-control-unsigned-latest/`。Xcode 为两个目标请求开发描述文件都返回 `PLA Update available`；现有通配描述文件不含 Network Extensions。处理团队协议本身不能证明网络扩展用途获准、真机识别成功或能够自主操作系统。

## 快速追踪

- Android：`a88fc26` 目标绑定和审批；`94200e4` 字段核对；`e0d9c23` 模型逐轮确认；`f2f645a` 硬截止和翻页；`34ccf2b` 算式；`dde263e` 重建提示；`678fa7b` 旧版模拟器回归；`2544a55` 跨应用优先；`76e67c4` 离线客户端；`111db69` 新版回归；`5091d23` 可选离线 API 检查；`afe01f5` 排除结果预览；`b101fc9` 系统计算器入口；`ebe29f3` 模型接口；`4e8fecf` Google 计算器显示区只读与历史剪枝；`c98e757` 真机回执复核。
- iOS：`3974cdb` 任务状态机；`82a7f0a` 截图；`abf340b` 端侧模型；`ab25ac6` 端内网页；`73bc690` 修复取消闪退；`c729c06` UI 自动化；`4ca4ce4` 签名打包；`9667ee0` 提醒正文；`c03d087` 后台中断；`dd7602a` 冷启动检查；`885e845` 损坏保护。
- iOS 实验：`7b5f289` 条件编译入口；`1c5e012` 计算器策略与负例；`47d0ae8` / `20d7cea` 生命周期和停止；`4a39158` 识别与调度联合测试。`6cbd8b6` 原生兼容构建；`ee00436` 键盘同排识别；`8dff252` 合成画面到两次原生点按命令和终止，输入接收端为内存测试替身。`991c1e6` 选择数字与分列识别；`1cbb2e0` 画面变化取消；`4aa9e5a` 硬截止；`fb8b59d` 合成画面联测；`5d666a6` 可选目标扫描。此代码未进入标准版 IPA。
- 公共接口：`a16de99` / `4834461` CLI 技能导出；`9952301` / `35653a4` 双端规划验证；`074524c` 离线验包。完整记录：`git log --reverse --oneline 80ad444..HEAD`。

## 无设备复验

在已装好工程依赖的开发 Mac 上运行；下列命令不安装软件、不操作设备：

```sh
npm run check
npm run build
node --test --test-concurrency=2 test/actions.test.mjs test/mobile-template.test.mjs test/skills-loader.test.mjs test/skills-loader-strict-mode.test.mjs test/auto-skill-refiner.test.mjs test/cli-skills.test.mjs test/cli-skills-validate.test.mjs test/skills-spec-validator.test.mjs test/config-skills-spec-mode.test.mjs test/prompts.test.mjs test/workspace-templates.test.mjs test/workspace.test.mjs
bash android/standalone/test-core.sh
bash android/standalone/test-skills.sh
bash android/standalone/test-goal.sh
bash android/standalone/test-autocheck.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/test-core.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer node scripts/test-mobile-plans.mjs
bash scripts/verify-mobile.sh
```

最后一步要求本地原始交付目录，重新构建时请用新的文件夹并重新验收再更新哈希。实际设备测试不可复用模拟器专用的 UI 脚本。
