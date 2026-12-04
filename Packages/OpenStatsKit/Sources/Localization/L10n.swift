import Foundation

/// 界面语言。源代码里的文案是简体中文；选择其他语言时，`tr` 在显示前把中文换成对应译文。
///
/// 翻译表以中文原文为键：没有插值的文案精确匹配；带插值的文案用 `{}` 表示插入的内容，
/// 例如 “{} 个进程” → “{} processes”，译文里可以写 `{1}`、`{2}` 调整顺序。
public enum AppLanguage: String, CaseIterable, Sendable {
    case system, chinese, traditionalChinese, english, japanese

    /// 跟随系统时按系统首选语言选择：繁体中文地区用繁体，其他中文用简体，日语用日语，其余用英文。
    /// 读全局偏好而不是 Locale.preferredLanguages：后者会被应用自己写入的 AppleLanguages 覆盖
    public var resolved: AppLanguage {
        guard self == .system else { return self }
        let global = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Self.resolve(preferred: global?.first ?? Locale.preferredLanguages.first ?? "zh")
    }

    /// 系统语言代码（zh-Hans-CN、zh-TW、ja-JP、en……）对应的界面语言
    public static func resolve(preferred: String) -> AppLanguage {
        let code = preferred.lowercased().replacingOccurrences(of: "_", with: "-")
        let parts = code.split(separator: "-").map(String.init)
        switch parts.first {
        case "zh":
            if parts.contains("hans") { return .chinese }
            if parts.contains("hant") || parts.contains("tw") || parts.contains("hk") || parts.contains("mo") { return .traditionalChinese }
            return .chinese
        case "ja":
            return .japanese
        default:
            return .english
        }
    }

    /// 写入 AppleLanguages 的语言代码；跟随系统时为 nil
    var languageCode: String? {
        switch self {
        case .system: nil
        case .chinese: "zh-Hans"
        case .traditionalChinese: "zh-Hant"
        case .english: "en"
        case .japanese: "ja"
        }
    }

    /// 让系统提供的文字（日期、显示器名称、应用名称）与界面语言一致：写入应用自己的 AppleLanguages，下次启动生效
    public func applyToProcessLocale(defaults: UserDefaults = .standard) {
        // 地区保持用户设置（影响日期顺序、单位等），只换语言
        let region = (CFPreferencesCopyValue("AppleLocale" as CFString, kCFPreferencesAnyApplication,
                                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String)
            .map { Locale(identifier: $0).region?.identifier ?? "US" } ?? "US"
        guard let code = languageCode else {
            defaults.removeObject(forKey: "AppleLanguages")
            defaults.removeObject(forKey: "AppleLocale")
            return
        }
        defaults.set([code], forKey: "AppleLanguages")
        defaults.set(code.replacingOccurrences(of: "-", with: "_") + "_\(region)", forKey: "AppleLocale")
    }
}

public enum L10n {
    /// 默认中文；应用启动时按设置调用 configure。单元测试与辅助工具不调用，始终保持中文原文
    nonisolated(unsafe) public private(set) static var language: AppLanguage = .chinese
    /// 截图与调试时记录没有翻译的中文，便于补全
    nonisolated(unsafe) public static var missLog: URL?

    public static var isEnglish: Bool { language == .english }

    /// 界面用中文（简体或繁体）：只有中文的数据（例如第三方返回的中文说明）可以直接显示
    public static var isChinese: Bool { language == .chinese || language == .traditionalChinese }

    /// 格式化日期用的地区：简体中文沿用系统设置；其他语言换成对应语言的月份名等，地区沿用系统设置
    public static var locale: Locale {
        guard let code = language.languageCode, language != .chinese else { return .current }
        return Locale(identifier: code.replacingOccurrences(of: "-", with: "_") + "_" + (Locale.current.region?.identifier ?? "US"))
    }

    /// 系统接口取地区名、语言名等用的语言代码
    public static var languageIdentifier: String { language.languageCode ?? "zh-Hans" }

    /// 数据里同时有中文和英文两种写法（地名、运营商等）时选一种：中文界面用中文（繁体界面转成繁体），其他语言用英文
    public static func pick(chinese: String, english: String) -> String {
        switch language {
        case .chinese, .system: chinese
        case .traditionalChinese: traditional(chinese)
        case .english, .japanese: english
        }
    }

    /// 只有中文的数据在繁体界面下逐字转成繁体，其他语言原样返回
    public static func chineseText(_ text: String) -> String {
        language == .traditionalChinese ? traditional(text) : text
    }

    /// 简体到繁体的逐字转换（系统 ICU 的 Hans-Hant），用于翻译表没有收录的文字
    public static func traditional(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
    }

    public static func configure(_ language: AppLanguage) {
        lock.lock()
        self.language = language.resolved
        cache = [:]
        lock.unlock()
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String] = [:]
    nonisolated(unsafe) private static var misses = Set<String>()

    static func translate(_ text: String) -> String {
        guard language != .chinese, language != .system, containsChinese(text) else { return text }
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[text] { return cached }
        let result: String
        switch language {
        case .traditionalChinese:
            // 表里没有的条目逐字转成繁体，至少字形一致
            result = Translations.traditionalChinese.translate(text) ?? {
                recordMiss(text)
                return traditional(text)
            }()
        case .japanese:
            // 表里没有的条目退回英文
            result = Translations.japanese.translate(text) ?? Translations.shared.translate(text) ?? {
                recordMiss(text)
                return text
            }()
        default:
            result = Translations.shared.translate(text) ?? {
                recordMiss(text)
                return text
            }()
        }
        // 带数字的文案不断变化，缓存设上限
        if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        cache[text] = result
        return result
    }

    static func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3000...0x303F).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }

    private static func recordMiss(_ text: String) {
        guard let missLog, misses.insert(text).inserted else { return }
        if let handle = try? FileHandle(forWritingTo: missLog) {
            handle.seekToEndOfFile()
            handle.write(Data((text.replacingOccurrences(of: "\n", with: "\\n") + "\n").utf8))
            try? handle.close()
        } else {
            try? Data((text + "\n").utf8).write(to: missLog)
        }
    }
}

/// 界面文案：非简体中文界面下返回对应译文，简体中文原样返回
@inline(__always)
public func tr(_ text: String) -> String {
    L10n.translate(text)
}

/// 翻译表：精确匹配表与带 `{}` 的模板。每种语言一个实例
final class Translations: @unchecked Sendable {
    /// 英文
    static let shared = Translations(tables: Translations.tables)
    static let traditionalChinese = Translations(tables: [Translations.traditionalChineseTable])
    static let japanese = Translations(tables: [Translations.japaneseTable])

    private var exact: [String: String] = [:]
    private var templates: [Template] = []

    struct Template {
        let fragments: [String]
        let regex: NSRegularExpression
        let english: String
    }

    /// 原文 → 译文（测试用来核对各语言表的键集合与占位符）
    private(set) var entries: [String: String] = [:]

    private init(tables: [String]) {
        for table in tables {
            for line in table.split(separator: "\n", omittingEmptySubsequences: true) {
                let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { continue }
                let source = String(parts[0]).replacingOccurrences(of: "\\n", with: "\n")
                let english = String(parts[1]).replacingOccurrences(of: "\\n", with: "\n")
                entries[source] = english
                if source.contains("{}") {
                    let fragments = source.components(separatedBy: "{}")
                    let pattern = "^" + fragments.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "(.*?)") + "$"
                    if let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) {
                        templates.append(Template(fragments: fragments.filter { !$0.isEmpty }, regex: regex, english: english))
                    }
                } else {
                    exact[source] = english
                }
            }
        }
        // 片段越长越具体，优先匹配
        templates.sort { $0.fragments.joined().count > $1.fragments.joined().count }
    }

    func translate(_ text: String, depth: Int = 0) -> String? {
        if let english = exact[text] { return english }
        let range = NSRange(text.startIndex..., in: text)
        for template in templates where template.fragments.allSatisfy(text.contains) {
            guard let match = template.regex.firstMatch(in: text, range: range) else { continue }
            var values: [String] = []
            for index in 1..<match.numberOfRanges {
                guard let r = Range(match.range(at: index), in: text) else { continue }
                let value = String(text[r])
                // 插进来的内容本身也可能是中文（例如来自其他模块的名称），能翻就翻
                values.append(depth < 2 && L10n.containsChinese(value) ? (translate(value, depth: depth + 1) ?? value) : value)
            }
            return fill(template.english, values)
        }
        return nil
    }

    private func fill(_ english: String, _ values: [String]) -> String {
        var result = english
        // 先替换带序号的 {1}{2}，再按顺序替换 {}
        for (index, value) in values.enumerated() {
            result = result.replacingOccurrences(of: "{\(index + 1)}", with: value)
        }
        var iterator = values.makeIterator()
        while let range = result.range(of: "{}") {
            result.replaceSubrange(range, with: iterator.next() ?? "")
        }
        return result
    }
}
