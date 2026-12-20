# 手机上的 Skydive：谁看画面，谁执行动作

2026-12-19 · [移动端入口](mobile.md) · [分版本验收](mobile-acceptance.md) · [控制版签名和试机](../ios/DeviceLab/README.md)

**尚未证实 OpenPocket 脱离电脑后能在这台 iPhone 上自动点按。** 已签名并安装的 0.3.1 (10) 是一个受限实验：让 OpenPocket 看系统计算器，按用户说的目标逐键操作，最后单独看结果。它不是一套可操纵任意 App 的通用助手。此前的普通签名诊断版没有这条执行路径。 [Mac 辅助对照](../ios/DeviceLab/DeviceCheck/README.md)已实际驱动系统计算器输入并读回 25，不能替代本项验收。

## 不同实现的“实时”指什么

- [OpenAI 官方 Skydive](https://learn.chatgpt.com/docs/features/skydive) 描述的是电脑上的产品，语音模式同时接收屏幕实时视频和麦克风音频，并能在应用间操作。不能据此推断 iOS 上的第三方演示也在使用同一套接口或模型。
- [Poki](https://github.com/JosssphZhou/poki) 是可以审查的 iPhone 对照实现。固定代码快照中，[设备侧接口](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios-app/Poki/Runtime/InProcessWDA.swift#L364-L425)获取截图和界面信息，[Screen](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios/PokiCore/Sources/PokiCore/Screen.swift#L819-L837)并行观察，[Computer](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios/PokiCore/Sources/PokiCore/Computer.swift#L556-L575)用 OCR 补充信息，[聊天循环](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios-app/Poki/Chat/PiLoop.swift#L826-L830)及[语音动作](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios-app/Poki/Voice/FastVoiceActions.swift#L2009-L2044)能向模型提供图像和文本。实时交互不等于每一帧都上传。其[内置扩展工程](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios-app/project.yml#L1-L39)与[外部连接工程](https://github.com/JosssphZhou/poki/blob/ad04b16651b0cce10621ac7b92aae9b5c5be41e3/native/ios-app/project-external.yml#L1-L3)要区分；不能把一个变体的安装条件套到所有构建。
- OpenPocket 选择复用 [cell-use 固定版本](https://github.com/Raynan00/cell-use/tree/e2e9b7aab1d84741396a11d5ec0a1c218f222e8c) 的手机会话、动作运行器、输入适配和包内隧道，不需要用户另装 VPN App。隧道只负责连接；配对、画面、输入就绪和命令送达是分别验证的条件。Poki 在这里是架构参考，未引入它的执行服务。

## 本次实际接入的路径

1. **说一句话。** [首页](../ios/DeviceLab/Host/DeviceLabView.swift)默认打开视觉任务，支持打字或本机听写。例：“请帮我用系统计算器算一下二十七加上十二，并核对结果。”[任务解析器](../ios/DeviceLab/Visual/VisualGoal.swift)计算合法按键序列和期望读数。允许 1–99 两个正整数的一次四则运算、结果为 0–999 的整数，或输入并核对两位数。没有通用规划器；不会自行启动其他应用。
2. **接收视频。** [设备控制器](../ios/DeviceLab/Host/DeviceLabController.swift)在视觉模式走 `probeScreenshots: false` 的控制流。设备侧 HEVC 解码后，[实时帧筛选](../ios/DeviceLab/Host/LiveFrameGate.swift)忽略起始静态图，检查连接编号、帧序、时间、竖屏和尺寸。启动前的画面不送模型。用户须先准备好清零的系统计算器，授权本轮后切到它，进入后台 4 秒后才开始决策。
3. **发当前画面。** 每次决策只选一张合格帧。[图像预处理](../ios/DeviceLab/Visual/VisualFrame.swift)核对深色基础键盘布局，遮住顶部 20%，缩到最高 1280 像素，在内存编码为 JPEG。没有可证明身份的前台应用标识；遮挡不保证清除所有个人信息。限专用、无通知和无历史内容的测试环境。
4. **模型给出下一键。** [RealtimeVision](../ios/DeviceLab/Visual/RealtimeVision.swift)经一个 WebSocket 发独立的 `input_image` 和文字请求，[VisualAgent](../ios/DeviceLab/Visual/VisualAgent.swift)只接受一次操作。模型报告当前读数、键名和位置；手机逐项核对，不能指定任意动作。旧 OCR 不参与该路径。最多 6 次点按、7 次图像请求，按 API 用量计费，不能用当前实现消耗 ChatGPT 订阅额度。
5. **执行与验证。** [画面监视](../ios/DeviceLab/Host/CalculatorFeed.swift)在模型回答期间持续检查新帧；画面明显变化就取消。输入要经过原生会话，送达不明不重复。下一步还要求读数区域实际改变。最后一帧不附目标、期望答案及历史对话，单独请模型读结果，与本地算术核对。模型仍可能误读；必须以真机实际显示为准。

所选 [GPT-Realtime-2.1 的输入规格](https://developers.openai.com/api/docs/models/gpt-realtime-2.1)支持图像但不直接接收视频，故采用[实时会话的图像请求](https://developers.openai.com/api/docs/guides/realtime-conversations)。这与 [GPT-Live 的 WebRTC 视频轨道](https://developers.openai.com/api/docs/guides/voice-webrtc)不同：不是把屏幕和麦克风持续串流给云端。若以后采用连续媒体轨道，要重新确认会话授权、传输范围及停止行为，不能复用逐帧许可。

## 下一次真机实验，按哪一步算通过

- **签名**：团队持有人审阅协议并确认用途允许后，主 App 和 Packet Tunnel 扩展各自具备有效的权限、描述文件和同一设备授权。通过[签名预检](../ios/DeviceLab/Compat/profile-check.md)再装。普通签名版自检、签名成功或 VPN 连接都不算输入成功。
- **连接**：本人在专用设备确认配对、VPN 和本机连接。确认实时帧及输入均就绪。静止界面是否持续供帧、选中运算符后样式是否变化、后台时限和接口兼容性都要在 iOS 27.4 上验证。
- **任务**：得到针对 iOS 的图像发送及 API 用量许可后，现场换一条支持的任务。只操作系统计算器，用户不参与中间点按，电脑不代控。独立记录实际键序、最终显示、OpenPocket 读回与停止原因，不留截图、密钥或配对信息。任何一项缺失均不计通过。
- **停止**：另测切回、画面变化、过期和连接丢失；不能继续点按或自动重试。当前没有以上真机记录。[禁网测试](../ios/DeviceLab/RuntimeTests/README.md)覆盖编解码和内存接收端，不覆盖真机权限、真机输入或在线模型。
