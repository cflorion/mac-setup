// Turns the Caps Lock state off, whatever the keyboard or Karabiner do.
// Karabiner maps the CapsLock key to Hyper, so a Caps Lock switched on while
// Karabiner was not grabbing the keyboard (FileVault or login screen, restart
// of Karabiner, a remote screen session) could only be undone by a restart.
//
//   caps-off           turn it off once
//   caps-off --watch   stay running and turn it off within a second whenever
//                      it comes on (LaunchAgent io.github.cflorion.caps-off)
import Foundation
import IOKit
import IOKit.hidsystem

func openHIDSystem() -> io_connect_t? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    var connect: io_connect_t = 0
    guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else { return nil }
    return connect
}

func capsLockOn(_ connect: io_connect_t) -> Bool? {
    var state = false
    guard IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS else { return nil }
    return state
}

func turnOff(_ connect: io_connect_t) -> Bool {
    IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false) == KERN_SUCCESS
}

if CommandLine.arguments.dropFirst().first == "--watch" {
    setvbuf(stdout, nil, _IOLBF, 0)
    var connect: io_connect_t? = nil
    while true {
        if connect == nil { connect = openHIDSystem() }
        if let c = connect {
            switch capsLockOn(c) {
            case true?:
                let ok = turnOff(c)
                print("\(ISO8601DateFormatter().string(from: Date())) Caps Lock was on, turned off: \(ok)")
            case nil:
                IOServiceClose(c); connect = nil   // reopen after sleep or a HID reset
            default:
                break
            }
        }
        sleep(1)
    }
}

guard let connect = openHIDSystem() else { fputs("caps-off: cannot open IOHIDSystem\n", stderr); exit(1) }
let ok = turnOff(connect)
IOServiceClose(connect)
exit(ok ? 0 : 1)
