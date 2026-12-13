import SwiftUI
import UniformTypeIdentifiers

@MainActor final class WorkoutImportState:ObservableObject {
    @Published private(set) var busy=false
    @Published private(set) var status=""
    private var lastCheck:Date?
    private var current:Task<WorkoutBatch?,Error>?
    private var generation=UUID()
    func cancel() {
        generation=UUID()
        current?.cancel();current=nil
        busy=false;status=""
        lastCheck=nil
    }
    func check(_ host:LifeHost,at now:Date) {
        guard let stored=host.life.workoutFile,!busy else{return}
        if let prior=lastCheck,(0..<300).contains(now.timeIntervalSince(prior)) {return}
        begin(host,file:URL(fileURLWithPath:stored.path),at:now,bind:true,automatic:true)
    }
    func unbind(_ host:LifeHost) {
        cancel()
        host.editLife{$0.workoutFile=nil}
        status="已停止检查文件，已导入的训练仍保留。"
    }
    func begin(_ host:LifeHost,file:URL,at now:Date,bind:Bool,automatic:Bool=false) {
        guard !busy else{return}
        let stored=host.life.workoutFile
        if automatic && (!bind || stored?.path != file.path) {return}
        lastCheck=now
        let token=UUID()
        generation=token;busy=true
        if !automatic {status="正在本机读取训练记录…"}
        let prior=automatic ? stored?.signature:nil
        let load=Task.detached(priority:.utility) { () throws -> WorkoutBatch? in
            let access=file.startAccessingSecurityScopedResource()
            defer{if access {file.stopAccessingSecurityScopedResource()}}
            return try WorkoutReader.load(file,now:now,ifChangedFrom:prior)
        }
        current=load
        Task { [weak self,weak host] in
            guard let self,let host else{return}
            defer {
                if generation==token {current=nil;busy=false}
            }
            do {
                guard let batch=try await load.value,generation==token else{return}
                if automatic && host.life.workoutFile != stored {return}
                var count=0
                let undo=try await host.planStore.apply("导入运动记录"){[weak self] state in
                    guard self?.generation==token else{throw CancellationError()}
                    count=batch.merge(into:&state)
                }
                guard generation==token else{return}
                if bind {
                    host.editLife{$0.workoutFile=WorkoutFile(path:file.path,signature:batch.signature)}
                }
                let repeated=batch.workouts.count-count
                var parts=[batch.seen==0 ? "没有找到训练记录":"新增 \(count) 次训练"]
                if repeated>0 {parts.append("跳过 \(repeated) 次重复")}
                if batch.invalid>0 {parts.append("\(batch.invalid) 条时间或时长无效")}
                status=parts.joined(separator:"，")+"。"
                if undo != nil {host.reportPlanChange(status,undo:undo)}
            } catch {
                guard generation==token else{return}
                status=(error as? DeskError)?.message ?? (automatic ?
                    "无法读取所选文件，请重新选择或解除关联。":"导入未完成，请检查文件和读取权限。")
            }
        }
    }
}

extension LifeHost {
    func refreshWorkoutsIfNeeded(at date:Date) {workoutImport.check(self,at:date)}
    var workoutGoal:Int {min(240,max(5,life.smartPreferences?.exerciseGoal ?? 30))}
    func recordedExerciseMinutes(at date:Date)->Int {
        let day=engine.cal.startOfDay(for:date)
        return planStore.state.wellbeing.reduce(0){count,event in
            guard event.domain == .body,event.at>=day,event.at<=date,
                  let minutes=event.minutes,(1...1440).contains(minutes) else{return count}
            return count+minutes
        }
    }
    func metExerciseGoal(at date:Date)->Bool {recordedExerciseMinutes(at:date)>=workoutGoal}
}

struct WorkoutImportCard:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var importer:WorkoutImportState
    @ObservedObject private var state:PlanStore
    @ObservedObject private var preferences:LifePreferencesState
    @ViewState private var showPicker=false
    @ViewState private var bind=false
    @ViewState private var details=false
    @ViewState private var selectionError=""
    init(host:LifeHost) {
        self.host=host;importer=host.workoutImport;state=host.planStore;preferences=host.preferencesState
    }
    var body:some View {
        let minutes=host.recordedExerciseMinutes(at:Date())
        let goal=host.workoutGoal
        let selected=preferences.life.workoutFile
        return VStack(alignment:.leading,spacing:10){
            CardHeading(title:"运动记录",symbol:"figure.run") {
                Text(L("今天 \(minutes) / \(goal) 分钟")).monospacedDigit().font(.system(size:14,weight:.medium))
                if importer.busy {ProgressView().controlSize(.small)}
            }
            ProgressView(value:min(1,Double(minutes)/Double(goal))).progressViewStyle(.linear)
            Text(L(minutes>=goal ? "今天的活动时长已达标，久坐休息照常。":"只累计有时长的运动记录，不把离席时间算作运动。"))
                .foregroundStyle(.secondary).font(.callout)
            HStack(spacing:12) {
                Button(L("导入训练")){bind=false;showPicker=true}.disabled(importer.busy)
                Button(L(selected==nil ? "关联导出文件":"更换关联文件")){bind=true;showPicker=true}.disabled(importer.busy)
                if selected != nil {
                    Button(L("解除关联")){importer.unbind(host)}
                }
            }
            if let selected {
                Text(L("已关联「\(URL(fileURLWithPath:selected.path).lastPathComponent)」。每五分钟检查一次，只在这个文件更新后重新导入。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if !selectionError.isEmpty || !importer.status.isEmpty {
                Text(selectionError.isEmpty ? importer.status:selectionError)
                    .font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            InlineDetails("运动目标与导入说明",isExpanded:$details){
                Stepper(L("每日目标 \(goal) 分钟"),value:Binding(get:{host.workoutGoal},set:{value in
                    host.editLife{
                        var smart=$0.smartPreferences ?? SmartPreferences()
                        smart.exerciseGoal=value
                        $0.smartPreferences=smart
                    }
                }),in:5...240,step:5)
                Text(L("在 iPhone「健康」的摘要页点头像，选「导出所有健康数据」，把 ZIP 或其中的导出 XML 放到 Mac 上。Apple Watch 训练需先同步到 iPhone。"))
                Text(L("只在本机读取训练类型、时间和活动时长。关联后请用新的导出文件替换原文件，其他位置不会被扫描。解除关联保留已导入记录。"))
            }
        }.lifeCard(compact:true)
        .fileImporter(isPresented:$showPicker,allowedContentTypes:[.xml,.zip]) { result in
            switch result {
            case .success(let file):
                selectionError=""
                importer.begin(host,file:file,at:Date(),bind:bind)
            case .failure:
                selectionError="未能选择文件，请重试。"
            }
        }
    }
}
