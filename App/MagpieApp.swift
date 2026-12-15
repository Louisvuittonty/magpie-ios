import SwiftUI

@main
struct MagpieApp: App {
    @State private var gateway = Gateway()
    var body: some Scene {
        WindowGroup { Root().environment(gateway) }
    }
}

struct Root: View {
    @Environment(Gateway.self) var g
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    var body: some View {
        TabView(selection:$tab) {
            Tab("网关", systemImage:"antenna.radiowaves.left.and.right", value:0) { Home() }
            Tab("服务商", systemImage:"server.rack", value:1) { ProvidersView() }
            Tab("用量", systemImage:"chart.bar.xaxis", value:2) { History() }
            Tab("设置", systemImage:"gearshape", value:3) { Preferences() }
        }
        .tabBarMinimizeBehavior(.never)
        .overlay(alignment:.top) {
            if let toast = g.toast {
                Text(toast).font(.subheadline.bold()).padding(.horizontal,16).padding(.vertical,10)
                    .glassEffect().transition(.move(edge:.top).combined(with:.opacity)).allowsHitTesting(false)
            }
        }
        .alert("Magpie",isPresented:Binding(get:{g.problem != nil},set:{ if !$0 {g.problem = nil} })) {
            Button("好",role:.cancel){}
        } message: { Text(g.problem ?? "") }
        .task {
            await g.boot()
            #if targetEnvironment(simulator)
            await simulatorRun(g, tab:$tab)
            #endif
        }
        .task(id:phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(6))} catch {return}
                if g.running && !g.busy && tab != 3 {await g.refresh()}
            }
        }
    }
}

struct Home: View {
    @Environment(Gateway.self) var g
    @Environment(\.colorScheme) private var scheme
    @State private var add = false
    @State private var showHelp = false
    @State private var console = false
    @State private var catalog = false
    var body: some View {
        NavigationStack {
            ZStack {
                ZStack {
                    Color(uiColor:.systemGroupedBackground)
                    LinearGradient(colors:[.cyan.opacity(0.20),.blue.opacity(0.08),.clear], startPoint:.top, endPoint:.center)
                }.ignoresSafeArea()
                ScrollView {
                    VStack(alignment:.leading,spacing:20) {
                        masthead
                        if g.ready && g.enabled == 0 {
                            Button {
                                if g.providers.isEmpty { add = true } else { catalog = true }
                            } label: {
                                HStack(spacing:12) {
                                    Image(systemName:g.providers.isEmpty ? "plus.circle.fill":"power.circle.fill").font(.title).foregroundStyle(.blue)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(g.providers.isEmpty ? "添加第一个服务商" : "服务商已停用").font(.headline)
                                        Text(g.providers.isEmpty ? "填入 API 密钥，接入你的模型" : "前往「服务商」打开开关").font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.caption.bold())
                                }.padding(17).contentShape(Rectangle())
                            }.buttonStyle(.plain).background(.background,in:.rect(cornerRadius:24))
                        }
                        connection
                        if !g.models.isEmpty {
                            HStack {
                                Text("可用模型").font(.title3.bold())
                                Spacer()
                                Button("全部 \(g.models.count)",systemImage:"chevron.right") {catalog = true}
                                    .labelStyle(.titleAndIcon).font(.footnote.bold())
                            }.padding(.horizontal,4)
                            VStack(alignment:.leading,spacing:14) {
                                ForEach(g.models.prefix(3),id:\.self) { model in
                                    Button {g.copy(model,label:"模型 ID")} label: {
                                        HStack {Image(systemName:"cpu").foregroundStyle(.blue); Text(verbatim:model).lineLimit(1).truncationMode(.middle); Spacer(); Image(systemName:"doc.on.doc").foregroundStyle(.secondary)}
                                    }.buttonStyle(.plain)
                                }
                            }.font(.subheadline).padding(18).background(.background,in:.rect(cornerRadius:24))
                        }
                        Text("仅限本机访问。切换到其他 App 或锁屏后，iOS 可能暂停网关。")
                            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal,5)
                    }.frame(maxWidth:620).padding(.horizontal,18).padding(.vertical,10).frame(maxWidth:.infinity)
                }.refreshable { await g.refresh() }
            }
            .navigationTitle("Magpie")
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) { Button("使用说明", systemImage:"questionmark") {showHelp = true} }
            }
            .sheet(isPresented:$showHelp) { Guide() }
            .sheet(isPresented:$add) { ProviderEditor(item:nil) }
            .sheet(isPresented:$catalog) { if g.models.isEmpty {ProvidersView()} else {ModelList()} }
            .sheet(isPresented:$console) { Playground() }
        }
    }
    private var masthead: some View {
        VStack(alignment:.leading,spacing:22) {
            HStack {
                VStack(alignment:.leading, spacing:8) {
                    HStack(spacing:7) {
                        Circle().fill(g.running ? Color.mint : Color.gray).frame(width:9,height:9)
                        Text("本机网关").font(.subheadline.bold()).opacity(0.92)
                    }
                    Text(!g.ready && g.busy ? "正在启动" : g.running ? "运行中" : "已停止").font(.largeTitle.bold())
                    Text("\(g.enabled) 个服务商 · \(g.models.count) 个模型").font(.subheadline).opacity(0.86)
                }
                Spacer(minLength:0)
            }
            GlassEffectContainer(spacing:12) {
                HStack(spacing:12) {
                    Button { Task { await g.switchPower(!g.running) } } label: {
                        Label(g.running ? "停止" : "启动",systemImage:"power").frame(maxWidth:.infinity).padding(.vertical,5)
                    }.buttonStyle(.glass).disabled(g.busy)
                    Button {console = true} label: {
                        Label("试用模型",systemImage:"bubble.left.and.text.bubble.right").frame(maxWidth:.infinity).padding(.vertical,5)
                    }.buttonStyle(.glass).disabled(!g.running || g.models.isEmpty)
                }.font(.subheadline.bold()).buttonBorderShape(.capsule)
            }
        }
        .padding(21).foregroundStyle(.white)
        .background(alignment:.topTrailing) {
            Image("Bird").resizable().scaledToFit().frame(width:160,height:160).offset(x:5,y:-4).accessibilityHidden(true)
        }
        .background {
            ZStack {
                LinearGradient(colors:[Color(red:0.045,green:0.11,blue:0.31),Color(red:0.09,green:0.30,blue:0.75)], startPoint:.topLeading, endPoint:.bottomTrailing)
                RadialGradient(colors:[Color.cyan.opacity(0.8),.clear],center:UnitPoint(x:0.91,y:0.22),startRadius:6,endRadius:185)
            }.saturation(g.running ? 1 : 0.22)
        }.clipShape(.rect(cornerRadius:32)).environment(\.colorScheme,.dark)
    }
    private var connection: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("客户端连接").font(.title3.bold()).padding(.leading,4)
            VStack(spacing:14) {
                copyRow("Base URL",g.address,icon:"link") { g.copy(g.address,label:"地址") }
                Divider()
                copyRow("本机密钥","mp-••••••••••••",icon:"key") { Task {await g.copyKey()} }
            }.padding(18).background(.background,in:.rect(cornerRadius:24))
        }
    }
    private func copyRow(_ title:String,_ value:String,icon:String,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:13) {
                Image(systemName:icon).foregroundStyle(.blue).frame(width:23)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim:value).font(.system(.subheadline,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.62)
                }
                Spacer(minLength:0)
                Image(systemName:"doc.on.doc").foregroundStyle(.blue)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("轻点复制")
    }
}

struct ModelList: View {
    @Environment(Gateway.self) private var g
    @Environment(\.dismiss) var dismiss
    @State private var query = ""
    var body: some View {
        NavigationStack {
            List(g.models.filter{query.isEmpty || $0.localizedCaseInsensitiveContains(query)},id:\.self) { id in
                Button {g.copy(id,label:"模型 ID"); dismiss()} label: {
                    HStack {Text(verbatim:id); Spacer(); Image(systemName:"doc.on.doc")}
                }
            }.navigationTitle("复制模型 ID").searchable(text:$query,prompt:"搜索模型")
            .toolbar {Button("关闭"){dismiss()}}
        }
    }
}
