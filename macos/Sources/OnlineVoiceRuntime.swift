import Foundation

actor OnlineVoiceRuntime {
    static let shared=OnlineVoiceRuntime()
    private var ready=[URL:URL]()
    private var preparing=[URL:Task<URL,Error>]()
    func python(at runtime:URL)async throws->URL {
        if let result=ready[runtime]{return result}
        if let task=preparing[runtime]{return try await task.value}
        let task=Task.detached(priority:.utility){ ()throws->URL in
            guard let script=WhaleResources.url(forResource:"PrepareOnlineVoice",withExtension:"sh"),
                  let manifest=WhaleResources.url(forResource:"OnlineVoice",withExtension:"json") else{
                throw DeskError("缺少在线语音组件，请重新安装最新版。")
            }
            let process=Process(),output=Pipe()
            process.executableURL=URL(fileURLWithPath:"/bin/bash")
            process.arguments=[script.path,runtime.path,manifest.path]
            process.standardOutput=output;process.standardError=FileHandle.nullDevice
            let timeout=DispatchWorkItem{if process.isRunning{process.terminate()}}
            try process.run()
            DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+240,execute:timeout)
            let bytes=output.fileHandleForReading.readDataToEndOfFile();process.waitUntilExit();timeout.cancel()
            guard process.terminationStatus==0,
                  let path=String(data:bytes,encoding:.utf8)?.trimmingCharacters(in:.whitespacesAndNewlines),
                  !path.isEmpty,FileManager.default.isExecutableFile(atPath:path) else{
                throw DeskError("在线语音环境准备失败，请检查网络后重试。音色和原数据已保留。")
            }
            return URL(fileURLWithPath:path)
        }
        preparing[runtime]=task
        do {
            let path=try await task.value;preparing[runtime]=nil;ready[runtime]=path;return path
        } catch {preparing[runtime]=nil;throw error}
    }
}
