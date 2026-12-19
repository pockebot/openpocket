# OpenPocket Mobile · 从源码到真机的版本沿革

[使用入口](mobile.md) · [验收表、包哈希与离线检查](mobile-acceptance.md)

这里记录的是截至 `3a6ab39` 的历史快照。后续 [0.3.1 (4) 的实时视频和模型控制实验](mobile-skydive.md)与早期 OCR 路径独立，尚未通过 iPhone 操作验收。

截至 2026-12-19 的 `3a6ab39`，**Android 第 5 版在 Pixel 上跑通了一次本机规则驱动的跨应用计算；iPhone 仅验证了标准版自检和诊断版的失败边界**。两端都没有真实账户推理后自主操作的验收。这里的“单 App”指手机只安装一个 OpenPocket 客户端，运行时由它自己规划、观察、执行和核对；系统计算器是被操作的目标。电脑负责构建或收取回执、独立 Lab 充当测试目标，都不能替代这一验证。

## 154 次提交做了什么

范围固定为 `80ad444..3a6ab39`（不含左端，含右端），共 154 次非合并提交、149 个变化文件，其中 Android 50 个、iOS 88 个。下表按 `git log --reverse` 顺序划分连续区间，末列是该阶段结束位置，**不是签名包的唯一源码标识**。

| 序号 | 里程碑与边界 | 末提交 |
|---|---|---|
| 1–51 | 两端原生本地规划与逐步确认；iOS 增加用户选图、系统交接、端内网页和模型选项，Android 增加目标窗口绑定、独立 Lab 和逐轮模型建议。桌面只导出文本模板。 | `ea8e259` |
| 52–68 | 独立的 iOS DeviceLab 目标增加签名检查、配对、画面与初版两次点按策略。补齐 Android 本地工作区、模板导出和双端验包。 | `68ed2ea` |
| 69–92 | Android 0.1.1 (2) 收紧审批时限和翻页；新增跨语言计划对照。iOS 标准版 0.2.3 (2) 用带运行编号的自检留证，九项均通过。 | `684da06` |
| 93–116 | Android 0.2.0 (3) 以跨应用入口为主，在模拟器验证独立 Lab。iOS 0.3.0 (3) 编入 ARM64 运行时与隧道，加入可选两位数、画面变化取消和超时；合成帧驱动内存接收端。 | `5d666a6` |
| 117–126 | Android 0.2.1 (4) 区分预览与最终结果、排除历史记录；Pixel 逐步批准固定的 `7+8`，独立 Lab 另测。 | `a35b109` |
| 127–143 | Android 0.3.0 (5) 新增受限目标、逐键读回、一次启动、可选登录及模型规划。Pixel 的 `36＋28` 走本机规则。iOS 控制版增加中英文两位数目标预览，仍未装机。 | `6e906ae` |
| 144–152 | Android 0.3.1 (6) 另存为离线候选；iOS 0.2.4 (6) 真机诊断对比两类合成图、Vision 变体与本机模型。验包开始区分“回执有效”和“能力通过”。 | `f892046` |
| 153–154 | `a5d66de` 增加同帧按行复核；`3a6ab39` 增加缺键图像拒绝测试。均晚于真机诊断，未上手机。 | `3a6ab39` |

只读复核这段历史，不要以移动中的 `HEAD` 代替右端：

```sh
git rev-list --count 80ad444..3a6ab39
git diff --shortstat 80ad444..3a6ab39
git log --reverse --oneline 80ad444..3a6ab39
git diff --name-only f7e1d91..af14ac5 -- android/standalone/src/main
```

## 沿执行路径找代码

- **桌面 → 两端**：[模板导出](../src/skills/mobile-template.ts) 只传名称和待核对的一行指令；[双端比对](../scripts/test-mobile-plans.mjs) 验证导入和本地规划的一致性，不执行手机动作。
- **Android 自动任务**：[MainActivity](../android/standalone/src/main/java/ai/openpocket/standalone/MainActivity.java) 先用 [GoalPlan](../android/standalone/src/main/java/ai/openpocket/standalone/GoalPlan.java) 限定算式或同签名 Lab 任务。可选 [CloudPlanner](../android/standalone/src/main/java/ai/openpocket/standalone/CloudPlanner.java) 只收本次目标文字，返回计划须与本机解析一致。[TaskService](../android/standalone/src/main/java/ai/openpocket/standalone/TaskService.java) 在目标窗口执行，[AutoCheck](../android/standalone/src/main/java/ai/openpocket/standalone/AutoCheck.java) 核对每一步。旧的 [ModelClient](../android/standalone/src/main/java/ai/openpocket/standalone/ModelClient.java) 是另一路逐轮预览，不是第 5 版实测路径。
- **iOS 标准版**：[TaskSession](../ios/OpenPocket/Sources/Tasks/TaskSession.swift) 管理计划、批准与取消。[系统交接](../ios/OpenPocket/Sources/Integrations/SystemActions.swift)、[用户提供图像](../ios/OpenPocket/Sources/Screen/ScreenReader.swift)、[端内网页](../ios/OpenPocket/Sources/Browser/BrowserSession.swift) 分别有独立的观察范围；“已转交”不等于目标应用已完成操作。
- **iOS 实验版**：[目标解析](../ios/DeviceLab/Policy/CalculatorGoal.swift) 只接受输入并核对两位数，不做加法。控制版由 [DeviceLabController](../ios/DeviceLab/Host/DeviceLabController.swift) 管理会话，[CalculatorFeed](../ios/DeviceLab/Host/CalculatorFeed.swift) 监测决策期变化，[CalculatorAgent](../ios/DeviceLab/Policy/CalculatorAgent.swift) 根据新帧决定单次动作或停止。诊断版的 [PolicyProbe](../ios/DeviceLab/OnPhone/PolicyProbe.swift) 只用合成帧调用策略，不含发送输入的通路。

## 下次单 App 验收从哪里接

**Android：先锁定 APK，再判断是否复现。** `f7e1d91` 与 `af14ac5` 之间，主程序目录只改了清单；`2605647` 的登录源码已含 `InvalidGrant`。归档第 5、6 版编译类有差异，不能把差异归因于版本提交，也不能保证检出第 5 版的版本提交即可还原历史包。复核用第 5 版哈希和 Pixel 回执，新包另记源码、哈希、签名和安装版本。下一轮在获准的测试机上断开电脑，使用本机规则、清空的 Google 计算器和新的合规算式，记录一次启动、逐键变化、`result_final`、步数以及停止用例。真实登录、在线推理另行授权验收，不能从离线协议测试推断。

**iOS：识别、签名、真实输入是三项独立检查。** 标准、诊断、控制构建都使用 `ai.openpocket.mobile`，安装同标识的构建会替换前版。两个未签名的控制版归档都标为 0.3.0 (3)，以目录和构建来源区分，不靠版本排序。计算器只开放 70 个两位数目标：十位不能为 1 或 6，因为合成测试中的中间读数不可靠。

1. **先验证新策略。** `a5d66de` 仅在上游报告键盘不完整、有漏字且无歧义时，才由 [CalculatorLabels](../ios/DeviceLab/Policy/CalculatorLabels.swift) 对**同一帧**分四行重读。须看到十个唯一数字键，再做独立标签、位置与读数复核；缺键不能按间距补点。`3a6ab39` 检查移除 7、3 或 0 的图像仍被拒绝。先复跑[本机策略测试](../ios/DeviceLab/Tests/test-calculator.sh)与[内存帧流联测](../ios/DeviceLab/RuntimeTests/README.md)。若获准重测 iPhone，给新诊断包独立构建号和回执目录，并同步调整[构建](../ios/DeviceLab/OnPhone/build.sh)与[校验](../ios/DeviceLab/OnPhone/verify.mjs)中的版本限制，保留第 6 版失败记录。看 `policy` 和 `reference` 的完整策略结果；`compareVision` / `diagnose` 直接读上游 OCR，不能据此断言新分支已运行。
2. **单独确认控制版的权限。** 依照 [DeviceLab 前置条件](../ios/DeviceLab/README.md) 先由团队核实条款与用途，确认主程序及 Packet Tunnel 扩展都有匹配的权限、描述文件与签名。当时的 `PLA Update available` 和通配描述文件缺少能力是独立问题。内含非公开桥接，构建成功不代表 Apple 支持该路径。
3. **仅在许可与前置条件齐备后验真机。** 本人确认替换、配对、局域网与本机 VPN；连接前选定目标，确认画面与输入就绪后批准一次测试。由本人切到已归零的系统计算器，电脑不代控。以 42 为例，须观察到两次独立点按、`0 → 4 → 42` 和应用内最终核对。画面匹配不能证明前台应用身份，错误、超时或结果不明即停止，不重试。记录构建、目标和结果，不保存个人画面。即使通过，也只证明这项两位数输入，不能当成模型规划或通用跨应用控制。
