#if os(Linux)
import Foundation
import PhoneDibsCore

let missing = [
    "vault": "stored logins need a place that other programs of the same user cannot read, and Linux has none ready",
    "fill": "there are no stored logins on Linux yet; ask the person to sign in on the phone",
    "read": "use `phonedibs shot FILE.png`, or: phonedibs exec -- adb exec-out uiautomator dump /dev/tty",
    "kvm": "the check of its certificate exists only for macOS so far",
    "setup": "there is no app; connect the phone with adb, then run: phonedibs check",
]

extension Service {
    /// The vault and the KVM. Also refused here, because not every client is this program.
    func desk(_: Request, _: Line) -> Reply { Reply(.error, "not available on Linux") }
}

func autoreleasepool(_ work: () -> Void) { work() }
#endif
