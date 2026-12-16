import SwiftUI
import FoundationModels
import Security

enum Narrator {
    static func credentials(_ endpoint:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.orneryd.AegirsOdessy.narrator",
         kSecAttrAccount as String:endpoint]
    }
    static func store(_ key:String, at endpoint:String) throws {
        let query=credentials(endpoint)
        let data=[kSecValueData as String:Data(key.utf8),
                  kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String:Any]
        var status=SecItemUpdate(query as CFDictionary,data as CFDictionary)
        if status==errSecItemNotFound {
            status=SecItemAdd(query.merging(data){_,v in v} as CFDictionary,nil)
        }
        guard status==errSecSuccess else {throw OceanFailure(errorDescription:"Could not save the API key.")}
    }
    static func endpoint(_ value:String) -> URL? {
        guard let url=URL(string:value),url.scheme=="https",url.host != nil,url.user==nil,
              url.password==nil,url.query==nil,url.fragment==nil else {return nil}
        return url
    }
    static func respond(to prompt:String) async throws -> String {
        let prefs=UserDefaults.standard
        if !prefs.bool(forKey:"remote") {
            guard SystemLanguageModel.default.isAvailable else {
                throw OceanFailure(errorDescription:"Apple Intelligence is unavailable on this device.")
            }
            return try await LanguageModelSession().respond(to:prompt).content
        }
        let base=prefs.string(forKey:"endpoint") ?? ""
        guard let url=endpoint(base),let model=prefs.string(forKey:"model"),!model.isEmpty else {
            throw OceanFailure(errorDescription:"Set an HTTPS base URL and model name.")
        }
        var query=credentials(base)
        query[kSecReturnData as String]=true
        var result:CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result)==errSecSuccess,
              let data=result as? Data,let key=String(data:data,encoding:.utf8) else {
            throw OceanFailure(errorDescription:"Save an API key for this endpoint.")
        }
        var request=URLRequest(url:url.appending(path:"chat/completions"),timeoutInterval:45)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        request.httpBody=try JSONSerialization.data(withJSONObject:["model":model,"messages":[["role":"user","content":prompt]]])
        let (bytes,reply)=try await URLSession.shared.data(for:request)
        guard let http=reply as? HTTPURLResponse,(200...299).contains(http.statusCode),
              let json=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              let choices=json["choices"] as? [[String:Any]],let message=choices.first?["message"] as? [String:Any],
              let text=message["content"] as? String else {
            throw OceanFailure(errorDescription:"The narrator did not return a message.")
        }
        return text
    }
}

struct NarratorSettings:View {
    @AppStorage("remote") var remote=false
    @AppStorage("endpoint") var endpoint="https://api.openai.com/v1"
    @AppStorage("model") var model=""
    @State private var key=""
    @State private var status=""
    var body:some View {
        Picker("Narrator",selection:$remote) {
            Text("On device").tag(false)
            Text("OpenAI compatible").tag(true)
        }.pickerStyle(.segmented)
        if remote {
            VStack(alignment:.leading) {
                TextField("HTTPS base URL including /v1",text:$endpoint).keyboardType(.URL)
                TextField("Model name",text:$model)
                SecureField("API key",text:$key)
                Button("Save key in Keychain") {
                    do {
                        try Narrator.store(key,at:endpoint)
                        UserDefaults.standard.set(endpoint,forKey:"endpoint")
                        key="";status="Key saved for this endpoint."
                    } catch {status=error.localizedDescription}
                }.disabled(key.isEmpty || Narrator.endpoint(endpoint)==nil)
                Text(status).font(.caption)
            }.textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            .onChange(of:endpoint){_,_ in status=""}
        } else {
            Text("Requires Apple Intelligence on this iPhone.").font(.footnote)
        }
    }
}
