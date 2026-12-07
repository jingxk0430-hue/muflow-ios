#import "../Source/FolderPicker.hpp"
#include <cassert>

@interface IFDFolderTestPresenter : UIViewController
@property(nonatomic,strong) UIViewController *recorded;
@end
@implementation IFDFolderTestPresenter
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.recorded=controller;
    if (completion) completion();
}
@end
@interface IFDFolderTestService : NSObject
@property NSUInteger originalOpenCount;
@property NSUInteger originalHideCount;
- (void)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(IFDFolderCompletion)completion;
- (void)hideDocumentPickerWithAnimated:(BOOL)animated;
@end
@implementation IFDFolderTestService
- (void)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(IFDFolderCompletion)completion {
    self.originalOpenCount++;
}
- (void)hideDocumentPickerWithAnimated:(BOOL)animated { self.originalHideCount++; }
@end
@interface IFDFolderBadABI : NSObject
- (id)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(IFDFolderCompletion)completion;
- (void)hideDocumentPickerWithAnimated:(BOOL)animated;
@end
@implementation IFDFolderBadABI
- (id)showFolderPickerWithUrl:(NSURL *)url from:(UIViewController *)presenter completion:(IFDFolderCompletion)completion { return self; }
- (void)hideDocumentPickerWithAnimated:(BOOL)animated {}
@end

static void IFDVerifyFolderPicker(void) {
    assert(NSThread.isMainThread);
    assert(!IFDInstallFolderPickerClass(IFDFolderBadABI.class));
    assert(IFDInstallFolderPickerClass(IFDFolderTestService.class));
    assert(IFDInstallFolderPickerClass(IFDFolderTestService.class));
    IFDFolderTestService *service=[IFDFolderTestService new];
    IFDFolderTestPresenter *presenter=[IFDFolderTestPresenter new];
    NSURL *folder=[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    // A child fixture must remain at its original URL: this is a directory
    // connection, not a file importer or an enumeration/copy implementation.
    NSURL *child=[folder URLByAppendingPathComponent:@"ifd-folder-child.txt"];
    NSData *bytes=[@"directory child unchanged" dataUsingEncoding:NSUTF8StringEncoding];
    assert([bytes writeToURL:child atomically:YES]);
    __block NSUInteger calls=0;
    __block NSURL *received=nil;
    @autoreleasepool {
        [service showFolderPickerWithUrl:folder from:presenter completion:^(NSURL *url){ calls++;received=url; }];
    }
    IFDFolderSession *session=objc_getAssociatedObject(service,IFDFolderSessionKey);
    UIDocumentPickerViewController *picker=session.picker;
    assert(service.originalOpenCount==0 && session && picker.delegate==session);
    assert(picker.documentPickerMode==UIDocumentPickerModeOpen);
    assert(!picker.allowsMultipleSelection);
    assert([picker.directoryURL isEqual:folder]);
    // A double tap must not replace the pending callback or cancel its picker.
    [service showFolderPickerWithUrl:nil from:presenter completion:^(NSURL *url){ assert(false); }];
    assert(objc_getAssociatedObject(service,IFDFolderSessionKey)==session && !session.finished);
    [session documentPicker:picker didPickDocumentsAtURLs:@[folder]];
    assert(calls==1 && received==folder && session.finished);
    assert(!objc_getAssociatedObject(service,IFDFolderSessionKey));
    assert([[NSData dataWithContentsOfURL:child] isEqual:bytes]);
    // A late cancellation after successful delivery must not call the host twice.
    [session documentPickerWasCancelled:picker]; assert(calls==1);
    [service showFolderPickerWithUrl:nil from:presenter completion:^(NSURL *url){assert(!url);calls++;}];
    session=objc_getAssociatedObject(service,IFDFolderSessionKey);picker=session.picker;
    [session documentPickerWasCancelled:picker];
    assert(calls==2 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
    // Host-driven close uses the new session and still forwards its old close.
    [service showFolderPickerWithUrl:nil from:presenter completion:^(NSURL *url){assert(!url);calls++;}];
    [service hideDocumentPickerWithAnimated:NO];
    assert(calls==3 && service.originalHideCount==1 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
    [service showFolderPickerWithUrl:nil from:presenter completion:^(NSURL *url){assert(!url);calls++;}];
    session=objc_getAssociatedObject(service,IFDFolderSessionKey);
    UIPresentationController *presentation=[[UIPresentationController alloc]
        initWithPresentedViewController:session.picker presentingViewController:presenter];
    [session presentationControllerDidDismiss:presentation];
    assert(calls==4 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
    // Empty/ambiguous system responses are cancellation, never a folder link.
    [service showFolderPickerWithUrl:nil from:presenter completion:^(NSURL *url){assert(!url);calls++;}];
    session=objc_getAssociatedObject(service,IFDFolderSessionKey);
    [session documentPicker:session.picker didPickDocumentsAtURLs:@[]];
    assert(calls==5 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
    [service showFolderPickerWithUrl:nil from:nil completion:^(NSURL *url){assert(!url);calls++;}];
    assert(calls==6 && !objc_getAssociatedObject(service,IFDFolderSessionKey));
    [NSFileManager.defaultManager removeItemAtURL:child error:nil];
}
