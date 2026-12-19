# OpenPocket · iPhone 独立开发版

## 直接安装

标准版最低 iOS 17，包名 `ai.openpocket.mobile`。开发签名只覆盖签名团队描述文件登记的设备，不能把 IPA 当作任意 iPhone 通用下载链接。App 运行时不要求连接电脑、越狱、VPN、配对文件或额外输入法。通过 Xcode 在授权设备上安装需要启用开发者模式。不要把含签名和设备描述文件的产物公开发布。

已配对的开发 Mac 可以用 Xcode → Window → Devices and Simulators → 选中正确设备 → Installed Apps 下的 +，选择签名的 `Payload/OpenPocket.app`。或在仓库根目录先查看设备列表，明确选择自己的设备后安装：

```sh
xcrun devicectl list devices
xcrun devicectl device install app --device '<已授权设备标识>' output/mobile/ios/Payload/OpenPocket.app
```

不使用外部安装服务。更新同包前确认是同一团队签名、没有待保存输入。签名过期或换新设备须用自己的开发团队重签。安装之后可以断开数据线。在设置页打开「本机自检」，检查 9 项结果；自检用临时合成数据，不读用户的笔记，不调用外部模型。

开发者也可在已授权、解锁且无未保存输入的设备上单独检查已安装的 build 2 及以上版本。先用 `xcrun devicectl list devices` 人工核对目标，再运行 `node ios/check-installed.mjs --device '<CoreDevice Identifier UUID>'`。它只重启 OpenPocket 进入自检，按随机编号读取这个应用本次生成的 9 项结果，不会安装、配对或确认权限。结束后退出并正常打开 OpenPocket。对于名称以 `OpenPocket ` 或 `OpenPocket-` 开头的专用临时模拟器，可改用 `--simulator '<UUID>'`；模拟器的报告路径会随该设备清理而失效。真机与模拟器结果不可互相替代。

## 第一次运行

1. 输入 `记笔记 周五开会；添加待办 准备演示；计算 (12+3)*4；搜索 开会`，点运行。核对并批准两项写入，预期结果为 60 和搜索命中的笔记。口袋中可勾选待办；停止任务不会回滚已经批准的写入。
2. 「画面助手」手动选图后本机识别、查找文字并框选位置，选中识别行后核对并保存。不是全局截屏服务。图片和识别内容不会作为指令提交。
3. 「网页助手」运行离线公交示例：`输入 目的地 西湖；点击 查询；点击 直达车；检查 08:45`。逐步确认后核对结果。真实外部网页只支持用户确认的 HTTPS 正文查找、检查；不执行来源网页脚本，不自动点击或提交。
4. 「我的技能」可保存当前指令并导出为文本，在另一台设备核对后导入。技能只填入编辑框，不自动执行。分享前请检查个人信息。
5. 语音需要麦克风、语音识别许可和系统可用的普通话离线识别。识别后可编辑，需自行运行。不可用时使用文字输入。

## 系统与模型

- `5分钟后提醒我 喝水` / `计时 30秒` 安排本地通知，不写系统时钟。拒绝通知权限或专注模式可能影响提醒。
- `在地图搜索 上海博物馆`、`导航到 上海博物馆` 交给 Apple 地图。 `新建日程 2027-05-20 14:00 讨论方案` 打开系统日程草稿，请本人决定保存或取消。需要离开应用的动作只允许在最后一步。
- `运行快捷指令 晚安` 或 `运行快捷指令 生成卡片 | 今天的会议` 仅调用已存在的同名快捷指令。请先检查快捷指令内容、网络和权限，交接不等于对方成功完成。分隔符为左右带空格的竖线。
- 在快捷指令中搜索 OpenPocket，可加入本地计算、准备任务，以及 iOS 18+ 的图片文字识别。准备任务仅导入草稿；从快捷指令传入的图片只返回识别文本，后续流程由用户管理。
- `复制算式 7乘以8` 在确认后写入限时本机剪贴板，请在计算器中手动粘贴。仅用本地算术不操作系统计算器。
- 本地指令优先。支持 Apple 智能的 iOS 26+ 设备可以开启「本机智能规划」。模型不可用时不会擅自切到线上。未开本机智能时可选填兼容 chat completions 的 HTTPS 服务地址、模型名和密钥。配置存放在本机钥匙串。只有无法在本地处理的单句且本人再次同意，才交给服务；网络或模型可能收费。不发送工作区、设备界面或历史。模型不能创建系统动作，只能建议笔记、待办、搜索、计算或回复，写入另行确认。

## 自行构建与复验

标准版使用 Xcode 26.6 已构建。以下命令假设在仓库根目录；若系统默认开发工具指向独立 CommandLineTools，请仅为当前命令指定 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。不需要安装 npm 包或下载 Swift 依赖。

```sh
bash ios/test-core.sh
bash ios/package-device.sh '<自己的开发团队ID>' output/mobile/ios-new
```

打包脚本需要已有开发证书和描述文件，不自动注册新设备、变更开发者账户或发布。它复核 .app 和 IPA 中重新解包的签名、标识、架构、快捷指令元数据及文件内容。输出目录必须是新目录。

UI 测试只应在专用临时模拟器上运行；会安装应用及测试运行器。示例：

```sh
xcodebuild -project ios/OpenPocket/OpenPocket.xcodeproj -scheme OpenPocket \
  -derivedDataPath ios/OpenPocket/.build/DerivedData -configuration Debug \
  -destination 'platform=iOS Simulator,id=<专用测试模拟器UUID>' \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES -parallel-testing-enabled NO test
```

独立 WebKit 回归：另用名称以 `OpenPocket-Browser-QA-` 开头的一次性模拟器执行 `bash ios/BrowserTests/run-browser-tests.sh <UUID>`，测试包会使用与正式应用相同的标识。不要用真实手机替代这个测试目标。

标准版不包含任意跨应用点按、后台读屏或自动输入。另见 [iOS 27 开发者验证](DeviceLab/README.md)：独立构建，需额外签名、系统授权和本人配对，绝不能把标准版验收当作其验收。
