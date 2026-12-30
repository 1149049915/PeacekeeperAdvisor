# Windows 10 免费云端构建指南（TrollStore）

目标：通过 GitHub Actions 的 macOS runner 编译 iOS 15.5 原型，并导出 unsigned IPA 与同内容的 TIPA 文件。无需付费 Apple Developer Program，也无需在 Windows 安装 Xcode。

## 重要隐私说明

最省钱的路径是把源码放在 **Public GitHub repository**。GitHub 官方说明：标准 macOS runner 在公开仓库免费且不限量。公开仓库意味着源代码对所有人可见；当前源码不应包含 Apple ID 密码、个人令牌、私钥或其他秘密。不要把任何账号密码或证书放进仓库。

如果必须使用 Private repository，GitHub Free 有每月 Actions 配额，但 macOS runner 消耗额度比 Linux 快得多；超额可能收费。必须先在 GitHub Billing 中将 Actions spending limit 设为 0，或确保不会超额。完全免费且避免意外账单时，优先公开仓库。

## 步骤

1. 在 Windows 浏览器登录 GitHub，创建一个新的 **Public** repository，例如 `PeacekeeperAdvisor`。不要勾选自动生成 README、License 或 .gitignore（避免首次推送冲突）。
2. 解压源码 ZIP，把 `PeacekeeperAdvisor` 文件夹里的全部内容（包括隐藏的 `.github` 文件夹）上传到仓库根目录。可用 GitHub 网页的 Add file → Upload files；如果网页不显示隐藏目录，使用 GitHub Desktop 或 Git 命令上传。
3. 确认仓库根目录能看到：`PeacekeeperAdvisor.xcodeproj`、`PeacekeeperAdvisor/`、`BroadcastExtension/`、`.github/workflows/build-trollstore.yml`。
4. 打开仓库 Actions 页面。如果出现启用 Actions 的提示，选择允许该仓库运行 Actions。
5. 左侧选择 **Build PeacekeeperAdvisor for TrollStore**，点击 **Run workflow**，再点绿色的 Run workflow。
6. 等待任务完成。若成功，打开本次运行页面底部的 Artifacts，下载 `PeacekeeperAdvisor-iOS15-TrollStore`，解压后应包含：
   - `PeacekeeperAdvisor-unsigned.ipa`
   - `PeacekeeperAdvisor.tipa`
   - `xcodebuild.log`
7. 把 IPA 或 TIPA 传到 iPhone 的“文件”App。打开 TrollStore → Apps → `+` → Install IPA File，选择文件安装。

## 构建方式和边界

- GitHub Actions 的 macOS 15 runner 提供 Xcode，工作流执行 `xcodebuild`，不使用付费签名证书。
- 编译后用 `ldid` 将项目中的 App Group entitlement 写入主 App 与 ReplayKit 扩展可执行文件，再打包为 IPA；TIPA 是相同包内容的 TrollStore 文件扩展名。
- 工作流会检查 ZIP 结构以及 ReplayKit 扩展是否被嵌入，但这不等于 iPhone 真机已安装或广播功能已验证。
- 普通 Apple ID 不参与这条 TrollStore 安装路径；无需 Apple Developer Program 会员。
- 如果构建失败，把 `xcodebuild.log` 下载后发给开发者即可，不需要自行猜错因。

## 当前工程已知限制

当前代码仍是第一阶段原型：通用 OCR 和启发式文字提示，尚无经真实游戏截图校准的 HUD 识别、安全区像素识别、可靠语音播报或真机长时间稳定性验证。构建成功不代表这些功能已完成。
