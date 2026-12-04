import Localization
import Metrics
import SwiftUI

/// 通知设置里的自定义规则：列表、添加、编辑、删除、开关
struct CustomAlertRulesSection: View {
    @Environment(AppModel.self) private var model
    @State private var editing: UUID?

    var body: some View {
        let settings = model.settings
        let rules = settings.customAlertRules
        let fahrenheit = settings.useFahrenheit

        SettingsGroup(caption: tr("自定义规则")) {
            ForEach(Array(rules.enumerated()), id: \.element.id) { index, rule in
                let isEditing = editing == rule.id
                GroupRow(showsDivider: index > 0) {
                    SettingRow(title: rule.summary(fahrenheit: fahrenheit), subtitle: rule.detail, icon: rule.metric.symbol) {
                        HStack(spacing: DS.Space.s2) {
                            MiniIconButton(systemName: isEditing ? "checkmark" : "pencil", help: isEditing ? tr("完成") : tr("编辑规则")) {
                                editing = isEditing ? nil : rule.id
                            }
                            MiniIconButton(systemName: "trash", help: tr("删除规则")) {
                                if editing == rule.id { editing = nil }
                                settings.customAlertRules.removeAll { $0.id == rule.id }
                            }
                            DSToggle(isOn: binding(rule).isEnabled, label: rule.summary(fahrenheit: fahrenheit))
                        }
                    }
                }
                if isEditing {
                    GroupRow {
                        CustomAlertRuleEditor(rule: binding(rule), fahrenheit: fahrenheit)
                    }
                }
            }
            GroupRow(showsDivider: !rules.isEmpty) {
                HStack {
                    Button {
                        let rule = CustomAlertRule(metric: .cpuLoad)
                        settings.customAlertRules.append(rule)
                        editing = rule.id
                    } label: {
                        Label(tr("添加规则"), systemImage: "plus")
                    }
                    .buttonStyle(DSButtonStyle(kind: .secondary))
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// 按标识绑定到设置里的那条规则；规则被删掉后写入不再生效
    private func binding(_ rule: CustomAlertRule) -> Binding<CustomAlertRule> {
        let settings = model.settings
        return Binding(
            get: { settings.customAlertRules.first { $0.id == rule.id } ?? rule },
            set: { updated in
                guard let index = settings.customAlertRules.firstIndex(where: { $0.id == rule.id }),
                      settings.customAlertRules[index] != updated else { return }
                settings.customAlertRules[index] = updated
            })
    }
}

/// 一条规则的编辑区：指标、条件与阈值、持续时间、冷却时间、恢复时通知
private struct CustomAlertRuleEditor: View {
    @Binding var rule: CustomAlertRule
    let fahrenheit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s3) {
            SettingRow(title: tr("指标")) {
                Picker(tr("指标"), selection: Binding(get: { rule.metric }, set: { rule.setMetric($0) })) {
                    ForEach(AlertMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            SettingRow(title: tr("条件")) {
                HStack(spacing: DS.Space.s2) {
                    SegmentedControl(selection: $rule.comparison,
                                     options: AlertComparison.allCases.map { ($0, $0.title) })
                        .frame(width: DS.Size.sidebarWidth / 2 + DS.Space.s6)
                    threshold
                }
            }
            SettingRow(title: tr("持续时间")) {
                Picker(tr("持续时间"), selection: $rule.duration) {
                    ForEach(CustomAlertRule.durationOptions, id: \.self) { seconds in
                        Text(seconds == 0 ? tr("立即") : CustomAlertRule.durationText(seconds)).tag(seconds)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            SettingRow(title: tr("冷却时间")) {
                Picker(tr("冷却时间"), selection: $rule.cooldown) {
                    ForEach(CustomAlertRule.cooldownOptions, id: \.self) { seconds in
                        Text(CustomAlertRule.durationText(seconds)).tag(seconds)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
            SettingRow(title: tr("恢复时通知")) {
                DSToggle(isOn: $rule.notifyOnRecovery, label: tr("恢复时通知"))
            }
        }
        .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
    }

    @ViewBuilder private var threshold: some View {
        if rule.metric.unit == .pressure {
            Picker(tr("阈值"), selection: $rule.threshold) {
                ForEach(AlertMetric.pressureLevels, id: \.value) { level in
                    Text(level.title).tag(level.value)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
        } else {
            HStack(spacing: DS.Space.s1) {
                TextField(tr("阈值"),
                          value: Binding(get: { rule.metric.displayThreshold(rule.threshold, fahrenheit: fahrenheit) },
                                         set: { rule.threshold = rule.metric.storedThreshold($0, fahrenheit: fahrenheit) }),
                          format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.plain)
                    .dsFont(.sm)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, DS.Space.s2)
                    .frame(width: DS.Space.s16 + DS.Space.s4, height: DS.Size.controlHeight)
                    .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .strokeBorder(DS.Palette.neutral300, lineWidth: DS.Size.stroke))
                    .accessibilityLabel(tr("阈值"))
                Text(verbatim: rule.metric.unitLabel(fahrenheit: fahrenheit))
                    .dsFont(.sm)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(minWidth: DS.Space.s8, alignment: .leading)
            }
        }
    }
}
