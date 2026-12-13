import Foundation

enum AzureSpeech {
    static let defaultRegion = "southeastasia"

    static func region(_ input:String) throws -> String {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        guard value.range(of:#"^[a-z][a-z0-9]{1,39}$"#,options:.regularExpression) != nil else {
            throw DeskError("请填写 Azure 资源所在的 Region，例如 southeastasia。")
        }
        return value
    }

    static func style(for voice:VoicePersona) -> String {
        switch voice {
        case .serena:return "gentle"
        case .vivian:return "cheerful"
        case .sohee,.eric:return "calm"
        case .uncleFu:return "narration-professional"
        case .dylan:return "chat"
        }
    }

    static func request(text:String,voice:VoicePersona,key:String,region raw:String,rate:Double,
                        relaxedYunjian:Bool=false) throws -> URLRequest {
        let region=try region(raw)
        guard !key.isEmpty,let url=URL(string:"https://"+region+".tts.speech.microsoft.com/cognitiveservices/v1") else {
            throw DeskError("请在声音与播报中设置 Azure Speech 密钥和 Region。")
        }
        let characters=text.unicodeScalars.filter { scalar in
            let n=scalar.value
            return [9,10,13].contains(n) || (32...0xD7FF).contains(n) || (0xE000...0xFFFD).contains(n) || (0x10000...0x10FFFF).contains(n)
        }
        let escaped=String(characters).replacingOccurrences(of:"&",with:"&amp;")
            .replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
            .replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"'",with:"&apos;")
        let style=relaxedYunjian && voice == .eric ? "narration-relaxed":style(for:voice)
        let percent=Int(((max(0.65,min(1.7,rate.isFinite ? rate:1))-1)*100).rounded())
        let speed=(percent>=0 ? "+":"")+String(percent)+"%"
        let xml="""
        <speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xmlns:mstts="https://www.w3.org/2001/mstts" xml:lang="zh-CN"><voice name="\(voice.mandarinNeural)"><mstts:express-as style="\(style)" styledegree="0.45"><prosody rate="\(speed)">\(escaped)</prosody></mstts:express-as></voice></speak>
        """
        let body:String
        if AppStrings.code=="en" {
            body="<speak version=\"1.0\" xml:lang=\"en-US\"><voice name=\""+voice.englishNeural+"\"><prosody rate=\""+speed+"\">"+escaped+"</prosody></voice></speak>"
        } else {body=xml}
        var result=URLRequest(url:url,timeoutInterval:35)
        result.httpMethod="POST"
        result.setValue(key,forHTTPHeaderField:"Ocp-Apim-Subscription-Key")
        result.setValue("application/ssml+xml",forHTTPHeaderField:"Content-Type")
        result.setValue("audio-24khz-96kbitrate-mono-mp3",forHTTPHeaderField:"X-Microsoft-OutputFormat")
        result.setValue("WhaleBreath",forHTTPHeaderField:"User-Agent")
        result.httpBody=Data(body.utf8)
        return result
    }
}
