# iPhone 真机对照测试 · 由 Mac 驱动

**这不是 OpenPocket 单包自主控制的验收。** 在 Xcode 26.6、iPhone 16 Pro / iOS 27.4、已装控制版 0.3.1 (9) 上，[两项 XCUITest](Sources/PocketCheck.swift) 分开执行并通过，成功记录均为 0 个附件：

- `testOfflineSelector`：在 OpenPocket 选择「离线诊断」，确认目标选择界面出现。未配对、未启用 VPN。
- `testAppleCalculator`：由测试 Runner 激活苹果计算器，核对显示 0、AC 可用和十个数字键，随机选择 20–59 中的两位数。此次无障碍（AX）读回 **0 → 2 → 25**。没有点 AC、读取历史或用模型识图。前 3 次因未识别 AC 或数字键，在输入前停止。修正后按不同 AX 元素类型查询显示区，按标签或标识、位置和唯一性找键，不盲点坐标。

第 10 版另跑 `testEmptyVaultPreflight`：首次检查按钮在可见区外，未点按；增加在离线页内滚动后通过，报告 0 个附件。测试只点「检查本机配对」，确认出现两个配对入口且没有隧道入口；不读取钥匙串内容、不点击配对。结束后已卸载临时运行器并确认第 10 版仍安装。

## 复验前审查

1. 仅在本人明确授权的测试机上，用现有团队签名并临时安装独立的 `ai.openpocket.mobile.uitests.xctrunner`。如需新增描述文件须确认授权。目标只允许已安装的 `ai.openpocket.mobile` 和 `com.apple.calculator`。保持解锁、竖屏；本人先将计算器切至基础模式、清零并关闭历史。不得自动处理配对码、系统权限或其他弹窗。
2. 用已安装的 XcodeGen 根据 [Project.yml](Project.yml) 在独立工作目录生成工程；指定授权团队、真机和独立 DerivedData，用 Xcode 26.6 对 `PocketCheck` 方案执行 `build-for-testing`（Debug、iphoneos）。核对签名、目标及依赖，避免用标准版覆盖已装控制版。
3. 在本目录执行 `node prepare-run.mjs <原始.xctestrun> <同目录新文件.xctestrun>`，两个参数均指向构建产物目录。[脚本](prepare-run.mjs) 只接受指定的独立 Runner 清单（格式 1），不安装、不执行。复查新清单：系统和用户附件均为 `keepNever`，关闭本地化截图及并行执行；仅选择截图格式不能关闭采集。禁止主动截图、录屏、导出元素树或发送画面。
4. 只用**新清单**运行 `xcodebuild test-without-building`，指定 `-xctestrun`、获准的 `-destination`、`-collect-test-diagnostics never`，每次只选一个 `-only-testing:PocketCheck/PocketCheck/<方法名>`。现场监督，遇弹窗或读数不符即停止，不自动重试。只核对通过数、附件数及 `POCKET_CHECK:` 标记，不分享原始日志、结果包、签名或设备标识。

这三项测试彼此独立。要验证手机自行控制，请按[控制版步骤](../README.md)断开电脑后另测，不能把 Runner 的点按算作 OpenPocket 的输入回执。
