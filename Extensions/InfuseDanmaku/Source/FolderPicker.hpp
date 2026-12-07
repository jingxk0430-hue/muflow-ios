#pragma once
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

// Only the verified Infuse folder service is replaced. File/XML import, media
// enumeration and the host's bookmark/storage implementation remain with Infuse.
typedef void (^IFDFolderCompletion)(NSURL *);
static const void *IFDFolderSessionKey=&IFDFolderSessionKey;

static void IFDFolderTrace(NSString *stage) {
    NSLog(@"[InfuseDanmaku folder 0.4.1] %@",stage);
    // Do not record directory paths, names, URLs or selected folder contents.
    NSString *root=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    if (!root) return;
    NSString *path=[root stringByAppendingPathComponent:@"Infuse-folder-diagnostics.txt"];
    NSString *line=[NSString stringWithFormat:@"%@ 0.4.1 %@\n",NSDate.date,stage];
    NSData *data=[line dataUsingEncoding:NSUTF8StringEncoding];
    NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path];
    if (!file) { [data writeToFile:path atomically:YES]; return; }
    NSError *error=nil;
    unsigned long long length=0;
    if ([file seekToEndReturningOffset:&length error:&error]) {
        if (length>65536) { [file truncateAtOffset:0 error:&error]; [file seekToOffset:0 error:&error]; }
        if (!error) [file writeData:data error:&error];
    }
    [file closeAndReturnError:nil];
}

@interface IFDFolderSession : NSObject <UIDocumentPickerDelegate,UIAdaptivePresentationControllerDelegate>
@property(nonatomic,weak) id service;
@property(nonatomic,weak) UIViewController *presenter;
@property(nonatomic,strong) UIDocumentPickerViewController *picker;
@property(nonatomic,copy) IFDFolderCompletion completion;
@property(nonatomic) BOOL finished;
- (void)finish:(NSURL *)url animated:(BOOL)animated;
- (void)showFrom:(UIViewController *)presenter directory:(NSURL *)url;
@end

@implementation IFDFolderSession
- (void)showFrom:(UIViewController *)presenter directory:(NSURL *)url {
    NSAssert(NSThread.isMainThread,@"Folder UI must run on the main thread");
    if (self.finished) return;
    if (![presenter isKindOfClass:UIViewController.class]) {
        IFDFolderTrace(@"presenter-missing"); [self finish:nil animated:NO]; return;
    }
    while (presenter.presentedViewController && !presenter.presentedViewController.isBeingDismissed)
        presenter=presenter.presentedViewController;
    self.presenter=presenter;
    // A directory grant is in-place access, never an import/copy of its files.
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
    picker.allowsMultipleSelection=NO;
    picker.shouldShowFileExtensions=YES;
    if (url.isFileURL) picker.directoryURL=url;
    picker.delegate=self;
    self.picker=picker;
    picker.presentationController.delegate=self;
    IFDFolderTrace(@"present folder-only open-in-place delegate-retained");
    [presenter presentViewController:picker animated:YES completion:^{
        picker.presentationController.delegate=self;
        IFDFolderTrace(@"presented");
    }];
}
- (void)finish:(NSURL *)url animated:(BOOL)animated {
    NSAssert(NSThread.isMainThread,@"Folder completion must run on the main thread");
    if (self.finished) return;
    self.finished=YES;
    IFDFolderCompletion completion=self.completion;
    self.completion=nil;
    UIDocumentPickerViewController *picker=self.picker;
    picker.delegate=nil;
    picker.presentationController.delegate=nil;
    self.picker=nil;
    // Keep the association until dismissal completes so a second request cannot
    // present over the departing picker. Capture self until delivery is done.
    void (^deliver)(void)=^{
        if (objc_getAssociatedObject(self.service,IFDFolderSessionKey)==self)
            objc_setAssociatedObject(self.service,IFDFolderSessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        IFDFolderTrace(url?@"deliver directory-url to host":@"deliver cancel to host");
        // The host receives the original security-scoped directory URL and
        // remains responsible for creating/persisting its own bookmark.
        BOOL scoped=url?[url startAccessingSecurityScopedResource]:NO;
        @try { if (completion) completion(url); }
        @finally { if (scoped) [url stopAccessingSecurityScopedResource]; }
    };
    if (picker.presentingViewController) [picker dismissViewControllerAnimated:animated completion:deliver];
    else deliver();
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.finished || picker!=self.picker) return;
    IFDFolderTrace([NSString stringWithFormat:@"did-pick count=%lu",(unsigned long)urls.count]);
    // Do not enumerate the selected tree, copy files, or replace the URL with a
    // path. Converting it loses the system's security-scoped grant.
    NSURL *url=urls.count==1?urls.firstObject:nil;
    if (!url.isFileURL) { IFDFolderTrace(@"invalid directory response"); [self finish:nil animated:YES]; return; }
    [self finish:url animated:YES];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker {
    if (picker!=self.picker) return;
    IFDFolderTrace(@"picker-cancelled"); [self finish:nil animated:YES];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    IFDFolderTrace(@"presentation-dismissed"); [self finish:nil animated:NO];
}
@end

static BOOL IFDFolderMethodMatches(Method method,BOOL opening) {
    if (!method || method_getNumberOfArguments(method)!=(opening?5u:3u)) return NO;
    char type[128]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,"v")) return NO;
    if (opening) {
        for (unsigned int index=2;index<5;index++) {
            method_getArgumentType(method,index,type,sizeof(type));
            if (type[0]!='@' || (index==4 && type[1]!='?')) return NO;
        }
    } else {
        method_getArgumentType(method,2,type,sizeof(type));
        if (strcmp(type,@encode(BOOL))) return NO;
    }
    return YES;
}

static BOOL IFDInstallFolderPickerClass(Class cls) {
    if (!cls) return NO;
    static NSMutableSet<NSString *> *installed;
    if (!installed) installed=[NSMutableSet set];
    NSString *name=NSStringFromClass(cls);
    if ([installed containsObject:name]) return YES;
    SEL open=NSSelectorFromString(@"showFolderPickerWithUrl:from:completion:");
    SEL hide=NSSelectorFromString(@"hideDocumentPickerWithAnimated:");
    Method opening=class_getInstanceMethod(cls,open),hiding=class_getInstanceMethod(cls,hide);
    if (!IFDFolderMethodMatches(opening,YES) || !IFDFolderMethodMatches(hiding,NO)) {
        IFDFolderTrace(@"host ABI unavailable; original folder service preserved"); return NO;
    }
    IMP originalHide=method_getImplementation(hiding);
    IMP replacement=imp_implementationWithBlock(^(id service,NSURL *directory,UIViewController *presenter,IFDFolderCompletion completion){
        void (^begin)(void)=^{
            IFDFolderSession *existing=objc_getAssociatedObject(service,IFDFolderSessionKey);
            if (existing) {
                // Keep the outstanding request intact. Its completion must not
                // receive the second request's URL or a premature cancellation.
                IFDFolderTrace(@"duplicate request ignored");
                return;
            }
            IFDFolderSession *session=[IFDFolderSession new];
            session.service=service; session.completion=completion;
            objc_setAssociatedObject(service,IFDFolderSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [session showFrom:presenter directory:directory];
        };
        if (NSThread.isMainThread) begin(); else dispatch_async(dispatch_get_main_queue(),begin);
    });
    IMP hideReplacement=imp_implementationWithBlock(^(id service,BOOL animated){
        void (^close)(void)=^{
            IFDFolderSession *session=objc_getAssociatedObject(service,IFDFolderSessionKey);
            [session finish:nil animated:animated];
            ((void(*)(id,SEL,BOOL))originalHide)(service,hide,animated);
        };
        if (NSThread.isMainThread) close(); else dispatch_async(dispatch_get_main_queue(),close);
    });
    if (!class_addMethod(cls,open,replacement,method_getTypeEncoding(opening)))
        method_setImplementation(class_getInstanceMethod(cls,open),replacement);
    if (!class_addMethod(cls,hide,hideReplacement,method_getTypeEncoding(hiding)))
        method_setImplementation(class_getInstanceMethod(cls,hide),hideReplacement);
    [installed addObject:name];
    IFDFolderTrace(@"native folder-service replacement installed");
    return YES;
}

static void IFDInstallFolderPicker(void) {
    IFDInstallFolderPickerClass(NSClassFromString(@"_TtC6infuse24DocumentPickerServiceIOS"));
}
