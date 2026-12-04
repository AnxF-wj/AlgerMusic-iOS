import Foundation
import CommonCrypto
import Security

enum CryptoBox {

    // MARK: - MD5

    static func md5(_ s: String) -> String { md5(Data(s.utf8)) }

    static func md5(_ d: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_MD5_DIGEST_LENGTH))
        d.withUnsafeBytes { ptr in
            _ = CC_MD5(ptr.baseAddress, CC_LONG(d.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 随机

    static func randomBytes(_ count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }

    static func randomKeyString(_ count: Int = 16) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<count).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }

    // MARK: - AES

    static func aes(_ data: Data, key: Data, iv: Data?, encrypt: Bool, ecb: Bool) -> Data? {
        let keyLen = key.count
        guard keyLen == 16 || keyLen == 24 || keyLen == 32 else { return nil }
        var outLength = 0
        let capacity = data.count + 16
        var out = Data(count: capacity)
        let ivData = iv ?? Data(count: 16)
        let options = CCOptions(kCCOptionPKCS7Padding) | (ecb ? CCOptions(kCCOptionECBMode) : 0)

        let status = out.withUnsafeMutableBytes { outPtr -> CCCryptorStatus in
            data.withUnsafeBytes { dataPtr -> CCCryptorStatus in
                ivData.withUnsafeBytes { ivPtr -> CCCryptorStatus in
                    key.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                        CCCrypt(encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                options,
                                keyPtr.baseAddress, keyLen,
                                ecb ? nil : ivPtr.baseAddress,
                                dataPtr.baseAddress, data.count,
                                outPtr.baseAddress, capacity,
                                &outLength)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return out.prefix(outLength)
    }

    // MARK: - RSA

    private static var keyCache: [String: SecKey] = [:]

    static func rsaEncryptPKCS1(_ data: Data, modulusHex: String, exponentHex: String) -> Data? {
        let cacheKey = "\(modulusHex)|\(exponentHex)"
        var key = keyCache[cacheKey]
        if key == nil {
            guard let n = Data(hexString: modulusHex), let e = Data(hexString: exponentHex) else { return nil }
            let der = asn1Sequence([asn1Integer(n), asn1Integer(e)])
            let attrs: [CFString: Any] = [
                kSecAttrKeyType: kSecAttrKeyTypeRSA,
                kSecAttrKeyClass: kSecAttrKeyClassPublic,
                kSecAttrKeySizeInBits: n.count * 8
            ]
            var err: Unmanaged<CFError>?
            key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &err)
            if let k = key { keyCache[cacheKey] = k }
        }
        guard let pk = key else { return nil }
        var err: Unmanaged<CFError>?
        guard let out = SecKeyCreateEncryptedData(pk, .rsaEncryptionPKCS1, data as CFData, &err) else { return nil }
        return out as Data
    }

    static func rsaEncryptPKCS1(_ data: Data, pem: String) -> Data? {
        let body = pem
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let der = Data(base64Encoded: body) else { return nil }
        let attrs: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var err: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, &err) else { return nil }
        guard let out = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, data as CFData, &err) else { return nil }
        return out as Data
    }

    // MARK: - ASN.1

    private static func asn1Length(_ len: Int) -> Data {
        if len < 128 { return Data([UInt8(len)]) }
        var bytes: [UInt8] = []
        var l = len
        while l > 0 {
            bytes.insert(UInt8(l & 0xFF), at: 0)
            l >>= 8
        }
        return Data([0x80 | UInt8(bytes.count)] + bytes)
    }

    private static func asn1Integer(_ d: Data) -> Data {
        // 注意：不要用 Data.insert/removeFirst 原地改写。
        // Foundation 的 Data.InlineSlice 在极小 Data 上做 replaceSubrange 会 brk 崩溃（已实测）。
        var bytes = Array(d)
        while bytes.count > 1 && bytes[0] == 0 { bytes.removeFirst() }
        if let f = bytes.first, f & 0x80 != 0 { bytes.insert(0, at: 0) }
        return Data([0x02]) + asn1Length(bytes.count) + Data(bytes)
    }

    private static func asn1Sequence(_ items: [Data]) -> Data {
        let body = items.reduce(Data(), +)
        return Data([0x30]) + asn1Length(body.count) + body
    }
}

extension Data {
    init?(hexString: String) {
        var hex = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.count % 2 != 0 { hex = "0" + hex }
        var data = Data(capacity: hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        if hex.isEmpty { return nil }
        self = data
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
