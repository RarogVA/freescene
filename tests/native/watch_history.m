#import "../../macos/Native/FSWatchHistory.h"
int main(void) { @autoreleasepool {
    NSCAssert(NSProcessInfo.processInfo.environment[@"FREESCENE_DATA"], @"Use an isolated profile");
    NSDictionary *base=@{@"title":@"Series",@"sourceType":@"torrent",@"provider":@"Zona"};
    FSWatchLaunch *clock=[FSWatchLaunch new];[clock select:@"torrent:abc:1" metadata:base];
    [clock sample:YES at:0];[clock sample:YES at:1];[clock sample:NO at:2.999];
    NSCAssert([FSWatchSnapshot()[@"entries"] count]==0,@"Less than 3 seconds is absent");
    [clock sample:NO at:100];[clock sample:YES at:101];[clock sample:YES at:101.01];
    NSCAssert([FSWatchSnapshot()[@"entries"] count]==1,@"Three seconds accumulated excluding pause");
    NSNumber *time=FSWatchSnapshot()[@"entries"][0][@"watchedAt"];[clock sample:YES at:102];
    NSCAssert([time isEqual:FSWatchSnapshot()[@"entries"][0][@"watchedAt"]],@"Once per launch");
    FSWatchRecord(@"torrent:abc:1",@{@"title":@"Series",@"sourceType":@"torrent",@"subtitle":@"/private/Series.S01E01.mkv",@"url":@"https://secret/?token=yes"},2000);
    FSWatchRecord(@"torrent:abc:2",base,3000);
    NSArray *entries=FSWatchSnapshot()[@"entries"];
    NSCAssert(entries.count==2 && [entries[0][@"id"] isEqual:FSWatchHash(@"torrent:abc:2")],@"Distinct files sorted");
    NSCAssert([entries[1][@"provider"] isEqual:@"Zona"] && [entries[1][@"subtitle"] isEqual:@"Series.S01E01.mkv"],@"Merge known fields and basename only");
    NSCAssert(!entries[1][@"url"],@"No URL stored");
    NSCAssert([FSWatchRemove(@[entries[0][@"id"]]) integerValue]==1,@"Delete only requested entry");
    NSCAssert(FSWatchRemove(@[@"invalid"])==nil,@"Reject invalid ids");
    for(int i=0;i<502;i++)FSWatchRecord([NSString stringWithFormat:@"file:%d",i],base,4000+i);
    entries=FSWatchSnapshot()[@"entries"];
    NSCAssert(entries.count==500 && [entries[0][@"watchedAt"] integerValue]==4501,@"Bounded and newest first");
    [@"{broken" writeToFile:FSWatchHistoryPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSCAssert([FSWatchSnapshot()[@"entries"] count]==0,@"Corrupt store recovers");
    NSCAssert(FSWatchRecord(@"fresh",base,6000),@"Can write after corruption");
    NSDictionary *source=@{@"title":@"Series",@"sourceType":@"provider",@"catalogId":@"kino-web:/series/test.html",@"catalogKind":@"series",@"catalogName":@"Series",@"catalogYear":@2026,@"sourceProvider":@"example",@"sourceId":@"web:/series/test.html:1",@"webEpisodeIndex":@4,@"webPlayer":@2,@"url":@"https://expired/?token=secret"};
    NSCAssert(FSWatchRecord(@"source",source,7000),@"Stable source saved");
    NSDictionary *saved=FSWatchSnapshot()[@"entries"][0];
    NSCAssert([saved[@"catalogId"] isEqual:source[@"catalogId"]] && [saved[@"webEpisodeIndex"] isEqual:@4] && !saved[@"url"],@"Stable replay fields only");
    FSWatchLaunch *first=[FSWatchLaunch new];[first select:@"source" metadata:source];
    [first sample:YES at:10];[first sample:YES at:13];
    [first observePosition:90000 duration:200000 ended:NO];
    [first select:@"next" metadata:source];
    NSCAssert(![first takeResumeForDuration:200000],@"Never seek another episode");
    FSWatchLaunch *reopened=[FSWatchLaunch new];[reopened select:@"source" metadata:source];
    NSCAssert(![reopened takeResumeForDuration:15000],@"Skip a short preroll");
    NSCAssert([reopened takeResumeForDuration:200000]==90000 && ![reopened takeResumeForDuration:200000],@"Persist across launches, seek once");
    [reopened sample:YES at:15];[reopened sample:YES at:18];
    [reopened observePosition:125000 duration:0 ended:NO];[reopened flush];
    saved=FSWatchSnapshot()[@"entries"][0];
    NSCAssert([saved[@"positionMs"] isEqual:@125000] && [saved[@"durationMs"] isEqual:@0],@"Unknown length retains time only");
    [reopened observePosition:150000 duration:200000 ended:NO];
    [reopened observePosition:0 duration:0 ended:YES];
    NSCAssert(!FSWatchSnapshot()[@"entries"][0][@"positionMs"],@"Completion clears the bookmark, not the history");
    [reopened observePosition:45000 duration:70000 ended:NO];
    FSWatchRemove(@[saved[@"id"]]);[reopened flush];
    NSCAssert([FSWatchSnapshot()[@"entries"] count]==1,@"Late callback cannot recreate a deleted record");
    NSCAssert(FSWatchRecord(@"source",source,8000),@"Reopened history");
    NSCAssert(!FSWatchSaveProgress(@"source",7000,35000,60000),@"Reject a stale writer");
    NSCAssert(FSWatchSaveProgress(@"source",8000,40000,40000) && !FSWatchSnapshot()[@"entries"][0][@"positionMs"],@"Reject a completed time");
    NSMutableDictionary *bad=[source mutableCopy];bad[@"id"]=FSWatchHash(@"source");bad[@"watchedAt"]=@9000;
    for(id malformed in @[@YES,@-1,@604800001,@1000.5,@"50000",NSNull.null]) {
        bad[@"positionMs"]=malformed;
        NSCAssert(FSWatchWrite(@[bad]) && !FSWatchSnapshot()[@"entries"][0][@"positionMs"],@"Ignore corrupt bookmarks");
    }
    puts("watch history: three-second threshold, pause, deduplication, removal, metadata, limit and corruption passed");
} return 0; }
