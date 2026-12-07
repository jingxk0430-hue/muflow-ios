#import "../Source/FolderPicker.hpp"
#include <cassert>

@interface IFDFolderTestPresenter : UIViewController
@property(nonatomic,strong) UIViewController *recorded;
@end
@implementation IFDFolderTestPresenter
@end
static void IFDFolderRecordPresentation(id presenter,SEL selector,id controller,BOOL animated,id completion) {
    ((IFDFolderTestPresenter *)presenter).recorded=controller;
    if(completion)((void(^)(void))completion)();
}
@class IFDFolderTestService;
@interface IFDFolderTestDelegate : NSObject <UIDocumentPickerDelegate>
@property(nonatomic,weak) IFDFolderTestService *service;
@property(nonatomic,copy) void(^completion)(id);
@end
@interface IFDFolderTestService : NSObject
@property NSUInteger originalOpenCount;
@property NSUInteger originalHideCount;
@property NSUInteger cancelCount;
@property(nonatomic,strong) NSDictionary *savedConnection;
@property(nonatomic,weak) IFDFolderTestDelegate *lastDelegate;
@property(nonatomic,weak) IFDFolderTestPresenter *presenter;
- (void)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(void(^)(id))completion;
- (void)hideDocumentPickerWithAnimated:(BOOL)animated;
@end
@implementation IFDFolderTestDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self.service hideDocumentPickerWithAnimated:NO];
    // Model the host business pipeline: the UI completion gets a SAVED SHARE,
    // not an NSURL. A replacement that bypasses this must fail the regression.
    self.service.savedConnection=@{@"directoryURL":urls.firstObject,@"savedByOriginalHost":@YES};
    self.completion(self.service.savedConnection);
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker { self.service.cancelCount++; }
@end
@implementation IFDFolderTestService
- (void)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(void(^)(id))completion {
    self.originalOpenCount++; self.presenter=(IFDFolderTestPresenter *)presenter;
    UIDocumentPickerViewController *picker=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
    picker.directoryURL=url;picker.allowsMultipleSelection=NO;
    IFDFolderTestDelegate *delegate=[IFDFolderTestDelegate new];
    delegate.service=self;delegate.completion=completion;self.lastDelegate=delegate;picker.delegate=delegate;
    [presenter presentViewController:picker animated:NO completion:nil];
}
- (void)hideDocumentPickerWithAnimated:(BOOL)animated { self.originalHideCount++; self.presenter.recorded=nil; }
@end
@interface IFDFolderBadABI : NSObject
- (id)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(void(^)(id))completion;
- (void)hideDocumentPickerWithAnimated:(BOOL)animated;
@end
@implementation IFDFolderBadABI
- (id)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(void(^)(id))completion { return self; }
- (void)hideDocumentPickerWithAnimated:(BOOL)animated {}
@end
static void IFDVerifyFolderPicker(void) {
    assert(NSThread.isMainThread);
    assert(!IFDInstallFolderPickerClass(IFDFolderBadABI.class));
    assert(IFDInstallFolderPickerClass(IFDFolderTestService.class));
    assert(IFDInstallFolderPickerClass(IFDFolderTestService.class));
    IMP originalPresent=IFDFolderOriginalPresent;
    IFDFolderOriginalPresent=(IMP)IFDFolderRecordPresentation;
    IFDFolderTestService *service=[IFDFolderTestService new];
    IFDFolderTestPresenter *presenter=[IFDFolderTestPresenter new];
    NSURL *folder=[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    NSURL *child=[folder URLByAppendingPathComponent:@"ifd-folder-child.txt"];
    NSData *bytes=[@"directory child unchanged" dataUsingEncoding:NSUTF8StringEncoding];
    assert([bytes writeToURL:child atomically:YES]);
    __block NSUInteger calls=0;__block id received=nil;
    @try {
        @autoreleasepool {
            [service showFolderPickerWithUrl:folder from:presenter completion:^(id share){calls++;received=share;}];
        }
        IFDFolderSession *session=objc_getAssociatedObject(service,IFDFolderSessionKey);
        UIDocumentPickerViewController *picker=(UIDocumentPickerViewController *)presenter.recorded;
        assert(service.originalOpenCount==1 && session && picker.delegate==session && service.lastDelegate);
        assert(picker.documentPickerMode==UIDocumentPickerModeOpen && !picker.allowsMultipleSelection);
        assert([picker.directoryURL isEqual:folder] && !IFDFolderActiveService);
        [service showFolderPickerWithUrl:nil from:presenter completion:^(id share){assert(false);}];
        assert(service.originalOpenCount==1 && !session.finished);
        [session documentPicker:picker didPickDocumentsAtURLs:@[folder]];
        assert(calls==1 && received==service.savedConnection && [received isKindOfClass:NSDictionary.class]);
        assert(received[@"directoryURL"]==folder && [received[@"savedByOriginalHost"] boolValue]);
        assert(service.originalHideCount==1 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
        assert([[NSData dataWithContentsOfURL:child] isEqual:bytes]);
        [session documentPickerWasCancelled:picker];assert(calls==1 && service.cancelCount==0);
        [service showFolderPickerWithUrl:nil from:presenter completion:^(id share){assert(false);}];
        session=objc_getAssociatedObject(service,IFDFolderSessionKey);picker=(id)presenter.recorded;
        [session documentPickerWasCancelled:picker];
        assert(service.cancelCount==1 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
        [service showFolderPickerWithUrl:folder from:presenter completion:^(id share){calls++;received=share;}];
        session=objc_getAssociatedObject(service,IFDFolderSessionKey);picker=(id)presenter.recorded;
        [session documentPicker:picker didPickDocumentAtURL:folder];
        assert(calls==2 && received==service.savedConnection && service.originalOpenCount==3);
        [service showFolderPickerWithUrl:nil from:presenter completion:^(id share){assert(false);}];
        [service hideDocumentPickerWithAnimated:NO];
        assert(!objc_getAssociatedObject(service,IFDFolderSessionKey));
        // Unrelated file/XML pickers must keep their original delegate.
        UIDocumentPickerViewController *file=[[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        IFDFolderTestDelegate *delegate=[IFDFolderTestDelegate new];file.delegate=delegate;
        [presenter presentViewController:file animated:NO completion:nil];
        assert(file.delegate==delegate && !objc_getAssociatedObject(file,IFDFolderSessionKey));
    } @finally {
        IFDFolderOriginalPresent=originalPresent;
        [NSFileManager.defaultManager removeItemAtURL:child error:nil];
    }
}
