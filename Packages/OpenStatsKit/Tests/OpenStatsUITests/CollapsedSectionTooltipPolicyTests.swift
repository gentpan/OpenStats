import Foundation
import Testing

/// 源码策略检查，不是 Tooltip 计时/鼠标交互的崩溃复现测试。
/// 点击展开会移除共享折叠行，不能重新给这个瞬时按钮挂原生 SwiftUI Tooltip。
@Suite struct CollapsedSectionTooltipPolicyTests {
    private func source(_ file: String) throws -> String {
        let package = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: package.appendingPathComponent("Sources/OpenStatsUI/Popover/\(file)"),
                          encoding: .utf8)
    }

    private func collapsedSectionSource() throws -> String {
        let text = try source("PopoverRootView.swift")
        let start = try #require(text.range(of: "struct CollapsedSection: View {"))
        let end = try #require(text.range(of: "\nextension View {", range: start.upperBound..<text.endIndex))
        // 只检查实际声明，注释中的说明不应导致失败。
        return text[start.lowerBound..<end.lowerBound].components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test func transientExpansionButtonDoesNotInstallNativeTooltip() throws {
        let row = try collapsedSectionSource()
        #expect(!row.contains(".help("))
    }

    @Test func expansionActionAndAccessibleSummaryRemainAvailable() throws {
        let row = try collapsedSectionSource()
        #expect(row.contains("Button(action: expand)"))
        #expect(row.contains(#".accessibilityLabel(tr("展开\(title)"))"#))
        #expect(row.contains(".accessibilityValue(summary)"))
    }

    @Test func dnsAndPurityUseTheSharedExpansionControl() throws {
        let network = try source("NetworkPopover.swift")
        #expect(network.contains("CollapsedSection(title: PopoverSection.networkDNS.title"))
        #expect(network.contains("model.settings.setExpanded(.networkDNS, true)"))
        #expect(network.contains("CollapsedSection(title: PopoverSection.networkPurity.title"))
        #expect(network.contains("model.settings.setExpanded(.networkPurity, true)"))
    }
}
