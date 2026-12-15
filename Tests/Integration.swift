import Foundation
import SwiftUI

#if targetEnvironment(simulator)
@MainActor func simulatorRun(_ g:Gateway, tab:Binding<Int>) async {
    guard ProcessInfo.processInfo.arguments.contains("-verify") else {return}
    func flag(_ label:String) {
        try? label.write(to:URL.documentsDirectory.appending(path:"stage"),atomically:true,encoding:.utf8)
    }
    do {
        guard g.running else {throw Notice(g.problem ?? "start")}
        flag("boot")
        try await Task.sleep(for:.seconds(5))
        let v = Endpoint(id:"", name:"Local Lab",kind:"chat",base:"http://127.0.0.1:8099/v1",models:["magpie-mini"],off:false)
        try await g.save(v,key:"test-fixture")
        guard let p=g.providers.first else {throw Notice("add")}
        try await g.toggle(p)
        guard g.providers.first?.off == true else {throw Notice("off")}
        try await g.toggle(p)
        await g.switchPower(false)
        guard !g.running else {throw Notice("stop")}
        await g.switchPower(true)
        guard g.running else {throw Notice("restart")}
        flag("online")
        let local = try await g.access()
        func ask(_ suffix:String, _ authorized:Bool, _ model:String? = nil) async throws -> (Data,Int) {
            var req = URLRequest(url:URL(string:g.address+suffix)!,timeoutInterval:15)
            if authorized {req.setValue("Bearer "+local,forHTTPHeaderField:"Authorization")}
            if let model {
                req.httpMethod="POST"
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
                req.httpBody=try JSONSerialization.data(withJSONObject:["model":model,"messages":[["role":"user","content":"Hello"]]] as [String:Any])
            }
            let (body,res)=try await URLSession.shared.data(for:req)
            return (body,(res as? HTTPURLResponse)?.statusCode ?? 0)
        }
        guard try await ask("/models",false).1 == 401 else {throw Notice("access")}
        guard try await ask("/magpie/usage",true).1 == 404 else {throw Notice("surface")}
        let (list,status)=try await ask("/models",true)
        guard status == 200, let data=try JSONSerialization.jsonObject(with:list) as? [String:Any], let entries=data["data"] as? [[String:Any]], let model=entries.compactMap({$0["id"] as? String}).first(where:{$0.contains("magpie-mini")}) else {throw Notice("model list \(status)")}
        let (answer,http)=try await ask("/chat/completions",true,model)
        guard http == 200, String(decoding:answer,as:UTF8.self).contains("Fixture OK") else {throw Notice("chat \(http)")}
        try await Task.sleep(for:.seconds(1))
        await g.refresh()
        guard !g.models.isEmpty else {throw Notice("models")}
        flag("configured")
        try await Task.sleep(for:.seconds(5))
        tab.wrappedValue=1
        flag("providers")
        try await Task.sleep(for:.seconds(5))
        tab.wrappedValue=2
        flag("usage")
        try await Task.sleep(for:.seconds(5))
        tab.wrappedValue=3
        flag("preferences")
        try await Task.sleep(for:.seconds(5))
        try await g.remove(p)
        guard g.providers.isEmpty else {throw Notice("remove")}
        await g.rotate()
        flag("done")
    } catch {flag("failed: \(error.localizedDescription)")}
}
#endif
