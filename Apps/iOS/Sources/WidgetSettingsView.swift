import SwiftUI
import DuoPadKit

/// Widget settings, opened by touching and holding any LCD.
///
/// A free user can look through the whole library. Choosing a Pro widget
/// shows it on the LCD for a few seconds as a preview and opens the Pro
/// sheet. Nothing here is marked up with Pro badges beyond a small lock.
struct WidgetSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var engine: WidgetEngine
    @Environment(\.dismiss) private var dismiss
    @State private var showPro = false

    private var isPro: Bool { engine.entitlements(model).allows(.pro) }

    var body: some View {
        NavigationStack {
            Form {
                subSection
                displaySection("Main display", display: .main,
                               footer: "Swipe the large LCD on the Desk screen to change it there.")
                displaySection("Gauge", display: .gauge,
                               footer: "The meter on the Desk screen. Phone Battery reads this phone, not the Mac.")
                switchingSection
                styleSection
                focusSection
                citySection
            }
            .navigationTitle("LCD Widgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { EditButton().disabled(!isPro) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showPro) { UpgradeSheet(trigger: .proWidget) }
        }
    }

    // MARK: Widgets

    private var subSection: some View {
        Section {
            ForEach(engine.settings.widgets(for: .sub)) { widget in
                widgetRow(widget, display: .sub)
            }
            .onMove { from, to in
                var ids = engine.settings.widgets(for: .sub).map(\.widgetId)
                ids.move(fromOffsets: from, toOffset: to)
                engine.settings.order = ids
            }
            .moveDisabled(!isPro)
        } header: {
            Text("Sub display")
        } footer: {
            Text(isPro ? proFooter : "Daily Status is included. The other widgets are part of Pro. Choose one to preview it on the LCD.")
        }
    }

    private var proFooter: String {
        let base = "Swipe the LCD left or right to step through these in this order."
        guard WidgetRegistry.includesSamples else { return base }
        // Development builds only: Release builds do not offer these widgets.
        return base + " Widgets marked Sample data show made-up values, labelled DEMO on the LCD."
    }

    private func displaySection(_ title: String, display: WidgetDisplay, footer: String) -> some View {
        Section {
            ForEach(engine.settings.widgets(for: display)) { widget in
                widgetRow(widget, display: display)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
        }
    }

    private func widgetRow(_ widget: WidgetDescriptor, display: WidgetDisplay) -> some View {
        let allowed = engine.entitlements(model).allows(widget.requiredEntitlement)
        let selected = engine.settings.selection(for: display) == widget.widgetId
        return Button {
            if !engine.apply(widget.widgetId, on: display, model: model) { showPro = true }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(widget.widgetName).foregroundStyle(.primary)
                    Text(widget.isSampleOnly ? "\(widget.category) · Sample data" : widget.category)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !allowed {
                    Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.tertiary)
                        .accessibilityLabel("Part of Pro")
                } else if selected {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                        .accessibilityLabel("Selected")
                }
            }
            .contentShape(Rectangle())
        }
    }

    // MARK: Switching

    private var switchingSection: some View {
        Section {
            Picker("Default widget", selection: $engine.settings.defaultWidget) {
                ForEach(engine.settings.widgets(for: .sub)) { widget in
                    Text(widget.widgetName).tag(widget.widgetId)
                }
            }
            Toggle("Pin current widget", isOn: Binding(
                get: { engine.settings.pinned != nil },
                set: { engine.settings.pinned = $0 ? engine.settings.selection(for: .sub) : nil }))
            Toggle("Switch with the Mac app", isOn: $engine.settings.autoSwitch)
            if engine.settings.autoSwitch {
                ForEach(engine.settings.activeRules) { rule in
                    Picker(rule.appName, selection: Binding(
                        get: { rule.widgetID },
                        set: { engine.settings.setRule(appName: rule.appName, bundleID: rule.bundleID, widgetID: $0) })) {
                        ForEach(engine.settings.widgets(for: .sub)) { widget in
                            Text(widget.widgetName).tag(widget.widgetId)
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { engine.settings.activeRules[$0].bundleID }
                    engine.settings.rules.removeAll { ids.contains($0.bundleID) }
                }
                if let app = model.tiles.frontApp, !app.bundleID.isEmpty,
                   !engine.settings.rules.contains(where: { $0.bundleID == app.bundleID }) {
                    Button("Add a rule for \(app.name)") {
                        engine.settings.setRule(appName: app.name, bundleID: app.bundleID,
                                                widgetID: engine.settings.selection(for: .sub))
                    }
                }
            }
        } header: {
            Text("Switching")
        } footer: {
            Text(isPro
                 ? "The default widget shows at launch and when no rule matches. A pinned widget stays until you unpin it. Rules follow the app in front on the Mac."
                 : "Pinning and switching with the Mac app are part of Pro.")
        }
        .disabled(!isPro)
    }

    // MARK: Style

    private var styleSection: some View {
        let themeDefault = LCDStyles.defaultStyle(forTheme: WidgetTheme.activeID)
        let current = engine.look(for: model).style
        return Section {
            ForEach(LCDStyles.all) { style in
                let allowed = engine.entitlements(model)
                    .allows(LCDStyles.requirement(for: style, themeID: WidgetTheme.activeID))
                Button {
                    if allowed {
                        engine.settings.styleID = style.id == themeDefault.id ? nil : style.id
                    } else {
                        showPro = true
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("09:41")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: style.ink))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: style.background)))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(style.name).foregroundStyle(.primary)
                            if style.id == themeDefault.id {
                                Text("This theme's own display").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !allowed {
                            Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.tertiary)
                                .accessibilityLabel("Part of Pro")
                        } else if current.id == style.id {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                                .accessibilityLabel("Selected")
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
        } header: {
            Text("Display style")
        } footer: {
            Text("The style changes how the LCDs look, not what they show.")
        }
    }

    // MARK: Focus timer and cities

    private var focusSection: some View {
        Section {
            Stepper("Focus: \(engine.settings.focus.focusMinutes) min",
                    value: $engine.settings.focus.focusMinutes, in: 1...90)
            Stepper("Break: \(engine.settings.focus.breakMinutes) min",
                    value: $engine.settings.focus.breakMinutes, in: 1...30)
            Stepper("Long break: \(engine.settings.focus.longBreakMinutes) min",
                    value: $engine.settings.focus.longBreakMinutes, in: 1...60)
            Stepper("Sessions per round: \(engine.settings.focus.sessionsPerRound)",
                    value: $engine.settings.focus.sessionsPerRound, in: 1...8)
            Button("Reset Focus Timer", role: .destructive) { engine.resetFocus() }
        } header: {
            Text("Focus timer")
        } footer: {
            Text("Runs on this phone. Tap the widget to start or pause. A new length applies from the next phase.")
        }
        .disabled(!isPro)
    }

    private var citySection: some View {
        Section {
            ForEach(WorldClock.cities) { city in
                Button {
                    engine.settings.toggle(city: city)
                } label: {
                    HStack {
                        Text(city.name).foregroundStyle(.primary)
                        Spacer()
                        if let index = engine.settings.cities.firstIndex(of: city) {
                            Text(index == 0 ? "Large clock" : "\(index + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
            }
        } header: {
            Text("World clock")
        } footer: {
            Text("Up to \(WorldClock.maxCities) cities. The first one you choose is the large clock.")
        }
        .disabled(!isPro)
    }
}
