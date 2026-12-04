import Foundation
import Testing
@testable import Localization

// 繁体中文与日语：每张语言表必须覆盖英文表的全部原文，占位符数量一致。不切换全局语言
@Suite struct MultiLanguageTests {
    static let languages: [(String, Translations)] = [("繁体", .traditionalChinese), ("日语", .japanese)]

    @Test func tablesCoverEnglishKeys() {
        let english = Set(Translations.shared.entries.keys)
        for (name, table) in Self.languages {
            let keys = Set(table.entries.keys)
            let missing = english.subtracting(keys).sorted()
            let extra = keys.subtracting(english).sorted()
            #expect(missing.isEmpty, "\(name)表缺少：\(missing.prefix(20))")
            #expect(extra.isEmpty, "\(name)表多出：\(extra.prefix(20))")
        }
    }

    @Test func placeholdersMatch() {
        for (name, table) in Self.languages {
            for (source, translation) in table.entries {
                #expect(Self.placeholdersMatch(source: source, translation: translation), "\(name)：\(source) → \(translation)")
                #expect(!translation.trimmingCharacters(in: .whitespaces).isEmpty, "\(name)：\(source) 译文为空")
            }
        }
    }

    /// 原文有 n 个 `{}`：译文要么也是 n 个 `{}`，要么恰好用 {1}…{n} 调序
    static func placeholdersMatch(source: String, translation: String) -> Bool {
        let count = source.components(separatedBy: "{}").count - 1
        let plain = translation.components(separatedBy: "{}").count - 1
        let numbered = Set(translation.matches(of: /\{(\d+)\}/).map { Int($0.output.1)! })
        if numbered.isEmpty { return plain == count }
        return plain == 0 && numbered == Set(count > 0 ? Array(1...count) : [])
    }

    @Test func traditionalUsesTaiwanTerms() {
        let table = Translations.traditionalChinese
        #expect(table.translate("内存") == "記憶體")
        #expect(table.translate("磁盘") == "磁碟")
        #expect(table.translate("网络") == "網路")
        #expect(table.translate("设置") == "設定")
        #expect(table.translate("菜单栏") == "選單列")
        #expect(table.translate("12 个进程") == "12 個處理程序")
        // 繁体译文里不应残留简体字
        for (source, translation) in table.entries {
            #expect(L10n.traditional(translation) == translation, "可能含简体字：\(source) → \(translation)")
        }
    }

    @Test func japaneseUsesMacTerms() {
        let table = Translations.japanese
        #expect(table.translate("内存") == "メモリ")
        #expect(table.translate("菜单栏") == "メニューバー")
        #expect(table.translate("进程") == "プロセス")
        #expect(table.translate("设置") == "設定")
        #expect(table.translate("设置 · 关于") == "設定 · 情報")
        // 调序模板：启用/停用要能接「しました」
        #expect(table.translate("已启用“Foo”") == "「Foo」を有効化しました")
    }

    @Test func fallbackConvertsToTraditional() {
        #expect(L10n.traditional("内存与网络") == "內存與網絡")
    }

    @Test(arguments: [
        ("zh-Hans-CN", AppLanguage.chinese), ("zh-Hans", .chinese), ("zh-CN", .chinese), ("zh", .chinese), ("zh-SG", .chinese),
        ("zh-Hant-TW", .traditionalChinese), ("zh-Hant", .traditionalChinese), ("zh-TW", .traditionalChinese),
        ("zh-HK", .traditionalChinese), ("zh_Hant_HK", .traditionalChinese), ("zh-Hans-HK", .chinese),
        ("ja-JP", .japanese), ("ja", .japanese), ("en-US", .english), ("fr-FR", .english), ("ko", .english),
    ])
    func resolvesSystemLanguage(code: String, expected: AppLanguage) {
        #expect(AppLanguage.resolve(preferred: code) == expected)
    }

    @Test func explicitLanguagesResolveToThemselves() {
        for language in AppLanguage.allCases where language != .system {
            #expect(language.resolved == language)
        }
    }

    /// zh-Hant.lproj、ja.lproj 的键与 en.lproj 一致，占位符一致
    @Test(arguments: ["App/%@.lproj/Localizable.strings", "App/%@.lproj/AppShortcuts.strings", "Widget/%@.lproj/Localizable.strings"])
    func bundleStringsCoverEnglish(pattern: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        func load(_ language: String) throws -> [String: String] {
            let data = try Data(contentsOf: root.appendingPathComponent(String(format: pattern, language)))
            return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        }
        let english = try load("en")
        let placeholders = { (text: String) in text.matches(of: /\$\{[a-zA-Z]+\}/).map { String($0.output) }.sorted() }
        for language in ["zh-Hant", "ja"] {
            let table = try load(language)
            #expect(Set(table.keys) == Set(english.keys), "\(language)：\(pattern) 的键与英文不一致")
            for (key, value) in table {
                #expect(!value.isEmpty)
                #expect(placeholders(key) == placeholders(value), "\(language)：\(key) 的占位符不一致")
            }
        }
    }
}
