import SwiftUI

struct Preferences: View {
    @Environment(Gateway.self) var g
    @State private var guide = false
    @State private var editing = false
    @State private var value = ""
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("监听地址",value:"127.0.0.1")
                    Button {value = String(g.port);editing = true} label: {
                        HStack {Text("端口").foregroundStyle(.primary); Spacer(); Text(String(g.port)); Image(systemName:"chevron.right").font(.caption)}
                    }
                    Button("重置本机密钥",systemImage:"arrow.triangle.2.circlepath"){confirm = true}
                } header: { Text("本机网关") } footer: {
                    Text("重开 App 会恢复上次的启停状态。仅接受这台设备上携带本机密钥的请求。切换端口或停止网关会中断正在进行的请求。")
                }
                Section {
                    Button("接入指南",systemImage:"book"){guide = true}
                    NavigationLink {
                        ScrollView {
                            Text(verbatim:licenseText).font(.system(.footnote,design:.monospaced)).padding().textSelection(.enabled)
                        }.navigationTitle("开源许可").navigationBarTitleDisplayMode(.inline)
                    } label: {Label("开源许可",systemImage:"doc.text")}
                    Link(destination:URL(string:"https://github.com/Louisvuittonty/magpie-ios")!) {Label("项目源码",systemImage:"chevron.left.forwardslash.chevron.right")}
                } header:{Text("帮助")}
                Section {
                    LabeledContent("Magpie iOS",value:"1.0.0")
                    LabeledContent("网关核心",value:"v0.1.6530")
                } footer:{Text("基于 yetone/magpie 的非官方移植。API 密钥存放在本机应用沙盒的配置文件中。推理请求会发送至你配置的服务商。")}
            }.navigationTitle("设置")
            .sheet(isPresented:$guide){Guide()}
            .alert("网关端口",isPresented:$editing) {
                TextField("1024–65535",text:$value).keyboardType(.numberPad)
                Button("取消",role:.cancel){}
                Button("保存") {if let n=Int(value){Task {await g.changePort(n)}}}.disabled(!(1024...65535).contains(Int(value) ?? 0))
            }
            .confirmationDialog("旧密钥将立即失效，需要重新配置已连接的客户端。",isPresented:$confirm,titleVisibility:.visible){
                Button("重置密钥", role:.destructive){Task{await g.rotate()}}
            }
        }
    }
    var licenseText: String {
        guard let u=Bundle.main.url(forResource:"Licenses",withExtension:"txt") else {return "MIT · yetone/magpie"}
        return (try? String(contentsOf:u,encoding:.utf8)) ?? "MIT · yetone/magpie"
    }
}

struct Guide: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("1  添加服务商") {Text("在「服务商」点 +，用快捷填入选择接口，输入自己的 API 密钥与模型 ID。OpenAI 兼容接口也可尝试获取模型列表。")}
                Section("2  在本机验证") {Text("回首页启动网关，在「试用模型」中发送一条消息。模型运行在服务商侧，调用可能产生费用。")}
                Section("3  连接其他客户端") {Text("在支持自定义 OpenAI 接口的客户端中，依次粘贴首页的 Base URL、本机密钥和模型 ID。每次复制后请在 2 分钟内粘贴。不要把上游密钥当成本机密钥。")}
                Section("使用限制") {Text("本机网关只在 iOS 允许运行时可用，不会在后台永久驻留。不能导入电脑端登录状态，不运行桌面插件，也不开放局域网。")}
            }.navigationTitle("接入指南").toolbar {Button("完成"){dismiss()}}
        }.presentationDetents([.large])
    }
}
