// tools/ble-proxy/Sources/BLEProxy/ChunkAccumulator.swift
//
// Reassembles GATT notification chunks into complete framed payloads.
// Byte-for-byte port of mobile-app/lib/features/sync/transport/
// frame_codec.dart's FrameReassembler.
//
// Wire format:
//   byte 0:    0xF1   (MAGIC0)
//   byte 1:    0x5C   (MAGIC1)
//   byte 2:    0x01   (VERSION)
//   byte 3:    0x00   (FLAGS, reserved)
//   bytes 4-5: payload length, u16 BIG-ENDIAN
//   bytes 6-7: CRC16-CCITT-FALSE (poly 0x1021, init 0xFFFF), u16 BIG-ENDIAN
//   bytes 8-n: JSON payload
//
// Earlier Swift port was a naive subset: trusted magic, version,
// flags, length and skipped CRC. Under bursty load the chunk stream
// has small jitter (dropped notification, misaligned chunk boundary)
// that the naive parser interprets as garbage frames — a random
// `0xF1 0x5C` in payload bytes becomes a "magic", a random `len` of
// e.g. 2506 reads next, and the parser blocks waiting for 2514 bytes
// to accumulate while real frames pile up behind. The Dart
// FrameReassembler avoids this with:
//   • version + flags validation
//   • length-cap validation (kFrameMaxPayload = 8192)
//   • CRC16-CCITT-FALSE check
//   • phantom-length guard — while waiting for a long frame to fill,
//     scan from offset 8 for the next magic; if found, the current
//     frame is bogus, jump to the next real one
//   • multi-byte jump to next magic via indexOfMagic (instead of
//     dropFirst() one byte at a time)
// This file ports all of that faithfully.
//
// `final class + NSLock` rather than actor: CoreBluetooth callbacks
// fire on a serial queue, so feed() called sync from there is already
// serialized; the lock is belt-and-braces for any future caller from
// a different queue.

import Foundation

/// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflect, no xorout).
/// Twin of crc16Ccitt in frame_codec.dart.
@inline(__always)
private func crc16Ccitt(_ data: Data) -> UInt16 {
    var crc: UInt32 = 0xFFFF
    for byte in data {
        crc ^= UInt32(byte) << 8
        for _ in 0..<8 {
            if crc & 0x8000 != 0 {
                crc = ((crc << 1) ^ 0x1021) & 0xFFFF
            } else {
                crc = (crc << 1) & 0xFFFF
            }
        }
    }
    return UInt16(crc & 0xFFFF)
}

private let kFrameMagic0: UInt8 = 0xF1
private let kFrameMagic1: UInt8 = 0x5C
private let kFrameVersion: UInt8 = 0x01
private let kFrameHeaderLen = 8
private let kFrameMaxPayload = 8192

/// Find the next occurrence of `0xF1 0x5C` in `buf[from...]`.
/// Returns nil if not found.
@inline(__always)
private func indexOfMagic(_ buf: Data, from: Int) -> Int? {
    guard buf.count > 1 else { return nil }
    var i = from
    let end = buf.count - 1
    while i < end {
        if buf[i] == kFrameMagic0 && buf[i + 1] == kFrameMagic1 {
            return i
        }
        i += 1
    }
    return nil
}

final class ChunkAccumulator {
    private let lock = NSLock()
    /// We keep `buf` as a contiguous Data with startIndex always 0
    /// (rebuilt on every consumption) so indexing is straightforward.
    private var buf = Data()

    func feed(_ chunk: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        buf.append(chunk)
        var out: [Data] = []

        while true {
            if buf.count < kFrameHeaderLen { break }

            // 1. Magic check. On mismatch, jump to next magic via
            //    indexOfMagic — much faster convergence than dropFirst().
            if buf[0] != kFrameMagic0 || buf[1] != kFrameMagic1 {
                if let i = indexOfMagic(buf, from: 1) {
                    buf = buf.subdata(in: i..<buf.count)
                    continue
                }
                // No magic anywhere; keep at most the last byte in
                // case it's a straddling 0xF1 we need to combine with
                // the next chunk's 0x5C.
                if let last = buf.last {
                    buf = Data([last])
                } else {
                    buf = Data()
                }
                break
            }

            // 2. Version + flags validation. Skip 2 bytes on mismatch
            //    (index 1 is 0x5C, can't be a new magic start).
            if buf[2] != kFrameVersion {
                buf = buf.subdata(in: 2..<buf.count)
                continue
            }
            if buf[3] != 0x00 {
                buf = buf.subdata(in: 2..<buf.count)
                continue
            }

            // 3. Length + CRC fields.
            let len = (Int(buf[4]) << 8) | Int(buf[5])
            let crc = (UInt16(buf[6]) << 8) | UInt16(buf[7])

            // 4. Length sanity.
            if len > kFrameMaxPayload {
                buf = buf.subdata(in: 2..<buf.count)
                continue
            }

            // 5. Wait for full frame OR phantom-length guard.
            if buf.count < kFrameHeaderLen + len {
                if let j = indexOfMagic(buf, from: kFrameHeaderLen) {
                    // A new magic appeared INSIDE the expected payload
                    // region → current frame's len was bogus; jump.
                    buf = buf.subdata(in: j..<buf.count)
                    continue
                }
                break  // genuinely still arriving
            }

            // 6. CRC validation. Resync on mismatch (drop 2 bytes,
            //    same reasoning as flags-bad).
            let payload = buf.subdata(
                in: kFrameHeaderLen..<(kFrameHeaderLen + len))
            if crc16Ccitt(payload) != crc {
                buf = buf.subdata(in: 2..<buf.count)
                continue
            }

            // 7. Valid frame — emit the full 8+len bytes (header +
            //    payload) so the client side can re-validate via
            //    its own FrameReassembler.
            let frame = buf.subdata(in: 0..<(kFrameHeaderLen + len))
            out.append(frame)
            buf = buf.subdata(in: (kFrameHeaderLen + len)..<buf.count)
        }
        return out
    }
}
