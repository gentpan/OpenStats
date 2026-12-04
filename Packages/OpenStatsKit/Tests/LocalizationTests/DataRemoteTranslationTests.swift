import Testing
@testable import Localization

@Suite struct DataRemoteTranslationTests {
    @Test func newStringsHaveEnglish() {
        let table = Translations.shared
        #expect(table.translate("远程设备") == "Remote Devices")
        #expect(table.translate("更新于 10:20:30") == "Updated 10:20:30")
        #expect(table.translate("30 天") == "30 days")
        #expect(table.translate("90 天") == "90 d")
        #expect(table.translate("令牌错误") == "Wrong token")
    }
}
