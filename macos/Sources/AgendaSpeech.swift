import Foundation

// The transcript is retained unchanged in the conversation. Only this parsing
// copy loses filler words, so a title and the original instruction stay distinct.
struct AgendaSpeech {
    let original:String
    let text:String
    let question:Bool
    let requested:Bool
    let correction:Bool
    let withdrawn:Bool
    let readOnly:Bool
    static let number = #"[0-9零〇一二两三四五六七八九十百]+"#
    static let duration = #"(?:半个?小时|[一三]刻钟|[0-9一二两三四五六七八九十百]+(?:个半|半|个)?(?:小时|钟头)(?:半|[0-9一二两三四五六七八九十]+分(?:钟)?)?|[0-9一二两三四五六七八九十百]+分钟)"#
    static let filler = #"^(?:(?:嗨|你好|那个|呃+|嗯+|唔+|啊+|对了|对对|那个啥|就是[说]?|小鲸(?:鱼)?|我想说|我跟你说|麻烦了|就是说|我说(?!错)|诶|哎|然后呢|然后|那就|再就是)[,，、。!！\s]*)+"#
    static let prefix = #"^(?:(?:那现在|现在|那(?!个|条|场|次|一|项)|就|麻烦(?:你)?|拜托(?:你)?|请(?:你)?|你(?:再)?|可不可以|可以|能不能|能否|可否|能帮我|能给我|帮忙|给我|替我|帮我|我想让你|我想要|我想|我得|我要|我需要|我打算|直接|尽量|顺便|一下)[,，\s]*)+"#
    static let ending = #"(?:好不好|可不可以|可以吗|行不行|好吗|行吗|就好了|就行了|就可以了|就好|就行|一下吧|一下呗|吧|呀|哦|啊|呗|啦|嘛|哈|呢|吗|(?<!什)么|了|[。，,!！？?；;])+$"#
    static let stop = #"算了(?:吧)?$|还是算了|当我没说|这句(?:作废|不要了|不算)|撤回这句|先别(?:加|排|记|动|改|删|做|操作|执行|提交|安排|设置)|(?:先|暂时|还是)?不(?:要|用|必|需要)?(?:加了|改了|挪了|排了|记了|删了|调了|取消了|安排了|执行了)|算了[,，]?(?:先不|别|不用)|取消(?:本次|这次)(?:操作|修改|请求)"#
    static let advice = #"如果|假如|假设|要是|举[个例]|比如|比方|示例|示范|假定|想问|问问|建议|可行|适合|合适|可不可以不|要不要|应不应该|该不该|该怎么|你觉得|讨论一下|考虑|怎么(?:改|加|删|挪|安排|设置|取消)|如何(?:改|加|删|挪|安排|设置|取消)|会不会|会怎样|[有没]什么影响|有没有冲突|会冲突|有冲突吗|冲突吗|方便吗|好不好|能否不|有没有时间|只(?:是)?(?:看看|问|查|看|听|给|说|讨论|提供|想)|已经.{0,18}了[吗没]|了[吗没么]$|[有没]有.{0,12}(?:删|改|取消|挪|安排)|还是.+[？?]|帮我(?:看看|分析|评估)|翻译|解释|润色|复述|你为什么|为啥|支持|你(?:会|能)(?:做什么|干什么)"#
    static let denial = #"不(?:要|用|想|必|需要|希望|打算|可以|能|许|愿意|准)(?:再|帮我|替我|给我|把|将|动|实际|自动|真|改|加|删|取消|提醒|提前|推迟|安排|记|做|执行|设|排)|先不(?:动|改|删|加|安排|记|取消|调|排)|别(?:帮我|替我|给我|把|再|动|删|取消|改|加|挪|排|记|安排|调|关|执行)|不能不|可以不|并没|没做完|没完成|还没做|未完成.*(?:标为|标成)"#

    init(_ raw:String) {
        original=raw
        let s=raw.folding(options:.widthInsensitive,locale:nil)
            .trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:#"(?<=[\p{Han}0-9])\s+(?=[\p{Han}0-9:])"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:"礼拜",with:"周")
            .replacingOccurrences(of:"安排一下",with:"安排")
            .replacingOccurrences(of:"明儿个",with:"明天").replacingOccurrences(of:"明儿",with:"明天")
            .replacingOccurrences(of:"今儿",with:"今天").replacingOccurrences(of:"后儿",with:"后天")
            .replacingOccurrences(of:"早晨",with:"早上")
            .replacingOccurrences(of:#"(今天|明天|后天|下午|上午|晚上|早上)[,，]?\1"#,with:"$1",options:.regularExpression)
            .replacingOccurrences(of:#"([,，、。])(?:嗯+|呃+|那个|就是|然后呢|就是说)(?:[,，、。])"#,with:"$1",options:.regularExpression)
            .agendaDrop(Self.filler)
        let base=s.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        let scan=base.replacingOccurrences(of:"能不能",with:"可以").replacingOccurrences(of:"可不可以",with:"可以")
        question=s.hasSuffix("?") || base.agendaHas(#"(吗|么|呢|对吧|好不好|行不行)$"#)
        requested=base.agendaHas(#"帮我|给我|麻烦|替我|请你|劳驾|(?:能不能|可不可以|可以|请)(?:把|将|直接|安排|添加|提醒我|删掉|取消)|帮忙|行吗$|可以吗$"#)
        correction=base.agendaHas(#"^(?:不是[，,]|错了|说错了|改口|我说错|不对|我的意思是|应该是|还是改|我是说|改成|换成|其实是|算错了)"#)
        withdrawn=scan.agendaHas(Self.stop)
        let muteOnly=scan.agendaHas(#"(?:先别|不用|不要|别|不再)提醒(?:我)?(?:了|啦)?(?:[，,]?日程留着)?$"#)
        let quoted=raw.agendaHas(#"“[^”]+”|「[^」]+」|\"[^\"]+\""#) && scan.agendaHas(#"说的|说了|这句话|原话|写着|里面|什么意思|告诉我|引用|举例|翻译|润色|解释"#)
        readOnly=scan.agendaHas(Self.advice) || quoted || (!muteOnly && scan.agendaHas(Self.denial)) ||
            (question && !requested && !base.agendaHas(#"是不是可以.{0,12}(?:安排到|改到|挪到|移到)"#))
        text=base.agendaDrop(Self.prefix).agendaDrop(Self.filler).agendaDrop(Self.ending)
            .trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
    }

    static func undo(_ raw:String)->Bool {
        let s=Self(raw)
        return !s.readOnly && s.text.agendaHas(#"^(?:我说错了[,，]?|错了[,，]?|说错了[,，]?|不对[,，]?|那|刚刚|刚才|请|帮我)*(?:撤销|撤回|还原|恢复)(?:一下)?(?:刚才|上|前面|之前|刚刚)?(?:的)?(?:那|这|上)?(?:一|1)?(?:步|次|个|条|项)?(?:操作|修改|改动|安排|改期|删除|日程)?$"#)
    }
}

extension String {
    func agendaHas(_ pattern:String)->Bool {range(of:pattern,options:.regularExpression) != nil}
    func agendaDrop(_ pattern:String)->String {replacingOccurrences(of:pattern,with:"",options:.regularExpression)}
    var agendaTrim:String {trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))}
    func agendaMatch(_ pattern:String)->[String]? {
        guard let re=try? NSRegularExpression(pattern:pattern),
              let hit=re.firstMatch(in:self,range:NSRange(startIndex...,in:self)) else{return nil}
        let s=self as NSString
        return (0..<hit.numberOfRanges).map{hit.range(at:$0).location==NSNotFound ? "":s.substring(with:hit.range(at:$0))}
    }
}
