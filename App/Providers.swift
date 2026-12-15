import Foundation
import SwiftUI

private enum ProviderKind: String, CaseIterable {
    case chat, responses, anthropic, gemini

    var title: String {
        switch self {
        case .chat: return "OpenAI 兼容"
        case .responses: return "OpenAI Responses"
        case .anthropic: return "Anthropic"
        case .gemini: return "Gemini"
        }
    }

    var example: String {
        switch self {
        case .chat, .responses: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    var supportsDiscovery: Bool { self == .chat || self == .responses }

    var addressHint: String {
        switch self {
        case .chat, .responses: return "填写到 /v1，不含具体接口路径。"
        case .anthropic: return "只填到域名，不加 /v1。"
        case .gemini: return "填写到 /v1beta，不加 /models。"
        }
    }

    func validatedURL(_ address: String) -> URL? {
        guard let parts = URLComponents(string: address, encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              (1...65535).contains(parts.port ?? 443),
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        var path = parts.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        switch self {
        case .chat, .responses: guard path.hasSuffix("/v1") else { return nil }
        case .anthropic: guard path.isEmpty else { return nil }
        case .gemini: guard path.hasSuffix("/v1beta") else { return nil }
        }
        return parts.url
    }
}

private func providerPresented<T>(_ value: Binding<T?>) -> Binding<Bool> {
    Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
}

private extension View {
    func providerError(_ message: Binding<String?>) -> some View {
        alert("操作失败", isPresented: providerPresented(message), presenting: message.wrappedValue) { _ in
            Button("好", role: .cancel) {}
        } message: { Text(verbatim: $0) }
    }
}

struct ProvidersView: View {
    @Environment(Gateway.self) private var gateway
    @State private var editor: EditorSheet?
    @State private var removal: Endpoint?
    @State private var pendingID: String?
    @State private var errorMessage: String?

    private struct EditorSheet: Identifiable {
        let id = UUID()
        let item: Endpoint?
    }

    var body: some View {
        NavigationStack {
            List {
                if !gateway.providers.isEmpty {
                    Section {
                        ForEach(gateway.providers) { item in
                            row(item)
                                .swipeActions(allowsFullSwipe: false) {
                                    Button("删除", systemImage: "trash", role: .destructive) { removal = item }
                                }
                        }
                    } header: {
                        Text("已启用 \(gateway.providers.filter { !$0.off }.count) / \(gateway.providers.count)")
                    } footer: {
                        Text("轻点名称编辑，向左轻扫删除。")
                    }
                }
            }
            .disabled(pendingID != nil)
            .overlay {
                if gateway.providers.isEmpty {
                    ContentUnavailableView {
                        Label("尚无服务商", systemImage: "server.rack")
                    } description: {
                        Text("添加服务商，配置可供本机网关使用的模型。")
                    } actions: {
                        Button("添加服务商") { editor = EditorSheet(item: nil) }
                            .buttonStyle(.glassProminent)
                    }
                }
            }
            .navigationTitle("服务商")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加服务商", systemImage: "plus") { editor = EditorSheet(item: nil) }
                        .buttonStyle(.glassProminent)
                        .disabled(pendingID != nil)
                }
            }
            .sheet(item: $editor) { ProviderEditor(item: $0.item) }
            .confirmationDialog("删除服务商？", isPresented: providerPresented($removal),
                                titleVisibility: .visible, presenting: removal) { item in
                Button("删除", role: .destructive) { update(item, removing: true) }
                Button("取消", role: .cancel) {}
            } message: { item in
                Text("删除后，网关将无法再通过“\(item.name)”调用模型。")
            }
            .providerError($errorMessage)
        }
        .tint(.blue)
    }

    private func row(_ item: Endpoint) -> some View {
        HStack(spacing: 12) {
            Button { editor = EditorSheet(item: item) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: item.name).font(.headline)
                    Text("\(ProviderKind(rawValue: item.kind)?.title ?? item.kind) · \(item.models.count) 个模型")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("编辑服务商")
            if pendingID == item.id {
                ProgressView()
            } else {
                Toggle("启用\(item.name)", isOn: Binding(
                    get: { !item.off },
                    set: { if $0 == item.off { update(item, removing: false) } }
                ))
                .labelsHidden()
            }
        }
    }

    private func update(_ item: Endpoint, removing: Bool) {
        guard pendingID == nil else { return }
        pendingID = item.id
        Task {
            defer { pendingID = nil }
            do {
                if removing { try await gateway.remove(item) }
                else { try await gateway.toggle(item) }
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

struct ProviderEditor: View {
    @Environment(Gateway.self) private var gateway
    @Environment(\.dismiss) private var dismiss
    private let item: Endpoint?
    @State private var name: String
    @State private var kind: ProviderKind
    @State private var base: String
    @State private var key = ""
    @State private var modelText: String
    @State private var saving = false
    @State private var fetching = false
    @State private var catalog: ProviderCatalog?
    @State private var errorMessage: String?

    init(item: Endpoint?) {
        self.item = item
        _name = State(initialValue: item?.name ?? "")
        _kind = State(initialValue: ProviderKind(rawValue: item?.kind ?? "") ?? .chat)
        _base = State(initialValue: item?.base ?? "")
        _modelText = State(initialValue: item?.models.joined(separator: "\n") ?? "")
    }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var address: String { base.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var url: URL? { kind.validatedURL(address) }
    private var needsKey: Bool { item == nil || address != item?.base }
    private var token: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validToken: Bool { !token.isEmpty && token.utf8.allSatisfy { (33...126).contains($0) } }
    private var models: [String] {
        var seen = Set<String>()
        return modelText.split(whereSeparator: isModelSeparator).map { String($0) }
            .filter { seen.insert($0).inserted }
    }
    private var canSave: Bool {
        !saving && !fetching && !title.isEmpty && url != nil && !models.isEmpty &&
            (validToken || (!needsKey && token.isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                connectionSection
                keySection
                modelSection
            }
            .disabled(saving || fetching)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(item == nil ? "新增服务商" : "编辑服务商")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }
                        .buttonStyle(.glass).disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if saving { ProgressView() } else { Text("保存") }
                    }
                    .buttonStyle(.glassProminent).disabled(!canSave)
                }
            }
            .sheet(item: $catalog) { result in
                ProviderModelPicker(ids: result.ids, initial: models) {
                    modelText = $0.joined(separator: "\n")
                }
            }
            .task(id: fetching) {
                if fetching { await loadModels() }
            }
            .providerError($errorMessage)
        }
        .interactiveDismissDisabled(saving)
        .tint(.blue)
    }

    private var connectionSection: some View {
        Section {
            if item == nil {
                Menu {
                    Button("OpenAI") { fill("OpenAI", .chat) }
                    Button("DeepSeek") { fill("DeepSeek", .chat, "https://api.deepseek.com/v1") }
                    Button("Anthropic") { fill("Anthropic", .anthropic) }
                    Button("Gemini") { fill("Gemini", .gemini) }
                } label: { Label("快捷填入", systemImage: "wand.and.stars") }
            }
            TextField("服务商名称", text: $name)
            Picker("接口类型", selection: $kind) {
                ForEach(ProviderKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            TextField("基础地址", text: $base, prompt: Text(verbatim: kind.example))
                .keyboardType(.URL)
                .onChange(of: base) { _, _ in key = "" }
        } header: {
            Text("连接")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.addressHint)
                if !address.isEmpty && url == nil {
                    Text("请检查路径并使用 HTTPS 地址，不含用户名、密码、查询参数或片段。")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var keySection: some View {
        Section {
            SecureField(needsKey ? "输入 API 密钥" : "留空保留原密钥", text: $key)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
        } header: {
            Text("API 密钥")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                if item != nil && needsKey && token.isEmpty {
                    Text("基础地址已更改，请重新输入密钥。").foregroundStyle(.orange)
                }
                if !token.isEmpty && !validToken {
                    Text("密钥不能含空格、控制字符或非 ASCII 字符。").foregroundStyle(.red)
                }
                Text("请仅使用你有权使用的密钥。Magpie 将密钥保存在本机应用沙盒的配置文件中，不做云同步。")
            }
        }
    }

    private var modelSection: some View {
        Section {
            TextField("输入模型 ID", text: $modelText, axis: .vertical)
                .lineLimit(2...6)
            if kind.supportsDiscovery {
                Button { fetching = true } label: {
                    if fetching {
                        HStack { ProgressView(); Text("正在获取模型…") }
                    } else {
                        Label("获取模型列表", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(url == nil || !validToken)
            }
        } header: {
            Text("模型")
        } footer: {
            VStack(alignment: .leading, spacing: 3) {
                Text("至少填写一个模型 ID，多个可用逗号、换行或空格分隔。")
                if kind.supportsDiscovery {
                    Text("获取列表只会使用本次输入的密钥，向上述地址的 /models 接口发送请求。")
                }
            }
        }
    }

    private func fill(_ label: String, _ type: ProviderKind, _ endpoint: String? = nil) {
        name = label
        kind = type
        base = endpoint ?? type.example
    }

    private func save() {
        guard canSave else { return }
        let endpoint = Endpoint(id: item?.id ?? "", name: title, kind: kind.rawValue,
                                base: address, models: models, off: item?.off ?? false)
        let suppliedKey = token
        saving = true
        Task {
            defer { saving = false }
            do {
                try await gateway.save(endpoint, key: suppliedKey)
                key = ""
                dismiss()
            } catch { errorMessage = providerMessage(error, hiding: suppliedKey) }
        }
    }

    private func loadModels() async {
        defer { fetching = false }
        guard kind.supportsDiscovery, let url, validToken else { return }
        let suppliedKey = token
        do {
            let result = try await ProviderCatalog.fetch(base: url, key: suppliedKey)
            try Task.checkCancellation()
            catalog = result
        } catch {
            if !Task.isCancelled { errorMessage = providerMessage(error, hiding: suppliedKey) }
        }
    }
}

private func providerMessage(_ error: Error, hiding key: String) -> String {
    let text = error.localizedDescription
    return key.isEmpty ? text : text.replacingOccurrences(of: key, with: "••••")
}

private func isModelSeparator(_ c: Character) -> Bool {
    c.isWhitespace || c == "," || c == "，" || c == "、"
}

private final class ProviderNoRedirect: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                willPerformHTTPRedirection response: HTTPURLResponse,
                                newRequest request: URLRequest,
                                completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct ProviderCatalog: Identifiable {
    let id = UUID()
    let ids: [String]

    private struct Page: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }

    private struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func fetch(base: URL, key: String) async throws -> ProviderCatalog {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: ProviderNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: base.appendingPathComponent("models"))
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw Failure(message: "服务商未返回有效的 HTTP 响应。")
        }
        if (300...399).contains(http.statusCode) {
            throw Failure(message: "已阻止重定向，请核对服务商的基础地址。")
        }
        guard (200...299).contains(http.statusCode) else {
            throw Failure(message: "无法获取模型列表（HTTP \(http.statusCode)）。请检查地址和密钥权限。")
        }
        // 仅使用模型 ID，不显示服务商返回的原始响应或错误正文。
        guard let page = try? JSONDecoder().decode(Page.self, from: data) else {
            throw Failure(message: "模型列表格式不兼容，请手动填写模型 ID。")
        }
        let ids = Set(page.data.map(\.id).filter {
            !$0.isEmpty && !$0.contains(where: isModelSeparator) && !$0.contains(key)
        })
        guard !ids.isEmpty else { throw Failure(message: "未获取到可用模型，请手动填写模型 ID。") }
        return ProviderCatalog(ids: ids.sorted())
    }
}

private struct ProviderModelPicker: View {
    @Environment(\.dismiss) private var dismiss
    private let choices: [String]
    private let apply: ([String]) -> Void
    @State private var selected: Set<String>
    @State private var search = ""

    init(ids: [String], initial: [String], apply: @escaping ([String]) -> Void) {
        let existing = Set(initial)
        choices = initial + ids.filter { !existing.contains($0) }
        _selected = State(initialValue: existing)
        self.apply = apply
    }

    private var filtered: [String] {
        search.isEmpty ? choices : choices.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self, selection: $selected) { id in
                Text(verbatim: id)
            }
            .environment(\.editMode, .constant(.active))
            .searchable(text: $search, prompt: "搜索模型 ID")
            .navigationTitle("选择模型")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", role: .cancel) { dismiss() }.buttonStyle(.glass)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        apply(choices.filter { selected.contains($0) })
                        dismiss()
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(selected.isEmpty)
                }
            }
        }
        .tint(.blue)
    }
}
