import Foundation
import Darwin

/// Relaunches SpringBoard (respring) so the home screen re-renders app
/// icons from their bundles. SpringBoard runs as the same user
/// (mobile); once the engine has unsandboxed CarEdit, a plain SIGKILL
/// restarts it cleanly. Returns false when SpringBoard cannot be found
/// or the signal is refused (still sandboxed) — the caller then tells
/// the user to reboot instead.
///
/// Approach follows huami1314/Facet (GPL-3.0): enumerate PIDs and match
/// the process name, with a low-PID probe as fallback.
enum Respring {
    private typealias ProcListPids = @convention(c) (UInt32, UInt32, UnsafeMutableRawPointer?, Int32) -> Int32
    private typealias ProcName = @convention(c) (Int32, UnsafeMutableRawPointer?, UInt32) -> Int32

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle = dlopen(nil, RTLD_NOW),
              let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }

    private static func springBoardPID() -> pid_t? {
        guard let procName = symbol("proc_name", as: ProcName.self) else { return nil }

        func name(of pid: pid_t) -> String? {
            var buffer = [CChar](repeating: 0, count: 64)
            let written = buffer.withUnsafeMutableBufferPointer { ptr in
                procName(pid, ptr.baseAddress, UInt32(ptr.count))
            }
            guard written > 0 else { return nil }
            return String(cString: buffer)
        }

        // Preferred: enumerate every PID and match the process name.
        if let procListPids = symbol("proc_listpids", as: ProcListPids.self) {
            let bytes = procListPids(1, 0, nil, 0) // PROC_ALL_PIDS
            if bytes > 0 {
                var pids = [pid_t](repeating: 0, count: Int(bytes) / MemoryLayout<pid_t>.stride)
                let filled = pids.withUnsafeMutableBufferPointer { ptr in
                    procListPids(1, 0, ptr.baseAddress, bytes)
                }
                if filled > 0 {
                    for pid in pids where pid > 1 {
                        if name(of: pid) == "SpringBoard" { return pid }
                    }
                }
            }
        }
        // Fallback: a filtered process list can hide SpringBoard, but
        // proc_name still answers for a caller-supplied PID.
        for pid in pid_t(2)...pid_t(4096) {
            if name(of: pid) == "SpringBoard" { return pid }
        }
        return nil
    }

    /// Kills SpringBoard; it relaunches immediately. The icon cache
    /// should be invalidated first (see IconCache), otherwise the home
    /// screen may keep showing the cached old icon.
    @discardableResult
    static func now() -> Bool {
        guard let pid = springBoardPID(), pid > 1 else { return false }
        return kill(pid, SIGKILL) == 0
    }
}
