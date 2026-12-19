# iOS 27 开发者验证 · 非标准版功能

这是受限的设备验证目标，不是已验证可分发的 IPA，也不提供全局操作服务。标准版不编译这里的源码、不含 VPN 权限。实验版与标准版同为 `ai.openpocket.mobile`，两者不能并排安装；测试前先确认设备、团队与替换范围。不要向测试设备以外分发。

## 边界

**当前 iPhone 16 Pro / iOS 27.4 未通过验收。** [同机离线诊断](OnPhone/README.md)发现 Vision 在完整键盘校验阶段漏识别，Mac 的合成图成功不能外推到 iPhone。真机与所有离线测试结果分别见[验收记录](../../docs/mobile-acceptance.md)。本次未进行真实跨应用输入。

前置条件不只是技术签名。请团队持有人先核实 [Apple 开发者许可协议第 26 页 G 节](https://developer.apple.com/support/downloads/terms/apple-developer-program/Apple-Developer-Program-License-Agreement-English.pdf#page=26) 对网络功能主用途及授权的限制。不能假定手机操作助手符合要求；仅在符合适用条款且获得所需权限时才继续配置及设备验证。

只对**本人拥有、以正常开发者流程配对并已授权**的 iPhone 使用。需要签署有效团队协议、开发描述文件、主 App 与 `ai.openpocket.mobile.tunnel` 扩展的 Packet Tunnel 签名能力、本机明确同意 VPN 和开发者配对。系统服务、设备配对与可用性均由 iOS 决定。不能以工具链、签名或本机网络连接成功推断已取得输入能力。不使用外来配对记录、不连其他手机、不提取凭据，测试结束后可在系统设置中移除本次新增的配置。

实验只实现一次系统计算器两位数输入。连接前选择目标，默认 77，可选十位为 2、3、4、5、7、8、9，个位 0–9。首位 1 和 6 的中间读数在合成测试中漏识别，故这 20 种目标在输入前即拒绝。控制器不接受外部脚本、坐标、远程命令或模型指令。授权后仅在短暂的后台时间内消费本次流，按完整数字键盘、界面文字、读数、尺寸和会话序号核对，最多点击两次检测出的数字键。每步都需新的画面，最终看到选定的两位数才报告已验证。识别期间新帧与参考帧明显不同时会停止；无法消除画面流的所有时间差。失去输入流、超时或切回立即停止；画面不入日志、不上传。**没有可信的前台 bundle ID**，画面匹配无法证明应用身份；不要在含个人内容、系统弹窗、敏感通知或有相似布局的页面上使用。仍需本人在计算器中核对。

## 单包控制版：已用 Xcode 26.6 编译，尚未真机验证

连接前也可选「用一句话设置目标」，例如「在系统计算器输入 42 并核对」或「Enter 42 in the system calculator and verify.」。仅解析明确输入且复核两位数的请求，必须先应用预览，不支持算式、通用模型规划或其他应用。编辑期间旧目标不能发起连接。

0.3.0 (3) 的主程序内包含真实 CellUseRuntime、画面接收、原生输入适配与控制器，扩展在同一包的 `PlugIns/PocketTunnel.appex`。兼容构建使用 iOS 26.5 SDK；**只在运行 iOS 27 及以上的设备显示「手机控制」首屏**。这条非上游构建路径不证明 iOS 27.4 上的开发者服务或私有接口兼容。安装过 0.2.3 (2) 的设备仍是标准版，升级系统不会改变已装的二进制。

本机固定依赖保留在 `ios/DeviceLab/.build/cell-use`（不进 Git）。需已有 Xcode 26.6、Node.js、XcodeGen、Python 3、Git、Rust stable 的 aarch64-apple-ios 目标及锁定的 Cargo 缓存。从仓库根目录执行：

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash ios/DeviceLab/Compat/build.sh unsigned
```

脚本校验已准备的上游源码和补丁，离线编译 ARM64 Rust 库，在全新目录生成独立 Swift 包，显式注入真实会话/钥匙串实现以替代依赖宏，适配类型化错误、内存所有权与路由闭包。只编译设备所需模块；不改系统 Xcode、上游清单、签名策略或现有 App。工作目录及 App 路径在输出中。每次保留约 0.9 GiB 的可复建目录，开始前至少保留 45 GiB 可用空间。多个构建模式会重新生成同名工程，请勿并发。未签名产物**不能安装**。

### 续接签名与验收

1. 由团队 Account Holder 在 [开发者账户](https://developer.apple.com/account/) 审阅处理新版协议。确认账号有权为这两个标识配置 Network Extension；主应用和内嵌扩展都需要匹配的开发描述文件及 Packet Tunnel 权限。不要提供密码、验证码或配对记录。
2. 用上面的命令将 `unsigned` 换成 `sign '<团队ID>'` 使用已有描述文件；**仅在团队授权更新描述文件时**改用 `provision '<团队ID>'`。后者会调用 Xcode 自动签名服务。两者均不安装 App。要求构建成功、两份签名和两份描述文件都通过 `Compat/verify.sh`；权限失败不能改装普通版或无签名版冒充通过。
3. 在已授权 iPhone 同意覆盖同标识标准版后，通过 Xcode 安装本次构建打印出的签名 App。检查开发者服务已准备好。本人确认本地 VPN、局域网及本机配对；无需外部 VPN App。不要接入其他控制器。启用本机 VPN 可能影响已有连接。
4. 保持手机解锁、竖屏，由你本人先准备好读数为零的系统计算器。在 OpenPocket「手机控制」连接前选定目标，例如 42，等待本机画面和输入就绪。确认一次性测试后立即切回计算器，保持画面干净，不再手动点击。只有观察到真实计算器从 0 到 4 再到 42（或选择的对应序列）、返回后显示核对成功，且执行期间无电脑代控，才记录本项通过。画面有误或结果不确定就停止；不要自动重试。

## 上游构建与结构检查

使用 [cell-use 0.1.0-alpha.2](https://github.com/Raynan00/cell-use/releases/tag/0.1.0-alpha.2)（`e2e9b7aab1d84741396a11d5ec0a1c218f222e8c`）；核对其固定的 [原生运行时](https://github.com/Raynan00/cell-use/blob/0.1.0-alpha.2/Docs/runtime-integration.md) 和 [本地隧道](https://github.com/Raynan00/cell-use/blob/0.1.0-alpha.2/Docs/embedded-tunnel.md)。组件分别提供 agent 接口、隧道、DeviceHub 会话；根 Swift 包单独使用并不能控制手机。随包保留其 Apache-2.0 LICENSE、NOTICE、第三方声明、DeviceHub 和 idevice MIT 许可证等。上游包含非公开媒体桥接，不能视作 Apple 支持的公开控制 API 或商店上架保证。

使用已授权准备好的干净源码目录、XcodeGen 和已安装工具。下列命令从仓库根目录运行，`CELL_USE_ROOT` 必须是对应版本的绝对路径。脚本不会自动注册团队或设备，不能替代 Apple 的授权步骤。

```sh
bash ios/DeviceLab/Tests/test-calculator.sh "$CELL_USE_ROOT"
bash ios/DeviceLab/build.sh check
bash ios/DeviceLab/build.sh signing '<开发团队ID>'
```

- 第一个命令把合成画面送入实际的 OCR、`CalculatorAgent` 和固定版本的 `PhoneActionRunner`，确认第三次观察才结束。送达回执是模拟的，测试中会分支验证回执失败、迟到、重复和超时后不重试。该命令禁止测试进程联网，不连接设备。追加 `--sweep` 可跑完全部 70 种可选目标的合成图三次识别和坐标比对，检查另 20 个在输入前被拒绝。完整运行时另见[离线联测](RuntimeTests/README.md)。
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
