// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Personal display shortcuts. The device-specific Command flag leaves normal
/// left-Command app shortcuts alone. MainHandledTap keeps input responsive
/// while the display action and its state stay on the main loop.
final class DisplayShortcutService {
    static let shared = DisplayShortcutService()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var held = Set<Int>()
    private var enabled = false

    func sync(enabled: Bool) {
        self.enabled = enabled
        guard enabled, SessionActivity.shared.isActive, AXIsProcessTrusted() else {
            stop()
            return
        }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { stop() }
        guard tap == nil else { return }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let created = MainHandledTap.create(
            tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, _ in
                DisplayShortcutService.shared.handle(type: type, event: event)
            }, userInfo: nil) else { return }
        tap = created
        let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
        source = newSource
        MainHandledTap.serve(newSource)
        CGEvent.tapEnable(tap: created, enable: true)
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            MainHandledTap.retire(tap, source: source)
        }
        tap = nil
        source = nil
        held.removeAll()
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            sync(enabled: enabled)
            return Unmanaged.passUnretained(event)
        }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp {
            return held.remove(code) != nil ? nil : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown, enabled, SessionActivity.shared.isActive,
              !ShortcutCapture.isCapturing, !CleaningModeManager.shared.isActive,
              !IsSecureEventInputEnabled() else { return Unmanaged.passUnretained(event) }
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        if !isRepeat { held.remove(code) }
        guard let action = BrightnessSupport.rightCommandDisplayAction(keyCode: code, flags: event.flags),
              !isRepeat || held.contains(code) else {
            return held.contains(code) ? nil : Unmanaged.passUnretained(event)
        }
        guard BrightnessService.shared.adjustDisplayShortcut(action) else {
            return held.contains(code) ? nil : Unmanaged.passUnretained(event)
        }
        held.insert(code)
        return nil
    }
}
