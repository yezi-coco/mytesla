import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct FontSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var activeLanguageTab: Int = 0 // 0 = 中文字体, 1 = 英文字体
    @State private var searchText: String = ""
    @State private var chineseOnly: Bool = true
    @State private var showSystemFontPicker = false
    @State private var showFileImporter = false
    @State private var isImportingFont = false
    @State private var errorMessage: String?
    @State private var toastMessage: String?

    private let sizePresets: [(title: String, scale: Double)] = [
        ("偏小", 0.90),
        ("标准", 1.00),
        ("偏大", 1.10),
        ("大号", 1.15)
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.pageBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Fixed header bar
                HStack {
                    LiquidGlassCircleButton(systemName: "chevron.left") {
                        dismiss()
                    }
                    Spacer()
                    Text("字体设置")
                        .appFont(size: 17, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Color.clear.frame(width: 40, height: 40)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)

                // Pinned live preview card (always visible while scrolling font list)
                previewCard
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.bottom, 10)

                Divider()
                    .opacity(0.55)

                ScrollView {
                    VStack(spacing: 14) {
                        sizeScaleCard
                        fontSelectionCard
                        customImportCard
                        resetButton
                    }
                    .padding(.horizontal, AppTheme.pagePadding)
                    .padding(.top, 12)
                    .padding(.bottom, AppTheme.scrollBottomInset + 16)
                }
            }

            if let toastMessage {
                VStack {
                    Spacer()
                    Text(toastMessage)
                        .appFont(size: 13.5, weight: .semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.82))
                        .clipShape(Capsule())
                        .padding(.bottom, 28)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .enableSwipeBack()
        .onAppear {
            AppFontCatalog.invalidateDeviceCache()
        }
        .sheet(isPresented: $showSystemFontPicker) {
            SystemFontPickerSheet { pickedId in
                showSystemFontPicker = false
                AppFontCatalog.invalidateDeviceCache()
                var next = appState.fontConfig
                next.revision += 1
                appState.fontConfig = next
                applyFont(pickedId)
                Task { await showToast("已应用 \(AppFontCatalog.shortName(for: pickedId))") }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [
                .font,
                UTType(filenameExtension: "ttf"),
                UTType(filenameExtension: "otf"),
                UTType(filenameExtension: "ttc")
            ].compactMap { $0 },
            allowsMultipleSelection: false
        ) { result in
            handleFontImport(result)
        }
        .alert("操作失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - 1. Live Preview Card
    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("预览效果")
                    .appFont(size: 13, weight: .semibold)
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(appState.fontConfig.syncLanguages ? "中英文同步" : "中英文独立")
                    .appFont(size: 11, weight: .semibold)
                    .foregroundStyle(AppTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppTheme.blue.opacity(0.10))
                    .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "steeringwheel")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.teal)
                    Text("陆家嘴金融城 → 世纪公园")
                        .appFont(size: 15, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text("17:30 - 18:21")
                        .appFont(size: 12, weight: .medium, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textSecondary)
                }

                HStack(spacing: 0) {
                    previewMetric(value: "33.0", unit: "km", label: "行驶里程")
                    previewMetric(value: "15.5", unit: "kWh/100km", label: "平均能耗")
                    previewMetric(value: "51", unit: "min", label: "行程时长")
                }
                .padding(.vertical, 7)
                .background(AppTheme.metricBoxBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text("平均速度 42 km/h · 51min · ¥38.65 · Tesla Model Y")
                    .appFont(size: 12.5, weight: .medium)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
        }
        .appCard(padding: 13)
    }

    private func previewMetric(value: String, unit: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .numericFont(size: 17.5)
                    .foregroundStyle(AppTheme.textPrimary)
                Text(unit)
                    .appFont(size: 10.5, weight: .medium)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Text(label)
                .appFont(size: 11)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Font Size Scale Card
    private var sizeScaleCard: some View {
        let pct = Int((appState.fontConfig.clampedScale * 100.0).rounded())
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("字号大小")
                    .appFont(size: 15, weight: .semibold)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(appState.fontConfig.scaleLabel)
                    .appFont(size: 12, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.blue)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(AppTheme.blue.opacity(0.10))
                    .clipShape(Capsule())
            }

            HStack(spacing: 12) {
                Button {
                    let next = max(AppFontConfig.minScale, (appState.fontConfig.sizeScale - 0.05).roundedToStep(0.05))
                    appState.fontConfig.sizeScale = next
                } label: {
                    Text("A-")
                        .appFont(size: 13, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 34, height: 30)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Slider(
                    value: Binding(
                        get: { appState.fontConfig.clampedScale },
                        set: { appState.fontConfig.sizeScale = $0.roundedToStep(0.05) }
                    ),
                    in: AppFontConfig.minScale...AppFontConfig.maxScale,
                    step: 0.05
                )
                .tint(AppTheme.blue)

                Button {
                    let next = min(AppFontConfig.maxScale, (appState.fontConfig.sizeScale + 0.05).roundedToStep(0.05))
                    appState.fontConfig.sizeScale = next
                } label: {
                    Text("A+")
                        .appFont(size: 15, weight: .bold)
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 34, height: 30)
                        .background(AppTheme.metricBoxBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                ForEach(sizePresets, id: \.title) { preset in
                    let isSelected = abs(pct - Int((preset.scale * 100).rounded())) <= 2
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            appState.fontConfig.sizeScale = preset.scale
                        }
                    } label: {
                        Text("\(preset.title) \(Int((preset.scale * 100).rounded()))%")
                            .appFont(size: 12, weight: .semibold)
                            .foregroundStyle(isSelected ? .white : AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(isSelected ? AppTheme.blue : AppTheme.metricBoxBackground)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .appCard(padding: 16)
    }

    // MARK: - 3. Device-Installed Fonts Card
    private var fontSelectionCard: some View {
        let filtered = filteredOptions
        let selectedId = currentSelectedId

        return VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(
                get: { appState.fontConfig.syncLanguages },
                set: { newVal in
                    withAnimation(.snappy(duration: 0.2)) {
                        var next = appState.fontConfig
                        next.syncLanguages = newVal
                        if newVal {
                            next.englishFontId = next.chineseFontId
                        }
                        appState.fontConfig = next
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("中英文同步设置")
                        .appFont(size: 15, weight: .semibold)
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(appState.fontConfig.syncLanguages ? "中文、英文与数字使用同一套字体" : "分别选择中文字体与英文/数字字体")
                        .appFont(size: 12)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .tint(AppTheme.blue)

            if !appState.fontConfig.syncLanguages {
                Picker("字体类别", selection: $activeLanguageTab) {
                    Text("中文字体 · \(AppFontCatalog.shortName(for: appState.fontConfig.chineseFontId))").tag(0)
                    Text("英文字体 · \(AppFontCatalog.shortName(for: appState.fontConfig.englishFontId))").tag(1)
                }
                .pickerStyle(.segmented)
            }

            // Native iOS system font picker button (accesses user-installed profile fonts too)
            Button {
                showSystemFontPicker = true
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AppTheme.blue.opacity(0.14))
                            .frame(width: 32, height: 32)
                        Image(systemName: "textformat.abc")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.blue)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("打开系统字体选择器")
                            .appFont(size: 14, weight: .semibold)
                            .foregroundStyle(AppTheme.blue)
                        Text("可选取「设置 → 通用 → 字体」中安装的全部字体")
                            .appFont(size: 11.5)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AppTheme.blue.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            // Search bar
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AppTheme.textTertiary)
                TextField("搜索本机已安装字体...", text: $searchText)
                    .appFont(size: 13.5)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(AppTheme.metricBoxBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Header with count + Chinese filter toggle when in Chinese tab
            HStack {
                Text("本机已安装字体")
                    .appFont(size: 12.5, weight: .semibold)
                    .foregroundStyle(AppTheme.textSecondary)
                Text("共 \(filtered.count) 款")
                    .appFont(size: 11, weight: .semibold, design: .rounded)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(AppTheme.metricBoxBackground)
                    .clipShape(Capsule())
                Spacer()
                if !appState.fontConfig.syncLanguages && activeLanguageTab == 0 {
                    Button {
                        withAnimation(.snappy(duration: 0.16)) {
                            chineseOnly.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: chineseOnly ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12.5))
                            Text("仅显示支持中文")
                                .appFont(size: 11.5, weight: .medium)
                        }
                        .foregroundStyle(chineseOnly ? AppTheme.blue : AppTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if filtered.isEmpty {
                Text("未找到匹配的已安装字体")
                    .appFont(size: 13)
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, opt in
                        fontOptionRow(opt, isSelected: opt.id == selectedId)
                        if idx < filtered.count - 1 {
                            Divider().padding(.leading, 4)
                        }
                    }
                }
            }
        }
        .appCard(padding: 16)
    }

    private var baseOptions: [FontOption] {
        if appState.fontConfig.syncLanguages {
            return AppFontCatalog.allInstalledOptions
        }
        if activeLanguageTab == 0 {
            return chineseOnly ? AppFontCatalog.installedChineseOptions : AppFontCatalog.allInstalledOptions
        }
        return AppFontCatalog.installedEnglishOptions
    }

    private var filteredOptions: [FontOption] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = baseOptions
        guard !query.isEmpty else { return base }
        return base.filter { opt in
            opt.displayName.lowercased().contains(query)
                || opt.familyName.lowercased().contains(query)
                || opt.subtitle.lowercased().contains(query)
        }
    }

    private var currentSelectedId: String {
        if appState.fontConfig.syncLanguages || activeLanguageTab == 0 {
            return appState.fontConfig.chineseFontId
        }
        return appState.fontConfig.englishFontId
    }

    private func fontOptionRow(_ option: FontOption, isSelected: Bool) -> some View {
        Button {
            applyFont(option.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(option.displayName)
                            .font(AppFontResolver.previewFont(for: option, size: 15.5, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                        if option.isImported {
                            Text("本地")
                                .appFont(size: 10, weight: .semibold)
                                .foregroundStyle(AppTheme.purple)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(AppTheme.purple.opacity(0.12))
                                .clipShape(Capsule())
                        } else if option.isUserFont {
                            Text("用户")
                                .appFont(size: 10, weight: .semibold)
                                .foregroundStyle(AppTheme.orange)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(AppTheme.orange.opacity(0.14))
                                .clipShape(Capsule())
                        } else if option.supportsChinese && option.id != AppFontCatalog.systemId {
                            Text("中文")
                                .appFont(size: 10, weight: .semibold)
                                .foregroundStyle(AppTheme.teal)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(AppTheme.teal.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                    Text(option.subtitle)
                        .appFont(size: 11.5)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(AppTheme.blue)
                }
            }
            .padding(.vertical, 10.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileRowButtonStyle())
    }

    private func applyFont(_ id: String) {
        withAnimation(.snappy(duration: 0.18)) {
            var next = appState.fontConfig
            if next.syncLanguages {
                next.chineseFontId = id
                next.englishFontId = id
            } else if activeLanguageTab == 0 {
                next.chineseFontId = id
            } else {
                next.englishFontId = id
            }
            appState.fontConfig = next
        }
    }

    // MARK: - 4. Local Custom Font Import Card
    private var customImportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导入自定义字体文件")
                .appFont(size: 15, weight: .semibold)
                .foregroundStyle(AppTheme.textPrimary)

            Text("也可从「文件」直接导入 .ttf 或 .otf 字体文件，仅本 App 内使用。")
                .appFont(size: 12)
                .foregroundStyle(AppTheme.textSecondary)

            Button {
                showFileImporter = true
            } label: {
                HStack(spacing: 8) {
                    if isImportingFont {
                        ProgressView()
                            .controlSize(.small)
                            .tint(AppTheme.blue)
                        Text("正在导入字体...")
                            .appFont(size: 14, weight: .semibold)
                    } else {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("从「文件」导入字体 (.ttf / .otf)")
                            .appFont(size: 14, weight: .semibold)
                    }
                }
                .foregroundStyle(AppTheme.blue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(AppTheme.blue.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isImportingFont)

            if !appState.importedFonts.isEmpty {
                Divider().padding(.vertical, 2)
                VStack(spacing: 8) {
                    ForEach(appState.importedFonts) { rec in
                        HStack(spacing: 10) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.purple)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rec.displayName)
                                    .appFont(size: 14, weight: .medium)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text(rec.postScriptName)
                                    .appFont(size: 11)
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                appState.deleteImportedFont(rec)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(AppTheme.red)
                                    .frame(width: 32, height: 32)
                                    .background(AppTheme.red.opacity(0.10))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .appCard(padding: 16)
    }

    // MARK: - 5. Reset Button
    private var resetButton: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                appState.resetFontConfig()
            }
            Task { await showToast("已恢复系统默认字体与字号") }
        } label: {
            Text("恢复默认字体与字号")
                .appFont(size: 14.5, weight: .semibold)
                .foregroundStyle(AppTheme.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
        }
        .buttonStyle(TactileCardButtonStyle())
    }

    private func handleFontImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            errorMessage = err.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            isImportingFont = true
            Task {
                do {
                    let record = try await appState.importCustomFont(from: url)
                    isImportingFont = false
                    applyFont(record.id)
                    await showToast("已导入 \(record.displayName)")
                } catch {
                    isImportingFont = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func showToast(_ msg: String) async {
        withAnimation { toastMessage = msg }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        withAnimation { toastMessage = nil }
    }
}

// MARK: - Native iOS System Font Picker

private struct SystemFontPickerSheet: UIViewControllerRepresentable {
    let onPick: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let config = UIFontPickerViewController.Configuration()
        config.includeFaces = false
        config.displayUsingSystemFont = false
        let picker = UIFontPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIFontPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        let onPick: (String) -> Void

        init(onPick: @escaping (String) -> Void) {
            self.onPick = onPick
        }

        func fontPickerViewControllerDidPickFont(_ viewController: UIFontPickerViewController) {
            guard let descriptor = viewController.selectedFontDescriptor else { return }
            let family = descriptor.object(forKey: .family) as? String
            let ps = descriptor.postscriptName
            if let family, !family.isEmpty, !UIFont.fontNames(forFamilyName: family).isEmpty {
                onPick("\(AppFontCatalog.familyPrefix)\(family)")
            } else {
                onPick("\(AppFontCatalog.postScriptPrefix)\(ps)")
            }
        }
    }
}

private extension Double {
    func roundedToStep(_ step: Double) -> Double {
        (self / step).rounded() * step
    }
}
