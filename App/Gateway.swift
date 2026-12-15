import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct Endpoint: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var kind: String
    var base: String
    var models: [String]
    var off: Bool
}
struct RequestLog: Decodable, Identifiable {
    let id: UInt64
    let date, status, ms, input, output: Int
    let model, source: String
}
struct Totals: Decodable {
    var calls = 0, errors = 0, input = 0, output = 0
    var bars: [Int] = []
}
struct Notice: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
private struct Message: Encodable {
    let op, dir, period: String
    let port: Int
    let item: Endpoint?
    let key: String?
}
private struct Reply: Decodable {
    let error: String?
    let running: Bool?
    let port, started: Int?
    let key: String?
    let models: [String]?
    let providers: [Endpoint]?
    let calls: [RequestLog]?
    let usage: Totals?
}
private actor Kernel {
    private var folder: URL?
    func call(_ op: String, _ period: String, _ port: Int, _ item: Endpoint? = nil, _ key: String? = nil) throws -> Reply {
        if folder == nil {
            var url = URL.applicationSupportDirectory.appending(path: "Magpie", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var opts = URLResourceValues()
            opts.isExcludedFromBackup = true
            try url.setResourceValues(opts)
            folder = url
        }
        let m = Message(op: op, dir: folder!.path, period: period, port: port, item: item, key: key)
        var request = String(decoding: try JSONEncoder().encode(m), as: UTF8.self).utf8CString
        return try request.withUnsafeMutableBufferPointer { buf in
            let result = MPRequest(buf.baseAddress!)
            defer { free(result) }
            let data = Data(bytes:result, count:strlen(result))
            let reply = try JSONDecoder().decode(Reply.self, from:data)
            if let error = reply.error { throw Notice(error) }
            return reply
        }
    }
}

@MainActor @Observable final class Gateway {
    private let kernel = Kernel()
    var running = false
    var busy = false
    var ready = false
    var providers: [Endpoint] = []
    var models: [String] = []
    var recent: [RequestLog] = []
    var usage = Totals()
    var started: Date?
    var period = "today"
    var port = UserDefaults.standard.integer(forKey:"port").nonzero ?? 3425
    var problem: String?
    var toast: String?
    var address: String { "http://127.0.0.1:\(port)/v1" }
    var enabled: Int { providers.filter { !$0.off }.count }
    @ObservationIgnored private var dismissToast: Task<Void, Never>?
    func notify(_ text: String) {
        dismissToast?.cancel()
        withAnimation { toast = text }
        dismissToast = Task {
            try? await Task.sleep(for:.seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation { toast = nil }
        }
    }
    func copy(_ text: String, label: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options:[.localOnly:true, .expirationDate: Date().addingTimeInterval(120)])
        notify("已复制\(label) · 2 分钟有效")
    }
    func access() async throws -> String {
        guard let s = try await kernel.call("access",period,port).key else { throw Notice("无法读取本机密钥") }
        return s
    }
    func copyKey() async {
        do { copy(try await access(), label:"本机密钥") } catch {problem = error.localizedDescription}
    }
    private func apply(_ r: Reply, for window: String) {
        guard let online = r.running else { return }
        running = online
        if let n = r.port, online { port = n }
        if let ts = r.started, online { started = Date(timeIntervalSince1970: Double(ts)) } else { started = nil }
        providers = r.providers ?? []
        models = r.models ?? []
        recent = r.calls ?? []
        if period == window { usage = r.usage ?? Totals() }
        ready = true
    }
    private func dispatch(_ op: String, _ item: Endpoint? = nil, _ key: String? = nil, on desired: Int? = nil) async throws {
        let window = period
        let response = try await kernel.call(op,window,desired ?? port,item,key)
        apply(response,for:window)
    }
    func save(_ item: Endpoint, key: String) async throws { try await dispatch("save",item,key) }
    func toggle(_ item: Endpoint) async throws { try await dispatch("toggle",item) }
    func remove(_ item: Endpoint) async throws { try await dispatch("delete",item) }
    func refresh() async {
        do { try await dispatch("status") } catch { if !ready { problem = error.localizedDescription } }
    }
    func switchPower(_ on: Bool, port desired: Int? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await dispatch(on ? "start" : "stop",on:desired)
            UserDefaults.standard.set(running, forKey:"autoStart")
            if running { UserDefaults.standard.set(port,forKey:"port") }
        } catch {
            problem = error.localizedDescription
            await refresh()
        }
    }
    func changePort(_ desired: Int) async {
        if running { await switchPower(true,port:desired) }
        else { port = desired; UserDefaults.standard.set(port,forKey:"port") }
    }
    func rotate() async {
        do { try await dispatch("rotate"); notify("本机密钥已重置") } catch { problem = error.localizedDescription }
    }
    func boot() async {
        guard !ready, !busy else { return }
        if UserDefaults.standard.object(forKey:"autoStart") as? Bool ?? true { await switchPower(true) }
        else { await refresh() }
    }
}
private extension Int { var nonzero: Int? { self == 0 ? nil : self } }
