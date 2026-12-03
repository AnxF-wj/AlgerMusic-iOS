import Foundation
import Compression

enum InflateTool {

    /// 兼容 zlib / gzip / raw deflate 三种封装的解压
    static func inflate(_ data: Data) -> Data? {
        guard data.count > 2 else { return nil }
        var payload = data
        let b0 = payload[payload.startIndex]
        let b1 = payload[payload.startIndex + 1]

        let isZlib = (b0 & 0x0F) == 0x08 && ((Int(b0) << 8) + Int(b1)) % 31 == 0
        if isZlib {
            payload = payload.subdata(in: 2..<payload.count)
        } else if b0 == 0x1F && b1 == 0x8B {
            var offset = 10
            if payload.count > 12 {
                let flg = payload[3]
                if flg & 0x04 != 0 {
                    let xlen = Int(payload[10]) | (Int(payload[11]) << 8)
                    offset += 2 + xlen
                }
                if flg & 0x08 != 0 {
                    while offset < payload.count && payload[offset] != 0 { offset += 1 }
                    offset += 1
                }
                if flg & 0x10 != 0 {
                    while offset < payload.count && payload[offset] != 0 { offset += 1 }
                    offset += 1
                }
                if flg & 0x02 != 0 { offset += 2 }
            }
            guard offset < payload.count else { return nil }
            payload = payload.subdata(in: offset..<payload.count)
        }
        return rawInflate(payload)
    }

    static func rawInflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var capacity = max(data.count * 6, 8192)
        for _ in 0..<7 {
            var out = Data(count: capacity)
            let written = out.withUnsafeMutableBytes { dst -> Int in
                data.withUnsafeBytes { src -> Int in
                    guard let d = dst.bindMemory(to: UInt8.self).baseAddress,
                          let s = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(d, capacity, s, data.count, nil, COMPRESSION_ZLIB)
                }
            }
            if written > 0 && written < capacity {
                return out.prefix(written)
            }
            if written == 0 {
                return nil
            }
            capacity *= 4
        }
        return nil
    }
}
