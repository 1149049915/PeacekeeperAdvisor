# Peacekeeper Advisor — iOS 15.5 原型源码 v0.2

目标设备：iPhone 13 Pro Max / iOS 15.5。当前交付物是 Xcode 源码工程，不是 IPA/TIPA。

## 本版本包含
- SwiftUI 主 App 与 ReplayKit Broadcast Upload Extension 两个 target。
- 通过 `RPSystemBroadcastPickerView` 由用户主动启动系统屏幕广播。
- 扩展接收 ReplayKit 视频帧，约每 0.5 秒尝试一次 Vision OCR。
- OCR 文本、帧计数、状态和保守提示通过 App Group UserDefaults 共享。
- 初步从 OCR 文本中尝试提取“剩余/存活人数”及安全区相关文字。
- 没有游戏内存读取、协议分析、自动触控、客户端修改或反作弊绕过。

## 重要限制
- HUD 数字提取是通用正则启发式，尚未用和平精英真实截图校准，可能误识别。
- 当前没有小地图像素级安全区识别、敌人识别、路线规划或可靠语音播报。
- 主 App 只在前台轮询共享数据；切到游戏后不会显示自定义悬浮窗。
- ReplayKit 扩展在游戏期间能否持续运行、App Group 是否正常、实际帧率/发热/耗电，均需真机验证。
- 当前容器是 Linux，没有 Xcode、iOS SDK、Apple codesign 工具或 Apple Developer provisioning，因此未编译、未签名、未生成 IPA/TIPA。

## macOS 构建前需要配置
1. 使用支持 iOS 15.5 deployment target 的 Xcode 打开 `PeacekeeperAdvisor.xcodeproj`。
2. 将主 App Bundle ID 和扩展 Bundle ID 改成你有权使用的唯一标识。
3. 将两个 target 的 App Group entitlement 改为同一个、已配置且可用的 App Group ID；同时修改 `App.swift` 与 `SampleHandler.swift` 中的 suiteName。
4. 在主 App target 的 `BroadcastPicker.preferredExtension` 中同步修改扩展 Bundle ID。
5. 为两个 target 配置签名团队及对应 provisioning/entitlements。仅修改 bundle ID 不会自动创建 App Group 权限。
6. 编译安装到 iOS 15.5 真机，验证广播按钮是否能列出扩展、扩展是否收到帧、主 App 是否读到共享结果。

## 构建 IPA 的示例命令
完成签名配置后，在 macOS/Xcode 环境执行（将 scheme、team 和路径替换为实际值）：

```bash
xcodebuild -project PeacekeeperAdvisor.xcodeproj \
  -scheme PeacekeeperAdvisor -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/PeacekeeperAdvisor.xcarchive archive

xcodebuild -exportArchive \
  -archivePath build/PeacekeeperAdvisor.xcarchive \
  -exportPath build/export \
  -exportOptionsPlist ExportOptions.plist
```

`ExportOptions.plist` 必须按实际签名/导出方式配置。TrollStore 分发也必须先获得正确构建的 app bundle；不能仅把任意 zip 改名为 `.tipa`。

## 验收清单
- [ ] 主 App 安装并启动
- [ ] 系统广播菜单显示“苟分参谋”扩展
- [ ] 启动广播后扩展收到 video sample buffers
- [ ] App Group 数据可被主 App 读取
- [ ] 在真实游戏画面下 OCR 结果可复核
- [ ] 连续运行 20 分钟无扩展崩溃/明显过热
- [ ] 停止广播后状态正确更新

以上项目在完成真机测试前均不得标记为通过。
