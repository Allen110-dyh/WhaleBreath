import Combine
import Foundation

@MainActor final class SpeechCredentials: ObservableObject {
    @Published private(set) var dedicatedOpenAI: Bool?
    @Published private(set) var dedicatedAzure: Bool?
    private var azureVersion=0
    private var azureKey:String?
    private let chatConfigured: () -> Bool
    private let chatGeneration: () -> Int
    private let chatVault: AssistantSecrets
    private let speechVault: (SpeechProvider) -> AssistantSecrets
    private var version = 0
    private var cached: (value:String, chatGeneration:Int?)?

    init(chatConfigured:@escaping () -> Bool, chatGeneration:@escaping () -> Int = {0},
         chatVault:AssistantSecrets = WhaleKeychain(),
         speechVault:@escaping (SpeechProvider) -> AssistantSecrets = {
             WhaleKeychain(service:"org.whalebreath.desktop.speech."+$0.rawValue,label:$0.title+" 语音")
         }) {
        self.chatConfigured=chatConfigured
        self.chatGeneration=chatGeneration
        self.chatVault=chatVault
        self.speechVault=speechVault
    }

    var configured: Bool { dedicatedOpenAI == true || chatConfigured() }

    func inspect() async {
        guard dedicatedOpenAI == nil else { return }
        let before=version
        let present=try? await speechVault(.openai).containsItem()
        if version==before, let present, dedicatedOpenAI != present { dedicatedOpenAI=present }
    }

    func available() async -> Bool {
        await inspect()
        return configured
    }
    func azureAvailable() async -> Bool {
        if let dedicatedAzure {return dedicatedAzure}
        let revision=azureVersion
        let present=try? await speechVault(.azure).containsItem()
        if revision==azureVersion, let present {dedicatedAzure=present}
        return dedicatedAzure==true
    }

    func key(for provider:SpeechProvider, allowInteraction:Bool = false) async throws -> String {
        if provider == .azure {
            if let azureKey {return azureKey}
            let revision=azureVersion
            guard let key=try await speechVault(.azure).read(allowInteraction:allowInteraction),!key.isEmpty else {
                throw DeskError("尚未配置 Azure 语音密钥。")
            }
            guard revision==azureVersion else{throw DeskError("Azure 密钥已更新，请重试。")}
            azureKey=key;dedicatedAzure=true
            return key
        }
        guard provider == .openai else {
            return try await speechVault(provider).read(allowInteraction:allowInteraction) ?? ""
        }
        let chatVersion=chatGeneration(), start=version
        if let cached, cached.chatGeneration == nil || (chatConfigured() && cached.chatGeneration == chatVersion) {
            return cached.value
        }
        await inspect()
        var value:String?
        var shared=false
        if dedicatedOpenAI != false {
            do { value=try await speechVault(.openai).read(allowInteraction:allowInteraction) }
            catch {
                if dedicatedOpenAI == true || !chatConfigured() {throw error}
            }
        }
        if value == nil, chatConfigured() {
            shared=true
            value=try await chatVault.read(allowInteraction:allowInteraction)
        }
        guard let value else { throw DeskError("请在声音与播报中设置 OpenAI 语音密钥。") }
        guard start==version, !shared || chatVersion==chatGeneration() else {throw DeskError("语音密钥已更新，请重试。")}
        let key=try ModelEndpoint.openAI.credential(value)
        cached=(key,shared ? chatVersion:nil)
        return key
    }

    func save(_ raw:String, for provider:SpeechProvider) async throws {
        let key=provider == .openai ? try ModelEndpoint.openAI.credential(raw) : raw.trimmingCharacters(in:.whitespacesAndNewlines)
        try await speechVault(provider).save(key)
        if provider == .azure {azureVersion+=1;dedicatedAzure=true;azureKey=key}
        if provider == .openai {
            version+=1
            dedicatedOpenAI=true
            cached=(key,nil)
        }
    }

    func authorizeOpenAI() async throws {
        version+=1
        cached=nil
        dedicatedOpenAI=nil
        _=try await key(for:.openai,allowInteraction:true)
    }

    func removeDedicatedOpenAI() async throws {
        try await speechVault(.openai).remove()
        version+=1
        cached=nil
        dedicatedOpenAI=false
    }
    func removeAzure() async throws {
        try await speechVault(.azure).remove()
        azureVersion+=1;azureKey=nil;dedicatedAzure=false
    }
}
