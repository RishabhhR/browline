import Darwin
import Foundation

/// Finds the app a command line program was started from.
public enum HostApp {
    /// The outermost app among a process's ancestors. Outermost, because Codex itself sits inside ChatGPT's bundle
    /// even when it was started from Terminal.
    public static func bundleID(from pid: pid_t = getppid()) -> String? {
        var pid = pid, found: String?
        for _ in 0..<32 where pid > 1 {
            if let app = appPath(path(pid)) { found = app }
            pid = parent(pid)
        }
        return found.flatMap { Bundle(path: $0)?.bundleIdentifier }
    }

    /// `/Applications/A.app/Contents/Helpers/B.app/Contents/MacOS/B` belongs to `/Applications/A.app`.
    static func appPath(_ executable: String) -> String? {
        executable.range(of: ".app/Contents/").map { String(executable[..<$0.lowerBound]) + ".app" }
    }

    private static func path(_ pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let n = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return n > 0 ? String(decoding: buffer[..<Int(n)], as: UTF8.self) : ""
    }

    private static func parent(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&mib, 4, &info, &size, nil, 0) == 0 && size > 0 ? info.kp_eproc.e_ppid : 0
    }
}
