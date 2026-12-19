# macOS 端原生适配器离线验证

使用 Apple Silicon、macOS 26、Xcode 26.6，准备已审阅的本地 CellUse
`e2e9b7aab1d84741396a11d5ec0a1c218f222e8c` 和由 `Compat/prepare.mjs`
生成、含 `Sources/PhoneProbeRouting` 的 PocketNative。用现有构建目录替换
下面的 `arm64.EXAMPLE`；测试不生成、修改或下载依赖。

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
CELL_USE_ROOT="$PWD/ios/DeviceLab/.build/cell-use" \
bash ios/DeviceLab/RuntimeTests/test-runtime.sh ios/DeviceLab/.build/arm64.EXAMPLE/PocketNative
```

脚本直接用 swiftc 编译 macOS 测试进程，不执行包清单。编译和测试都禁止联网，
只允许写临时构建目录；退出时自动清理。只跑合成输入，不编译设备控制器、
DeviceHubLive 或隧道扩展，不配对、不访问凭据、不请求用户授权。

- 上游测试：CellUseRuntimeTests 2 项、PhoneProbeCoreTests 47 项、
  PhoneProbeRoutingTests 7 项。路由检测与传输均由测试提供内存实现。
- 联合测试：真实 `DeviceSession` 帧流 → `CellUseRuntime` →
  OpenPocket 的 `CalculatorAgent` 和 Vision OCR → 原生 `DeviceCommand`。
  按原始等待时间和连续帧数门槛，向每种合成读数送入两个新时间戳。
  目标 77、78、80、70、42：按像素核对两次点按，且最终读数正确才成功。
  另验初始读数错误时无输入、中间或最终读数不符时停止、
  回执不确定时只尝试释放输入而不重试。通过正式的 `CalculatorFeed`
  在决策中送入同尺寸的独立帧：内容稳定时通过，读数改变时零输入取消。

- 视频与视觉：`LiveFrameGate` 拒绝错会话、超龄、乱序、回退静态图；视觉任务用模拟回复验证 9−4 的 4 次操作和 5 个读数，决策期间换画面会取消。`LiveCodecTests.swift` 单独用 VideoToolbox 将 1080 × 2340 测试帧编码为 HEVC，再经 DeviceHub 解码器、实时帧检查、PNG、布局与坐标筛选；要求系统提供 HEVC 编解码器，缺少时测试失败。

预期 Swift Testing 报告 64 个测试方法全部通过。
这是内存会话测试，不能证明系统授权、真实屏幕识别、后台运行或真机输入已成功。
