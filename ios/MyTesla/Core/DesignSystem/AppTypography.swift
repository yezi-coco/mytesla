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
    let familyName: String
    let regularPS: String?
    let mediumPS: String?
    let semiboldPS: String?
    let boldPS: String?
    let weightCount: Int
    let isImported: Bool
    let isUserFont: Bool
    let systemDesign: UIFontDescriptor.SystemDesign?
    let supportsChinese: Bool
    let supportsEnglish: Bool

    init(
        id: String,
        displayName: String,
        subtitle: String,
        familyName: String,
        regularPS: String?,
        mediumPS: String?,
        semiboldPS: String?,
        boldPS: String?,
        weightCount: Int,
        isImported: Bool,
        isUserFont: Bool = false,
        systemDesign: UIFontDescriptor.SystemDesign? = nil,
        supportsChinese: Bool,
        supportsEnglish: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.familyName = familyName
        self.regularPS = regularPS
        self.mediumPS = mediumPS
        self.semiboldPS = semiboldPS
        self.boldPS = boldPS
        self.weightCount = weightCount
        self.isImported = isImported
        self.isUserFont = isUserFont
        self.systemDesign = systemDesign
        self.supportsChinese = supportsChinese
        self.supportsEnglish = supportsEnglish
    }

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
    case fileReadFailed(String)
    case registrationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidFontFile:
            return "无法解析该字体文件，请选择有效的 .ttf 或 .otf 文件。"
        case .fileReadFailed(let msg):
            return "无法读取所选字体文件：\(msg)"
        case .registrationFailed(let msg):
            return "字体注册失败：\(msg)"
        }
    }
}

// MARK: - Dynamic Device-Installed & Imported Font Catalog

enum AppFontCatalog {
    static let systemId = "system"
    static let familyPrefix = "family:"
    static let postScriptPrefix = "ps:"

    private static let excludedFamilies: Set<String> = [
        "Apple Color Emoji",
        "Apple Symbols",
        "Symbol",
        "Zapf Dingbats",
        "Wingdings"
    ]

    private static let stateLock = NSLock()
    private static var _importedRecords: [ImportedFontRecord] = []
    private static var _importedDescriptors: [String: UIFontDescriptor] = [:]
    private static var _cachedDeviceFonts: [FontOption]?

    static let systemOption = FontOption(
        id: systemId,
        displayName: "系统默认",
        subtitle: "SF Pro + 苹方",
        familyName: "System",
        regularPS: nil,
        mediumPS: nil,
        semiboldPS: nil,
        boldPS: nil,
        weightCount: 0,
        isImported: false,
        systemDesign: .default,
        supportsChinese: true,
        supportsEnglish: true
    )

    static let systemRoundedOption = FontOption(
        id: "system_rounded",
        displayName: "SF Pro Rounded",
        subtitle: "系统内置 · 圆角英文与数字",
        familyName: "SF Pro Rounded",
        regularPS: nil,
        mediumPS: nil,
        semiboldPS: nil,
        boldPS: nil,
        weightCount: 0,
        isImported: false,
        systemDesign: .rounded,
        supportsChinese: false,
        supportsEnglish: true
    )

    static let systemSerifOption = FontOption(
        id: "system_serif",
        displayName: "New York",
        subtitle: "系统内置 · 苹果衬线体",
        familyName: "New York",
        regularPS: nil,
        mediumPS: nil,
        semiboldPS: nil,
        boldPS: nil,
        weightCount: 0,
        isImported: false,
        systemDesign: .serif,
        supportsChinese: false,
        supportsEnglish: true
    )

    static let systemMonoOption = FontOption(
        id: "system_mono",
        displayName: "SF Mono",
        subtitle: "系统内置 · 等宽仪表数字",
        familyName: "SF Mono",
        regularPS: nil,
        mediumPS: nil,
        semiboldPS: nil,
        boldPS: nil,
        weightCount: 0,
        isImported: false,
        systemDesign: .monospaced,
        supportsChinese: false,
        supportsEnglish: true
    )

    static let systemDesignOptions: [FontOption] = [
        systemOption,
        systemRoundedOption,
        systemSerifOption,
        systemMonoOption
    ]

    static var importedRecords: [ImportedFontRecord] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _importedRecords
    }

    static func setImportedRecords(_ records: [ImportedFontRecord]) {
        stateLock.lock()
        _importedRecords = records
        _cachedDeviceFonts = nil
        stateLock.unlock()
        AppFontResolver.clearCache()
    }

    static func invalidateDeviceCache() {
        stateLock.lock()
        _cachedDeviceFonts = nil
        stateLock.unlock()
        AppFontResolver.clearCache()
    }

    static func importedDescriptor(for id: String) -> UIFontDescriptor? {
        stateLock.lock()
        if let cached = _importedDescriptors[id] {
            stateLock.unlock()
            return cached
        }
        let record = _importedRecords.first(where: { $0.id == id })
        stateLock.unlock()

        guard let record else { return nil }
        let fileURL = customFontsDirectory.appendingPathComponent(record.fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let desc = loadDescriptor(from: fileURL) else {
            return nil
        }
        let uiDesc = desc as UIFontDescriptor
        stateLock.lock()
        _importedDescriptors[id] = uiDesc
        stateLock.unlock()
        return uiDesc
    }

    static var importedOptions: [FontOption] {
        importedRecords.map { rec in
            let coverage: (chinese: Bool, english: Bool)
            if let desc = importedDescriptor(for: rec.id) {
                let ctFont = CTFontCreateWithFontDescriptor(desc as CTFontDescriptor, 16, nil)
                coverage = glyphCoverage(ctFont: ctFont)
            } else {
                coverage = glyphCoverage(for: rec.postScriptName)
            }
            return FontOption(
                id: rec.id,
                displayName: rec.displayName,
                subtitle: "\(rec.familyName) · 本地导入",
                familyName: rec.familyName,
                regularPS: rec.postScriptName,
                mediumPS: rec.postScriptName,
                semiboldPS: rec.postScriptName,
                boldPS: rec.postScriptName,
                weightCount: 1,
                isImported: true,
                supportsChinese: coverage.chinese,
                supportsEnglish: coverage.english
            )
        }
    }

    static var deviceFonts: [FontOption] {
        stateLock.lock()
        if let cached = _cachedDeviceFonts {
            stateLock.unlock()
            return cached
        }
        stateLock.unlock()

        let scanned = scanDeviceFonts()
        stateLock.lock()
        _cachedDeviceFonts = scanned
        stateLock.unlock()
        return scanned
    }

    static var installedChineseOptions: [FontOption] {
        [systemOption] + importedOptions + deviceFonts.filter(\.supportsChinese)
    }

    static var installedEnglishOptions: [FontOption] {
        systemDesignOptions + importedOptions + deviceFonts.filter(\.supportsEnglish)
    }

    static var allInstalledOptions: [FontOption] {
        let cn = deviceFonts.filter(\.supportsChinese)
        let enOnly = deviceFonts.filter { !$0.supportsChinese && $0.supportsEnglish }
        return systemDesignOptions + importedOptions + cn + enOnly
    }

    static func option(for id: String) -> FontOption? {
        if let sys = systemDesignOptions.first(where: { $0.id == id }) {
            return sys
        }
        if let imp = importedOptions.first(where: { $0.id == id }) {
            return imp
        }
        if id.hasPrefix(familyPrefix) {
            let family = String(id.dropFirst(familyPrefix.count))
            if let hit = deviceFonts.first(where: { $0.familyName == family }) {
                return hit
            }
            return buildFamilyOption(familyName: family)
        }
        if id.hasPrefix(postScriptPrefix) {
            let ps = String(id.dropFirst(postScriptPrefix.count))
            return buildPostScriptOption(postScriptName: ps)
        }
        return nil
    }

    static func shortName(for id: String) -> String {
        guard let opt = option(for: id) else { return "系统默认" }
        return opt.displayName
    }

    private static func scanDeviceFonts() -> [FontOption] {
        var results: [FontOption] = []
        var seenFamilies = Set<String>()

        // 1. Query persistent user/profile-installed fonts via CoreText (requires com.apple.developer.user-fonts)
        if let descriptors = CTFontManagerCopyRegisteredFontDescriptors(.persistent, true) as? [CTFontDescriptor] {
            var userByFamily: [String: [String]] = [:]
            for desc in descriptors {
                guard let family = (CTFontDescriptorCopyAttribute(desc, kCTFontFamilyNameAttribute) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !family.isEmpty,
                      !family.hasPrefix("."),
                      !excludedFamilies.contains(family),
                      let ps = CTFontDescriptorCopyAttribute(desc, kCTFontNameAttribute) as? String,
                      !ps.isEmpty else { continue }
                userByFamily[family, default: []].append(ps)
            }
            for (family, psNames) in userByFamily {
                let uniquePS = Array(Set(psNames)).sorted()
                guard let opt = buildOption(familyName: family, rawNames: uniquePS, isUserFont: true) else { continue }
                guard opt.supportsChinese || opt.supportsEnglish else { continue }
                seenFamilies.insert(family)
                results.append(opt)
            }
        }

        // 2. Scan system-accessible UIFont families
        for family in UIFont.familyNames {
            if seenFamilies.contains(family) || family.hasPrefix(".") || excludedFamilies.contains(family) {
                continue
            }
            guard let opt = buildFamilyOption(familyName: family) else { continue }
            guard opt.supportsChinese || opt.supportsEnglish else { continue }
            results.append(opt)
        }

        results.sort { lhs, rhs in
            if lhs.isUserFont != rhs.isUserFont {
                return lhs.isUserFont && !rhs.isUserFont
            }
            if lhs.supportsChinese != rhs.supportsChinese {
                return lhs.supportsChinese && !rhs.supportsChinese
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
        return results
    }

    private static func buildFamilyOption(familyName: String) -> FontOption? {
        let rawNames = UIFont.fontNames(forFamilyName: familyName)
        guard !rawNames.isEmpty else { return nil }
        return buildOption(familyName: familyName, rawNames: rawNames, isUserFont: false)
    }

    private static func buildOption(familyName: String, rawNames: [String], isUserFont: Bool) -> FontOption? {
        guard !rawNames.isEmpty else { return nil }

        let nonItalic = rawNames.filter { name in
            let lower = name.lowercased()
            return !lower.contains("italic") && !lower.contains("oblique")
        }
        let candidates = nonItalic.isEmpty ? rawNames : nonItalic

        let regular = pickVariant(from: candidates, preferredTokens: ["regular", "roman", "w3", "book", "normal", "text"])
            ?? candidates.first(where: {
                let lower = $0.lowercased()
                return !lower.contains("bold") && !lower.contains("heavy") && !lower.contains("black") && !lower.contains("light") && !lower.contains("thin") && !lower.contains("ultra") && !lower.contains("condensed")
            })
            ?? candidates[0]

        let medium = pickVariant(from: candidates, preferredTokens: ["medium", "w4", "w5", "demi"])
        let semibold = pickVariant(from: candidates, preferredTokens: ["semibold", "demibold", "w6"])
        let bold = pickVariant(from: candidates, preferredTokens: ["bold", "heavy", "w7", "w8", "black"])

        let ctFont = CTFontCreateWithName(regular as CFString, 16, nil)
        let localizedName = (CTFontCopyLocalizedName(ctFont, kCTFontFamilyNameKey, nil) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = (localizedName?.isEmpty == false ? localizedName! : familyName)
        let coverage = glyphCoverage(ctFont: ctFont)

        let weightCount = rawNames.count
        let subtitle: String
        if isUserFont {
            subtitle = "\(familyName) · 描述文件/用户字体"
        } else if displayName != familyName {
            subtitle = "\(familyName) · \(weightCount) 个字重"
        } else {
            subtitle = "已安装 · \(weightCount) 个字重"
        }

        return FontOption(
            id: "\(familyPrefix)\(familyName)",
            displayName: displayName,
            subtitle: subtitle,
            familyName: familyName,
            regularPS: regular,
            mediumPS: medium,
            semiboldPS: semibold,
            boldPS: bold,
            weightCount: weightCount,
            isImported: false,
            isUserFont: isUserFont,
            supportsChinese: coverage.chinese,
            supportsEnglish: coverage.english
        )
    }

    private static func buildPostScriptOption(postScriptName: String) -> FontOption? {
        guard let uiFont = UIFont(name: postScriptName, size: 16) else { return nil }
        let ctFont = CTFontCreateWithName(postScriptName as CFString, 16, nil)
        let localizedName = (CTFontCopyLocalizedName(ctFont, kCTFontFullNameKey, nil) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = (localizedName?.isEmpty == false ? localizedName! : uiFont.familyName)
        let coverage = glyphCoverage(ctFont: ctFont)

        return FontOption(
            id: "\(postScriptPrefix)\(postScriptName)",
            displayName: displayName,
            subtitle: "\(uiFont.familyName) · 系统字体",
            familyName: uiFont.familyName,
            regularPS: postScriptName,
            mediumPS: postScriptName,
            semiboldPS: postScriptName,
            boldPS: postScriptName,
            weightCount: 1,
            isImported: false,
            supportsChinese: coverage.chinese,
            supportsEnglish: coverage.english
        )
    }

    private static func pickVariant(from names: [String], preferredTokens: [String]) -> String? {
        for token in preferredTokens {
            if let hit = names.first(where: { name in
                let lower = name.lowercased()
                return lower.contains(token) && !lower.contains("condensed") && !lower.contains("compressed") && !lower.contains("narrow")
            }) {
                return hit
            }
        }
        for token in preferredTokens {
            if let hit = names.first(where: { $0.lowercased().contains(token) }) {
                return hit
            }
        }
        return nil
    }

    private static func glyphCoverage(for postScriptName: String) -> (chinese: Bool, english: Bool) {
        let ctFont = CTFontCreateWithName(postScriptName as CFString, 16, nil)
        return glyphCoverage(ctFont: ctFont)
    }

    private static func glyphCoverage(ctFont: CTFont) -> (chinese: Bool, english: Bool) {
        let cnChars: [UniChar] = [0x4E2D, 0x884C] // 中, 行
        var cnGlyphs: [CGGlyph] = [0, 0]
        let hasCN = CTFontGetGlyphsForCharacters(ctFont, cnChars, &cnGlyphs, 2) && cnGlyphs[0] != 0 && cnGlyphs[1] != 0

        let enChars: [UniChar] = [0x0041, 0x0030] // A, 0
        var enGlyphs: [CGGlyph] = [0, 0]
        let hasEN = CTFontGetGlyphsForCharacters(ctFont, enChars, &enGlyphs, 2) && enGlyphs[0] != 0 && enGlyphs[1] != 0

        return (hasCN, hasEN)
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

    private static func loadDescriptor(from fileURL: URL) -> CTFontDescriptor? {
        if let mapped = try? Data(contentsOf: fileURL, options: .mappedIfSafe),
           let descs = CTFontManagerCreateFontDescriptorsFromData(mapped as CFData) as? [CTFontDescriptor],
           let first = descs.first {
            return first
        }
        if let descs = CTFontManagerCreateFontDescriptorsFromURL(fileURL as CFURL) as? [CTFontDescriptor],
           let first = descs.first {
            return first
        }
        return nil
    }

    private static func hasValidFontMagicBytes(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4), header.count == 4 else { return false }
        let bytes = [UInt8](header)
        let isTTF = bytes == [0x00, 0x01, 0x00, 0x00]
        let isOTF = bytes == [0x4F, 0x54, 0x54, 0x4F] // OTTO
        let isTrue = bytes == [0x74, 0x72, 0x75, 0x65] // true
        let isTTC = bytes == [0x74, 0x74, 0x63, 0x66] // ttcf
        return isTTF || isOTF || isTrue || isTTC
    }

    static func registerSavedFonts(_ records: [ImportedFontRecord]) {
        let dir = customFontsDirectory
        var loadedDescriptors: [String: UIFontDescriptor] = [:]
        for rec in records {
            let fileURL = dir.appendingPathComponent(rec.fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            var err: Unmanaged<CFError>?
            _ = CTFontManagerRegisterFontsForURL(fileURL as CFURL, .process, &err)
            if let desc = loadDescriptor(from: fileURL) {
                loadedDescriptors[rec.id] = desc as UIFontDescriptor
            }
        }
        stateLock.lock()
        _importedDescriptors = loadedDescriptors
        stateLock.unlock()
        setImportedRecords(records)
    }

    static func importFontFile(from sourceURL: URL) throws -> ImportedFontRecord {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let rawExt = sourceURL.pathExtension.lowercased()
        let allowedExts: Set<String> = ["ttf", "otf", "ttc"]
        let destExt = allowedExts.contains(rawExt) ? rawExt : (rawExt.isEmpty ? "ttf" : rawExt)

        let uniqueId = "custom_\(UUID().uuidString.prefix(8).lowercased())"
        let destName = "\(uniqueId).\(destExt)"
        let destURL = customFontsDirectory.appendingPathComponent(destName)
        if FileManager.default.fileExists(atPath: destURL.path) {
            try? FileManager.default.removeItem(at: destURL)
        }

        // Safely coordinate reading from Files / iCloud Drive / third-party File Providers
        var coordError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordError) { coordinatedURL in
            do {
                try FileManager.default.copyItem(at: coordinatedURL, to: destURL)
            } catch {
                do {
                    let data = try Data(contentsOf: coordinatedURL, options: .mappedIfSafe)
                    try data.write(to: destURL, options: .atomic)
                } catch let readErr {
                    copyError = readErr
                }
            }
        }
        if let coordError {
            try? FileManager.default.removeItem(at: destURL)
            throw AppFontError.fileReadFailed(coordError.localizedDescription)
        }
        if let copyError {
            try? FileManager.default.removeItem(at: destURL)
            throw AppFontError.fileReadFailed(copyError.localizedDescription)
        }
        guard FileManager.default.fileExists(atPath: destURL.path) else {
            throw AppFontError.fileReadFailed("目标文件未生成，请确认文件已下载到本机后重试。")
        }

        // Validate by extension or binary header magic bytes so renamed font files also work
        if !allowedExts.contains(rawExt) && !hasValidFontMagicBytes(at: destURL) {
            try? FileManager.default.removeItem(at: destURL)
            throw AppFontError.invalidFontFile
        }

        // Descriptor-first validation works even if the same font name conflicts with a profile font
        guard let first = loadDescriptor(from: destURL) else {
            try? FileManager.default.removeItem(at: destURL)
            throw AppFontError.invalidFontFile
        }

        // Best-effort process registration (ignore 105 AlreadyRegistered, 305 DuplicatedName, or conflicts)
        var regErr: Unmanaged<CFError>?
        _ = CTFontManagerRegisterFontsForURL(destURL as CFURL, .process, &regErr)

        stateLock.lock()
        _importedDescriptors[uniqueId] = first as UIFontDescriptor
        stateLock.unlock()

        let ctFont = CTFontCreateWithFontDescriptor(first, 16, nil)
        let psName = (CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String)
            ?? (CTFontCopyPostScriptName(ctFont) as String)
        let family = (CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String)
            ?? (CTFontCopyFamilyName(ctFont) as String)
        let localized = (CTFontCopyLocalizedName(ctFont, kCTFontFamilyNameKey, nil) as String?)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let display: String
        if let localized, !localized.isEmpty {
            display = localized
        } else if !family.isEmpty {
            display = family
        } else {
            display = baseName
        }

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
        stateLock.lock()
        _importedDescriptors.removeValue(forKey: record.id)
        stateLock.unlock()
        invalidateDeviceCache()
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
        if let sysDesign = option.systemDesign {
            return .system(size: size, weight: weight, design: swiftDesign(from: sysDesign))
        }
        if option.isImported, let desc = AppFontCatalog.importedDescriptor(for: option.id) {
            return Font(UIFont(descriptor: desc.withSize(size), size: size))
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
        return resolvedOptionDescriptor(opt, size: size, weight: weight, uiWeight: uiWeight)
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
            return resolvedOptionDescriptor(opt, size: size, weight: weight, uiWeight: uiWeight)
        }
        return UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
    }

    private static func resolvedOptionDescriptor(
        _ opt: FontOption,
        size: CGFloat,
        weight: Font.Weight,
        uiWeight: UIFont.Weight
    ) -> UIFontDescriptor {
        if let sysDesign = opt.systemDesign {
            let base = UIFont.systemFont(ofSize: size, weight: uiWeight).fontDescriptor
            return base.withDesign(sysDesign) ?? base
        }
        let wantsBold = weight == .bold || weight == .heavy || weight == .black || weight == .semibold
        if opt.isImported, let desc = AppFontCatalog.importedDescriptor(for: opt.id) {
            let sized = desc.withSize(size)
            if wantsBold {
                return sized.withSymbolicTraits(.traitBold) ?? sized
            }
            return sized
        }
        if let ps = opt.postScriptName(for: weight), let ui = UIFont(name: ps, size: size) {
            if opt.weightCount == 1 && wantsBold {
                return ui.fontDescriptor.withSymbolicTraits(.traitBold) ?? ui.fontDescriptor
            }
            return ui.fontDescriptor
        }
        if let reg = opt.regularPS, let ui = UIFont(name: reg, size: size) {
            if wantsBold {
                return ui.fontDescriptor.withSymbolicTraits(.traitBold) ?? ui.fontDescriptor
            }
            return ui.fontDescriptor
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
