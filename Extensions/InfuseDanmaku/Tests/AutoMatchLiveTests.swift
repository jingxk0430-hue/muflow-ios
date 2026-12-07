import Foundation

@main struct AutoMatchLiveTests {
    static func main() async throws {
        let matcher=IFDAutoMatcher(key:"",model:"MiniMax-M3.1-Flash",cache:IFDAutoCatalogCache())
        var records:[[String:Any]]=[]
        let searchRows=try await matcher.search("一人之下")
        let searchAvailable=searchRows.contains(where: { $0.title == "一人之下 第6季" && $0.links["qq"] != nil })
        let verifiedCover=IFDCandidate(id:"verified-mpv-s6",title:"一人之下 第6季",year:"2026",category:"动漫",links:["qq":"https://v.qq.com/x/cover/mzc00200fobieel/e4102vrv0ev.html"])
        // Same filenames and episodes as the actual local mpv acceptance run.
        // This executes the shipped Swift matcher and actual source loader.
        for episode in [18,6,17,19,25,26,1] {
            let start=Date()
            let metadata=["0.filename":"一人之下S06E\(String(format:"%02d",episode)).mp4"]
            let identity: IFDIdentity
            var candidate: IFDCandidate
            if searchAvailable {
                (identity,candidate)=try await matcher.match(metadata,sourceLoader:{ url in try await IFDOnlineSourceBridge.sourcePayload(url.absoluteString) })
            } else {
                // Record cloud search availability separately from the official
                // catalog/comment contract. The local CN search response is
                // replayed through the same Swift parser in the fixture suite.
                identity=try await matcher.identify(metadata);candidate=verifiedCover
                let url=try await matcher.episodeURL(identity,candidate:candidate,site:"qq")
                candidate.resolvedEpisodeURLs["qq"]=url
                candidate.acquiredPayload=try await IFDOnlineSourceBridge.sourcePayload(url.absoluteString)
            }
            guard identity.season==6,identity.episode==episode,let url=candidate.resolvedEpisodeURLs["qq"],
                  url.path.contains("/mzc00200fobieel/"),let payload=candidate.acquiredPayload,
                  let comments=payload["comments"] as? [[String:Any]],!comments.isEmpty,
                  (payload["failedSegments"] as? Int ?? 0)==0 else {
                throw ServiceError.rejected("Live Swift S06E\(episode) did not acquire complete source comments")
            }
            records.append(["season":6,"episode":episode,"url":url.absoluteString,"comments":comments.count,"failedSegments":0,"seconds":Date().timeIntervalSince(start)])
            print("Live Tencent S06E\(episode): \(comments.count) comments")
        }
        let first=try await matcher.identify(["filename":"一人之下S01E01.mp4"])
        let work=IFDCandidate(id:"verified-s1",title:"一人之下 国语",year:"2016",category:"动漫",links:["qq":"https://v.qq.com/x/cover/mzc00200a7qrcod/u00399oinu5.html"])
        let firstURL=try await matcher.episodeURL(first,candidate:work,site:"qq")
        let payload=try await IFDOnlineSourceBridge.sourcePayload(firstURL.absoluteString)
        guard let comments=payload["comments"] as? [[String:Any]],!comments.isEmpty,(payload["failedSegments"] as? Int ?? 0)==0 else {throw ServiceError.rejected("Live S01E01 failed")}
        records.append(["season":1,"episode":1,"url":firstURL.absoluteString,"comments":comments.count,"failedSegments":0,"knownCover":true])
        let result:[String:Any]=["passed":true,"realNetwork":true,"paidAIRequests":0,"cloudSearchCandidates":searchRows.count,"cloudSearchAvailable":searchAvailable,
            "catalogSeed":searchAvailable ? "live search" : "public cover independently verified by local mpv; cloud search unavailable","episodes":records]
        if CommandLine.arguments.count>1 {try JSONSerialization.data(withJSONObject:result,options:.prettyPrinted).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))}
        print("Swift real-network matching and source acquisition: all eight episodes passed")
    }
}
