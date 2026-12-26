// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct DisplayWarmthControls: View {
    @ObservedObject private var brightness = BrightnessService.shared
    @AppStorage(DefaultsKey.brightnessWarmthMode) private var mode = "custom"
    @AppStorage(DefaultsKey.brightnessWarmthLevel) private var strength = 0.5
    @AppStorage(DefaultsKey.brightnessWarmthDayTemperature) private var dayTemperature = 6500
    @AppStorage(DefaultsKey.brightnessWarmthDayBrightness) private var dayBrightness = 1.0
    @AppStorage(DefaultsKey.brightnessWarmthNightBrightness) private var nightBrightness = 0.8
    @AppStorage(DefaultsKey.brightnessWarmthZIP) private var savedZIP = ""
    @AppStorage(DefaultsKey.brightnessWarmthTransitionMinutes)
    private var transitionMinutes = BrightnessSupport.WarmthSchedule.defaultTransitionMinutes
    @AppStorage(DefaultsKey.brightnessWarmthGlobalTemperature) private var globalTemperature = 0
    @AppStorage(DefaultsKey.brightnessWarmthGlobalBrightness) private var globalBrightness = 0.0
    @State private var zipEntry = ""
    @State private var zipError: String?
    @State private var settingsOpen = false
    @State private var previewMinute: Double?
    @State private var previewTask: Task<Void, Never>?

    private let amber = Color(red: 1, green: 0.70, blue: 0.30)
    private let dayBlue = Color(red: 0.48, green: 0.71, blue: 0.96)
    private var location: BrightnessSupport.SolarZIP? { BrightnessSupport.SolarZIP.location(for: savedZIP) }

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let minute = previewMinute ?? BrightnessSupport.WarmthSchedule.minute(of: context.date)
                let schedule = location?.schedule(on: context.date, transitionMinutes: transitionMinutes)
                    ?? .init(start: 0, end: 0)
                let amount = schedule.amount(atMinute: minute)
                let profile = BrightnessSupport.WarmthAppearance.profile(.standard)
                let appearance = profile.day.blended(toward: profile.night, amount: amount)
                let current = appearance.applyingGlobalAdjustments(.standard)
                HStack(spacing: 12) {
                    dial(minute: minute, appearance: previewMinute == nil ? current : appearance,
                         amount: amount, schedule: schedule)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("lightbulb.dashboard")
                    globalControls(current)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            }

            zipControls
            HStack {
                Button {
                    if previewTask == nil { startPreview() } else { stopPreview() }
                } label: {
                    Label(previewTask == nil ? "Preview" : "Stop preview",
                          systemImage: previewTask == nil ? "play.circle" : "stop.circle")
                }
                .accessibilityIdentifier("lightbulb.preview")
                .disabled(location == nil)
                Spacer()
                Button {
                    settingsOpen.toggle()
                } label: {
                    Label(settingsOpen ? "Done" : "Settings", systemImage: settingsOpen ? "checkmark" : "gearshape")
                }
                .accessibilityIdentifier("lightbulb.settings")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11, weight: .medium))

            if settingsOpen { configuration }
        }
        .onAppear {
            zipEntry = savedZIP
            if mode != BrightnessSupport.WarmthMode.custom.rawValue {
                mode = BrightnessSupport.WarmthMode.custom.rawValue
                brightness.syncWithPreferences()
            }
        }
        .onDisappear { stopPreview() }
        .onChange(of: savedZIP) { _, value in
            zipEntry = value
            stopPreview()
            brightness.syncWithPreferences()
        }
        .onChange(of: transitionMinutes) { _, _ in
            stopPreview()
            brightness.syncWithPreferences()
        }
        .onChange(of: strength) { _, _ in brightness.syncWithPreferences() }
        .onChange(of: dayTemperature) { _, _ in brightness.syncWithPreferences() }
        .onChange(of: dayBrightness) { _, _ in brightness.syncWithPreferences() }
        .onChange(of: nightBrightness) { _, _ in brightness.syncWithPreferences() }
        .onChange(of: globalTemperature) { _, _ in brightness.syncWithPreferences() }
        .onChange(of: globalBrightness) { _, _ in brightness.syncWithPreferences() }
    }

    private func globalControls(_ current: BrightnessSupport.WarmthAppearance) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                verticalControl("Brightness", icon: "sun.max", tint: .yellow,
                                value: Binding(get: { globalBrightness == 0 ? current.brightness : globalBrightness },
                                               set: { globalBrightness = $0 }),
                                range: 0.2...1, step: 0.01,
                                readout: current.brightness.formatted(.percent.precision(.fractionLength(0))))
                verticalControl("Temperature", icon: "thermometer.medium", tint: amber,
                                value: Binding(get: { Double(globalTemperature == 0 ? current.temperature : globalTemperature) },
                                               set: { globalTemperature = Int($0) }),
                                range: 2700...6500, step: 50,
                                readout: "\(current.temperature.formatted(.number.grouping(.never))) K")
            }
            Button("Use schedule") {
                globalBrightness = 0
                globalTemperature = 0
            }
            .buttonStyle(.borderless)
            .font(.system(size: 9))
            .disabled(globalBrightness == 0 && globalTemperature == 0)
        }
        .disabled(previewMinute != nil)
    }

    private func verticalControl(_ title: String, icon: String, tint: Color,
                                 value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                                 readout: String) -> some View {
        func adjust(to proposed: Double) {
            let adjusted = min(range.upperBound, max(range.lowerBound, proposed))
            if value.wrappedValue != adjusted { value.wrappedValue = adjusted }
        }

        return VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            GeometryReader { geometry in
                let inset: CGFloat = 7
                let travel = max(1, geometry.size.height - 2 * inset)
                let fraction = (value.wrappedValue - range.lowerBound) /
                    (range.upperBound - range.lowerBound)
                let thumbY = inset + travel * (1 - fraction)

                ZStack(alignment: .bottom) {
                    Capsule().fill(.primary.opacity(0.12))
                    Capsule().fill(tint.opacity(0.75))
                        .frame(height: max(inset, geometry.size.height - thumbY))
                }
                .frame(width: 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) {
                    Circle().fill(.white)
                        .frame(width: 13, height: 13)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .offset(y: thumbY - 6.5)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let fraction = min(1, max(0, 1 - (drag.location.y - inset) / travel))
                    let steps = (fraction * (range.upperBound - range.lowerBound) / step).rounded()
                    adjust(to: range.lowerBound + steps * step)
                })
            }
            .frame(width: 36, height: 76)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(readout))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: adjust(to: value.wrappedValue + step)
                case .decrement: adjust(to: value.wrappedValue - step)
                @unknown default: break
                }
            }
            .help(title)

            Text(readout)
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(width: 42)
    }

    private func dial(minute: Double, appearance: BrightnessSupport.WarmthAppearance, amount: Double,
                      schedule: BrightnessSupport.WarmthSchedule) -> some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 12
                for segment in 0..<96 {
                    let from = Double(segment) * 15
                    let warmth = schedule.amount(atMinute: from + 7.5)
                    let color = warmth == 0 ? dayBlue : warmth == 1 ? amber : amber.opacity(0.45)
                    var arc = Path()
                    arc.addArc(center: center, radius: radius, startAngle: .degrees(angle(at: from)),
                               endAngle: .degrees(angle(at: from + 15.25)), clockwise: false)
                    context.stroke(arc, with: .color(color.opacity(0.78)), lineWidth: 12)
                }
                let radians = angle(at: minute) * .pi / 180
                let dot = CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
                let marker = Path(ellipseIn: CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14))
                context.fill(marker, with: .color(.white))
                context.stroke(marker, with: .color(.black.opacity(0.28)), lineWidth: 1)
            }
            .accessibilityHidden(true)
            VStack(spacing: 3) {
                let phase = amount == 0 ? "Day" : amount == 1 ? "Night" : "Transition"
                let label = location == nil ? "Set ZIP code" : (previewMinute == nil ? phase : "Preview")
                Label(label, systemImage: location == nil ? "location" :
                      (amount == 0 ? "sun.max.fill" : amount == 1 ? "moon.fill" : "sun.horizon.fill"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(amount == 0 ? dayBlue : amber)
                Text("\(appearance.temperature.formatted(.number.grouping(.never))) K")
                    .font(.system(size: 19, weight: .semibold, design: .rounded).monospacedDigit())
                Text(appearance.brightness, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                Text(time(for: Int(minute)), style: .time)
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 142, height: 142)
    }

    private func angle(at minute: Double) -> Double { minute / 1440 * 360 - 90 }

    private var zipControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label("ZIP code", systemImage: "location")
                TextField("5-digit ZIP", text: $zipEntry)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 88)
                    .accessibilityLabel("ZIP code")
                    .accessibilityIdentifier("lightbulb.zip")
                    .onSubmit(saveZIP)
                Button("Set", action: saveZIP)
                    .disabled(zipEntry == savedZIP || zipEntry.isEmpty)
                Spacer(minLength: 0)
            }
            if let zipError {
                Text(zipError).foregroundStyle(.red)
            }
        }
        .controlSize(.small)
        .font(.system(size: 11))
        .onChange(of: zipEntry) { _, _ in zipError = nil }
    }

    private func saveZIP() {
        let zip = zipEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard zip.utf8.count == 5, zip.utf8.allSatisfy({ (48...57).contains($0) }) else {
            zipError = "Enter a 5-digit U.S. ZIP code."
            return
        }
        guard BrightnessSupport.SolarZIP.location(for: zip) != nil else {
            zipError = "ZIP code unavailable. Try a nearby residential ZIP."
            return
        }
        savedZIP = zip
        zipEntry = zip
    }

    private var configuration: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Slider(value: Binding(get: { Double(transitionMinutes) }, set: { transitionMinutes = Int($0) }),
                       in: 0...Double(BrightnessSupport.WarmthSchedule.transitionRange.upperBound), step: 5) {
                    Text("Transition period")
                }
                .accessibilityIdentifier("lightbulb.transition")
                .accessibilityValue(transitionDurationLabel)
                Text(transitionDurationLabel)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            profileControls("Day", icon: "sun.max.fill", tint: dayBlue,
                            temperature: Binding(get: { Double(dayTemperature) }, set: { dayTemperature = Int($0) }),
                            level: $dayBrightness)
            profileControls("Night", icon: "moon.fill", tint: amber,
                            temperature: Binding(get: { Double(BrightnessSupport.WarmthAppearance.nightTemperature(strength: strength)) },
                                                 set: { strength = (6500 - $0) / 3800 }),
                            level: $nightBrightness)
        }
        .controlSize(.small)
        .font(.system(size: 10.5))
    }

    private var transitionDurationLabel: String {
        if transitionMinutes == 0 { return "Instant" }
        return Duration.seconds(transitionMinutes * 60).formatted(.units(allowed: [.minutes], width: .abbreviated))
    }

    private func profileControls(_ title: String, icon: String, tint: Color,
                                 temperature: Binding<Double>, level: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon).fontWeight(.semibold).foregroundStyle(tint)
            HStack {
                Slider(value: temperature, in: 2700...6500, step: 50) { Text("Temperature") }
                Text("\(Int(temperature.wrappedValue).formatted(.number.grouping(.never))) K")
                    .frame(width: 48, alignment: .trailing).monospacedDigit()
            }
            HStack {
                Slider(value: level, in: 0.2...1, step: 0.01) { Text("Brightness") }
                Text(level.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .frame(width: 48, alignment: .trailing).monospacedDigit()
            }
        }
        .tint(tint)
    }

    private func time(for minute: Int) -> Date {
        let calendar = Calendar.autoupdatingCurrent
        let anchor = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15)) ?? .now
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: anchor) ?? anchor
    }

    private func startPreview() {
        let profile = BrightnessSupport.WarmthAppearance.profile(.standard)
        guard let schedule = location?.schedule(on: Date(), transitionMinutes: transitionMinutes) else { return }
        previewTask = Task { @MainActor in
            let clock = ContinuousClock()
            let started = clock.now
            while !Task.isCancelled {
                let elapsed = started.duration(to: clock.now).components
                let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                guard seconds < 10 else { break }
                let minute = (Double(schedule.end) + seconds * 144).truncatingRemainder(dividingBy: 1440)
                previewMinute = minute
                brightness.setLightBulbPreview(profile.day.blended(toward: profile.night,
                                                                     amount: schedule.amount(atMinute: minute)))
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { stopPreview() }
        }
    }

    private func stopPreview() {
        guard let task = previewTask else { return }
        task.cancel()
        previewTask = nil
        previewMinute = nil
        brightness.setLightBulbPreview(nil)
    }
}
