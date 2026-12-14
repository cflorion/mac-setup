// Turns the Caps Lock state off, whatever the keyboard or Karabiner do.
// Karabiner maps the CapsLock key to Hyper, so a Caps Lock switched on while
// Karabiner was not grabbing the keyboard could only be undone by a restart.
import Foundation
import IOKit
import IOKit.hidsystem

let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
guard service != 0 else { fputs("caps-off: IOHIDSystem not found\n", stderr); exit(1) }
var connect: io_connect_t = 0
guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
    fputs("caps-off: cannot open IOHIDSystem\n", stderr); exit(1)
}
let result = IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), false)
IOServiceClose(connect)
IOObjectRelease(service)
exit(result == KERN_SUCCESS ? 0 : 1)
