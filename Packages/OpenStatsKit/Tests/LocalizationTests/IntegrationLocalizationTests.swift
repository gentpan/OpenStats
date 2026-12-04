import Foundation
import Testing
@testable import Localization

// 快捷指令、控件与小组件的文案：运行时文字走 tr 的翻译表，静态标题走 App / Widget 的 en.lproj
@Suite struct IntegrationLocalizationTests {
    @Test func runtimeTextsHaveEnglish() {
        let table = Translations.shared
        let samples: [(String, String)] = [
            ("CPU 占用 26%", "CPU usage 26%"),
            ("CPU 温度 62°C", "CPU temperature 62°C"),
            ("内存占用 62%（10 GB / 16 GB），压力正常", "Memory usage 62% (10 GB / 16 GB), pressure Normal"),
            ("磁盘可用 245 GB，共 1 TB", "245 GB free of 1 TB"),
            ("下载 1.4 MB/s，上传 512 B/s", "Download 1.4 MB/s, upload 512 B/s"),
            ("防休眠已开启，18:30 结束", "Keep Awake is on until 18:30"),
            ("风扇已切换到“降温”", "Fans set to “Cooling”"),
            ("磁盘可用 1.2 TB", "1.2 TB free"),
            ("风扇 · 自动", "Fans · Auto"),
        ]
        for (source, english) in samples {
            #expect(table.translate(source) == english)
        }
        for key in ["已接电源", "防休眠已关闭", "防休眠已开启", "OpenStats 尚未启动完成", "调节风扇需要先安装辅助工具",
                    "系统概览", "网络速度", "温度与风扇", "电池与蓝牙设备", "本机", "温度", "风扇", "下载", "上传",
                    "这台 Mac 没有电池", "读不到 CPU 温度", "查询公网 IP 失败"] {
            #expect(table.translate(key) != nil, "缺少译文：\(key)")
        }
    }

    /// en.lproj 里的 .strings 能解析，键是中文、值是英文
    @Test(arguments: ["App/en.lproj/Localizable.strings", "App/en.lproj/AppShortcuts.strings", "Widget/en.lproj/Localizable.strings"])
    func bundleStringsAreEnglish(path: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent(path))
        let table = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        #expect(!table.isEmpty)
        for (key, value) in table {
            #expect(!value.isEmpty && !L10n.containsChinese(value), "\(path)：\(key) 的译文不是英文")
            if key.contains("${") {
                let placeholders = { (text: String) in text.matches(of: /\$\{[a-zA-Z]+\}/).map { String($0.output) }.sorted() }
                #expect(placeholders(key) == placeholders(value), "\(path)：\(key) 的占位符不一致")
            }
        }
    }
}
