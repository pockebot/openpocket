# OpenPocket mobile · 内部候选包验收

2026-12-19，开发基线 `80ad444`。两个基础版达到内部试装条件，**不等同于双端真机闭环、全量桌面能力迁移或上架验收**。安装及共同测试用例见 [移动端说明](mobile.md)。本地签名产物、设备记录和截图位于 `output/mobile/`，不进 Git。

| 范围 | 已留证 | 仍需独立确认 |
|---|---|---|
| Android 应用源码 `8bf820e` | 106 个核心断言、技能验证、API 34 arm64 user 镜像 8 组 UI 回归；APK v3 验签、对齐与已安装哈希一致 | Android 真机与厂商限制，语音、真实云模型和第三方交接 |
| iPhone 标准应用源码 `3cfec89` | Xcode 26.6 / iOS 26.5 模拟器 9 项 XCUITest 同批通过，0 跳过；9 项自检和 13 项 WebKit 检查通过；开发签名、IPA 解包比对通过 | iPhone 16 Pro 中间版已装，因锁屏未启动。最终包重装、自检、语音、真实端侧/云端模型与系统交接尚未验证 |
| iOS 27 实验目标 | 独立 App + Packet Tunnel 结构无签名构建，22 项 cell-use 基础测试，离线合成画面 OCR 策略和拒绝路径；接口替身类型检查 | 完整 Xcode 27 编译、团队新版开发协议、双目标签名、本人配对和 VPN 同意、计算器真机验证 |
| 桌面衔接 | TypeScript 构建与检查、30 项相关 Node 测试；从显式移动元数据导出模板 | 不自动迁移插件、脚本或个人配置 |

Android 独立应用验证用另一个进程的无网络测试夹具；真实控件执行和模型协议的离线响应分开测试。Android API 36 软件仿真未稳定，未计入通过。iOS 的网页输入和点击仅针对内置测试页；截图识别使用合成图，外部页面用静态 HTML 测试。两端未使用真实付费 API，未上传用户图像。

## 快速追踪

- Android：`a88fc26` 目标绑定和审批；`94200e4` 字段核对；`e0d9c23` 模型逐轮确认；`304bdd9` / `d401e6f` 模拟器回归。
- iOS：`3974cdb` 任务状态机；`82a7f0a` 截图；`abf340b` 端侧模型；`ab25ac6` 端内网页；`73bc690` 修复取消闪退；`c729c06` UI 自动化；`4ca4ce4` 签名打包。
- iOS 实验：`7b5f289` 条件编译入口；`1c5e012` 计算器策略与负例；`47d0ae8` / `20d7cea` 生命周期和停止。此代码未进入标准版 IPA。
- 公共接口：`a16de99` / `4834461` CLI 技能导出；`03a9415` 离线验包。完整记录：`git log --reverse --oneline 80ad444..HEAD`。

## 无设备复验

在已装好工程依赖的开发 Mac 上运行；下列命令不安装软件、不操作设备：

```sh
npm run check
npm run build
node --test test/actions.test.mjs test/mobile-template.test.mjs test/skills-loader.test.mjs test/skills-loader-strict-mode.test.mjs test/auto-skill-refiner.test.mjs
bash android/standalone/test-core.sh
bash android/standalone/test-skills.sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/test-core.sh
bash scripts/verify-mobile.sh
```

最后一步要求本地原始交付目录，重新构建时请用新的文件夹并重新验收再更新哈希。实际设备测试不可复用模拟器专用的 UI 脚本。
