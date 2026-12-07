import Foundation

enum TencentAutoMatchTests {
    static func catalog(_ cid: String, _ numbers: [Int], tabs: [[String:Any]] = []) throws -> Data {
        let rows: [[String:Any]] = numbers.map { n in
            let vid = String(format:"video%05d",n)
            return ["item_id":vid,"item_params":["cid":cid,"vid":vid,"title":String(n),"is_trailer":"0"]]
        }
        let module: [String:Any] = ["module_params":["report_module_identify":"episode_list","tabs":String(decoding:try AutoMatchTests.response(tabs),as:UTF8.self)],"item_data_lists":["item_datas":rows]]
        return try AutoMatchTests.response(["ret":0,"data":["module_list_datas":[["module_datas":[module]]]]])
    }
    static func identity(_ episode: Int = 18) -> IFDIdentity {
        IFDIdentity(title:"一人之下",year:nil,season:6,episode:episode,isMovie:false,confidence:1)
    }
    static func run() async throws {
        let work = IFDCandidate(id:"s6",title:"一人之下 第6季",year:"2026",category:"动漫",links:["qq":"https://v.qq.com/x/cover/fixturecid/latest.html"])
        var matcher = IFDAutoMatcher(key:"",model:"fixture",transport:{ _ in throw IFDAutoError.message("unexpected request") },cache:IFDAutoCatalogCache())
        for name in ["一人之下S06E18.mp4","一人之下.S06E18.2160p.mkv","一人之下 第六季 第十八集.mp4"] {
            let value=try await matcher.identify(["3.filename":name])
            try AutoMatchTests.expect(value == identity(),"deterministic indexed filename without API key")
        }
        let structured=try await matcher.identify(["2.seriesTitle":"一人之下","2.seasonNumber":"6","2.episodeNumber":"18","2.year":"2016"])
        try AutoMatchTests.expect(structured == identity(),"structured metadata ignores generic series year")
        let asset=try await matcher.identify(["0.seriesName":"一人之下","0.title":"单集标题不是剧名","0.seasonNumber":"6","0.episodeNumber":"18"])
        try AutoMatchTests.expect(asset == identity(),"verified VFSMetadataAsset seriesName must precede episode title")
        let authoritative=try await matcher.identify(["current.seriesName":"一人之下","current.title":"第18集标题","current.seasonNumber":"6","current.episodeNumber":"18","1.filename":"一人之下S01E01.mp4"])
        try AutoMatchTests.expect(authoritative == identity(),"current scraped metadata outranks a conflicting filename")
        let selected=try await matcher.select(identity(),[work]);try AutoMatchTests.expect(selected?.id=="s6","exact title selection without AI")
        var checks=["explicit filename and host fields without AI","same-title same-season selection"]
        let tabs:[[String:Any]]=[
            ["begin":11,"end":20,"page_context":"cid=fixturecid&page_num=1&page_size=10&episode_begin=11&episode_end=20"],
            ["begin":21,"end":26,"page_context":"cid=fixturecid&page_num=2&page_size=27&episode_begin=21&episode_end=26"]]
        var calls=0
        matcher.transport={ request in
            calls += 1
            try AutoMatchTests.expect(request.url?.host=="pbaccess.video.qq.com" && request.value(forHTTPHeaderField:"Authorization")==nil,"official catalog with no API key")
            let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let params=body["page_params"] as! [String:String]
            try AutoMatchTests.expect(params["page_size"]=="10" && params["cid"]=="fixturecid","bounded source page")
            if params["page_context"]=="" {return try catalog("fixturecid",Array(1...10),tabs:tabs)}
            var cursor=URLComponents();cursor.percentEncodedQuery=params["page_context"]
            try AutoMatchTests.expect(cursor.queryItems!.first(where:{$0.name=="page_size"})?.value=="10","last-tab cursor size bound")
            return params["page_num"]=="1" ? try catalog("fixturecid",Array(11...20),tabs:tabs) : try catalog("fixturecid",Array(21...26),tabs:tabs)
        }
        let url=try await matcher.episodeURL(identity(),candidate:work,site:"qq")
        try AutoMatchTests.expect(url.path.hasSuffix("video00018.html") && calls==2,"E18 paginated exact number")
        _ = try await matcher.episodeURL(identity(19),candidate:work,site:"qq");try AutoMatchTests.expect(calls==2,"adjacent episode cache")
        _ = try await matcher.episodeURL(identity(25),candidate:work,site:"qq");try AutoMatchTests.expect(calls==4,"last page lookup")
        _ = try await matcher.episodeURL(identity(),candidate:work,site:"qq",refresh:true);try AutoMatchTests.expect(calls==6,"refresh bypasses cache")
        checks += ["E18 official cursor lookup","adjacent episode cache","last page includes bounded cursor","force refresh bypasses episode cache"]
        let bad=[try catalog("othercid",[18]),try catalog("fixturecid",[18,18]),try catalog("fixturecid",Array(1...11)),try catalog("fixturecid",[1]),
                 try catalog("fixturecid",[1],tabs:[["begin":11,"end":20,"page_context":"cid=othercid&page_num=1"]])]
        for data in bad {
            var invalid=matcher;invalid.cache=IFDAutoCatalogCache();invalid.transport={ _ in data }
            do {_ = try await invalid.episodeURL(identity(),candidate:work,site:"qq");throw ServiceError.invalidURL} catch is IFDAutoError {}
        }
        checks.append("wrong cover, duplicate index, oversized/missing page and forged cursor rejected")
        var publicCalls=0,aiCalls=0
        matcher.transport={ request in
            if request.url?.host=="api.minimaxi.com" {aiCalls += 1;throw IFDAutoError.http(503)}
            publicCalls += 1;if publicCalls==1 {throw URLError(.timedOut)}
            return try AutoMatchTests.response(["data":["longData":[]]])
        }
        _ = try await matcher.search("一人之下");try AutoMatchTests.expect(publicCalls==2,"one public network retry")
        var paid=IFDAutoMatcher(key:"fixture-key",model:"fixture",transport:matcher.transport,cache:IFDAutoCatalogCache())
        do {_ = try await paid.ai("parse",[:]);throw ServiceError.invalidURL} catch is IFDAutoError {}
        try AutoMatchTests.expect(aiCalls==1,"paid request no retry")
        checks += ["one public transient retry","no paid AI retry"]
        var sent:[[String:Any]]=[]
        paid.transport={ request in
            let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let messages=body["messages"] as! [[String:String]]
            let input=try JSONSerialization.jsonObject(with:Data(messages[1]["content"]!.utf8)) as! [String:Any]
            sent.append(input["metadata"] as! [String:Any])
            return try AutoMatchTests.aiResponse("{\"title\":\"一人之下\",\"season\":6,\"episode\":19,\"isMovie\":false,\"confidence\":0.99}")
        }
        let chat=try await paid.identify(["0.filename":"一人之下S06E18.mp4","userRequest":"换第19集","previousTitle":"一人之下","previousSeason":"6","previousEpisode":"18"])
        try AutoMatchTests.expect(chat.episode==19 && sent.count==1,"chat correction overrides current filename")
        checks.append("chat follow-up preserves context and overrides current filename")
        var searchCalls=0
        matcher.cache=IFDAutoCatalogCache()
        matcher.transport={ request in
            if request.url?.host=="api.so.360kan.com" {
                searchCalls += 1
                return try AutoMatchTests.response(["data":["longData":["rows":[["en_id":"s6","titleTxt":work.title,"year":"2026","cat_name":"动漫","playlinks":work.links]]]]])
            }
            let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
            let params=body["page_params"] as! [String:String]
            return params["page_context"]=="" ? try catalog("fixturecid",Array(1...10),tabs:tabs) : try catalog("fixturecid",Array(11...20),tabs:tabs)
        }
        let loader: (URL) async throws -> [String:Any] = { _ in ["comments":[["time":1,"text":"verified"]],"failedSegments":0] }
        _ = try await matcher.match(["filename":"一人之下S06E18.mp4"],sourceLoader:loader)
        _ = try await matcher.match(["filename":"一人之下S06E19.mp4"],sourceLoader:loader)
        try AutoMatchTests.expect(searchCalls==1,"work cache reuses verified work")
        _ = try await matcher.match(["filename":"一人之下S06E18.mp4"],refresh:true,sourceLoader:loader)
        try AutoMatchTests.expect(searchCalls==2,"refresh bypasses work cache")
        checks += ["whole match pipeline reuses work","refresh bypasses work cache"]
        if let fixture=ProcessInfo.processInfo.environment["IFD_LIVE_SEARCH_FIXTURE"] {
            let captured=try Data(contentsOf:URL(fileURLWithPath:fixture))
            matcher.cache=IFDAutoCatalogCache()
            matcher.transport={ request in
                if request.url?.host=="api.so.360kan.com" { return captured }
                let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
                let params=body["page_params"] as! [String:String]
                return try catalog(params["cid"]!,[18])
            }
            let (_,recorded)=try await matcher.match(["filename":"一人之下S06E18.mp4"],sourceLoader:loader)
            try AutoMatchTests.expect(recorded.id=="PUTqbp7qNIG2ED" && recorded.resolvedEpisodeURLs["qq"]!.path.contains("/mzc00200fobieel/"),"captured complete CN search page selects exact S06 and verified cover")
            checks.append("captured real CN search page through shipped Swift parser and selection")
        }
        let result:[String:Any]=["passed":true,"checks":checks]
        if let output=ProcessInfo.processInfo.environment["IFD_TEST_RESULT"] {try AutoMatchTests.response(result).write(to:URL(fileURLWithPath:output))}
        print(String(decoding:try AutoMatchTests.response(result),as:UTF8.self))
    }
}
