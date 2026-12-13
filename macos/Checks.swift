import Foundation

@main struct Check {
    @MainActor static func main() async throws {
        let temporary=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:temporary)}
        let host=await LifeHost.loaded(store:DiskStore(directory:temporary),simulatedActivity:{ _ in ActivitySample(idle:300) })
        precondition(!host.settings.cloudEnabled && !host.settings.assistantKeySaved)
        precondition(!host.settings.shareAssistantSummary && !host.settings.useActivityWatch)
        precondition(!host.briefPrefs.collectsNews && !host.foregroundPrefs.enabled)
        let state=host.planStore.state
        precondition(state.projects.isEmpty && state.memory.entries.isEmpty && (state.milestones ?? []).isEmpty)
        precondition(host.life.notes.isEmpty && host.life.weatherCity==nil)
        precondition(state.items.allSatisfy{$0.purpose != nil})
        try await host.planStore.apply("测试") {
            $0.projects.append(LifeProject(title:"示例",domain:.research,colorHex:"228855",goal:"4月交稿；3月校验"))
        }
        let reopened=await LifeHost.loaded(store:DiskStore(directory:temporary),simulatedActivity:{ _ in ActivitySample(idle:300) })
        precondition(ResearchGoalLine.lines(reopened.planStore.state.projects.first?.goal).map(\.body)==["校验","交稿"])
        precondition(reopened.planStore.state.items==state.items)
        print("PASS public defaults, isolated project persistence, timeline order and unchanged tasks")
    }
}
