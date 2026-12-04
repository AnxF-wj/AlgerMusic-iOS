import Foundation

#if DEBUG
import UIKit

/// 仅 Debug 生效：把关键节点与崩溃信息落到 Documents/diag.log，供 CI 冒烟测试读取
enum Diag {

    private static var dir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func mark(_ tag: String, _ extra: String = "") {
        let line = "\(fmt.string(from: Date())) [\(tag)] \(extra)\n"
        guard let data = line.data(using: .utf8) else { return }
        let url = dir.appendingPathComponent("diag.log")
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func install() {
        mark("APP.LAUNCH")
        NSSetUncaughtExceptionHandler(diagExceptionHandler)
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP] {
            signal(sig, diagSignalHandler)
        }
    }
}

// C 函数指针不接受闭包，必须是顶层函数
private func diagExceptionHandler(_ ex: NSException) {
    let cs = ex.callStackSymbols.prefix(16).joined(separator: " << ")
    Diag.mark("APP.EXCEPTION", "\(ex.name.rawValue) | \(ex.reason ?? "-") | \(cs)")
}

private func diagSignalHandler(_ sig: Int32) {
    Diag.mark("APP.SIGNAL", "sig=\(sig)")
    signal(sig, SIG_DFL)
    raise(sig)
}
#endif
