import Testing
@testable import OpenStatsUI
@testable import Localization

@Suite struct WindowBackdropTests {
    @Test func everyDecoratedStyleHasLightAndDarkPalettes() {
        #expect(WindowBackdropStyle.system.palette(dark: false) == nil)
        for style in WindowBackdropStyle.allCases where style != .system {
            for dark in [false, true] {
                let palette = style.palette(dark: dark)
                #expect(palette != nil)
                #expect(palette?.glows.isEmpty == false)
                #expect(palette?.glows.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) } == true)
            }
        }
    }

    @Test func styleNamesAreTranslated() {
        for style in WindowBackdropStyle.allCases {
            #expect(Translations.shared.translate(style.title) != nil)
        }
        #expect(Translations.shared.translate("窗口背景") == "Window Background")
    }
}

@Suite struct FrostedGlassTests {
    @Test func clarityMapsToTintOpacity() {
        #expect(abs(DS.Frosted.tintOpacity(for: 0) - 0.85) < 0.0001)
        #expect(abs(DS.Frosted.tintOpacity(for: 1) - 0.15) < 0.0001)
        #expect(abs(DS.Frosted.tintOpacity(for: 2) - 0.15) < 0.0001)
        #expect(DS.Frosted.tintOpacity(for: 0.3) > DS.Frosted.tintOpacity(for: 0.7))
    }

    @Test func slidersAreTranslated() {
        #expect(Translations.shared.translate("模糊") == "Blur")
        #expect(Translations.shared.translate("透明度") == "Transparency")
    }
}
