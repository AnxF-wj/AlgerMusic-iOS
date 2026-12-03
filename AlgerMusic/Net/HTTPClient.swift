import Foundation

struct HTTPResponse {
    var data: Data
    var status: Int
    var headers: [String: String]

    var text: String {
        String(data: data, encoding: .utf8) ?? ""
    }

    var json: Any? {
        try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    var jsonObject: [String: Any]? {
        json as? [String: Any]
    }
}

enum HTTPError: LocalizedError {
    case badURL
    case status(Int)
    case empty
    case decode
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "地址无效"
        case .status(let c): return "服务器返回 \(c)"
        case .empty: return "响应为空"
        case .decode: return "数据解析失败"
        case .transport(let m): return "网络错误：\(m)"
        }
    }
}

final class HTTPClient {
    static let shared = HTTPClient()

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = ["Accept": "*/*"]
        session = URLSession(configuration: config)
    }

    func get(_ urlString: String,
             headers: [String: String] = [:],
             timeout: TimeInterval = 18) async throws -> HTTPResponse {
        guard let url = URL(string: urlString) else { throw HTTPError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeout
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return try await perform(req)
    }

    func post(_ urlString: String,
              body: Data?,
              headers: [String: String] = [:],
              timeout: TimeInterval = 18) async throws -> HTTPResponse {
        guard let url = URL(string: urlString) else { throw HTTPError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return try await perform(req)
    }

    func postForm(_ urlString: String,
                  fields: [String: String],
                  headers: [String: String] = [:]) async throws -> HTTPResponse {
        let body = fields.map { "\(percentEncode($0.key))=\(percentEncode($0.value))" }
            .joined(separator: "&")
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded"
        return try await post(urlString, body: body.data(using: .utf8), headers: h)
    }

    private func perform(_ req: URLRequest) async throws -> HTTPResponse {
        do {
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            var headers: [String: String] = [:]
            http?.allHeaderFields.forEach { key, value in
                if let k = key as? String, let v = value as? String { headers[k.lowercased()] = v }
            }
            return HTTPResponse(data: data, status: http?.statusCode ?? 0, headers: headers)
        } catch {
            throw HTTPError.transport(error.localizedDescription)
        }
    }

    private func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

// MARK: - JSON 取值工具

extension Dictionary where Key == String, Value == Any {
    func dig(_ path: String) -> Any? {
        var current: Any? = self
        for part in path.split(separator: ".") {
            guard let dict = current as? [String: Any] else { return nil }
            current = dict[String(part)]
        }
        return current
    }
}

func jDict(_ value: Any?) -> [String: Any]? {
    guard let v = value else { return nil }
    return v as? [String: Any]
}

func jArr(_ value: Any?) -> [Any] {
    guard let v = value else { return [] }
    return (v as? [Any]) ?? []
}

func jArrOpt(_ value: Any?) -> [Any]? {
    guard let v = value else { return nil }
    return v as? [Any]
}

func jStr(_ value: Any?) -> String? {
    guard let v = value else { return nil }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return nil
}

func jInt(_ value: Any?) -> Int? {
    guard let v = value else { return nil }
    if let i = v as? Int { return i }
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) }
    if let d = v as? Double { return Int(d) }
    return nil
}

func jDouble(_ value: Any?) -> Double? {
    guard let v = value else { return nil }
    if let d = v as? Double { return d }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) }
    return nil
}

func jBool(_ value: Any?) -> Bool? {
    guard let v = value else { return nil }
    if let b = v as? Bool { return b }
    if let n = v as? NSNumber { return n.boolValue }
    return nil
}
