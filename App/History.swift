import SwiftUI
import Charts

struct History: View {
    @Environment(Gateway.self) var g
    var body: some View {
        @Bindable var state = g
        NavigationStack {
            List {
                Picker("统计范围", selection:$state.period) {
                    Text("今天").tag("today")
                    Text("近 7 天").tag("7d")
                    Text("近 30 天").tag("30d")
                }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Section {
                    VStack(alignment:.leading,spacing:18) {
                        HStack(alignment:.firstTextBaseline) {
                            Text(g.usage.calls.formatted()).font(.system(size:38,weight:.bold,design:.rounded))
                            Text("次请求").foregroundStyle(.secondary)
                            Spacer()
                            Text("失败 \(g.usage.errors)").foregroundStyle(g.usage.errors == 0 ? Color.secondary : .orange).font(.subheadline)
                        }
                        if g.usage.calls > 0 {
                            Chart(Array(g.usage.bars.indices),id:\.self) { i in
                                BarMark(x:.value("时段",i),y:.value("请求数",g.usage.bars[i]))
                                    .foregroundStyle(.blue.gradient).cornerRadius(5)
                            }.chartXAxis(.hidden).frame(height:140)
                            Text(g.period == "today" ? "今日每小时请求 · 从左至右" : "每天的请求 · 最右为今天").font(.caption).foregroundStyle(.secondary)
                        }
                        Divider()
                        HStack {
                            metric("输入 Token",g.usage.input,"arrow.down.left",.blue)
                            metric("输出 Token",g.usage.output,"arrow.up.right",.teal)
                        }
                    }.padding(.vertical,6)
                }
                Section {
                    if g.recent.isEmpty {
                        ContentUnavailableView("尚无调用",systemImage:"waveform.path.ecg",description:Text("使用首页的「试用模型」发送第一条请求。"))
                    }
                    ForEach(g.recent) { c in
                        HStack {
                            VStack(alignment:.leading,spacing:5) {
                                Text(verbatim:c.model.isEmpty ? "未知模型" : c.model).lineLimit(1).truncationMode(.middle)
                                Text("\(Date(timeIntervalSince1970:Double(c.date)),style:.time) · \(c.ms) ms · \(c.input+c.output) Token").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(String(c.status)).font(.system(.footnote,design:.monospaced).bold())
                                .foregroundStyle((200..<300).contains(c.status) ? Color.green : .orange)
                        }
                    }
                } header: {Text("本次运行 · 最近请求")} footer: {Text("下方明细仅显示本次运行的最近记录，与上面的时间筛选无关。不显示对话正文。")}
            }.navigationTitle("用量").refreshable{await g.refresh()}
            .task(id:g.period) {await g.refresh()}
        }
    }
    private func metric(_ label:String,_ number:Int,_ icon:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Label(label,systemImage:icon).font(.caption).foregroundStyle(color)
            Text(number.formatted()).font(.system(.title3,design:.rounded).bold())
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
