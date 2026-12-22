import AppKit
import ApplicationServices

/// Makes the first press of the MacBook's top row act as F1–F12 while Tomster Commander is the active app.
/// Without this, the top row sends media/brightness/volume events and only fn+F5 gives a real F5.
/// It needs the Accessibility permission, and it never touches keys when another app is in front.
final class FKeyTap {
    static let shared = FKeyTap()
    var onFKey: ((Int, Bool, Bool) -> Void)?   // F number, Command held, Shift held
    var onStateChange: ((Bool) -> Void)?
    private var tap: CFMachPort?
    private var timer: Timer?
    private let log = ProcessInfo.processInfo.environment["TC_LOG"] != nil

    // NX_SYSDEFINED media keys -> F number
    private let media: [Int: Int] = [
        3: 1, 2: 2,            // brightness down / up
        22: 5, 21: 6,          // keyboard backlight down / up (older MacBooks)
        20: 7, 18: 7,          // rewind / previous
        16: 8,                 // play/pause
        19: 9, 17: 9,          // fast-forward / next
        7: 10, 1: 11, 0: 12    // mute, volume down, volume up
    ]
    // Regular key codes some MacBooks send for F3–F6 (Mission Control, Launchpad/Spotlight, Dictation, DND)
    private let special: [Int: Int] = [160: 3, 131: 4, 177: 4, 176: 5, 178: 6]

    func start() {
        if tap == nil { attempt() }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.tap == nil else { return }
            self.attempt()
        }
    }

    private func attempt() {
        if !AXIsProcessTrusted() { return }   // the Setup screen asks for the permission
        let mask: CGEventMask = (1 << 10) | (1 << 11) | (1 << 14)   // keyDown, keyUp, NX_SYSDEFINED
        let cb: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = FKeyTap.shared.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            return FKeyTap.shared.process(type, event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: cb, userInfo: nil) else {
            if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
            return
        }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        DispatchQueue.main.async { self.onStateChange?(true) }
    }

    private func process(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        guard NSApp.isActive, NSApp.modalWindow == nil, !(NSApp.keyWindow is AuxWindow) else { return pass }   // extra windows keep the keys as they are
        if type.rawValue == 14 {
            guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
            let code = (ns.data1 & 0xFFFF0000) >> 16
            let flags = ns.data1 & 0x0000FFFF
            let down = ((flags & 0xFF00) >> 8) == 0xA
            let rep = (flags & 0x1) != 0
            if log { FileHandle.standardError.write(Data("media key \(code) down=\(down)\n".utf8)) }
            guard let n = media[code] else { return pass }
            let cmd = ns.modifierFlags.contains(.command)
            let shift = ns.modifierFlags.contains(.shift)
            if down && !rep { DispatchQueue.main.async { self.onFKey?(n, cmd, shift) } }
            return nil
        }
        let kc = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if log && type == .keyDown { FileHandle.standardError.write(Data("key \(kc)\n".utf8)) }
        guard let n = special[kc] else { return pass }
        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            let cmd = event.flags.contains(.maskCommand)
            let shift = event.flags.contains(.maskShift)
            DispatchQueue.main.async { self.onFKey?(n, cmd, shift) }
        }
        return nil
    }
}
