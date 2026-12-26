# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint
# Run from the repository root: python3 Tests/WarmthTransitionServiceTests.py
from pathlib import Path
import sys
sys.path.insert(0,'Tests')
from generate_sources import declaration
service='Sources/Vorssaint/Services/Display/BrightnessService.swift'
support='Sources/Vorssaint/Services/Display/BrightnessSupport.swift'
solar='Sources/Vorssaint/Services/Display/SolarZIP.swift'
s='import Foundation\n'
s+='enum BrightnessSupport {\n'+declaration(support,'    enum WarmthMode:')+declaration(support,'    struct WarmthAppearance:')+declaration(support,'    struct WarmthSchedule {')+declaration(solar,'    struct SolarZIP {')+declaration(support,'    struct WarmthTransition:')+declaration(support,'    static func effectiveWarmth(')+'}\n'
s+='''
enum DefaultsKey {
 static let brightnessWarmthEnabled = "enabled"
 static let brightnessWarmthFollowsNightShift = "follows"
 static let brightnessWarmthLevel = "level"
 static let brightnessWarmthMode = "mode"
 static let brightnessWarmthGlobalTemperature = "globalTemperature"
 static let brightnessWarmthGlobalBrightness = "globalBrightness"
 static let brightnessWarmthDayTemperature = "dayTemperature"
 static let brightnessWarmthDayBrightness = "dayBrightness"
 static let brightnessWarmthNightBrightness = "nightBrightness"
 static let brightnessWarmthZIP = "zip"
 static let brightnessWarmthTransitionMinutes = "duration"
}
final class UserDefaults {
 static let standard = UserDefaults()
 let store = Foundation.UserDefaults(suiteName: "com.vorssaint.tests.fade.integration")!
 var writes = 0
 func set(_ value: Any?, forKey key: String) { writes += 1; store.set(value, forKey: key) }
 func removeObject(forKey key: String) { writes += 1; store.removeObject(forKey: key) }
 func object(forKey key: String) -> Any? { store.object(forKey: key) }
 func data(forKey key: String) -> Data? { store.data(forKey: key) }
 func bool(forKey key: String) -> Bool { store.bool(forKey: key) }
 func double(forKey key: String) -> Double { store.double(forKey: key) }
 func integer(forKey key: String) -> Int { store.integer(forKey: key) }
 func string(forKey key: String) -> String? { store.string(forKey: key) }
 func removePersistentDomain(forName name: String) { store.removePersistentDomain(forName: name) }
}
final class Observer { var enabled: Bool? = true }
final class Fixture {
 var running = true
 var nightShiftObserver: Observer? = Observer()
 var nightShiftEnabled: Bool?
 var nightShiftState: Bool?
 var warmthTransition: BrightnessSupport.WarmthTransition?
 var warmthTransitionTimer: Timer?
 let stateLock = NSLock()
 static let warmthTransitionKey = "transition"
 var requests = 0
 var lightBulbPreview: BrightnessSupport.WarmthAppearance?
 func requestWarmthUpdate() { requests += 1 }
 deinit { warmthTransitionTimer?.invalidate() }
'''
for signature in ['    private var warmthMode:', '    private var scheduledWarmth:', '    private var displayAppearance:', '    private func updateNightShiftState()', '    private func advanceWarmthTransition()', '    private var displayWarmth:']:
 s+=declaration(service,signature).replace('private func','func',1).replace('private var','var',1)
s+='}\n'
s+='''
let defaults = UserDefaults.standard
let domain = "com.vorssaint.tests.fade.integration"
defaults.removePersistentDomain(forName: domain)
defer { defaults.removePersistentDomain(forName: domain) }
defaults.set(true, forKey: "enabled")
defaults.set(true, forKey: "follows")
defaults.set(0.8, forKey: "level")
var checks = 0
func check(_ value: Bool, _ label: String) { precondition(value, label); checks += 1 }
let f = Fixture()
f.updateNightShiftState()
check(f.displayWarmth == 0.8 && f.warmthTransitionTimer == nil, "manual activation during night applies full selected warmth immediately")
f.nightShiftObserver!.enabled = false
f.updateNightShiftState()
f.warmthTransition!.start = Date().addingTimeInterval(-1801)
f.advanceWarmthTransition()
f.nightShiftObserver!.enabled = true
f.updateNightShiftState()
check(f.displayWarmth < 0.001 && f.warmthTransitionTimer != nil, "scheduled sunset still starts a gradual fade")
f.warmthTransition!.start = Date().addingTimeInterval(-900)
let savedStart = f.warmthTransition!.start
f.updateNightShiftState()
check(f.warmthTransition!.start == savedStart && abs(f.displayWarmth - 0.4) < 0.001, "notification preserves progress")
defaults.set(0.4, forKey: "level")
f.updateNightShiftState()
check(abs(f.displayWarmth - 0.2) < 0.001 && f.warmthTransition!.start == savedStart, "slider preserves envelope")
defaults.set(try! JSONEncoder().encode(f.warmthTransition!), forKey: "transition")
let resumed = Fixture()
resumed.updateNightShiftState()
check(abs(resumed.displayWarmth - 0.2) < 0.001, "restart resumes persisted progress")
f.nightShiftObserver!.enabled = false
f.updateNightShiftState()
check(abs(f.displayWarmth - 0.2) < 0.001 && f.warmthTransition!.target == 0, "off signal fades rather than cutting to neutral")
f.warmthTransition!.start = Date().addingTimeInterval(-1801)
f.advanceWarmthTransition()
check(f.displayWarmth == 0 && f.warmthTransitionTimer == nil, "completed fade clears timer")
f.nightShiftObserver!.enabled = true
f.updateNightShiftState()
defaults.set(false, forKey: "follows")
f.updateNightShiftState()
check(f.displayWarmth == 0.4 && f.warmthTransitionTimer == nil && defaults.data(forKey:"transition") == nil, "manual mode applies strength immediately and clears schedule")
defaults.set(false, forKey: "enabled")
f.updateNightShiftState()
check(f.displayWarmth == 0, "disabled filter stays neutral")
defaults.set(true, forKey: "enabled")
defaults.set(true, forKey: "follows")
f.nightShiftObserver!.enabled = nil
f.updateNightShiftState()
check(f.displayWarmth == 0 && f.warmthTransitionTimer == nil, "unavailable status falls back to neutral")
let writesWhenUnavailable = defaults.writes
for _ in 0..<100 { f.updateNightShiftState() }
check(defaults.writes == writesWhenUnavailable, "unavailable status does not repeatedly write preferences")
defaults.set(false, forKey: "enabled")
f.updateNightShiftState()
let writesWhenDisabled = defaults.writes
for _ in 0..<100 { f.updateNightShiftState() }
check(defaults.writes == writesWhenDisabled, "disabled filter cannot create a preferences notification loop")
defaults.set(true, forKey: "enabled")
f.nightShiftObserver!.enabled = true
f.updateNightShiftState()
let writesWhileFading = defaults.writes
for _ in 0..<100 { f.updateNightShiftState(); f.advanceWarmthTransition() }
check(defaults.writes == writesWhileFading, "fade ticks and duplicate notifications do not write preferences")
let schedule = BrightnessSupport.WarmthSchedule(start: 21 * 60, end: 7 * 60)
check(schedule.amount(atMinute: 12 * 60) == 0, "custom schedule is neutral during the day")
check(schedule.amount(atMinute: 21 * 60 + 15) == 0.5, "custom schedule fades in at the chosen start")
check(schedule.amount(atMinute: 0) == 1, "custom schedule wraps midnight")
check(schedule.amount(atMinute: 7 * 60 + 15) == 0.5, "custom schedule fades out at the chosen end")
check(schedule.amount(atMinute: 7 * 60 + 30) == 0, "custom schedule returns to neutral")
check(BrightnessSupport.WarmthSchedule(start: 60, end: 60).amount(atMinute: 60) == 0, "equal times stay neutral")
check(BrightnessSupport.WarmthSchedule(start: 540, end: 550).amount(atMinute: 550) == 1, "a short schedule fades in without a jump at the end")
defaults.set("custom", forKey: "mode")
defaults.set("", forKey: "zip")
f.updateNightShiftState()
check(f.displayWarmth == 0 && f.warmthTransitionTimer == nil, "custom schedule ignores legacy Night Shift synchronization")
typealias Appearance = BrightnessSupport.WarmthAppearance
let day = Appearance(temperature: 6500, brightness: 1)
let night = Appearance(temperature: 3900, brightness: 0.8)
let midpoint = day.blended(toward: night, amount: 0.5)
check(midpoint.temperature == 5200 && abs(midpoint.brightness - 0.9) < 0.0001,
      "dashboard blends temperature and brightness together")
check(Appearance.nightTemperature(strength: (6500.0 - 3900) / 3800) == 3900,
      "temperature control round-trips in Kelvin")
defaults.set(6500, forKey: "dayTemperature")
defaults.set(1.0, forKey: "dayBrightness")
defaults.set(0.8, forKey: "nightBrightness")
check(f.displayAppearance == day, "custom schedule uses the configured daytime profile")
f.lightBulbPreview = night
check(f.displayAppearance == night, "preview applies both levels")
f.lightBulbPreview = nil
check(f.displayAppearance == day, "stopping preview restores the schedule")
defaults.set(false, forKey: "enabled")
f.lightBulbPreview = night
check(f.displayAppearance == .neutral, "turning the filter off overrides preview")
let zipTable = try String(contentsOfFile: "Sources/Vorssaint/Assets/solar-zip-coordinates.tsv", encoding: .utf8)
let locations = BrightnessSupport.SolarZIP.locations(in: zipTable)
let newYork = locations["10001"]!
let alaska = locations["99723"]!
check(locations["02108"] != nil && locations.count > 30_000, "ZIP table preserves leading zeros")
let iso = ISO8601DateFormatter()
let summer = iso.date(from: "2026-06-21T16:00:00Z")!
let winter = iso.date(from: "2026-12-06T17:00:00Z")!
let eastern = TimeZone(identifier: "America/New_York")!
let summerSchedule = newYork.schedule(on: summer, timeZone: eastern)
let winterSchedule = newYork.schedule(on: winter, timeZone: eastern)
check((320...330).contains(summerSchedule.end) && (1225...1235).contains(summerSchedule.start),
      "New York summer solar times include daylight saving")
check((418...431).contains(winterSchedule.end) && (982...998).contains(winterSchedule.start),
      "New York winter solar times include standard time")
check(alaska.schedule(on: summer).amount(atMinute: 720) == 0 &&
      alaska.schedule(on: winter).amount(atMinute: 720) == 1, "polar day and night remain steady")
let hourFade = BrightnessSupport.WarmthSchedule(start: 1260, end: 420, transitionMinutes: 60)
check(hourFade.amount(atMinute: 1290) == 0.5 && hourFade.amount(atMinute: 450) == 0.5,
      "selected period controls both day and night fades")
let instant = newYork.schedule(on: winter, timeZone: eastern, transitionMinutes: 0)
check(instant.amount(atMinute: Double(instant.start)) == 1 &&
      instant.amount(atMinute: Double(instant.end)) == 0, "zero duration switches immediately at each solar boundary")
let slowSolar = newYork.schedule(on: winter, timeZone: eastern, transitionMinutes: 120)
check(slowSolar.amount(atMinute: Double(slowSolar.start + 60)) == 0.5, "ZIP schedule respects selected duration")
print("FADE SERVICE OK (\\(checks) checks)")
'''
import subprocess
import tempfile
with tempfile.TemporaryDirectory(prefix="vorssaint-fade-tests-") as folder:
    source = Path(folder) / 'FadeService.swift'
    source.write_text(s)
    subprocess.run(['swift', str(source)], check=True)
