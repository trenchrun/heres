import Darwin
import GitCore

extension ProcessLookup {
    /// The user's processes listening on TCP ports, with their groups and folders; a process that ends meanwhile is left out.
    public static func listeners() -> [Listener] {
        let pids = list(of: pid_t(), room: 1_024) { proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0, $1) }
        return pids.filter { $0 > 0 }.flatMap { pid -> [Listener] in
            let ports = listeningPorts(of: pid)
            guard !ports.isEmpty, let started = entry(pid)?.started else { return [] }
            let group = getpgid(pid)
            guard group >= 0 else { return [] }
            let folder = folder(of: pid)
            return ports.sorted().map { Listener(pid: pid, started: started, group: group, folder: folder, port: $0) }
        }
    }

    private static func listeningPorts(of pid: pid_t) -> Set<Int> {
        let descriptors = list(of: proc_fdinfo(), room: 256) { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0, $1) }
        return Set(descriptors.compactMap { descriptor in
            guard descriptor.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return nil }
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size, Int(info.psi.soi_kind) == Int(SOCKINFO_TCP) else {
                return nil
            }
            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == TSI_S_LISTEN else { return nil }
            // the kernel keeps the port in network byte order
            return Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport)))
        })
    }

    private static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    // reads a libproc list, doubling the buffer until the kernel leaves room in it; empty when the read fails
    private static func list<Item>(of empty: Item, room: Int, read: (UnsafeMutableRawPointer, Int32) -> Int32) -> [Item] {
        var room = room
        while true {
            var items = [Item](repeating: empty, count: room)
            let (size, used) = items.withUnsafeMutableBytes { ($0.count, Int(read($0.baseAddress!, Int32($0.count)))) }
            guard used > 0 else { return [] }
            if used < size { return Array(items.prefix(used / MemoryLayout<Item>.stride)) }
            room *= 2
        }
    }
}
