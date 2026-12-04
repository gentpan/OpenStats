import Testing
@testable import Localization

@Suite struct FanCurveTranslationTests {
    @Test func translatesFanCurveTable() {
        let table = Translations.shared
        #expect(table.translate("风扇曲线") == "Fan Curve")
        #expect(table.translate("曲线点 3") == "Curve point 3")
        #expect(table.translate("增加温度") == "Increase Temperature")
    }
}
