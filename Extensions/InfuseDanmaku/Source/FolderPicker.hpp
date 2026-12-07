#pragma once
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static const void *IFDFolderSessionKey=&IFDFolderSessionKey;
static __weak id IFDFolderActiveService;
static IMP IFDFolderOriginalPresent;

static void IFDFolderTrace(NSString *stage) {
    NSLog(@"[InfuseDanmaku folder 0.4.3] %@",stage);
    NSString *root=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
    if (!root) return;
    NSString *path=[root stringByAppendingPathComponent:@"Infuse-folder-diagnostics.txt"];
    NSData *data=[[NSString stringWithFormat:@"%@ 0.4.3 %@\n",NSDate.date,stage] dataUsingEncoding:NSUTF8StringEncoding];
    NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path];
    if (!file) { [data writeToFile:path atomically:YES]; return; }
    NSError *error=nil; unsigned long long length=0;
    if ([file seekToEndReturningOffset:&length error:&error]) {
        if (length>65536) { [file truncateAtOffset:0 error:&error]; [file seekToOffset:0 error:&error]; }
        if (!error) [file writeData:data error:&error];
    }
    [file closeAndReturnError:nil];
}

// The host's completion parameter is opaque: it receives a saved share object,
// not the selected NSURL. Never call it ourselves or bypass host validation,
// security-scope management, repository insertion, bookmark creation or alerts.
@interface IFDFolderSession : NSObject <UIDocumentPickerDelegate>
@property(nonatomic,weak) id service;
@property(nonatomic,weak) UIDocumentPickerViewController *picker;
@property(nonatomic,strong) id<UIDocumentPickerDelegate> downstream;
@property(nonatomic) BOOL finished;
- (void)hostClosed;
@end

@implementation IFDFolderSession
- (void)releaseHost {
    self.downstream=nil;
    if (objc_getAssociatedObject(self.service,IFDFolderSessionKey)==self)
        objc_setAssociatedObject(self.service,IFDFolderSessionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The picker retains this lightweight, finished delegate until it goes away.
    // Its picker reference is weak, so there is no picker/delegate retain cycle.
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.finished || picker!=self.picker) return;
    self.finished=YES;
    id<UIDocumentPickerDelegate> target=self.downstream;
    IFDFolderTrace([NSString stringWithFormat:@"did-pick count=%lu; forward original directory result",(unsigned long)urls.count]);
    @try {
        if ([target respondsToSelector:@selector(documentPicker:didPickDocumentsAtURLs:)])
            [target documentPicker:picker didPickDocumentsAtURLs:urls];
        else if (urls.count==1 && [target respondsToSelector:@selector(documentPicker:didPickDocumentAtURL:)])
            [target documentPicker:picker didPickDocumentAtURL:urls.firstObject];
        else IFDFolderTrace(@"host directory delegate unavailable");
    } @finally { [self releaseHost]; }
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentAtURL:(NSURL *)url {
    [self documentPicker:picker didPickDocumentsAtURLs:url?@[url]:@[]];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker {
    if (self.finished || picker!=self.picker) return;
    self.finished=YES;
    id<UIDocumentPickerDelegate> target=self.downstream;
    IFDFolderTrace(@"cancel; forward original delegate");
    @try {
        if ([target respondsToSelector:@selector(documentPickerWasCancelled:)])
            [target documentPickerWasCancelled:picker];
    } @finally { [self releaseHost]; }
}
- (void)hostClosed {
    if (self.finished) return;
    self.finished=YES;
    IFDFolderTrace(@"host closed folder picker");
    [self releaseHost];
}
@end

static void IFDRetainFolderDelegate(UIDocumentPickerViewController *picker,id service) {
    id<UIDocumentPickerDelegate> downstream=picker.delegate;
    if (!downstream || [downstream isKindOfClass:IFDFolderSession.class] ||
        picker.documentPickerMode!=UIDocumentPickerModeOpen) {
        IFDFolderTrace(@"unexpected folder picker; original preserved"); return;
    }
    IFDFolderSession *session=[IFDFolderSession new];
    session.service=service; session.picker=picker; session.downstream=downstream;
    objc_setAssociatedObject(service,IFDFolderSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(picker,IFDFolderSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Explicit protocol methods make optional callback discovery independent of
    // the host's dynamic Rx delegate proxy. The original proxy stays retained.
    picker.delegate=session;
    IFDFolderTrace(@"present original folder-only in-place picker; forwarding delegate retained");
}

static void IFDInstallFolderPresentationHook(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        Method method=class_getInstanceMethod(UIViewController.class,@selector(presentViewController:animated:completion:));
        IFDFolderOriginalPresent=method_getImplementation(method);
        method_setImplementation(method,imp_implementationWithBlock(^(UIViewController *presenter,UIViewController *controller,BOOL animated,id completion){
            // Scope is the synchronous call from the verified folder service;
            // file/XML pickers and every unrelated presentation pass through.
            id service=NSThread.isMainThread?IFDFolderActiveService:nil;
            if (service && [controller isKindOfClass:UIDocumentPickerViewController.class])
                IFDRetainFolderDelegate((UIDocumentPickerViewController *)controller,service);
            ((void(*)(id,SEL,id,BOOL,id))IFDFolderOriginalPresent)(presenter,@selector(presentViewController:animated:completion:),controller,animated,completion);
        }));
    });
}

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
    IFDInstallFolderPresentationHook();
    IMP originalOpen=method_getImplementation(opening),originalHide=method_getImplementation(hiding);
    IMP replacement=imp_implementationWithBlock(^(id service,NSURL *directory,UIViewController *presenter,id completion){
        // The parameter's verified ABI is a block, although its argument is
        // deliberately opaque here. Copy before a possible main-queue handoff.
        id retainedCompletion=[completion copy];
        void (^begin)(void)=^{
            IFDFolderSession *existing=objc_getAssociatedObject(service,IFDFolderSessionKey);
            if (existing && !existing.finished && existing.picker) {
                IFDFolderTrace(@"duplicate request ignored"); return;
            }
            id previous=IFDFolderActiveService;
            IFDFolderActiveService=service;
            @try {
                ((void(*)(id,SEL,id,id,id))originalOpen)(service,open,directory,presenter,retainedCompletion);
            } @finally { IFDFolderActiveService=previous; }
        };
        if (NSThread.isMainThread) begin(); else dispatch_async(dispatch_get_main_queue(),begin);
    });
    IMP hideReplacement=imp_implementationWithBlock(^(id service,BOOL animated){
        void (^close)(void)=^{
            IFDFolderSession *session=objc_getAssociatedObject(service,IFDFolderSessionKey);
            [session hostClosed];
            ((void(*)(id,SEL,BOOL))originalHide)(service,hide,animated);
        };
        if (NSThread.isMainThread) close(); else dispatch_async(dispatch_get_main_queue(),close);
    });
    if (!class_addMethod(cls,open,replacement,method_getTypeEncoding(opening)))
        method_setImplementation(class_getInstanceMethod(cls,open),replacement);
    if (!class_addMethod(cls,hide,hideReplacement,method_getTypeEncoding(hiding)))
        method_setImplementation(class_getInstanceMethod(cls,hide),hideReplacement);
    [installed addObject:name];
    IFDFolderTrace(@"native folder delegate compatibility installed; host save pipeline preserved");
    return YES;
}
static void IFDInstallFolderPicker(void) {
    IFDInstallFolderPickerClass(NSClassFromString(@"_TtC6infuse24DocumentPickerServiceIOS"));
}
