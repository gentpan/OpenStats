import Testing
@testable import Localization

@Suite struct AlertsTranslationTests {
    @Test func translatesRuleTexts() {
        let table = Translations.shared
        #expect(table.translate("CPU 总占用高于 90%") == "Total CPU Usage above 90%")
        #expect(table.translate("电池电量低于 20%") == "Battery level below 20%")
        #expect(table.translate("当前值 95%，已持续 1 分钟") == "Now 95%, for 1 min")
        #expect(table.translate("网络下载速度已恢复") == "Download Speed back to normal")
        #expect(table.translate("持续 30 秒") == "For 30s")
        // 原有译文不受影响
        #expect(table.translate("网络已恢复") == "Network Restored")
        #expect(table.translate("持续时间") == "Duration")
    }
}
