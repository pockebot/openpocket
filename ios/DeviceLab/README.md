# iOS 27 开发者验证 · 非标准版功能

这是受限的设备验证目标，不是已验证可分发的 IPA，也不提供全局操作服务。标准版不编译这里的源码、不含 VPN 权限。实验版与标准版同为 `ai.openpocket.mobile`，两者不能并排安装；测试前先确认设备、团队与替换范围。不要向测试设备以外分发。

## 边界

**2026-12-20 · iPhone 16 Pro / iOS 27.4：控制版 0.3.1 (12) 已安装，应用自检 9/9。** 用户另行确认本机已配对。自检不检查配对、画面连接或输入。早期的[独立诊断版](OnPhone/README.md)使用合成图；详见[按构建号区分的验收记录](../../docs/mobile-acceptance.md)。

前置条件不只是技术签名。请团队持有人先核实 [Apple 开发者许可协议第 26 页 G 节](https://developer.apple.com/support/downloads/terms/apple-developer-program/Apple-Developer-Program-License-Agreement-English.pdf#page=26) 对网络功能主用途及授权的限制。不能假定手机操作助手符合要求；仅在符合适用条款且获得所需权限时才继续配置及设备验证。

只对**本人拥有、以正常开发者流程配对并已授权**的 iPhone 使用。需要签署有效团队协议、开发描述文件、主 App 与 `ai.openpocket.mobile.tunnel` 扩展的 Packet Tunnel 签名能力、本机明确同意 VPN 和开发者配对。系统服务、设备配对与可用性均由 iOS 决定。不能以工具链、签名或本机网络连接成功推断已取得输入能力。不使用外来配对记录、不连其他手机、不提取凭据，测试结束后可在系统设置中移除本次新增的配置。

**0.3.1 (12) 有两条路径**，均限受监督、干净的系统计算器测试环境。没有可信的前台应用标识；布局相似的页面可能通过，不能排除画面变化与输入之间的时间差。不要使用有个人资料、通知、弹窗或历史内容的设备。具体实现及证据：[手机端 Skydive 对照](../../docs/mobile-skydive.md)。

- 视觉模型：键入或在设备支持时本机听写任务。支持两位数输入和两个 1–99 整数的一次四则运算，答案限 0–999 的整数。手机消费实时解码的视频帧，排除启动静态图。授权后，每一步发送顶部遮挡的 JPEG 和文字到 OpenAI Realtime；最多 6 次单键操作、7 次观察（含最后的读回）。模型给出当前读数、下一键与位置；本机验证目标、位置与画面变化。最后一次不发预期答案。不是持续上传视频，不是任意 App 规划器。
- 离线诊断：使用本地 OCR，不上传画面。仅核对两位数字；首位 1 和 6 在合成测试中漏识别，对应 20 种目标会被拒绝，另外 70 种可选。该模式不能代替视觉模型验收。

模型模式需要单独的 API 使用许可、费用确认、本人输入当次密钥并同意发送画面，不使用 ChatGPT 套餐。遮挡顶部并不保证其他内容无敏感信息。手机端只发送有限的文字和图像，不向模型发送原始音视频。本轮未发起在线推理。

## 单包控制版：Xcode 26.6 兼容构建与开发签名

先选「离线诊断」，用选择器或「在系统计算器输入 42 并核对」设置本次目标。无需密钥，不上传画面。另行获准的「视觉模型」模式可试「帮我算一下二十四除以六并核对结果」。两种模式不互相降级。

0.3.1 (12) 的主程序内包含真实 CellUseRuntime、画面接收、原生输入适配与控制器，扩展在同一包的 `PlugIns/PocketTunnel.appex`。兼容构建使用 iOS 26.5 SDK；**只在运行 iOS 27 及以上的设备显示「手机控制」首屏**。这条非上游构建路径不证明 iOS 27.4 上的开发者服务或私有接口兼容。安装过 0.2.3 (2) 的设备仍是标准版，升级系统不会改变已装的二进制。

本机固定依赖保留在 `ios/DeviceLab/.build/cell-use`（不进 Git）。需已有 Xcode 26.6、Node.js、XcodeGen、Python 3、Git、Rust stable 的 aarch64-apple-ios 目标及锁定的 Cargo 缓存。从仓库根目录执行：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/DeviceLab/Compat/build.sh unsigned
```

脚本校验已准备的上游源码和补丁，离线编译 ARM64 Rust 库，在全新目录生成独立 Swift 包，显式注入真实会话/钥匙串实现以替代依赖宏，适配类型化错误、内存所有权与路由闭包。只编译设备所需模块；不改系统 Xcode、上游清单、签名策略或现有 App。工作目录及 App 路径在输出中。每次保留约 0.9 GiB 的可复建目录，开始前至少保留 45 GiB 可用空间。多个构建模式会重新生成同名工程，请勿并发。未签名产物**不能安装**。

### 续接签名与验收

1. 由团队 Account Holder 在 [开发者账户](https://developer.apple.com/account/) 审阅处理新版协议。确认账号有权为这两个标识配置 Network Extension；主应用和内嵌扩展都需要匹配的开发描述文件及 Packet Tunnel 权限。不要提供密码、验证码或配对记录。
2. 用上面的命令将 `unsigned` 换成 `sign '<团队ID>'` 使用已有描述文件；**仅在团队授权更新描述文件时**改用 `provision '<团队ID>'`。后者会调用 Xcode 自动签名服务。两者均不安装 App。要求构建成功、两份签名和两份描述文件都通过 `Compat/verify.sh`；权限失败不能改装普通版或无签名版冒充通过。
3. 在已授权 iPhone 同意覆盖同标识标准版后，通过 Xcode 安装本次构建打印出的签名 App。检查开发者服务已准备好。先连接 Wi-Fi，允许本机局域网访问；无需外部 VPN App。不要接入其他控制器。启用本机 VPN 可能影响已有连接。
4. 选定任务，点「检查本机配对」。已有唯一配对则跳至下一步。否则点「与本机配对」，等「已可发现」及「本机广播与监听端口一致」，再打开本机「设置 → 隐私与安全性 → 开发者模式」。只选本次完整的 `OpenPocket-XXXX`（DeviceHub 电脑协议配置），不要使用旧输入框。看清系统页标题，按下方两步判断，不要凭输入框的位数判断。
5. 仅在配对完成后启用本机隧道，核对系统提示。等待唯一配对与路由复核。确认无需电脑测试时拔下 USB，关闭桌面控制会话。
6. 保持解锁、竖屏，预先打开系统计算器的深色基础界面，确认显示 0、无历史面板。回到 OpenPocket，点「允许读取本应用画面并连接」，等待画面与输入就绪。视觉模式需另行同意画面传输及 API 用量。授权本次任务后立即切回计算器，保持画面干净，不再手动点击。确认真实计算器按顺序变化，最终读数与手机报告一致，且执行期间无电脑代控、无逐步批准，才算本次通过。回到 OpenPocket 会停止未完成任务。输入不确定不重试。

第 10 版的「用新身份对照配对一次」只适用于明确授权的离线诊断。两套独立钥匙串中只要任一已有待确认或已提交的配对，便不能发起对照。点击会再次查验并消耗本次机会；不删除、不覆盖原身份。已有唯一配对时续用对应记录，有冲突则停止。电脑端[真机对照测试](DeviceCheck/README.md)只验证了入口可用，没有自动点击配对。

### 设置出现输入框，App 却没有出码

1. **设备身份验证（可能出现）**：仅在本人手动打开的苹果系统「设置」明确要求 iPhone 密码时，由本人在该系统页确认身份。此时 App 可能仍显示「尚未收到系统请求」。OpenPocket 不收集解锁密码，不能在 App、聊天或配对码框中输入它。
2. **开发者配对码**：系统明确要求配对码后，才使用本次 OpenPocket 显示的码。没有横幅就切回 OpenPocket；仅在系统的配对码框输入。不要尝试旧码，不要发送数字、通知、截图或配对记录。如果标题不明确，或已完成第一步仍无新码，取消本轮，不重置设备或系统权限。

参考：[StikPair #9 当事人确认](https://github.com/StikDebug/StikPair/issues/9#issuecomment-5438282685)、[LL Pair 中文说明第 04 步](https://locationlab.net/ll-pair/support?lang=zh-Hans)、[WrapPin #49](https://github.com/suversal/WrapPin/issues/49#issuecomment-6919272333)。本次真机也由用户确认经历了上述两个独立提示。电脑通过 XCUITest 驱动的操作须另列，不算单包控制通过。

### 已配对，但建立画面会话后中断

第 10 版现场复现：已认证、进入开发者连接并收到服务目录，随后返回 `developer_image_incompatible` / `developer_readiness`，没有进入打开输入服务阶段。此时不能靠重复配对解决。第 11 版将连接阶段和标准化错误显示在界面，不输出底层错误载荷。

这台设备从 Xcode 26.6 的 `17F113` 换到 Xcode 27.3 的 `27C47` 后，保持已有配对和第 11 版安装，真机已收到输入就绪事件与多张连续的本地画面；用户确认就绪。开发镜像由 Apple 工具准备，App 不下载或替换它。

在已有 Apple 开发环境的 Mac 上，指定选用的 Xcode，并只读检查当前挂载的开发者镜像：

```sh
node ios/DeviceLab/Compat/check-ddi.mjs --device '<CoreDevice UUID>'
```

脚本使用 `--no-auto-mount-ddis`。返回 1 表示本次已知不符合要求的 `17F113` 或不可用，2 表示无法确认；返回 0 也只表示下一步需要真机复测。用兼容的 Apple Xcode 27 完成设备准备后再次核对。旧版 Xcode 和部分设备命令可能重新挂载旧镜像。不要卸载应用或删除已有配对。参见[同类故障](https://github.com/doronz88/pymobiledevice3/issues/2197#issuecomment-6828675398)、[cell-use 设备准备](https://github.com/Raynan00/cell-use/blob/0.1.0-alpha.2/Docs/setup.md)。

## 上游构建与结构检查

使用 [cell-use 0.1.0-alpha.2](https://github.com/Raynan00/cell-use/releases/tag/0.1.0-alpha.2)（`e2e9b7aab1d84741396a11d5ec0a1c218f222e8c`）；核对其固定的 [原生运行时](https://github.com/Raynan00/cell-use/blob/0.1.0-alpha.2/Docs/runtime-integration.md) 和 [本地隧道](https://github.com/Raynan00/cell-use/blob/0.1.0-alpha.2/Docs/embedded-tunnel.md)。组件分别提供 agent 接口、隧道、DeviceHub 会话；根 Swift 包单独使用并不能控制手机。随包保留其 Apache-2.0 LICENSE、NOTICE、第三方声明、DeviceHub 和 idevice MIT 许可证等。上游包含非公开媒体桥接，不能视作 Apple 支持的公开控制 API 或商店上架保证。

使用已授权准备好的干净源码目录、XcodeGen 和已安装工具。下列命令从仓库根目录运行，`CELL_USE_ROOT` 必须是对应版本的绝对路径。脚本不会自动注册团队或设备，不能替代 Apple 的授权步骤。

```sh
bash ios/DeviceLab/Tests/test-calculator.sh "$CELL_USE_ROOT"
bash ios/DeviceLab/build.sh check
bash ios/DeviceLab/build.sh signing '<开发团队ID>'
```

- 第一个命令把合成画面送入实际的 OCR、`CalculatorAgent` 和固定版本的 `PhoneActionRunner`，确认第三次观察才结束。送达回执是模拟的，测试中会分支验证回执失败、迟到、重复和超时后不重试。该命令禁止测试进程联网，不连接设备。追加 `--sweep` 可跑完全部 70 种可选目标的合成图三次识别和坐标比对，检查另 20 个在输入前被拒绝。完整运行时另见[离线联测](RuntimeTests/README.md)。
- 离线首帧回放：只使用本人授权、无个人信息且显示 0 的深色基础计算器 PNG。给第一个命令追加 `--live-step 42 < cleared.png`，不预先遮挡，按设备策略先验证状态栏和工具栏，再隔离图标。对照组 `--first-step 42 < cleared.png` 预先遮挡顶部 20%。两者均从标准输入读取；回放进程禁网、禁止写文件，不输出识别文字或画面，不向设备发送任何按键。首帧通过不等于后续点按和读回通过。
- `check` 只编译不签名的主应用和扩展结构；`signing` 检查两个目标是否能使用现有团队配置签名。两者不包含 iOS 27 输入运行时，**不要当成交付 App 安装**。
- 上游原始清单的构建需要 [Xcode 27](https://developer.apple.com/documentation/Xcode-Release-Notes/xcode-27-release-notes)、Swift 6.4、Rust 的 arm64 iOS 和 iOS Simulator 目标、Python 3、Git、ripgrep 和固定的原生依赖。预先审阅并批准依赖获取，保留足够磁盘，然后运行 `DEVELOPER_DIR=/Applications/Xcode-27.app/Contents/Developer bash ios/DeviceLab/build.sh native`。此命令会按上游清单取得依赖，先构建并验证 XCFramework，再生成工程。追加已有团队 ID 才签名。若 Xcode 要求审核 Swift 宏或新条款，必须由有权限的人完成，禁止跳过。
- Xcode 26 不能作为完整运行时的验收依据。自动化测试、类型检查与无签名构建成功均不等于真机验收。保留原版安装路径，未知状态不要自动重试输入。

## 本地底层接口复验（可选）

仅限已引入固定依赖、Rust 本机工具链和依赖缓存齐全的开发 Mac。先确保 `CELL_USE_ROOT` 指向上面的固定源码，DeviceHub 与 idevice 已按上游清单准备好。以下只在 macOS 上编译和运行离线库测试与 C 头文件约定检查，明确排除监听端口和连接真机的用例，不会生成 iOS XCFramework。若缺少缓存，应先取得安装许可。

```sh
RUSTC="$(rustup which rustc --toolchain stable)" \
  CARGO_TARGET_DIR="$CELL_USE_ROOT/.build/offline-rust" CARGO_PROFILE_TEST_DEBUG=0 CARGO_INCREMENTAL=0 \
  sandbox-exec -p '(version 1)(allow default)(deny network*)' \
  rustup run stable cargo test --locked --offline --jobs 3 \
  --manifest-path "$CELL_USE_ROOT/.build/devicehub/Rust/Cargo.toml" \
  --package device-hub-ffi --lib --test header_contract -- \
  --skip pairing_listener_is_dual_stack_and_reports_a_real_ephemeral_port \
  --skip live_ios_rsd_property_contract
```
