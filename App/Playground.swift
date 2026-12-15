import SwiftUI

struct Playground: View {
    @Environment(Gateway.self) private var g
    @Environment(\.dismiss) private var dismiss
    @State private var selected = ""
    @State private var prompt = ""
    @State private var output = ""
    @State private var failed = false
    @State private var task: Task<Void,Never>?
    @FocusState private var focus: Bool
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("模型",selection:$selected) {
                        ForEach(g.models,id:\.self){m in Text(verbatim:m).tag(m)}
                    }
                    TextField("给模型发一条消息",text:$prompt,axis:.vertical).lineLimit(3...10).focused($focus)
                } footer:{Text("通过本机网关发送单轮消息。请求会使用你的服务商额度。")}
                Section {
                    Button {
                        if let current=task {current.cancel()} else {
                            focus = false
                            task = Task {await send()}
                        }
                    } label: {
                        Label(task == nil ? "发送" : "停止",systemImage:task == nil ? "arrow.up.circle.fill" : "stop.circle").frame(maxWidth:.infinity)
                    }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .disabled(task == nil && (selected.isEmpty || prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if task != nil && output.isEmpty {ProgressView("等待回复…")}
                if !output.isEmpty {
                    Section(failed ? "提示":"回复") { Text(verbatim:output).textSelection(.enabled) }
                }
            }
            .navigationTitle("试用模型").navigationBarTitleDisplayMode(.inline)
            .toolbar {Button("完成"){dismiss()}}
            .onAppear {selected = g.models.first ?? ""}
            .onDisappear {task?.cancel()}
        }
    }
    private func send() async {
        output = ""; failed = false
        defer {task = nil}
        do {
            let key = try await g.access()
            var req = URLRequest(url:URL(string:g.address+"/chat/completions")!,timeoutInterval:120)
            req.httpMethod = "POST"
            req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:["model":selected,"stream":true,"messages":[["role":"user","content":prompt]]] as [String:Any])
            let cfg=URLSessionConfiguration.ephemeral
            cfg.urlCache = nil
            let session = URLSession(configuration:cfg)
            defer {session.invalidateAndCancel()}
            let (bytes, response) = try await session.bytes(for:req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code) else {throw Notice("请求失败（HTTP \(code)），请检查密钥、模型与接口类型。")}
            for try await line in bytes.lines {
                try Task.checkCancellation()
                let part=line.hasPrefix("data:") ? String(line.dropFirst(5)).trimmingCharacters(in:.whitespaces) : line
                if part == "[DONE]" {break}
                guard let obj=try? JSONSerialization.jsonObject(with:Data(part.utf8)) as? [String:Any],
                    let choice=(obj["choices"] as? [[String:Any]])?.first,
                    let delta=(choice["delta"] ?? choice["message"]) as? [String:Any],
                    let text=delta["content"] as? String else { continue }
                output += text
            }
            if output.isEmpty {throw Notice("未收到文本回复，请确认模型支持对话。")}
        } catch {
            if !Task.isCancelled {failed = true; output = error.localizedDescription}
        }
        await g.refresh()
    }
}
