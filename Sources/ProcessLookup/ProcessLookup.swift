import Darwin
import GitCore

/// Finds the Claude Code process a hook or MCP server runs under, and whether a recorded process still runs. macOS only.
public enum ProcessLookup {
    private static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "fish", "tcsh", "csh"]
    private static let maxLevels = 8

    /// The nearest ancestor of this process that isn't a shell, with its start time; nil when the walk reaches launchd.
    public static func sessionProcess() -> SessionProcess? {
        nearestNonShell(from: getppid(), entry: entry)
    }

    /// The process with its start time; nil when none has the PID.
    public static func process(_ pid: Int32) -> SessionProcess? {
        entry(pid).map { SessionProcess(pid: pid, started: $0.started) }
    }

    /// Whether the PID exists with the recorded start time.
    public static func isRunning(_ process: SessionProcess) -> Bool {
        entry(process.pid)?.started == process.started
    }
}

/// A process's parent, short name (`p_comm`) and start time in microseconds.
struct ProcessEntry: Equatable {
    let parent: Int32
    let name: String
    let started: Int64
}

extension ProcessLookup {
    /// The first process at or above `pid` whose name isn't a shell's, through `entry`; nil at PID 1, a missing entry, or after 8 levels.
    static func nearestNonShell(from pid: Int32, entry: (Int32) -> ProcessEntry?) -> SessionProcess? {
        var pid = pid
        for _ in 0..<maxLevels {
            guard pid > 1, let found = entry(pid) else { return nil }
            // a login shell's name starts with -
            let name = found.name.hasPrefix("-") ? String(found.name.dropFirst()) : found.name
            guard shells.contains(name) else { return SessionProcess(pid: pid, started: found.started) }
            pid = found.parent
        }
        return nil
    }

    /// A process's entry from `sysctl` (`CTL_KERN`, `KERN_PROC`, `KERN_PROC_PID`); nil when it doesn't exist.
    static func entry(_ pid: Int32) -> ProcessEntry? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        // a PID without a process succeeds with no data
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
        let start = info.kp_proc.p_un.__p_starttime
        return ProcessEntry(parent: info.kp_eproc.e_ppid, name: name, started: Int64(start.tv_sec) * 1_000_000 + Int64(start.tv_usec))
    }
}
