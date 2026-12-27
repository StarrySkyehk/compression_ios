import SwiftUI

struct VideoParametersSection: View {
    @Binding var settings: VideoCompressionSettings
    let metadata: VideoMetadata?

    @State private var showAdvancedVideo = false

    var body: some View {
        VStack(spacing: 14) {
            containerAndFormatCard
            dimensionsAndFPSCard
            videoEncodingCard
            audioCard
            trimAndPrivacyCard
        }
    }

    private var containerAndFormatCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("容器与流媒体", icon: "shippingbox.fill", tint: .cyan)

                Picker("输出格式", selection: binding(\.container)) {
                    ForEach(VideoContainer.allCases) { container in
                        Text(container.displayName).tag(container)
                    }
                }
                .pickerStyle(.segmented)

                Toggle(isOn: binding(\.optimizeForNetworkUse)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("网络快速启动 (Fast Start)")
                            .font(.subheadline.weight(.medium))
                        Text("将 moov 元数据前置，边下载边播")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.cyan)
            }
        }
    }

    private var dimensionsAndFPSCard: some View {
        let targetSize = metadata.map { settings.resolutionCap.targetSize(forDisplaySize: $0.displaySize) }
        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader("画面与帧率", icon: "aspectratio.fill", tint: .blue)
                    Spacer()
                    if let targetSize {
                        Text("输出 \(Int(targetSize.width))×\(Int(targetSize.height))")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.cyan)
                    } else {
                        Text("按各影片比例自适应")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.cyan)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("分辨率上限 (不放大原片)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("分辨率上限", selection: binding(\.resolutionCap)) {
                        ForEach(ResolutionCap.allCases) { cap in
                            Text(cap.displayName).tag(cap)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("帧率限制")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("帧率", selection: binding(\.frameRate)) {
                        ForEach(FrameRateOption.allCases) { fps in
                            Text(fps.displayName).tag(fps)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private var videoEncodingCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("视频编码器", icon: "cpu.fill", tint: .indigo)

                Picker("编码格式", selection: binding(\.codec)) {
                    ForEach(VideoCodecOption.allCases) { codec in
                        Text(codec.shortName).tag(codec)
                    }
                }
                .pickerStyle(.segmented)

                Picker("码率控制模式", selection: binding(\.rateControlMode)) {
                    ForEach(RateControlMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch settings.rateControlMode {
                case .quality:
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("画质系数")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int((settings.quality * 100).rounded()))%")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        Slider(value: binding(\.quality), in: 0.15...1.0, step: 0.05)
                            .tint(.cyan)
                        HStack {
                            Text("极致省流")
                            Spacer()
                            Text("均衡推荐")
                            Spacer()
                            Text("视觉无损")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }

                case .bitrate:
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("目标视频码率")
                                .font(.subheadline)
                            Spacer()
                            Text(String(format: "%.1f Mbps", settings.bitrateMbps))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        Slider(value: binding(\.bitrateMbps), in: 0.5...35.0, step: 0.5)
                            .tint(.cyan)
                    }

                case .targetSize:
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("目标文件体积")
                                .font(.subheadline)
                            Spacer()
                            Text("\(Int(settings.targetSizeMB.rounded())) MB")
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.cyan)
                        }
                        Slider(value: binding(\.targetSizeMB), in: 3...500, step: 1)
                            .tint(.cyan)
                    }
                }

                DisclosureGroup("高级编码选项", isExpanded: $showAdvancedVideo) {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("关键帧间隔 (GOP)", selection: binding(\.keyframeIntervalSeconds)) {
                            Text("自动").tag(0)
                            Text("1 秒").tag(1)
                            Text("2 秒").tag(2)
                            Text("5 秒").tag(5)
                        }
                        .pickerStyle(.segmented)

                        Toggle("启用 B-Frames 双向预测", isOn: binding(\.allowBFrames))
                            .font(.subheadline)
                            .tint(.cyan)
                    }
                    .padding(.top, 8)
                }
                .font(.subheadline.weight(.medium))
            }
        }
    }

    private var audioCard: some View {
        let hasAudio = metadata?.hasAudio ?? true
        return GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionHeader("音频轨道", icon: "waveform", tint: .mint)
                    Spacer()
                    if let metadata, !metadata.hasAudio {
                        Text("源视频无音轨")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if metadata == nil {
                        Text("仅对含音轨的视频生效")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle("保留并重编码音频 (AAC)", isOn: binding(\.audioEnabled))
                    .disabled(!hasAudio)
                    .tint(.cyan)

                if settings.audioEnabled && hasAudio {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("音频码率")
                                .font(.subheadline)
                            Spacer()
                            Picker("音频码率", selection: binding(\.audioBitrate)) {
                                ForEach(AudioBitrateOption.allCases) { opt in
                                    Text(opt.displayName).tag(opt)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        Picker("声道布局", selection: binding(\.audioChannels)) {
                            ForEach(AudioChannelMode.allCases) { ch in
                                Text(ch.displayName).tag(ch)
                            }
                        }
                        .pickerStyle(.segmented)

                        Picker("采样率", selection: binding(\.audioSampleRate)) {
                            Text("44.1 kHz").tag(44100)
                            Text("48 kHz").tag(48000)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
        }
    }

    private var trimAndPrivacyCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader("剪辑范围与隐私", icon: "scissors", tint: .orange)

                if let metadata {
                    let total = max(0.5, metadata.duration)
                    let currentStart = settings.trimStartSeconds ?? 0.0
                    let currentEnd = settings.trimEndSeconds ?? total
                    if total > 0.5 {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("开始: \(FormattingHelpers.formatDuration(currentStart))")
                                Spacer()
                                Text("片段时长: \(FormattingHelpers.formatDuration(max(0.1, currentEnd - currentStart)))")
                                    .foregroundStyle(.cyan)
                                Spacer()
                                Text("结束: \(FormattingHelpers.formatDuration(currentEnd))")
                            }
                            .font(.caption.monospacedDigit())

                            HStack(spacing: 12) {
                                Text("起")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Slider(
                                    value: Binding(
                                        get: { currentStart },
                                        set: { newVal in
                                            let clamped = min(newVal, max(0, currentEnd - 0.5))
                                            settings.trimStartSeconds = clamped <= 0.05 ? nil : clamped
                                            settings.preset = .custom
                                        }
                                    ),
                                    in: 0...max(0.2, total - 0.5)
                                )
                                .tint(.orange)
                            }

                            HStack(spacing: 12) {
                                Text("止")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Slider(
                                    value: Binding(
                                        get: { currentEnd },
                                        set: { newVal in
                                            let clamped = max(newVal, min(total, currentStart + 0.5))
                                            settings.trimEndSeconds = clamped >= (total - 0.05) ? nil : clamped
                                            settings.preset = .custom
                                        }
                                    ),
                                    in: 0.5...total
                                )
                                .tint(.orange)
                            }
                        }
                    }
                } else {
                    Text("批量模式下自动保留各影片完整时长；仅选择单个影片时可裁剪片头片尾。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                Toggle(isOn: binding(\.stripMetadata)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("移除设备与拍摄位置元数据")
                            .font(.subheadline.weight(.medium))
                        Text("清理 GPS、相机型号与创建时间标签")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(.orange)
            }
        }
    }

    private func sectionHeader(_ title: String, icon: String, tint: Color) -> some View {
        Label {
            Text(title)
                .font(.headline)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(tint)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<VideoCompressionSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                settings[keyPath: keyPath] = newValue
                settings.preset = .custom
            }
        )
    }
}
