import Foundation
@testable import Metrics
import Testing
@testable import OpenStatsUI

// 不切换界面语言：其他套件并行运行，依赖中文原文
@Suite struct IntentFormatTests {
    @Test func percentValuesAreClampedAndRoundedToOneDecimal() {
        #expect(IntentFormat.percentValue(0.1234) == 12.3)
        #expect(IntentFormat.percentValue(0.9999) == 100)
        #expect(IntentFormat.percentValue(1.5) == 100)
        #expect(IntentFormat.percentValue(-0.2) == 0)
    }

    @Test func temperatureFollowsTheUnitSetting() {
        #expect(IntentFormat.temperatureValue(61.26, fahrenheit: false) == 61.3)
        #expect(IntentFormat.temperatureValue(100, fahrenheit: true) == 212)
        #expect(IntentFormat.cpuTemperature(61.6, fahrenheit: false) == "CPU 温度 62°C")
        #expect(IntentFormat.cpuTemperature(100, fahrenheit: true) == "CPU 温度 212°F")
    }

    @Test func diskIsReportedInDecimalGigabytes() {
        #expect(IntentFormat.diskGigabytes(245_670_000_000) == 245.7)
        #expect(IntentFormat.diskGigabytes(0) == 0)
    }

    @Test func readingTexts() {
        #expect(IntentFormat.cpu(0.256) == "CPU 占用 26%")
        #expect(IntentFormat.network(download: 1_500_000, upload: 512) == "下载 1.4 MB/s，上传 512 B/s")
        var battery = BatteryStatus(level: 0.8, isCharging: true, isPluggedIn: true, isFullyCharged: false)
        battery.systemHealth = 0.91
        #expect(IntentFormat.battery(battery) == "电量 80%，充电中，健康度 91%")
        battery.isCharging = false
        battery.systemHealth = nil
        #expect(IntentFormat.battery(battery) == "电量 80%，已接电源")
        battery.isPluggedIn = false
        #expect(IntentFormat.battery(battery) == "电量 80%")
    }

    @Test func keepAwakeTexts() {
        #expect(IntentFormat.keepAwake(active: false, endDate: nil) == "防休眠已关闭")
        #expect(IntentFormat.keepAwake(active: true, endDate: nil) == "防休眠已开启")
        let text = IntentFormat.keepAwake(active: true, endDate: Date().addingTimeInterval(3600))
        #expect(text.hasPrefix("防休眠已开启，") && text.hasSuffix(" 结束"))
    }

    @Test func keepAwakeDurationsMatchTheAppPresets() {
        #expect(IntentFormat.keepAwakeDuration(minutes: nil) == nil)
        #expect(IntentFormat.keepAwakeDuration(minutes: 0) == .unlimited)
        #expect(IntentFormat.keepAwakeDuration(minutes: 60) == .hour1)
        #expect(IntentFormat.keepAwakeDuration(minutes: 720) == .hours12)
        #expect(IntentFormat.keepAwakeDuration(minutes: 45) == nil)
        // App 目标里的时长选项（KeepAwakeDurationOption）与这些原始值一一对应
        #expect(KeepAwakeController.Duration.allCases.map(\.rawValue) == [60, 120, 240, 480, 720, 0])
    }

    @Test func fanModesExcludeCustom() {
        #expect(IntentFormat.fanMode("automatic") == .automatic)
        #expect(IntentFormat.fanMode("cooling") == .cooling)
        #expect(IntentFormat.fanMode("maximum") == .maximum)
        #expect(IntentFormat.fanMode("custom") == nil)
        #expect(IntentFormat.fanMode("turbo") == nil)
    }

    @Test func pagesMapToPanelTabs() {
        // App 目标里的页面选项（PageOption）用的是这些原始值
        let pages = ["overview", "system", "history", "cpu", "gpu", "memory", "disk", "network", "thermal", "battery",
                     "processes", "keepAwake", "cleaner", "uninstaller", "startupItems", "settingsGeneral"]
        for page in pages { #expect(IntentFormat.page(page)?.rawValue == page) }
        #expect(IntentFormat.page(nil) == nil)
        #expect(IntentFormat.page("nowhere") == nil)
    }

    @Test func failureCarriesItsMessage() {
        let failure = IntentFailure("读不到 CPU 温度")
        #expect(failure.errorDescription == "读不到 CPU 温度")
    }
}
