// Exercise the actual UIKit composition, parser and asynchronous bitmap path.
#import "../Source/InfuseDanmaku.mm"
#include <cassert>
#import "folder_picker_test.hpp"
@implementation IFDOnlineSourceBridge
+ (NSProgress *)loadSourceURL:(NSString *)source completion:(void (^)(NSDictionary *,NSError *))completion {
    (void)source;(void)completion;return nil;
}
@end
static BOOL IFDTestAIEnabled=NO;
static NSUInteger IFDTestAIRequests=0;
static void (^IFDTestAICompletion)(NSDictionary *,NSError *);
static NSDictionary *IFDTestMetadata;
static BOOL IFDTestRefresh;
@implementation IFDAutoMatchBridge
+ (BOOL)hasAPIKey{return IFDTestAIEnabled;}
+ (BOOL)saveAPIKey:(NSString *)key{(void)key;return NO;}
+ (NSString *)modelName{return @"fixture";}
+ (BOOL)saveModelName:(NSString *)model{(void)model;return NO;}
+ (NSProgress *)loadMetadata:(NSDictionary *)metadata refresh:(BOOL)refresh completion:(void (^)(NSDictionary *,NSError *))completion {
    IFDTestMetadata=[metadata copy];IFDTestRefresh=refresh;++IFDTestAIRequests;IFDTestAICompletion=[completion copy];return [NSProgress progressWithTotalUnitCount:1];
}
@end
@interface IFDTestPlayer : NSObject
@property double currentTime;
@property BOOL isPaused;
@property float playbackRate;
@end
@implementation IFDTestPlayer
@end
@interface IFDTestController : UIViewController
@property(nonatomic,strong) IFDTestPlayer *player;
@property(nonatomic,strong) id modelContainer;
@end
@implementation IFDTestController
@end
@interface IFDTestMetadataNode : NSObject
@property(nonatomic,strong) id currentItem;
@property(nonatomic,strong) id vfsItem;
@property(nonatomic,strong) id metadata;
@property(nonatomic,copy) NSString *seriesName;
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy) NSString *fileName;
@property(nonatomic,strong) NSNumber *seasonNumber;
@property(nonatomic,strong) NSNumber *episodeNumber;
@end
@implementation IFDTestMetadataNode
@end
@interface IFDTestBadMetadataNode : NSObject
- (double)currentItem;
@end
@implementation IFDTestBadMetadataNode
- (double)currentItem{return 3.14;}
@end
static void IFDVerifyCurrentMetadata(IFDTestController *controller){
    IFDTestMetadataNode *model=[IFDTestMetadataNode new],*item=[IFDTestMetadataNode new],*vfs=[IFDTestMetadataNode new],*asset=[IFDTestMetadataNode new];
    model.currentItem=item;item.vfsItem=vfs;vfs.metadata=asset;
    asset.seriesName=@"一人之下";asset.title=@"这是单集标题";asset.seasonNumber=@6;asset.episodeNumber=@18;
    vfs.fileName=@"/private/library/一人之下S01E01.mp4";
    controller.modelContainer=model;
    NSDictionary *snapshot=IFDHostMetadata(controller);
    assert([snapshot[@"current.seriesName"] isEqual:@"一人之下"]&&[snapshot[@"current.seasonNumber"] isEqual:@"6"]&&[snapshot[@"current.episodeNumber"] isEqual:@"18"]);
    assert([snapshot.allValues containsObject:@"一人之下S01E01.mp4"]);
    for(NSString *value in snapshot.allValues)assert(![value containsString:@"/private"]);
    controller.modelContainer=[IFDTestBadMetadataNode new];
    assert(IFDHostMetadata(controller)[@"current.seriesName"]==nil);
    controller.modelContainer=nil;
}
@interface IFDTestApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) IFDSession *session;
@end
@implementation IFDTestApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)app;(void)options;
    IFDVerifyFolderPicker();
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    IFDTestController *vc=[IFDTestController new];vc.player=[IFDTestPlayer new];
    IFDVerifyCurrentMetadata(vc);
    vc.player.currentTime=7.25;vc.player.isPaused=YES;vc.player.playbackRate=1;
    self.window.rootViewController=vc;[self.window makeKeyAndVisible];vc.view.backgroundColor=[UIColor colorWithWhite:.08 alpha:1];
    self.session=[[IFDSession alloc] initWithController:vc];[self.session start];
    NSData *data=[NSData dataWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"effects-demo" ofType:@"xml"]];
    IFDXMLReader *reader=[IFDXMLReader new];NSXMLParser *parser=[[NSXMLParser alloc] initWithData:data];parser.delegate=reader;
    assert([parser parse]&&reader.comments.count==6);self.session.comments=reader.comments;[self.session rebuild];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{[self verify];});
    return YES;
}
- (void)verify {
    assert(self.session.clockAvailable&&self.session.labels.count>=3&&self.session.pendingImages.count==0);
    NSUInteger advanced=0,styled=0;
    for(IFDRenderLabel *label in self.session.labels.allValues) {
        assert(label.ink&&label.fallback==nil);
        if(label.advancedAnimation){++advanced;assert([label.layer animationForKey:ifd::effectKey].speed==0);}
        if(label.styleActive){++styled;assert(label.animatedLayers.count>0);}
    }
    assert(advanced==2&&styled>=1);
    NSString *directory=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds];
    UIImage *image=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *c){[self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES];}];
    [UIImagePNGRepresentation(image) writeToFile:[directory stringByAppendingPathComponent:@"effect-ui-preview.png"] atomically:YES];
    // Seek backwards through the real session; old advanced layers must leave.
    IFDTestController *vc=(IFDTestController *)self.window.rootViewController;vc.player.currentTime=3.25;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        for(IFDRenderLabel *label in self.session.labels.allValues)assert(!label.advancedAnimation);
        self.session.effectsEnabled=NO;[self.session rebuild];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            for(IFDRenderLabel *label in self.session.labels.allValues)assert(!label.styleActive&&label.animatedLayers.count==0);
            [self verifyBASWithAdvanced:advanced styled:styled];
        });
    });
}
- (void)verifyBASWithAdvanced:(NSUInteger)advanced styled:(NSUInteger)styled {
    // Native contract regressions beyond the language parser: cumulative text
    // states, intrinsic SVG ratio, discrete boundaries and physical resolution.
    IFDBASDocument *states=[IFDBASDocument parse:@"def text t {content=\"A\" textShadow=0} set t {content=\"B\"} 0s then set t {fontFamily=\"serif\"} 1s"];
    IFDBASPrepared *prepared=[IFDBASPrepared prepare:states size:self.window.bounds.size scale:3];
    assert(!prepared.error&&prepared.nodes[0][@"images"][@"B|serif|1"]);
    IFDBASDocument *geometry=[IFDBASDocument parse:@"def path p {d=\"M0 0H24V24Z\" viewBox=\"0 0 24 24\" width=20%}"];
    prepared=[IFDBASPrepared prepare:geometry size:self.window.bounds.size scale:3];assert(!prepared.error);
    CGRect square=[prepared.nodes[0][@"values"][@"bounds"][0] CGRectValue];assert(fabs(square.size.width-square.size.height)<.001);
    IFDBASDocument *large=[IFDBASDocument parse:@"def text t {content=\"清晰字号\" fontSize=80 scale=1.5 textShadow=0} set t {alpha=0} 1s,\"step-end\""];
    prepared=[IFDBASPrepared prepare:large size:self.window.bounds.size scale:3];assert(!prepared.error);
    IFDBASImage *asset=[prepared.nodes[0][@"images"][@"清晰字号|SimHei|1"] objectForKey:@"fill"];
    assert(CGImageGetWidth(asset.image)>=floor(asset.size.width*3*120/64));
    NSArray *times=prepared.nodes[0][@"times"];BOOL hasEdge=NO;
    for(NSUInteger i=1;i<times.count;++i)if(fabs([times[i] doubleValue]-1./large->scene.duration)<1e-9&&[times[i] doubleValue]-[times[i-1] doubleValue]<1e-5)hasEdge=YES;
    assert(hasEdge);
    NSString *source=[NSString stringWithContentsOfFile:[NSBundle.mainBundle pathForResource:@"bas-native-demo" ofType:@"bas"] encoding:NSUTF8StringEncoding error:nil];
    IFDBASDocument *document=[IFDBASDocument parse:source];assert(document.error==nil&&document->scene.nodes.size()==4);
    IFDComment *comment=[IFDComment new];comment.bas=document;comment.mode=9;comment.time=0;comment.text=@"BAS";
    IFDTestController *vc=(IFDTestController *)self.window.rootViewController;vc.player.currentTime=3;vc.player.isPaused=YES;
    self.session.comments=@[comment];self.session.effectsEnabled=YES;[self.session rebuild];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        assert(self.session.labels.count==0&&self.session.sceneLayers.count==1&&self.session.pendingScenes.count==0);
        IFDBASLayer *scene=self.session.sceneLayers[@0];assert(scene.root.sublayers.count==3); // caption is nested under title
        for(CALayer *layer in scene.layers)assert([layer animationForKey:ifd::effectKey].speed==0);
        CALayer *title=scene.root.sublayers[0];assert(title.sublayers.count==2); // ink + child caption
        CGPoint p=((CALayer *)title.presentationLayer).position;assert(fabs(p.x-self.window.bounds.size.width*.5)<1);
        NSString *directory=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds];
        UIImage *image=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *c){[self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES];}];
        [UIImagePNGRepresentation(image) writeToFile:[directory stringByAppendingPathComponent:@"bas-ui-preview.png"] atomically:YES];
        [self verifyMaskWithAdvanced:advanced styled:styled];
    });
}
- (void)verifyMaskWithAdvanced:(NSUInteger)advanced styled:(NSUInteger)styled {
    NSData *maskData=[[NSData alloc] initWithBase64EncodedString:@"TUFTSwAAAAECAAAAAAAAAQAAAAAAAAAAAAAAAAAAACB4nGNgYJjFAAY8timJJYlWmbmJ6an6xWXp2hW5OdZJicWpZiY6AR5+RlGVTkaJ4WHGgbmWJgHBnuWeLo7pviGRQDq73DPLxCLZ3c0g0dkpNzG8otgnwsswyT3U0jM3zCgq3LQsyj0w09M90NIz2wCo3skTpC8sK7s82MUpMSQkGSgWCmRnQ8WSy8MzPcsCssrLko2j8gLSbW0BHls02w==" options:0];
    self.session.biliMask=[[IFDBiliMask alloc] initWithData:maskData fps:15];assert(self.session.biliMask);
    [self.session resetMask];
    NSString *directory=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    IFDTestController *vc=(IFDTestController *)self.window.rootViewController;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        assert(self.session.maskImage&&self.session.overlay.layer.mask&&self.session.maskError==nil);
        vc.player.currentTime=10;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            assert(self.session.sceneLayers.count==0&&self.session.overlay.layer.mask==nil);vc.player.currentTime=3;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                assert(self.session.sceneLayers.count==1);self.session.effectsEnabled=NO;[self.session rebuild];assert(self.session.sceneLayers.count==0);
                [self.session stop];assert(self.session.labels.count==0&&self.session.sceneLayers.count==0&&self.session.displayLink==nil);
                [self verifyAutoMatchTransitions];
                [self verifyChat:^{
            NSData *result=[NSJSONSerialization dataWithJSONObject:@{@"passed":@YES,@"advancedLayers":@(advanced),@"styledLayers":@(styled),@"checks":@[@"XML",@"background bitmap delivery",@"paused layer composition",@"backward seek",@"effect disable",@"BAS native text/path/button",@"BAS parent bounds",@"BAS paused compositor",@"BAS expired and backward seek",@"SVG mask worker delivery and stale frame clear",@"stop cleanup",@"stable metadata auto trigger",@"next episode cancels old AI",@"stale AI completion discarded",@"stop cancels AI",@"match failure diagnostics and menu"]} options:NSJSONWritingPrettyPrinted error:nil];
            NSMutableDictionary *readback=[[NSJSONSerialization JSONObjectWithData:result options:0 error:nil] mutableCopy];
            readback[@"folderPickerChecks"]=@[@"original folder-only open-in-place picker",@"retained host delegate after autorelease pool",@"original directory URL and child bytes unchanged",@"host saves connection before UI completion",@"modern and legacy selection, cancel, host close and retry",@"duplicate request protection",@"unrelated file pickers unchanged",@"unsupported host ABI preserved"];
            readback[@"chatChecks"]=@[@"native sheet and menu",@"text send with bounded context",@"new query cancels old request",@"late reply ignored",@"accepted comments report in chat",@"follow-up receives matched identity",@"cancel and late completion",@"keyboard-safe layout and dismiss"];
            readback[@"metadataChecks"]=@[@"verified modelContainer/currentItem/vfsItem/metadata selector chain",@"seriesName and NSNumber season/episode",@"path reduced to basename",@"invalid getter ABI skipped",@"actual host values in current-video summary"];
            result=[NSJSONSerialization dataWithJSONObject:readback options:NSJSONWritingPrettyPrinted error:nil];
            [result writeToFile:[directory stringByAppendingPathComponent:@"effect-ui-result.json"] atomically:YES];
                }];
            });
        });
    });
}
- (void)verifyAutoMatchTransitions {
    IFDTestController *vc=(IFDTestController *)self.window.rootViewController;
    self.session.autoEnabled=YES;self.session.enabled=YES;self.session.manualSelection=NO;
    IFDTestAIEnabled=YES;vc.title=@"Fixture.S01E01.mkv";
    [self.session pollMetadata];[self.session pollMetadata];
    assert(IFDTestAIRequests==1&&self.session.onlineProgress);
    [self.session pollMetadata];assert(IFDTestAIRequests==1);
    NSProgress *old=self.session.onlineProgress;
    void (^first)(NSDictionary *,NSError *)=IFDTestAICompletion;
    vc.title=@"Fixture.S01E02.mkv";[self.session pollMetadata];
    assert(old.cancelled&&self.session.comments.count==0&&self.session.onlineProgress==nil);
    NSDictionary *late=@{@"comments":@[@{@"time":@1,@"mode":@1,@"text":@"old episode",@"color":@16777215}]};
    first(late,nil);assert(self.session.comments.count==0&&self.session.onlineProgress==nil);
    [self.session pollMetadata];assert(IFDTestAIRequests==2);
    NSProgress *second=self.session.onlineProgress;
    void (^last)(NSDictionary *,NSError *)=IFDTestAICompletion;
    [self.session stop];last(late,nil);
    assert(second.cancelled&&self.session.onlineProgress==nil&&self.session.comments.count==0&&self.session.metadataTimer==nil);
    [self.session matchMetadata:@{@"title":@"Fixture.S06E01"}];
    NSDictionary *diagnostics=@{@"identity":@{@"title":@"Fixture",@"season":@6,@"episode":@1},@"pagesChecked":@1,@"candidateCount":@1,@"sourceAttempts":@1,@"attempts":@[]};
    NSError *failure=[NSError errorWithDomain:@"fixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"已找到作品，但来源弹幕未取得",@"IFDAutoDiagnostics":diagnostics}];
    IFDTestAICompletion(nil,failure);
    assert([self.session.autoDiagnostics isEqual:diagnostics]&&[self.session.autoStatus containsString:@"来源弹幕"]);
    BOOL detailsMenu=NO;
    for(UIMenuElement *item in self.session.controlsMenu.children)if([item.title isEqual:@"查看识别与匹配详情"])detailsMenu=YES;
    assert(detailsMenu);assert([[self.session currentMetadataSummary] containsString:@"Fixture.S01E02.mkv"]);[self.session stop];
    IFDTestAICompletion=nil;IFDTestAIEnabled=NO;
}
- (void)verifyChat:(void (^)(void))done {
    BOOL menu=NO;for(UIMenuElement *item in self.session.controlsMenu.children)if([item.title isEqual:@"聊天找弹幕"])menu=YES;assert(menu);
    [self.session openDanmakuChat];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        UINavigationController *nav=(id)self.window.rootViewController.presentedViewController;
        IFDChatPanel *panel=(id)nav.viewControllers.firstObject;assert([panel isKindOfClass:IFDChatPanel.class]);
        assert(panel.input.bounds.size.height>=44&&panel.input.frame.size.width>50);
        panel.input.text=@"帮我找一人之下第六季第18集弹幕";[panel send];
        assert([IFDTestMetadata[@"userRequest"] containsString:@"第18集"]&&!IFDTestRefresh);
        NSProgress *old=self.session.onlineProgress;void (^late)(NSDictionary *,NSError *)=IFDTestAICompletion;
        panel.input.text=@"换第19集";[panel textFieldShouldReturn:panel.input];assert(old.cancelled);
        assert([IFDTestMetadata[@"previousRequest0"] containsString:@"第18集"]);
        late(nil,[NSError errorWithDomain:@"fixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"不应出现的旧回复"}]);
        assert(![panel.transcript.text containsString:@"不应出现的旧回复"]);
        NSDictionary *payload=@{@"comments":@[@{@"time":@1,@"mode":@1,@"text":@"聊天来源",@"color":@16777215}],@"failedSegments":@0,
            @"autoMatch":@{@"title":@"一人之下 第6季",@"season":@6,@"episode":@19,@"source":@"qq",@"url":@"https://v.qq.com/x/cover/test/video19.html"}};
        IFDTestAICompletion(payload,nil);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            assert(self.session.comments.count==1&&[panel.transcript.text containsString:@"已加载 1 条弹幕"]);
            panel.input.text=@"换第20集";[panel send];
            assert([IFDTestMetadata[@"previousEpisode"] isEqual:@"19"]);
            NSProgress *pending=self.session.onlineProgress;void (^stale)(NSDictionary *,NSError *)=IFDTestAICompletion;
            [panel cancelSearch];assert(pending.cancelled);stale(payload,nil);
            assert([panel.transcript.text containsString:@"已取消查找"]);
            [panel.input becomeFirstResponder];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            [self.window layoutIfNeeded];
            CGRect input=[panel.input convertRect:panel.input.bounds toView:panel.view];
            assert(CGRectGetMaxY(input)<=CGRectGetMinY(panel.view.keyboardLayoutGuide.layoutFrame));
            assert(input.size.width>panel.view.bounds.size.width*.6);
            [panel.input resignFirstResponder];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            NSString *directory=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
            UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithBounds:self.window.bounds];
            UIImage *image=[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *c){[self.window drawViewHierarchyInRect:self.window.bounds afterScreenUpdates:YES];}];
            [UIImagePNGRepresentation(image) writeToFile:[directory stringByAppendingPathComponent:@"chat-ui-preview.png"] atomically:YES];
            [panel close];assert(panel.closed);IFDTestAICompletion=nil;done();
            });
            });
        });
    });
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(IFDTestApp.class));}}
