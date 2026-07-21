// tools/ble-proxy/Sources/BLEProxy/IPCServer.swift
//
// TCP loopback server. Accepts N Flutter clients, line-buffers each
// connection, decodes IpcIn frames, hands each (clientId, IpcIn) to a
// handler closure. The handler can call `send(clientId, IpcOut)` to
// reply or `broadcast(IpcOut)` to fan-out.
//
// Implemented on plain POSIX/BSD sockets, NOT Network.framework: on
// macOS 26.x, NWListener rejects every parameter set at start-time with
// POSIXErrorCode 22 (EINVAL) routed through stateUpdateHandler's
// .failed branch — including a bare `NWListener(using: .tcp, on: .any)`
// with no local-endpoint restriction at all. A raw socket bound to
// 127.0.0.1 on an ephemeral port binds cleanly and is OS-version-proof.
// The public surface (port / setHandlers / send / broadcast / clientIds)
// is unchanged, so main.swift and BLEBridge are untouched.

import Foundation
import Darwin

enum IPCError: Error { case setup(String) }

actor IPCServer {
    private let listenFd: Int32
    private var clients: [Int: Int32] = [:]   // clientId -> connected socket fd
    private var nextClientId = 0
    private var onMessage: ((Int, IpcIn) -> Void)?
    private var onDisconnect: ((Int) -> Void)?

    let port: UInt16

    init() throws {
        // A write to a socket whose peer has closed raises SIGPIPE, which
        // would terminate the proxy. Ignore it process-wide; writes then
        // return EPIPE, which writeAll handles by dropping that client.
        signal(SIGPIPE, SIG_IGN)

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { throw IPCError.setup("socket() failed: errno \(errno)") }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes,
                   socklen_t(MemoryLayout<Int32>.size))

        // Bind to the loopback address directly — that's the loopback-only
        // guarantee (only 127.0.0.1 peers can connect), achieved without
        // the NWListener parameters that EINVAL on macOS 26.
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0                              // ephemeral port
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")  // loopback only

        let bindRc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if bindRc != 0 { let e = errno; close(fd)
            throw IPCError.setup("bind() failed: errno \(e)") }
        if listen(fd, 16) != 0 { let e = errno; close(fd)
            throw IPCError.setup("listen() failed: errno \(e)") }

        // Read back the OS-assigned ephemeral port.
        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRc = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        if nameRc != 0 { let e = errno; close(fd)
            throw IPCError.setup("getsockname() failed: errno \(e)") }

        self.listenFd = fd
        self.port = UInt16(bigEndian: bound.sin_port)
        FileHandle.standardError.write(Data(
            "[ipc] BSD socket bound 127.0.0.1:\(self.port)\n".utf8))
    }

    func setHandlers(
        onMessage: @escaping (Int, IpcIn) -> Void,
        onDisconnect: @escaping (Int) -> Void
    ) {
        self.onMessage = onMessage
        self.onDisconnect = onDisconnect
        // Blocking accept() runs on its own thread so it never ties up the
        // actor executor or the GCD cooperative pool.
        let fd = listenFd
        Thread.detachNewThread { [weak self] in
            guard let self else { return }
            self.acceptLoop(listenFd: fd)
        }
    }

    // ── Accept loop (own thread) ─────────────────────────────────────
    nonisolated func acceptLoop(listenFd: Int32) {
        while true {
            let cfd = accept(listenFd, nil, nil)   // loopback-bound, so only local peers
            if cfd < 0 {
                if errno == EINTR { continue }
                break   // listen socket closed / fatal
            }
            var one: Int32 = 1
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one,
                       socklen_t(MemoryLayout<Int32>.size))
            Task { await self.onAccept(cfd) }
        }
    }

    private func onAccept(_ fd: Int32) {
        let id = nextClientId
        nextClientId += 1
        clients[id] = fd
        FileHandle.standardError.write(Data("[ipc] client \(id) connected\n".utf8))
        Thread.detachNewThread { [weak self] in
            guard let self else { return }
            self.readLoop(clientId: id, fd: fd)
        }
    }

    // ── Per-client read loop (own thread) ────────────────────────────
    // Blocking read(); newline-split; decode each line via decodeIn.
    nonisolated func readLoop(clientId: Int, fd: Int32) {
        var pending = [UInt8]()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n <= 0 {
                if n < 0 && errno == EINTR { continue }
                break   // EOF (0) or error
            }
            pending.append(contentsOf: chunk[0..<n])
            while let nl = pending.firstIndex(of: 0x0A) {
                let line = Array(pending[..<nl])
                pending.removeSubrange(...nl)   // drop the line and its newline
                if line.isEmpty { continue }
                do {
                    let msg = try decodeIn(Data(line))
                    Task { await self.dispatch(clientId, msg) }
                } catch {
                    FileHandle.standardError.write(Data(
                        "[ipc] client \(clientId) bad frame dropped: \(error)\n".utf8))
                }
            }
        }
        close(fd)
        Task { await self.handleDisconnect(clientId) }
    }

    private func dispatch(_ clientId: Int, _ msg: IpcIn) {
        onMessage?(clientId, msg)
    }

    private func handleDisconnect(_ clientId: Int) {
        if clients.removeValue(forKey: clientId) != nil {
            FileHandle.standardError.write(
                Data("[ipc] client \(clientId) disconnected\n".utf8))
            onDisconnect?(clientId)
        }
    }

    // ── Outbound ─────────────────────────────────────────────────────
    func send(_ clientId: Int, _ msg: IpcOut) {
        guard let fd = clients[clientId] else { return }
        do {
            let data = try encodeOut(msg)   // already newline-terminated
            writeAll(fd: fd, data: data)
        } catch {
            FileHandle.standardError.write(Data(
                "[ipc] encode failed for client \(clientId): \(error)\n".utf8))
        }
    }

    func broadcast(_ msg: IpcOut) {
        let data: Data
        do { data = try encodeOut(msg) }
        catch {
            FileHandle.standardError.write(Data(
                "[ipc] broadcast encode failed: \(error)\n".utf8))
            return
        }
        for (_, fd) in clients { writeAll(fd: fd, data: data) }
    }

    func clientIds() -> [Int] { Array(clients.keys) }

    // Best-effort full write. On EPIPE/error the peer's read loop hits EOF
    // and cleans the client up; loopback small frames effectively never
    // block, so doing this from the actor is fine.
    private nonisolated func writeAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var off = 0
            let total = raw.count
            while off < total {
                let n = write(fd, base + off, total - off)
                if n > 0 { off += n }
                else if n < 0 && errno == EINTR { continue }
                else { break }   // EPIPE / error — give up on this client
            }
        }
    }
}
