import CoreLocation
import Testing
@testable import OpenStatsUI
@testable import Localization

@MainActor
@Suite struct LocationAccessTests {
    @Test func mapsAuthorizationStatus() {
        #expect(LocationAccess.state(for: .notDetermined) == .notDetermined)
        #expect(LocationAccess.state(for: .authorizedAlways) == .authorized)
        #expect(LocationAccess.state(for: .denied) == .denied)
        #expect(LocationAccess.state(for: .restricted) == .denied)
    }

    @Test func accessButtonTextsAreTranslated() {
        #expect(Translations.shared.translate("允许读取") == "Allow")
        #expect(Translations.shared.translate("打开定位服务设置") == "Open Location Services")
    }
}
