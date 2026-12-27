# 压影工坊 (CompressionStudio)

专为 **iOS 27** 打造的本地硬件级图片与影片压缩工具（灵感源自 HandBrake），采用原生 Swift 6、SwiftUI Liquid Glass 设计语言、VideoToolbox / AVFoundation 与 ImageIO 管线，零第三方二进制依赖，全程本地离线处理。

## 核心功能

### 影片压缩（HandBrake 式精细调控）
- **批量导入与预设**：支持从相册或“文件”一次导入多个影片（最多 20 个），提供极速分享 1080p、社交小体积 720p、画质优先 1080p60、4K 归档 (10-bit HEVC)、聊天发送 20MB。
- **编码与码率控制**：支持 `H.265 / HEVC`、`H.264 / AVC`、`HEVC 10-bit`，以及 **画质优先 / 固定码率 / 目标体积 (MB)** 三种码率控制模式。
- **容器与流媒体优化**：支持 `MP4`、`MOV`、`M4V`，默认开启网络快速启动 (`Fast Start / moov` 前置)。
- **分辨率与帧率**：支持保持原尺寸或限制 `4K / 1080p / 720p / 480p / 360p`（严格保持宽高比、不放大原片、偶数像素对齐），帧率支持原帧率或 `60 / 30 / 24 / 15 fps`。
- **高级参数与剪辑**：GOP 关键帧间隔、B-Frames 开关、AAC 音频重编码（64~320 kbps、声道、采样率）或静音、片头片尾区间裁剪（单选影片时）、元数据隐私清理，以及批量结果预览与一键导出到相册。

### 图片压缩（批量与画质分屏对比）
- **批量导入**：支持从系统相册一次选择最多 50 张图片或从“文件”导入。
- **预设与参数**：支持 `HEIC`、`JPEG`、`PNG (无损)` 输出格式，质量滑块、限制长边或按比例缩放。
- **隐私擦除**：支持保留全部、仅移除 GPS 位置、彻底清除 EXIF/TIFF/GPS 元数据。
- **分屏对比与批量导出到相册**：压缩完成后支持左右拖动滑杆实时对比原图与压缩图；支持开启“压缩完成后自动保存到相册”，或在结果页、队列页、历史页通过单次系统相册事务一键批量导出或勾选多选导出，以及批量分享。

### 后台队列与空间统计
- 顺序处理多个视频与图片压缩任务，支持实时进度查看、取消与失败重试。
- 自动统计累计节省空间、平均压缩率及历史输出管理。

## 项目结构

```text
CompressionStudio/
├── App/                 # 应用入口与 4 Tab 主框架
├── Models/              # 参数模型、预设、码率计算与格式化工具
├── Services/            # VideoCompressor, ImageCompressor, MediaInspector, QueueManager, HistoryStore
├── Views/               # Liquid Glass UI（影片 / 图片 / 队列 / 统计）
└── Resources/           # Info.plist 与 Assets.xcassets（含 1024x1024 应用图标）
CompressionStudioTests/  # 单元测试（码率/尺寸计算、图片压缩与隐私元数据测试）
project.yml              # XcodeGen 工程描述文件
.github/workflows/       # macOS / Xcode 27 自动化测试与 IPA 打包流水线
```

## GitHub Actions 云端编译 IPA

每次推送到 `main` 分支或手动触发 `Build iOS 27 IPA` 工作流时，GitHub Actions 会在 `xcode-27` (macOS 27 + Xcode 27 + iOS 27 SDK) 环境中自动执行：
1. `xcodegen generate` 生成 Xcode 工程；
2. 在 iOS Simulator 上运行 `CompressionStudioTests` 单元测试；
3. 编译 Release 无签名真机应用并打包为 `CompressionStudio-v<版本>-iOS27-unsigned.ipa`；
4. 上传为 Workflow Artifact 并按 `project.yml` 中的 `MARKETING_VERSION` 创建独立 GitHub Release（`v1.0.0`、`v1.1.0`、`v1.2.0`……）。

## 自签名安装到 iPhone (iOS 27)

由于 GitHub Actions 产物为未签名 `.ipa`，请从本仓库 **Releases**（选择对应版本如 `v1.2.0`）或 **Actions Artifacts** 下载 `.ipa` 后，使用以下任意工具配合您的 Apple ID 重签名安装到手机：
- **AltStore / SideStore**
- **Sideloadly**
- **TrollStore**（若设备支持）
- 或本地使用 Xcode / `ios-deploy` 重新签名安装。
