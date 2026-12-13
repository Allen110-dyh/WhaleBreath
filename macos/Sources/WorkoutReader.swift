import Foundation
import Darwin
import libxml2

/// Only the selected path and the last successfully imported file signature
/// are retained for optional refresh. A new archive elsewhere is never scanned.
struct WorkoutFile:Codable,Equatable {
    var path:String
    var signature:String
}

struct WorkoutBatch {
    var workouts:[WellbeingEvent]=[]
    var invalid=0
    var signature=""
    var seen=0
    private static let types=[
        "Walking":"步行","Running":"跑步","Cycling":"骑行","Swimming":"游泳","Yoga":"瑜伽",
        "TraditionalStrengthTraining":"力量训练","FunctionalStrengthTraining":"功能性训练",
        "HighIntensityIntervalTraining":"高强度间歇训练","Hiking":"徒步","Basketball":"篮球",
        "Badminton":"羽毛球","TableTennis":"乒乓球","Soccer":"足球","Tennis":"网球",
        "CrossTraining":"交叉训练","CoreTraining":"核心训练","Flexibility":"拉伸",
        "Rowing":"划船","Elliptical":"椭圆机","Pilates":"普拉提","Dance":"舞蹈","JumpRope":"跳绳"
    ]
    mutating func add(type:String?,start:Date?,end:Date?,duration:String?,unit:String?,now:Date) {
        seen+=1
        guard let type,type.hasPrefix("HKWorkoutActivityType"),type.count>21,
              let start,let end,end<=now.addingTimeInterval(300),start.timeIntervalSince1970>=0,
              (1...86400).contains(end.timeIntervalSince(start)),
              let duration,let amount=Double(duration),amount.isFinite,amount>0,
              let unit,let multiplier=["min":60.0,"s":1.0,"sec":1.0,"h":3600.0,"hr":3600.0][unit.lowercased()]
        else{invalid+=1;return}
        let active=amount*multiplier
        // Health's duration is active time. Never count the pause as exercise.
        guard active>=30,active<=end.timeIntervalSince(start)+2 else{invalid+=1;return}
        let label=Self.types[String(type.dropFirst("HKWorkoutActivityType".count))] ?? "体能训练"
        workouts.append(WellbeingEvent(domain:.body,title:label,at:start,minutes:Int((active/60).rounded()),habitKey:"exercise"))
    }

    /// The same workout may be exported by both Watch and iPhone with names
    /// in different languages. Compare starts and durations, not captions.
    @discardableResult func merge(into state:inout PlanState)->Int {
        var existing=[Int:[(Double,Int)]]()
        func remember(_ row:WellbeingEvent)->Bool {
            guard row.domain == .body,let minutes=row.minutes,minutes>0 else{return false}
            let start=row.at.timeIntervalSince1970
            let minute=Int(start/60)
            for bucket in (minute-1)...(minute+1) {
                if existing[bucket]?.contains(where:{abs($0.0-start)<=30 && abs($0.1-minutes)<=1})==true {return false}
            }
            existing[minute,default:[]].append((start,minutes))
            return true
        }
        for row in state.wellbeing {_=remember(row)}
        var count=0
        for row in workouts where remember(row) {
            state.wellbeing.append(row);count+=1
        }
        return count
    }
}

enum WorkoutReader {
    private static let limit:Int64=8*1024*1024*1024
    static func signature(_ url:URL)throws->String {
        guard url.isFileURL,["zip","xml"].contains(url.pathExtension.lowercased()) else{throw DeskError("请选择健康导出的 XML 或 ZIP 文件。")}
        let attributes=try FileManager.default.attributesOfItem(atPath:url.path)
        guard (attributes[.type] as? FileAttributeType) == .typeRegular, let size=attributes[.size] as? NSNumber,
              size.int64Value>0,size.int64Value<=limit,let stamp=attributes[.modificationDate] as? Date
        else{throw DeskError("文件不可用、为空或超过 8 GB。")}
        let inode=(attributes[.systemFileNumber] as? NSNumber)?.stringValue ?? ""
        return "\(size.int64Value)-\(stamp.timeIntervalSince1970)-\(inode)"
    }

    static func load(_ url:URL,now:Date,ifChangedFrom prior:String?=nil)throws->WorkoutBatch? {
        let before=try signature(url)
        if before==prior {return nil}
        try Task.checkCancellation()
        var result:WorkoutBatch
        if url.pathExtension.lowercased()=="zip" {
            let header=try FileHandle(forReadingFrom:url)
            defer {try? header.close()}
            guard try header.read(upToCount:4)==Data([0x50,0x4b,0x03,0x04]) else{throw DeskError("不是有效的健康导出 ZIP 文件。")}
            let name=try entry(in:url)
            result=try withArchive(["-xOf",url.path,"--",name]){try parse($0,now:now)}
        }else {
            let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
            result=try parse(file,now:now)
        }
        guard try signature(url)==before else{throw DeskError("文件还在更新，请等同步完成后再试。")}
        result.workouts.sort{$0.at<$1.at}
        result.signature=before
        return result
    }

    private static func entry(in url:URL)throws->String {
        let names=try withArchive(["-tf",url.path]) {handle -> Data in
            var data=Data()
            while let block=try handle.read(upToCount:65536),!block.isEmpty {
                try Task.checkCancellation()
                guard data.count+block.count<=8*1024*1024 else{throw DeskError("压缩包文件清单过大。")}
                data.append(block)
            }
            return data
        }
        let matches=String(decoding:names,as:UTF8.self).split(whereSeparator:\.isNewline).map(String.init).filter{path in
            let parts=path.split(separator:"/")
            guard let name=parts.last,["export.xml","导出.xml","輸出.xml","匯出.xml"].contains(name.lowercased()),
                  !path.hasPrefix("-"), !path.hasPrefix("/"),!parts.contains(".."),!parts.contains("__MACOSX"),
                  path.rangeOfCharacter(from:CharacterSet(charactersIn:"*?[]\\"))==nil else{return false}
            return true
        }
        guard matches.count==1,let file=matches.first else{throw DeskError("请选含有一份健康导出 XML 的原始压缩包，或直接选 XML 文件。")}
        return file
    }
    // bsdtar can read a Unicode member name such as 导出.xml without unpacking
    // any files into the filesystem. Only an exact, validated member is used.
    private static func withArchive<T>(_ arguments:[String],_ body:(FileHandle)throws->T)throws->T {
        let task=Process(),pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/tar")
        task.arguments=arguments
        task.environment=["LANG":"en_US.UTF-8","LC_ALL":"en_US.UTF-8"]
        task.standardOutput=pipe;task.standardError=FileHandle.nullDevice;task.standardInput=FileHandle.nullDevice
        try task.run()
        let input=pipe.fileHandleForReading
        defer {
            try? input.close()
            if task.isRunning {task.terminate();task.waitUntilExit()}
        }
        let answer=try body(input)
        try Task.checkCancellation()
        task.waitUntilExit()
        guard task.terminationStatus==0 else{throw DeskError("无法完整读取压缩包，请重新导出。")}
        return answer
    }

    private final class Source {
        let fd:Int32
        var bytes:Int64=0
        init(_ fd:Int32){self.fd=fd}
        func next(_ output:UnsafeMutablePointer<CChar>,_ length:Int32)->Int32 {
            guard !Task.isCancelled else{return -1}
            let n=Darwin.read(fd,output,Int(length))
            guard n>=0 else{return -1}
            bytes+=Int64(n)
            return bytes<=WorkoutReader.limit ? Int32(n):-1
        }
    }

    /// A pull reader streams only the six workout fields we need. No raw export
    /// or extracted file is cached on disk. Entity expansion and DTD loading stay off.
    private static func parse(_ file:FileHandle,now:Date)throws->WorkoutBatch {
        let source=Source(file.fileDescriptor)
        defer{withExtendedLifetime(source){}}
        let options=XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
        guard let reader=xmlReaderForIO({opaque,output,count in
            guard let opaque,let output else{return -1}
            return Unmanaged<Source>.fromOpaque(opaque).takeUnretainedValue().next(output,count)
        },nil,Unmanaged.passUnretained(source).toOpaque(),nil,nil,Int32(options)) else{throw DeskError("健康 XML 无法读取。")}
        defer {xmlFreeTextReader(reader)}
        func field(_ key:String)->String? {
            guard xmlTextReaderMoveToAttribute(reader,key)==1 else{return nil}
            defer{xmlTextReaderMoveToElement(reader)}
            guard let value=xmlTextReaderConstValue(reader),xmlStrlen(value)<=140 else{return nil}
            return String(cString:value)
        }
        let formatter=DateFormatter()
        formatter.calendar=Calendar(identifier:.gregorian)
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd HH:mm:ss Z"
        formatter.isLenient=false
        var result=WorkoutBatch(),validRoot=false
        var code=xmlTextReaderRead(reader)
        while code==1 {
            try Task.checkCancellation()
            if xmlTextReaderNodeType(reader)==Int32(XML_READER_TYPE_ELEMENT.rawValue),let name=xmlTextReaderConstName(reader) {
                let depth=xmlTextReaderDepth(reader)
                if depth==0 {validRoot=xmlStrEqual(name,"HealthData")==1}
                if validRoot && depth==1 && xmlStrEqual(name,"Workout")==1 {
                    guard result.seen<20000 else{throw DeskError("单份文件超过两万条训练记录，未写入。")}
                    result.add(type:field("workoutActivityType"),start:field("startDate").flatMap(formatter.date),
                               end:field("endDate").flatMap(formatter.date),duration:field("duration"),
                               unit:field("durationUnit"),now:now)
                }
            }
            code=xmlTextReaderRead(reader)
        }
        try Task.checkCancellation()
        guard code==0,validRoot else{throw DeskError("健康 XML 格式异常或内容不完整，未写入。")}
        return result
    }
}
