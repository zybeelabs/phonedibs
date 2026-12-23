// Exercises the KVM client from scripts/kvm-check.sh. Not part of the app.
import Foundation
import PhoneLink

setvbuf(stdout, nil, _IOLBF, 0)
let a = CommandLine.arguments
do {
    switch a[1] {
    case "look": print(try KVM.look(a[2]))
    case "is": print(KVM.isKVM(a[2]))
    case "find": print(try Neighbours.https().filter { KVM.isKVM($0) }.joined(separator: " "))
    case "login":
        let kvm = try KVM(host: a[2], fingerprint: a[3])
        try kvm.login(user: "admin", password: readLine() ?? "")
        try kvm.press("MetaLeft+KeyI")
        try kvm.type("a+b c")
        let s = try kvm.state()
        print("in keyboard=\(s.keyboard) picture=\(s.picture)")
    case "token":  // an existing session from a file, for tests against a real device
        let kvm = try KVM(host: a[2], fingerprint: a[3])
        try kvm.use(token: String(decoding: try Data(contentsOf: URL(fileURLWithPath: a[4])), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        let s = try kvm.state()
        print("keyboard=\(s.keyboard) picture=\(s.picture)")
        var frames = 0, bytes = 0, firstKey = false
        let start = Date()
        try kvm.video { data, key in
            if frames == 0 { firstKey = key }
            frames += 1
            bytes += data.count
            return Date().timeIntervalSince(start) < 3
        }
        print("frames=\(frames) kilobytes=\(bytes / 1024) startsWithKeyFrame=\(firstKey)")
    default: break
    }
} catch { print("error: \(error.localizedDescription)"); exit(1) }
