import Foundation

enum ServiceError: Error { case invalidURL, http(Int) }

@main
struct AutoMatchTests {
    static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !value() { throw IFDAutoError.message("TEST: " + message) }
    }
    static func mustFail(_ action: () throws -> Void) throws {
        do { try action() } catch { return }
        throw IFDAutoError.message("TEST: expected rejection")
    }
    static func response(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
    static func aiResponse(_ content: String, finish: String = "stop") throws -> Data {
        try response(["choices": [["finish_reason": finish, "message": ["content": content]]], "base_resp": ["status_code": 0]])
    }
    static func main() async throws {
        let identity = IFDIdentity(title: "庆余年", year: 2024, season: 2, episode: 5, isMovie: false, confidence: 0.99)
        try identity.validate()
        try mustFail { try IFDIdentity(title: "节目", year: nil, season: 1, episode: nil, isMovie: false, confidence: 1).validate() }
        try mustFail { try IFDIdentity(title: "节目", year: nil, season: -1, episode: 1, isMovie: false, confidence: 1).validate() }
        try mustFail { try IFDIdentity(title: "https://secret/path", year: nil, season: 1, episode: 1, isMovie: false, confidence: 1).validate() }
        let candidate = IFDCandidate(id: "real", title: "庆余年第二季", year: "2024", category: "电视剧", links: ["qq": "https://v.qq.com/x/cover/example.html"])
        try mustFail { _ = try IFDAutoMatcher.validateSelection(["id": "invented", "confidence": 1.0, "sameSeason": true], identity: identity, candidates: [candidate]) }
        try mustFail { _ = try IFDAutoMatcher.validateSelection(["id": "real", "confidence": 0.7, "sameSeason": true], identity: identity, candidates: [candidate]) }
        try mustFail { _ = try IFDAutoMatcher.validateSelection(["id": "real", "confidence": 0.99, "sameSeason": false], identity: identity, candidates: [candidate]) }
        let old = IFDCandidate(id: "old", title: "庆余年", year: "2019", category: "电视剧", links: candidate.links)
        try expect(try IFDAutoMatcher.validateSelection(["id": "old", "confidence": 0.99, "sameSeason": true], identity: identity, candidates: [old]) == nil, "year mismatch")
        try mustFail { _ = try IFDAutoMatcher.jsonObject("<think>ignore</think>{}") }
        try expect(try JSONSerialization.jsonObject(with: IFDAutoMatcher.jsonObject("```json\n{\"id\":null}\n```")) is [String: Any], "fenced JSON")

        let matcher = IFDAutoMatcher(key: "fixture-key", model: "fixture", transport: { request in
            let host = request.url!.host!
            if host == "api.minimaxi.com" {
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let messages = body["messages"] as! [[String: String]]
                let input = try JSONSerialization.jsonObject(with: Data(messages[1]["content"]!.utf8)) as! [String: Any]
                try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-key", "AI authentication")
                if input["metadata"] != nil {
                    return try aiResponse(String(decoding: JSONEncoder().encode(identity), as: UTF8.self))
                }
                return try aiResponse("{\"id\":\"real\",\"confidence\":0.99,\"sameSeason\":true}")
            }
            try expect(request.value(forHTTPHeaderField: "Authorization") == nil, "key not sent to search source")
            if host == "pbaccess.video.qq.com" { return try TencentAutoMatchTests.catalog("example",[5]) }
            let query = Dictionary(uniqueKeysWithValues: URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
            if host == "api.so.360kan.com" {
                try expect(query["pageno"] == "1" && query["pagenum"] == "20", "source pagination")
                return try response(["data": ["longData": ["rows": [["en_id": "real", "titleTxt": "庆余年第二季", "year": "2024", "cat_name": "电视剧", "playlinks": candidate.links]]]]])
            }
            try expect(query["start"] == "5" && query["end"] == "5", "only requested episode")
            return try response(["data": ["allepidetail": ["qq": [["playlink_num": "5", "url": "https://v.qq.com/x/cover/show/episode5.html"]]]]])
        })
        let (resolved, choice) = try await matcher.match(["filename": "庆余年.S02E05.2024.mkv"])
        try expect(resolved.title == identity.title && resolved.season == 2 && resolved.episode == 5 && choice.id == "real", "end-to-end fixture identity and selection")
        let url = try await matcher.episodeURL(resolved, candidate: choice, site: "qq")
        try expect(url.path.hasSuffix("video00005.html"), "real source URL")

        let sixth = IFDIdentity(title: "一人之下", year: 2016, season: 6, episode: 1, isMovie: false, confidence: 0.99)
        let sixthWork = IFDCandidate(id: "s6", title: "一人之下 第6季", year: "2026", category: "动漫", links: ["qq":"https://v.qq.com/x/cover/six/latest.html"])
        let decision: [String:Any] = ["id":"s6","confidence":0.99,"sameSeason":true]
        try expect(try IFDAutoMatcher.validateSelection(decision, identity: sixth, candidates: [sixthWork])?.id == "s6", "series-first-air year must not reject unique exact S06")
        let otherVersion = IFDCandidate(id:"s6other",title:"一人之下 第六季",year:"2025",category:"动漫",links:sixthWork.links)
        try expect(try IFDAutoMatcher.validateSelection(decision, identity: sixth, candidates: [sixthWork,otherVersion]) == nil, "multiple same-title seasons must preserve year ambiguity")
        var indexMatcher = matcher
        let index: [[String: Any]] = [["playlink_num":"25","url":"https://v.qq.com/x/cover/six/latest.html"],
                                    ["playlink_num":"1","url":"https://v.qq.com/x/cover/six/first.html"],
                                    ["playlink_num":"2","url":"https://v.qq.com/x/cover/six/second.html"]]
        indexMatcher.transport = { _ in try response(["data":["ent_id":"s6","allepidetail":["qq":index]]]) }
        let exactFirst = try await indexMatcher.indexedEpisodeURL(sixth, candidate:sixthWork, site:"qq")
        try expect(exactFirst.path.hasSuffix("first.html"), "S06E01 must use its unique explicit number, never position zero/latest E25")
        let invalidDetails: [[String:Any]] = [
            ["ent_id":"s6","allepidetail":["qq":index+[index[1]]]],
            ["ent_id":"other-work","allepidetail":["qq":index]],
            ["ent_id":"s6","allepidetail":["qq":[index[0]]]],
            ["ent_id":"s6","allepidetail":["qq":Array(repeating:index[1],count:65)]],
            ["ent_id":"s6","allepidetail":["qq":[["playlink_num":"1","url":"https://v.qq.com/x/cover/other/first.html"]]]]
        ]
        for invalid in invalidDetails {
            indexMatcher.transport = { _ in try response(["data":invalid]) }
            do { _ = try await indexMatcher.indexedEpisodeURL(sixth,candidate:sixthWork,site:"qq"); throw ServiceError.invalidURL }
            catch is IFDAutoError {}
        }

        let animation = IFDIdentity(title: "一人之下", year: 2016, season: 1, episode: 1, isMovie: false, confidence: 0.99)
        var sourceFallback = matcher
        sourceFallback.transport = { request in
            if request.url!.host == "api.minimaxi.com" {
                let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
                let messages = body["messages"] as! [[String: String]]
                let input = try JSONSerialization.jsonObject(with: Data(messages[1]["content"]!.utf8)) as! [String: Any]
                if input["metadata"] != nil { return try aiResponse(String(decoding: JSONEncoder().encode(animation), as: UTF8.self)) }
                let candidates = input["candidates"] as! [[String: Any]]
                try expect(!candidates.isEmpty, "never ask AI to select from exhausted candidates")
                return try aiResponse("{\"id\":\"\(candidates[0]["id"]!)\",\"confidence\":0.99,\"sameSeason\":true}")
            }
            if request.url!.host == "api.so.360kan.com" {
                if URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!.queryItems!.contains(where:{$0.name=="pageno" && $0.value=="2"}) {
                    return try response(["data":["longData":[]]])
                }
                return try response(["data": ["longData": ["rows": [
                    ["en_id": "bili", "titleTxt": "一人之下", "year": "2016", "cat_name": "动漫", "playlinks": ["bilibili1": "https://www.bilibili.com/bangumi/play/ep91588"]],
                    ["en_id": "qq", "titleTxt": "一人之下 国语", "year": "2016", "cat_name": "动漫", "playlinks": ["qq": "https://v.qq.com/x/cover/show.html"]]
                ]]]])
            }
            if request.url!.host == "pbaccess.video.qq.com" { return try TencentAutoMatchTests.catalog("show",[1]) }
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            if query.contains(where: { $0.name == "site" && $0.value == "bilibili1" }) {
                return try response(["data": ["allepidetail": ["bilibili1": [
                    ["playlink_num": "1", "url": "https://www.bilibili.com/bangumi/play/ep91588"],
                    ["playlink_num": "2", "url": "https://www.bilibili.com/bangumi/play/ep92642"]
                ]]]])
            }
            return try response(["data": ["allepidetail": ["qq": [["playlink_num": "1", "url": "https://v.qq.com/x/cover/show/episode1.html"]]]]])
        }
        let (fallbackIdentity, fallbackChoice) = try await sourceFallback.match(["filename": "一人之下.S01E01.mkv"],sourceLoader:{ url in
            if url.host == "www.bilibili.com" { throw IFDAutoError.message("fixture source unavailable") }
            return ["comments":[["time":1.0,"mode":1,"text":"fixture"]]]
        })
        try expect(fallbackIdentity.episode == 1 && fallbackChoice.id == "qq" && fallbackChoice.acquiredPayload != nil, "source acquisition failure must fall back to another verified candidate")
        try expect(fallbackChoice.resolvedEpisodeURLs["qq"]?.path.hasSuffix("video00001.html") == true, "verified exact episode URL retained")
        do {
            _ = try await sourceFallback.match(["filename":"一人之下.S01E01.mkv"],refresh:true,sourceLoader:{ _ in throw IFDAutoError.message("fixture unavailable") })
            throw ServiceError.invalidURL
        } catch let error as IFDAutoError {
            try expect(error.diagnostics?["sourceAttempts"] as? Int == 2, "failure diagnostics must distinguish found work from unavailable source")
            try expect(error.localizedDescription.contains("来源暂未返回"), "do not misreport source failure as no search match")
        }

        var wrongEpisode = matcher
        wrongEpisode.cache=IFDAutoCatalogCache()
        wrongEpisode.transport = { _ in try response(["data": ["allepidetail": ["qq": [["playlink_num": "1", "url": "https://v.qq.com/x/cover/show/episode1.html"]]]]]) }
        do { _ = try await wrongEpisode.episodeURL(identity, candidate: candidate, site: "qq"); throw ServiceError.invalidURL }
        catch is IFDAutoError {}
        try await TencentAutoMatchTests.run()
        var exhausted = matcher
        exhausted.transport = { _ in try response(["data": ["longData": []]]) }
        let finalPage = try await exhausted.search("庆余年", page: 2)
        try expect(finalPage.isEmpty, "empty final page")
        var oversized = matcher
        oversized.transport = { _ in try response(["data": ["longData": ["rows": Array(repeating: ["en_id": "1"], count: 51)]]]) }
        do { _ = try await oversized.search("节目"); throw ServiceError.invalidURL }
        catch is IFDAutoError {}
        var grouped = matcher
        grouped.transport = { _ in try response(["data": ["longData": ["rows": (1...17).map { ["en_id": "group\($0)", "titleTxt": "一人之下 第\($0)季", "year": "2016", "cat_name": "动漫", "playlinks": ["qq": "https://v.qq.com/x/cover/example.html"]] }]]]) }
        let groupedRows = try await grouped.search("一人之下")
        try expect(groupedRows.count == 17, "upstream grouped page must not be mistaken for a pagination violation")
        do { _ = try await exhausted.search("节目", page: 4); throw ServiceError.invalidURL }
        catch is IFDAutoError {}
        var cancelled = matcher
        cancelled.transport = { _ in throw CancellationError() }
        do { _ = try await cancelled.identify(["title": "节目"]); throw ServiceError.invalidURL }
        catch is CancellationError {}
        var truncated = matcher
        truncated.transport = { _ in try aiResponse("{}", finish: "length") }
        do { _ = try await truncated.identify(["title": "节目"]); throw ServiceError.invalidURL }
        catch is IFDAutoError {}
        print("auto match: identity, forged IDs, ambiguity, year, bounded pages, exact episode, key isolation, cancellation and truncated AI output passed")
    }
}
