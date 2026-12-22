import CoreText
import Foundation
import SwiftUI
import UIKit

// MARK: - Persisted Font Configuration & Imported Records

struct AppFontConfig: Codable, Equatable {
    var syncLanguages: Bool = true
    var chineseFontId: String = AppFontCatalog.systemId
    var englishFontId: String = AppFontCatalog.systemId
    var sizeScale: Double = 1.0
    var revision: Int = 0

    static let minScale: Double = 0.85
    static let maxScale: Double = 1.20

    var clampedScale: Double {
        min(Self.maxScale, max(Self.minScale, sizeScale))
    }

    var scaleLabel: String {
        let pct = Int((clampedScale * 100.0).rounded())
        if pct <= 92 { return "偏小 · \(pct)%" }
        if pct <= 104 { return "标准 · \(pct)%" }
        if pct <= 112 { return "偏大 · \(pct)%" }
        return "大号 · \(pct)%"
    }
}

struct ImportedFontRecord: Codable, Identifiable, Equatable {
    let id: String
    let fileName: String
    let displayName: String
    let postScriptName: String
    let familyName: String
}

struct FontOption: Identifiable, Equatable {
    let id: String
    let displayName: String
    let subtitle: String
    let regularPS: String?
    let mediumPS: String?
    let semiboldPS: String?
    let boldPS: String?
    let systemDesign: UIFontDescriptor.SystemDesign?
    let isDownloadableAppleFont: Bool
    let isImported: Bool
    let supportsChinese: Bool
    let supportsEnglish: Bool

    func postScriptName(for weight: Font.Weight) -> String? {
        switch weight {
        case .black, .heavy, .bold:
            return boldPS ?? semiboldPS ?? mediumPS ?? regularPS
        case .semibold:
            return semiboldPS ?? boldPS ?? mediumPS ?? regularPS
        case .medium:
            return mediumPS ?? semiboldPS ?? regularPS ?? boldPS
        default:
            return regularPS ?? mediumPS ?? semiboldPS ?? boldPS
        }
    }
}

enum AppFontError: LocalizedError {
    case invalidFontFile
    case downloadFailed(String)
    case registrationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidFontFile:
            return "无法解析该字体文件，请选择有效的 .ttf 或 .otf 文件。"
        case .downloadFailed(let msg):
            return "字体下载失败：\(msg)"
        case .registrationFailed(let msg):
            return "字体注册失败：\(msg)"
        }
    }
}

// MARK: - Built-in, Apple-Downloadable & Imported Font Catalog

enum AppFontCatalog {
    static let systemId = "system"

    private static let importedLock = NSLock()
    private static var _importedRecords: [ImportedFontRecord] = []

    static var importedRecords: [ImportedFontRecord] {
        importedLock.lock()
        defer { importedLock.unlock() }
        return _importedRecords
    }

    static func setImportedRecords(_ records: [ImportedFontRecord]) {
        importedLock.lock()
        _importedRecords = records
        importedLock.unlock()
        AppFontResolver.clearCache()
    }

    static var importedOptions: [FontOption] {
        importedRecords.map { rec in
            FontOption(
                id: rec.id,
                displayName: rec.displayName,
                subtitle: rec.familyName,
                regularPS: rec.postScriptName,
                mediumPS: rec.postScriptName,
                semiboldPS: rec.postScriptName,
                boldPS: rec.postScriptName,
                systemDesign: nil,
                isDownloadableAppleFont: false,
                isImported: true,
                supportsChinese: true,
                supportsEnglish: true
            )
        }
    }

    static let builtInChineseOptions: [FontOption] = {
        var opts: [FontOption] = [
            FontOption(
                id: systemId,
                displayName: "系统默认（苹方）",
                subtitle: "PingFang SC · 清晰均衡",
                regularPS: "PingFangSC-Regular",
                mediumPS: "PingFangSC-Medium",
                semiboldPS: "PingFangSC-Semibold",
                boldPS: "PingFangSC-Semibold",
                systemDesign: .default,
                isDownloadableAppleFont: false,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "pingfang_tc",
                displayName: "苹方繁（PingFang TC）",
                subtitle: "细腻黑体 · 繁体字形风格",
                regularPS: "PingFangTC-Regular",
                mediumPS: "PingFangTC-Medium",
                semiboldPS: "PingFangTC-Semibold",
                boldPS: "PingFangTC-Semibold",
                systemDesign: nil,
                isDownloadableAppleFont: false,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "hiragino",
                displayName: "冬青黑体（Hiragino Sans）",
                subtitle: "简洁利落 · 略带几何感",
                regularPS: "HiraginoSans-W3",
                mediumPS: "HiraginoSans-W3",
                semiboldPS: "HiraginoSans-W6",
                boldPS: "HiraginoSans-W6",
                systemDesign: nil,
                isDownloadableAppleFont: false,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            )
        ]

        if UIFont(name: "STHeitiSC-Light", size: 14) != nil {
            opts.append(
                FontOption(
                    id: "heiti",
                    displayName: "华文黑体（Heiti SC）",
                    subtitle: "经典黑体 · 高对比度",
                    regularPS: "STHeitiSC-Light",
                    mediumPS: "STHeitiSC-Medium",
                    semiboldPS: "STHeitiSC-Medium",
                    boldPS: "STHeitiSC-Medium",
                    systemDesign: nil,
                    isDownloadableAppleFont: false,
                    isImported: false,
                    supportsChinese: true,
                    supportsEnglish: true
                )
            )
        }

        opts.append(contentsOf: [
            FontOption(
                id: "songti",
                displayName: "宋体（Songti SC）",
                subtitle: "Apple 官方字体 · 人文书卷感",
                regularPS: "STSongti-SC-Regular",
                mediumPS: "STSongti-SC-Regular",
                semiboldPS: "STSongti-SC-Bold",
                boldPS: "STSongti-SC-Bold",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "kaiti",
                displayName: "楷体（Kaiti SC）",
                subtitle: "Apple 官方字体 · 温和手写感",
                regularPS: "STKaitiSC-Regular",
                mediumPS: "STKaitiSC-Regular",
                semiboldPS: "STKaitiSC-Bold",
                boldPS: "STKaitiSC-Bold",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "yuanti",
                displayName: "圆体（Yuanti SC）",
                subtitle: "Apple 官方字体 · 圆润柔和",
                regularPS: "STYuanti-SC-Regular",
                mediumPS: "STYuanti-SC-Regular",
                semiboldPS: "STYuanti-SC-Bold",
                boldPS: "STYuanti-SC-Bold",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "hanzipen",
                displayName: "翩翩体（HanziPen SC）",
                subtitle: "Apple 官方字体 · 轻盈钢笔字",
                regularPS: "HanziPenSC-W3",
                mediumPS: "HanziPenSC-W3",
                semiboldPS: "HanziPenSC-W5",
                boldPS: "HanziPenSC-W5",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "hannotate",
                displayName: "手札体（Hannotate SC）",
                subtitle: "Apple 官方字体 · 轻松笔记感",
                regularPS: "HannotateSC-W5",
                mediumPS: "HannotateSC-W5",
                semiboldPS: "HannotateSC-W7",
                boldPS: "HannotateSC-W7",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            ),
            FontOption(
                id: "xingkai",
                displayName: "行楷（Xingkai SC）",
                subtitle: "Apple 官方字体 · 潇洒行书",
                regularPS: "STXingkaiSC-Light",
                mediumPS: "STXingkaiSC-Light",
                semiboldPS: "STXingkaiSC-Bold",
                boldPS: "STXingkaiSC-Bold",
                systemDesign: nil,
                isDownloadableAppleFont: true,
                isImported: false,
                supportsChinese: true,
                supportsEnglish: true
            )
        ])

        return opts
    }()

    static let builtInEnglishOptions: [FontOption] = [
        FontOption(
            id: systemId,
            displayName: "系统默认（SF Pro）",
            subtitle: "数字默认圆体 · 现代清晰",
            regularPS: nil,
            mediumPS: nil,
            semiboldPS: nil,
            boldPS: nil,
            systemDesign: .default,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "system_rounded",
            displayName: "SF Pro Rounded",
            subtitle: "系统圆体 · 亲和顺滑",
            regularPS: nil,
            mediumPS: nil,
            semiboldPS: nil,
            boldPS: nil,
            systemDesign: .rounded,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "system_serif",
            displayName: "New York",
            subtitle: "苹果衬线体 · 精致杂志感",
            regularPS: nil,
            mediumPS: nil,
            semiboldPS: nil,
            boldPS: nil,
            systemDesign: .serif,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "system_mono",
            displayName: "SF Mono",
            subtitle: "系统等宽体 · 数据仪表风",
            regularPS: nil,
            mediumPS: nil,
            semiboldPS: nil,
            boldPS: nil,
            systemDesign: .monospaced,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "avenir_next",
            displayName: "Avenir Next",
            subtitle: "几何无衬线 · 高级车机感",
            regularPS: "AvenirNext-Regular",
            mediumPS: "AvenirNext-Medium",
            semiboldPS: "AvenirNext-DemiBold",
            boldPS: "AvenirNext-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "din_alternate",
            displayName: "DIN Alternate",
            subtitle: "工业数字体 · 醒目利落",
            regularPS: "DINAlternate-Bold",
            mediumPS: "DINAlternate-Bold",
            semiboldPS: "DINAlternate-Bold",
            boldPS: "DINAlternate-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "helvetica_neue",
            displayName: "Helvetica Neue",
            subtitle: "经典中性 · 瑞士设计风",
            regularPS: "HelveticaNeue",
            mediumPS: "HelveticaNeue-Medium",
            semiboldPS: "HelveticaNeue-Bold",
            boldPS: "HelveticaNeue-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "futura",
            displayName: "Futura",
            subtitle: "现代几何 · 锐利张力",
            regularPS: "Futura-Medium",
            mediumPS: "Futura-Medium",
            semiboldPS: "Futura-Bold",
            boldPS: "Futura-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "georgia",
            displayName: "Georgia",
            subtitle: "经典衬线 · 优雅易读",
            regularPS: "Georgia",
            mediumPS: "Georgia",
            semiboldPS: "Georgia-Bold",
            boldPS: "Georgia-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        ),
        FontOption(
            id: "menlo",
            displayName: "Menlo",
            subtitle: "等宽编程体 · 硬核科技感",
            regularPS: "Menlo-Regular",
            mediumPS: "Menlo-Regular",
            semiboldPS: "Menlo-Bold",
            boldPS: "Menlo-Bold",
            systemDesign: nil,
            isDownloadableAppleFont: false,
            isImported: false,
            supportsChinese: false,
            supportsEnglish: true
        )
    ]

    static var chineseOptions: [FontOption] {
        builtInChineseOptions + importedOptions
    }

    static var englishOptions: [FontOption] {
        builtInEnglishOptions + importedOptions
    }

    static var syncOptions: [FontOption] {
        let nonSystemEnglish = builtInEnglishOptions.filter { $0.id != systemId }
        return builtInChineseOptions + nonSystemEnglish + importedOptions
    }

    static func option(for id: String) -> FontOption? {
        if id == systemId { return builtInChineseOptions.first }
        if let hit = builtInChineseOptions.first(where: { $0.id == id }) { return hit }
        if let hit = builtInEnglishOptions.first(where: { $0.id == id }) { return hit }
        return importedOptions.first(where: { $0.id == id })
    }

    static func shortName(for id: String) -> String {
        guard let opt = option(for: id) else { return "系统默认" }
        if let parenIdx = opt.displayName.firstIndex(of: "（") {
            return String(opt.displayName[..<parenIdx])
        }
        return opt.displayName
    }

    static func isInstalled(_ option: FontOption) -> Bool {
        if option.id == systemId || option.systemDesign != nil {
            return true
        }
        guard let ps = option.regularPS else { return true }
        return UIFont(name: ps, size: 15) != nil
    }

    /// Download an official Apple on-demand font (e.g. Songti SC, Kaiti SC, Yuanti SC).
    static func downloadAppleFont(_ option: FontOption) async throws {
        let names = Array(Set([option.regularPS, option.boldPS].compactMap { $0 }))
        guard !names.isEmpty else { return }

        let descriptors = names.map { name in
            CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)
        } as CFArray

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let lock = NSLock()
            var didResume = false
            var capturedError: String?

            func finish(_ result: Result<Void, Error>) {
                lock.lock()
                let shouldResume = !didResume
                didResume = true
                lock.unlock()
                guard shouldResume else { return }
                switch result {
                case .success:
                    AppFontResolver.clearCache()
                    continuation.resume(returning: ())
                case .failure(let err):
                    continuation.resume(throwing: err)
                }
            }

            let started = CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors, nil) { state, progressParameter in
                let params = progressParameter as NSDictionary
                switch state {
                case .didFinish:
                    if let errMsg = capturedError {
                        finish(.failure(AppFontError.downloadFailed(errMsg)))
                    } else if Self.isInstalled(option) {
                        finish(.success(()))
                    } else {
                        finish(.failure(AppFontError.downloadFailed("未检测到可用字体，请确认网络畅通后重试。")))
                    }
                case .didFailWithError:
                    if let cfErr = params[kCTFontDescriptorMatchingError as String] as? NSError {
                        lock.lock()
                        capturedError = cfErr.localizedDescription
                        lock.unlock()
                    } else {
                        lock.lock()
                        capturedError = "系统字体下载服务返回错误。"
                        lock.unlock()
                    }
                    return false
                default:
                    break
                }
                return true
            }

            if !started {
                finish(.failure(AppFontError.downloadFailed("无法启动系统字体下载任务。")))
            }
        }
    }

    // MARK: - Local Custom Font Storage (.ttf / .otf)

    static var customFontsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func registerSavedFonts(_ records: [ImportedFontRecord]) {
        let dir = customFontsDirectory
        for rec in records {
            let fileURL = dir.appendingPathComponent(rec.fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            var err: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &err)
        }
        setImportedRecords(records)
    }

    static func importFontFile(from sourceURL: URL) throws -> ImportedFontRecord {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.lowercased()
        guard ["ttf", "otf", "ttc"].contains(ext) else {
            throw AppFontError.invalidFontFile
        }

        let uniqueId = "custom_\(UUID().uuidString.prefix(8).lowercased())"
        let destName = "\(uniqueId).\(ext)"
        let destURL = customFontsDirectory.appendingPathComponent(destName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destURL)

        var regErr: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterFontsForURL(destURL as CFURL, .process, &regErr)
        if !ok {
            let cfError = regErr?.takeRetainedValue()
            let code = cfError.map { CFErrorGetCode($0) } ?? -1
            // Allow alreadyRegistered error code (kCTFontManagerErrorAlreadyRegistered == 105)
            if code != 105 {
                try? FileManager.default.removeItem(at: destURL)
                let msg = cfError.map { String(CFErrorCopyDescription($0)) } ?? "未知错误"
                throw AppFontError.registrationFailed(msg)
            }
        }

        guard let descs = CTFontManagerCreateFontDescriptorsFromURL(destURL as CFURL) as? [CTFontDescriptor],
              let first = descs.first else {
            try? FileManager.default.removeItem(at: destURL)
            throw AppFontError.invalidFontFile
        }

        let psName = (CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String) ?? uniqueId
        let family = (CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String) ?? sourceURL.deletingPathExtension().lastPathComponent
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let display = family.isEmpty ? baseName : family

        return ImportedFontRecord(
            id: uniqueId,
            fileName: destName,
            displayName: display,
            postScriptName: psName,
            familyName: family
        )
    }

    static func removeFontFile(_ record: ImportedFontRecord) {
        let fileURL = customFontsDirectory.appendingPathComponent(record.fileName)
        var err: Unmanaged<CFError>?
        _ = CTFontManagerUnregisterFontsForURL(fileURL as CFURL, .process, &err)
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - Cached Font Resolver with CJK Cascade Fallback

enum AppFontResolver {
    private static let cache: NSCache<NSString, UIFont> = {
        let c = NSCache<NSString, UIFont>()
        c.countLimit = 192
        return c
    }()

    static func clearCache() {
        cache.removeAllObjects()
    }

    static func previewFont(for option: FontOption, size: CGFloat = 16, weight: Font.Weight = .medium) -> Font {
        if option.id == AppFontCatalog.systemId {
            return .system(size: size, weight: weight)
        }
        if let design = option.systemDesign {
            return .system(size: size, weight: weight, design: swiftDesign(from: design))
        }
        if let ps = option.postScriptName(for: weight), let ui = UIFont(name: ps, size: size) {
            return Font(ui)
        }
        return .system(size: size, weight: weight)
    }

    static func font(
        config: AppFontConfig,
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        let scaledSize = max(9.0, min(52.0, size * CGFloat(config.clampedScale)))

        let isDefault = (config.syncLanguages && config.chineseFontId == AppFontCatalog.systemId)
            || (!config.syncLanguages && config.chineseFontId == AppFontCatalog.systemId && config.englishFontId == AppFontCatalog.systemId)

        if isDefault {
            return .system(size: scaledSize, weight: weight, design: design)
        }

        let effectiveChineseId = config.chineseFontId
        let effectiveEnglishId = config.syncLanguages ? config.chineseFontId : config.englishFontId

        let key = "\(effectiveChineseId)|\(effectiveEnglishId)|\(String(format: "%.1f", scaledSize))|\(weightKey(weight))|\(designKey(design))|\(config.revision)" as NSString
        if let cached = cache.object(forKey: key) {
            return Font(cached)
        }

        let uiWeight = uiFontWeight(from: weight)
        let primaryDesc = makeDescriptor(
            optionId: effectiveEnglishId,
            size: scaledSize,
            weight: weight,
            uiWeight: uiWeight,
            fallbackDesign: design
        )

        let finalDesc: UIFontDescriptor
        if effectiveChineseId != effectiveEnglishId {
            let cnDesc = makeChineseFallbackDescriptor(
                optionId: effectiveChineseId,
                size: scaledSize,
                weight: weight,
                uiWeight: uiWeight
            )
            finalDesc = primaryDesc.addingAttributes([
                .cascadeList: [cnDesc]
            ])
        } else {
            finalDesc = primaryDesc
        }

        let resolved = UIFont(descriptor: finalDesc, size: scaledSize)
        cache.setObject(resolved, forKey: key)
        return Font(resolved)
    }

    private static func makeDescriptor(
        optionId: String,
        size: CGFloat,
        weight: Font.Weight,
        uiWeight: UIFont.Weight,
        fallbackDesign: Font.Design
    ) -> UIFontDescriptor {
        if optionId == AppFontCatalog.systemId {
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
            let targetDesign = uiDesign(from: fallbackDesign)
            return base.withDesign(targetDesign) ?? base
        }
        guard let opt = AppFontCatalog.option(for: optionId) else {
            return UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
        }
        if let sysDesign = opt.systemDesign {
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
            return base.withDesign(sysDesign) ?? base
        }
        if let ps = opt.postScriptName(for: weight), let ui = UIFont(name: ps, size: size) {
            return ui.fontDescriptor
        }
        if let reg = opt.regularPS, let ui = UIFont(name: reg, size: size) {
            return ui.fontDescriptor
        }
        return UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
    }

    private static func makeChineseFallbackDescriptor(
        optionId: String,
        size: CGFloat,
        weight: Font.Weight,
        uiWeight: UIFont.Weight
    ) -> UIFontDescriptor {
        if optionId == AppFontCatalog.systemId {
            let pfName: String
            switch weight {
            case .black, .heavy, .bold, .semibold:
                pfName = "PingFangSC-Semibold"
            case .medium:
                pfName = "PingFangSC-Medium"
            default:
                pfName = "PingFangSC-Regular"
            }
            if let ui = UIFont(name: pfName, size: size) {
                return ui.fontDescriptor
            }
            return UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
        }
        if let opt = AppFontCatalog.option(for: optionId) {
            if let sysDesign = opt.systemDesign {
                let base = UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
                return base.withDesign(sysDesign) ?? base
            }
            if let ps = opt.postScriptName(for: weight), let ui = UIFont(name: ps, size: size) {
                return ui.fontDescriptor
            }
            if let reg = opt.regularPS, let ui = UIFont(name: reg, size: size) {
                return ui.fontDescriptor
            }
        }
        return UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
    }

    private static func uiFontWeight(from weight: Font.Weight) -> UIFont.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }

    private static func uiDesign(from design: Font.Design) -> UIFontDescriptor.SystemDesign {
        switch design {
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        default: return .default
        }
    }

    private static func swiftDesign(from design: UIFontDescriptor.SystemDesign) -> Font.Design {
        switch design {
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        default: return .default
        }
    }

    private static func weightKey(_ weight: Font.Weight) -> String {
        switch weight {
        case .ultraLight: return "ul"
        case .thin: return "th"
        case .light: return "lt"
        case .regular: return "rg"
        case .medium: return "md"
        case .semibold: return "sb"
        case .bold: return "bd"
        case .heavy: return "hv"
        case .black: return "bk"
        default: return "df"
        }
    }

    private static func designKey(_ design: Font.Design) -> String {
        switch design {
        case .rounded: return "rd"
        case .serif: return "sr"
        case .monospaced: return "mn"
        default: return "df"
        }
    }
}

// MARK: - SwiftUI Environment & View Modifier

private struct AppFontConfigKey: EnvironmentKey {
    static let defaultValue = AppFontConfig()
}

extension EnvironmentValues {
    var appFontConfig: AppFontConfig {
        get { self[AppFontConfigKey.self] }
        set { self[AppFontConfigKey.self] = newValue }
    }
}

struct AppFontModifier: ViewModifier {
    @Environment(\.appFontConfig) private var fontConfig
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design

    func body(content: Content) -> some View {
        content.font(AppFontResolver.font(config: fontConfig, size: size, weight: weight, design: design))
    }
}

extension View {
    func appFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(AppFontModifier(size: size, weight: weight, design: design))
    }
}
