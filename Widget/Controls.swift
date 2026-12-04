import AppIntents
import AppKit
import Metrics
import SwiftUI
import WidgetKit

// 控制中心控件（macOS 26）。控件的意图在扩展的沙盒进程里执行，碰不到主应用的状态，所以只负责转交：
// 主应用在运行时发 Darwin 通知（每个操作一个名字，主应用在 SystemIntegration 里监听）；
// 没在运行时打开 openstats://command/…，由系统拉起主应用并执行同一个操作。
// “打开 OpenStats”始终走链接：由系统激活应用，后台应用自己调 activate 在 macOS 14 起可能被拒绝。
// 防休眠开关的状态读主应用写的共享快照，主应用状态一变就重写快照并让系统刷新控件。

enum ControlCommand {
    static func send(_ command: WidgetCommand) {
        if command == .open || NSRunningApplication.runningApplications(withBundleIdentifier: WidgetShare.appBundleIdentifier).isEmpty {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = command == .open
            NSWorkspace.shared.open(command.url, configuration: configuration)
        } else {
            command.post()
        }
    }
}

@available(macOS 26.0, *)
struct KeepAwakeValueProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        WidgetShare.read()?.isKeepAwakeActive() ?? false
    }
}

@available(macOS 26.0, *)
struct SetKeepAwakeControlIntent: SetValueIntent {
    static let title: LocalizedStringResource = "防休眠"
    static let isDiscoverable = false

    @Parameter(title: "开启")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        ControlCommand.send(value ? .keepAwakeOn : .keepAwakeOff)
        return .result()
    }
}

@available(macOS 26.0, *)
struct KeepAwakeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.keepAwakeControl, provider: KeepAwakeValueProvider()) { isOn in
            ControlWidgetToggle("防休眠", isOn: isOn, action: SetKeepAwakeControlIntent()) { on in
                Label(on ? "已开启" : "已关闭", systemImage: on ? "cup.and.saucer.fill" : "cup.and.saucer")
            }
        }
        .displayName("防休眠")
    }
}

@available(macOS 26.0, *)
struct PurgeMemoryControlIntent: AppIntent {
    static let title: LocalizedStringResource = "释放内存"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        ControlCommand.send(.purgeMemory)
        return .result()
    }
}

@available(macOS 26.0, *)
struct PurgeMemoryControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.purgeMemoryControl) {
            ControlWidgetButton(action: PurgeMemoryControlIntent()) {
                Label("释放内存", systemImage: "memorychip")
            }
        }
        .displayName("释放内存")
    }
}

@available(macOS 26.0, *)
struct OpenOpenStatsControlIntent: AppIntent {
    static let title: LocalizedStringResource = "打开 OpenStats"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        ControlCommand.send(.open)
        return .result()
    }
}

@available(macOS 26.0, *)
struct OpenAppControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.openAppControl) {
            ControlWidgetButton(action: OpenOpenStatsControlIntent()) {
                Label("打开 OpenStats", systemImage: "waveform.path.ecg")
            }
        }
        .displayName("打开 OpenStats")
    }
}
