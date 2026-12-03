import Foundation
import JavaScriptCore

struct LXScriptMeta {
    var sources: [String: String] = [:]
    /// 各音源声明的可用音质，如 ["wy": ["128k","320k","flac"]]
    var qualities: [String: [String]] = [:]
}

enum LXCallOutcome {
    case success(Any)
    case failure(String)
}

/// 在 JavaScriptCore 沙箱中运行 lx-music 风格的自定义音源脚本。
/// 已实现 lx 协议：on / send / request / utils.crypto / utils.buffer / utils.zlib
final class LXScriptEngine {

    private let queue = DispatchQueue(label: "fun.alger.lxengine", qos: .userInitiated)
    private var context: JSContext?
    private var pending: [Int: (LXCallOutcome) -> Void] = [:]
    private var nextId = 1
    private(set) var meta = LXScriptMeta()
    private(set) var started = false
    private var initedSeen = false

    private let script: String
    private let scriptName: String

    init(script: String, name: String) {
        self.script = script
        self.scriptName = name
    }

    // MARK: - 启动

    func start() async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            queue.async {
                if self.started {
                    cont.resume(returning: nil)
                    return
                }
                guard let ctx = JSContext() else {
                    cont.resume(returning: "无法创建 JS 运行环境")
                    return
                }
                self.context = ctx
                ctx.exceptionHandler = { _, exc in
                    if let e = exc, let msg = e.toString() {
                        print("[lx] exception: \(msg)")
                    }
                }
                self.installNatives(ctx)
                ctx.setObject(self.scriptName, forKeyedSubscript: "__dvScriptName" as NSString)
                ctx.evaluateScript(Self.bootstrap)
                if !self.script.isEmpty {
                    ctx.evaluateScript(self.script)
                }
                if let exc = ctx.exception, !exc.isUndefined, let msg = exc.toString() {
                    cont.resume(returning: "脚本执行出错：\(msg)")
                    return
                }
                self.started = true
                cont.resume(returning: nil)
            }
        }
    }

    func stop() {
        queue.async {
            self.pending.removeAll()
            self.context = nil
            self.started = false
        }
    }

    // MARK: - 调用

    func invoke(action: String, source: String, info: [String: Any], timeout: TimeInterval = 25) async -> LXCallOutcome {
        await withCheckedContinuation { (cont: CheckedContinuation<LXCallOutcome, Never>) in
            queue.async {
                guard let ctx = self.context else {
                    cont.resume(returning: .failure("引擎未初始化"))
                    return
                }
                let id = self.nextId
                self.nextId += 1
                let infoData = (try? JSONSerialization.data(withJSONObject: info)) ?? Data("{}".utf8)
                let infoJSON = String(data: infoData, encoding: .utf8) ?? "{}"

                var done = false
                self.pending[id] = { result in
                    if done { return }
                    done = true
                    cont.resume(returning: result)
                }

                ctx.setObject(action, forKeyedSubscript: "__dvA" as NSString)
                ctx.setObject(source, forKeyedSubscript: "__dvB" as NSString)
                ctx.setObject(infoJSON, forKeyedSubscript: "__dvC" as NSString)
                ctx.evaluateScript("__dv_invoke(\(id), __dvA, __dvB, __dvC)")

                self.queue.asyncAfter(deadline: .now() + timeout) {
                    if let cb = self.pending.removeValue(forKey: id) {
                        cb(.failure("音源响应超时"))
                    }
                }
            }
        }
    }

    private func complete(id: Int, ok: Bool, payload: String) {
        guard let cb = pending.removeValue(forKey: id) else { return }
        if ok {
            let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8), options: [.fragmentsAllowed])
            cb(.success(obj as Any))
        } else {
            cb(.failure(payload))
        }
    }

    // MARK: - 原生能力注入

    private func installNatives(_ ctx: JSContext) {
        let log: @convention(block) (String) -> Void = { msg in
            print("[lx] \(msg)")
        }
        ctx.setObject(log, forKeyedSubscript: "__dv_log" as NSString)

        let inited: @convention(block) (String) -> Void = { [weak self] json in
            self?.handleInited(json)
        }
        ctx.setObject(inited, forKeyedSubscript: "__dv_inited" as NSString)

        let finish: @convention(block) (Int, Bool, String) -> Void = { [weak self] id, ok, payload in
            self?.complete(id: id, ok: ok, payload: payload)
        }
        ctx.setObject(finish, forKeyedSubscript: "__dv_finish" as NSString)

        let schedule: @convention(block) (Int, Double) -> Void = { [weak self] tid, ms in
            guard let self else { return }
            let delay = max(0, min(ms, 60_000)) / 1000.0
            self.queue.asyncAfter(deadline: .now() + delay) {
                self.context?.evaluateScript("__dv_fire(\(tid))")
            }
        }
        ctx.setObject(schedule, forKeyedSubscript: "__dv_schedule" as NSString)

        let request: @convention(block) (String, String, JSValue) -> Void = { [weak self] url, opts, cb in
            self?.performRequest(url: url, optionsJSON: opts, callback: cb)
        }
        ctx.setObject(request, forKeyedSubscript: "__dv_request" as NSString)

        let md5: @convention(block) (JSValue) -> String = { value in
            if value.isString, let s = value.toString() {
                return CryptoBox.md5(s)
            }
            return CryptoBox.md5(Data(Self.bytes(from: value)))
        }
        ctx.setObject(md5, forKeyedSubscript: "__dv_crypto_md5" as NSString)

        let random: @convention(block) (Int) -> [UInt8] = { n in
            Array(CryptoBox.randomBytes(max(0, min(n, 4096))))
        }
        ctx.setObject(random, forKeyedSubscript: "__dv_crypto_random" as NSString)

        let aes: @convention(block) (JSValue, String, String, String, Bool) -> [UInt8] = { dataValue, mode, keyJSON, ivJSON, encrypt in
            let modeLower = mode.lowercased()
            let ecb = modeLower.contains("ecb")
            let keyBytes = Self.bytes(fromJSONArray: keyJSON)
            let ivBytes = Self.bytes(fromJSONArray: ivJSON)
            let input = Data(Self.bytes(from: dataValue))
            guard !input.isEmpty, !keyBytes.isEmpty else { return [] }
            let iv = ivBytes.isEmpty ? (ecb ? nil : Data(count: 16)) : Data(ivBytes)
            guard let out = CryptoBox.aes(input, key: Data(keyBytes), iv: iv, encrypt: encrypt, ecb: ecb) else {
                return []
            }
            return Array(out)
        }
        ctx.setObject(aes, forKeyedSubscript: "__dv_crypto_aes" as NSString)

        let rsa: @convention(block) (JSValue, String) -> [UInt8] = { dataValue, pem in
            let input = Data(Self.bytes(from: dataValue))
            guard let out = CryptoBox.rsaEncryptPKCS1(input, pem: pem) else { return [] }
            return Array(out)
        }
        ctx.setObject(rsa, forKeyedSubscript: "__dv_crypto_rsa" as NSString)

        let b64e: @convention(block) (JSValue) -> String = { value in
            Data(Self.bytes(from: value)).base64EncodedString()
        }
        ctx.setObject(b64e, forKeyedSubscript: "__dv_b64e" as NSString)

        let b64d: @convention(block) (String) -> [UInt8] = { s in
            Array(Data(base64Encoded: s, options: .ignoreUnknownCharacters) ?? Data())
        }
        ctx.setObject(b64d, forKeyedSubscript: "__dv_b64d" as NSString)

        let utf8e: @convention(block) (String) -> [UInt8] = { s in
            Array(s.utf8)
        }
        ctx.setObject(utf8e, forKeyedSubscript: "__dv_utf8e" as NSString)

        let utf8d: @convention(block) (JSValue) -> String = { value in
            String(decoding: Self.bytes(from: value), as: UTF8.self)
        }
        ctx.setObject(utf8d, forKeyedSubscript: "__dv_utf8d" as NSString)

        let inflate: @convention(block) (JSValue) -> [UInt8] = { value in
            let input = Data(Self.bytes(from: value))
            guard let out = InflateTool.inflate(input) else { return [] }
            return Array(out)
        }
        ctx.setObject(inflate, forKeyedSubscript: "__dv_inflate" as NSString)
    }

    private func handleInited(_ json: String) {
        guard let data = json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        var m = LXScriptMeta()
        if let sources = obj["sources"] as? [String: Any] {
            for (key, value) in sources {
                let dict = value as? [String: Any]
                let name = dict?["name"] as? String ?? key
                m.sources[key] = name
                if let qs = dict?["qualitys"] as? [Any] {
                    m.qualities[key] = qs.compactMap { $0 as? String }
                }
            }
        }
        meta = m
        initedSeen = true
    }

    // MARK: - 网络

    private func performRequest(url urlString: String, optionsJSON: String, callback: JSValue) {
        let opts = (try? JSONSerialization.jsonObject(with: Data(optionsJSON.utf8))) as? [String: Any] ?? [:]
        let method = ((opts["method"] as? String) ?? "GET").uppercased()
        let timeout = (opts["timeout"] as? Double) ?? 20
        let binary = (opts["binary"] as? Bool) ?? false
        var headers: [String: String] = [:]
        if let h = opts["headers"] as? [String: Any] {
            for (k, v) in h { if let s = v as? String { headers[k] = s } }
        }

        var body: Data?
        if let b = opts["body"] as? String {
            body = b.data(using: .utf8)
        } else if let form = opts["form"] as? [String: Any] {
            var parts: [String] = []
            for (k, v) in form { parts.append("\(Self.percentEncode(k))=\(Self.percentEncode("\(v)"))") }
            body = parts.joined(separator: "&").data(using: .utf8)
            if headers["Content-Type"] == nil {
                headers["Content-Type"] = "application/x-www-form-urlencoded"
            }
        }

        guard let url = URL(string: urlString) else {
            queue.async {
                callback.call(withArguments: ["URL 无效", NSNull()])
                self.context?.evaluateScript("void 0")
            }
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.timeoutInterval = max(3, min(timeout, 60))
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        let cb = callback
        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard let self else { return }
            if let error = error {
                let msg = error.localizedDescription
                self.queue.async {
                    cb.call(withArguments: [msg, NSNull()])
                    self.context?.evaluateScript("void 0")
                }
                return
            }
            let http = response as? HTTPURLResponse
            var obj: [String: Any] = [:]
            obj["statusCode"] = http?.statusCode ?? 0
            var hdrs: [String: String] = [:]
            http?.allHeaderFields.forEach { key, value in
                if let k = key as? String, let v = value as? String { hdrs[k] = v }
            }
            obj["headers"] = hdrs
            let payload = data ?? Data()
            obj["binary"] = binary
            if binary {
                obj["body"] = ""
                obj["bodyB64"] = payload.base64EncodedString()
            } else {
                obj["body"] = String(data: payload, encoding: .utf8) ?? String(decoding: payload, as: UTF8.self)
            }
            let jsonData = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
            let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"
            self.queue.async {
                cb.call(withArguments: [NSNull(), jsonStr])
                self.context?.evaluateScript("void 0")
            }
        }.resume()
    }

    // MARK: - 工具

    private static func bytes(from value: JSValue) -> [UInt8] {
        if value.isString, let s = value.toString() {
            return Array(s.utf8)
        }
        if value.isArray || value.isObject {
            var out: [UInt8] = []
            if let arr = value.toArray() {
                out.reserveCapacity(arr.count)
                for item in arr {
                    if let n = item as? NSNumber {
                        let v = n.intValue
                        out.append(UInt8(max(0, min(255, v))))
                    } else if let s = item as? String, let v = UInt8(s) {
                        out.append(v)
                    }
                }
            }
            return out
        }
        if let obj = value.toObject() as? [String: Any],
           let arr = obj["data"] as? [Any] {
            var out: [UInt8] = []
            for item in arr {
                if let n = item as? NSNumber { out.append(UInt8(max(0, min(255, n.intValue)))) }
            }
            return out
        }
        return []
    }

    private static func bytes(fromJSONArray json: String) -> [UInt8] {
        guard let data = json.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(arr.count)
        for item in arr {
            if let n = item as? NSNumber { out.append(UInt8(max(0, min(255, n.intValue)))) }
        }
        return out
    }

    private static func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - JS 运行时引导

    static let bootstrap = #"""
var __dv_handlers = {};
var __dv_tasks = {};
var __dv_taskSeq = 1;

function __dv_bufToString(b, enc) {
  enc = (enc || 'utf8').toLowerCase();
  if (enc === 'hex') {
    var s = '';
    for (var i = 0; i < b.length; i++) { var h = b[i].toString(16); s += h.length < 2 ? '0' + h : h; }
    return s;
  }
  if (enc === 'base64') { return __dv_b64e(Array.prototype.slice.call(b)); }
  if (enc === 'binary' || enc === 'latin1') {
    var s2 = '';
    for (var j = 0; j < b.length; j++) { s2 += String.fromCharCode(b[j]); }
    return s2;
  }
  return __dv_utf8d(Array.prototype.slice.call(b));
}

function __dv_makeBuf(input) {
  var src = [];
  if (input && typeof input.length === 'number') {
    if (input instanceof Uint8Array) { src = input; }
    else if (Array.isArray(input)) { src = input; }
    else { for (var i = 0; i < input.length; i++) { src.push(input[i]); } }
  }
  var b = new Uint8Array(src.length);
  for (var k = 0; k < src.length; k++) { b[k] = src[k] & 0xff; }
  b.__isBuf = true;
  b.toString = function (enc) { return __dv_bufToString(b, enc); };
  b.toJSON = function () { return { type: 'Buffer', data: Array.prototype.slice.call(b) }; };
  return b;
}

function __dv_toBytes(x) {
  if (x === null || x === undefined) return [];
  if (typeof x === 'string') return __dv_utf8e(x);
  if (x instanceof Uint8Array) return Array.prototype.slice.call(x);
  if (Array.isArray(x)) return x;
  if (x instanceof ArrayBuffer) return Array.prototype.slice.call(new Uint8Array(x));
  if (x && x.type === 'Buffer' && Array.isArray(x.data)) return x.data;
  if (x && typeof x.length === 'number') return Array.prototype.slice.call(x);
  return [];
}

function __dv_bufferFrom(value, enc) {
  if (typeof value === 'string') {
    enc = (enc || 'utf8').toLowerCase();
    if (enc === 'base64') return __dv_makeBuf(__dv_b64d(value));
    if (enc === 'hex') {
      var arr = [];
      for (var i = 0; i < value.length; i += 2) { arr.push(parseInt(value.substr(i, 2), 16) || 0); }
      return __dv_makeBuf(arr);
    }
    if (enc === 'binary' || enc === 'latin1') {
      var a2 = [];
      for (var j = 0; j < value.length; j++) { a2.push(value.charCodeAt(j) & 0xff); }
      return __dv_makeBuf(a2);
    }
    return __dv_makeBuf(__dv_utf8e(value));
  }
  if (typeof value === 'number') {
    return __dv_makeBuf(new Array(value).fill(0));
  }
  return __dv_makeBuf(__dv_toBytes(value));
}

function Buffer(arg, enc) { return __dv_bufferFrom(arg, enc); }
Buffer.from = __dv_bufferFrom;
Buffer.alloc = function (n) { return __dv_makeBuf(new Array(n | 0).fill(0)); };
Buffer.isBuffer = function (x) { return !!(x && x.__isBuf); };
Buffer.concat = function (list) {
  var total = 0, i;
  for (i = 0; i < list.length; i++) { total += list[i].length; }
  var out = new Uint8Array(total), offset = 0;
  for (i = 0; i < list.length; i++) { out.set(list[i], offset); offset += list[i].length; }
  return __dv_makeBuf(out);
};
globalThis.Buffer = Buffer;

globalThis.setTimeout = function (fn, ms) {
  var id = __dv_taskSeq++;
  __dv_tasks[id] = fn;
  __dv_schedule(id, ms || 0);
  return id;
};
globalThis.clearTimeout = function (id) { delete __dv_tasks[id]; };
globalThis.setInterval = function (fn, ms) { return globalThis.setTimeout(fn, ms || 1000); };
globalThis.clearInterval = function (id) { delete __dv_tasks[id]; };
function __dv_fire(id) {
  var fn = __dv_tasks[id];
  if (fn) {
    delete __dv_tasks[id];
    try { fn(); } catch (e) { __dv_log('timer error: ' + e); }
  }
}
globalThis.__dv_fire = __dv_fire;

globalThis.TextEncoder = function () {};
globalThis.TextEncoder.prototype.encode = function (s) { return __dv_makeBuf(__dv_utf8e(String(s))); };
globalThis.TextDecoder = function () {};
globalThis.TextDecoder.prototype.decode = function (b) { return __dv_utf8d(__dv_toBytes(b)); };

// console 必须完整：真实音源脚本常用 group/table/time 等，缺一个就会抛异常导致解析失败
(function () {
  function joinArgs(args) {
    var out = [];
    for (var i = 0; i < args.length; i++) {
      var v = args[i];
      if (v === null || v === undefined) { out.push(String(v)); continue; }
      if (typeof v === 'object') {
        try { out.push(JSON.stringify(v)); } catch (e) { out.push('[object]'); }
      } else { out.push(String(v)); }
    }
    return out.join(' ');
  }
  function printer(prefix) {
    return function () {
      try { __dv_log(prefix + joinArgs(arguments)); } catch (e) {}
    };
  }
  var noop = function () {};
  globalThis.console = {
    log: printer(''),
    info: printer(''),
    debug: printer(''),
    warn: printer('[warn] '),
    error: printer('[error] '),
    trace: printer('[trace] '),
    dir: printer(''),
    table: printer(''),
    group: noop,
    groupCollapsed: noop,
    groupEnd: noop,
    time: noop,
    timeEnd: noop,
    timeLog: noop,
    count: noop,
    countReset: noop,
    assert: noop,
    clear: noop,
    profile: noop,
    profileEnd: noop
  };
})();

globalThis.btoa = function (s) {
  var arr = [];
  for (var i = 0; i < String(s).length; i++) { arr.push(String(s).charCodeAt(i) & 0xff); }
  return __dv_b64e(arr);
};
globalThis.atob = function (s) {
  var bytes = __dv_b64d(String(s));
  var out = '';
  for (var i = 0; i < bytes.length; i++) { out += String.fromCharCode(bytes[i]); }
  return out;
};
globalThis.global = globalThis;

function __dv_crypto_aes_impl(buffer, mode, key, iv, encrypt) {
  var m = String(mode || 'aes-128-cbc').toLowerCase();
  var kb = (typeof key === 'string') ? __dv_utf8e(key) : __dv_toBytes(key);
  var ib = (iv === null || iv === undefined) ? [] : ((typeof iv === 'string') ? __dv_utf8e(iv) : __dv_toBytes(iv));
  var out = __dv_crypto_aes(__dv_toBytes(buffer), m, JSON.stringify(kb), JSON.stringify(ib), !!encrypt);
  return __dv_makeBuf(out || []);
}

var lx = {
  EVENT_NAMES: { request: 'request', inited: 'inited', updateAlert: 'updateAlert' },
  env: 'desktop',
  version: '2.0.0',
  currentScriptInfo: { name: __dvScriptName || 'custom-source', description: '', version: '', author: '', homepage: '', rawScript: '' },
  on: function (event, handler) { __dv_handlers[event] = handler; },
  send: function (event, data) {
    if (event === 'inited') {
      try { __dv_inited(JSON.stringify(data || {})); } catch (e) { __dv_log('inited error: ' + e); }
    }
  },
  request: function (url, options, callback) {
    var opts = options || {};
    if (typeof options === 'function') { callback = options; opts = {}; }
    try {
      __dv_request(String(url), JSON.stringify(opts), function (errMsg, respJSON) {
        if (errMsg !== null && errMsg !== undefined && errMsg !== '') {
          if (callback) callback(new Error(String(errMsg)), null);
          return;
        }
        var obj = JSON.parse(respJSON);
        if (obj.binary && obj.bodyB64) { obj.body = __dv_makeBuf(__dv_b64d(obj.bodyB64)); }
        if (callback) callback(null, obj);
      });
    } catch (e) {
      if (callback) callback(e, null);
    }
  },
  utils: {
    crypto: {
      md5: function (input) { return __dv_crypto_md5(input); },
      randomBytes: function (n) { return __dv_makeBuf(__dv_crypto_random(n || 16)); },
      aesEncrypt: function (buffer, mode, key, iv) { return __dv_crypto_aes_impl(buffer, mode, key, iv, true); },
      aesDecrypt: function (buffer, mode, key, iv) { return __dv_crypto_aes_impl(buffer, mode, key, iv, false); },
      rsaEncrypt: function (buffer, key) {
        var out = __dv_crypto_rsa(__dv_toBytes(buffer), String(key));
        if (!out || out.length === 0) { throw new Error('RSA 加密失败'); }
        return __dv_makeBuf(out);
      }
    },
    buffer: {
      from: __dv_bufferFrom,
      bufToString: function (buf, format) { return __dv_bufToString(buf, format); }
    },
    zlib: {
      inflate: function (buffer) {
        return new Promise(function (resolve, reject) {
          var out = __dv_inflate(__dv_toBytes(buffer));
          if (!out || out.length === 0) { reject(new Error('解压失败')); return; }
          resolve(__dv_makeBuf(out));
        });
      },
      deflate: function () { return Promise.reject(new Error('未实现 deflate')); }
    }
  }
};
globalThis.lx = lx;
globalThis.window = globalThis;

function __dv_invoke(__id, __action, __source, __infoJSON) {
  var handler = __dv_handlers && __dv_handlers['request'];
  if (!handler) { __dv_finish(__id, false, '脚本未注册 request 处理器'); return; }
  var ret;
  try {
    ret = handler({ source: __source, action: __action, info: JSON.parse(__infoJSON) });
  } catch (e) {
    __dv_finish(__id, false, String((e && e.message) || e));
    return;
  }
  Promise.resolve(ret).then(function (res) {
    try {
      __dv_finish(__id, true, JSON.stringify(res === undefined ? null : res));
    } catch (e) {
      __dv_finish(__id, false, '结果序列化失败: ' + e);
    }
  }, function (err) {
    __dv_finish(__id, false, String((err && err.message) || err));
  });
}
globalThis.__dv_invoke = __dv_invoke;
"""#
}
