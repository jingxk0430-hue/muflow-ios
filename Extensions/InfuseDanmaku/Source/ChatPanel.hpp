#pragma once
#import <UIKit/UIKit.h>

// Native sheet; requests and late replies are scoped to this controller.
@interface IFDChatPanel : UIViewController <UITextFieldDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic,strong) UITextView *transcript;
@property(nonatomic,strong) UITextField *input;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,copy) void (^onSend)(NSString *, void (^)(NSString *));
@property(nonatomic,copy) void (^onCancel)(void);
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *messages;
@property NSUInteger requestID;
@property BOOL closed;
- (void)send;
@end

@implementation IFDChatPanel
- (void)viewDidLoad {
    [super viewDidLoad];self.title=@"聊天找弹幕";self.view.backgroundColor=UIColor.systemBackgroundColor;
    self.messages=[NSMutableArray new];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"取消查找" style:UIBarButtonItemStylePlain target:self action:@selector(cancelSearch)];
    self.transcript=[UITextView new];self.transcript.editable=NO;self.transcript.backgroundColor=UIColor.clearColor;
    self.transcript.adjustsFontForContentSizeCategory=YES;self.transcript.accessibilityIdentifier=@"danmaku-chat-transcript";
    self.input=[UITextField new];self.input.placeholder=@"输入剧名、季数和集数";self.input.borderStyle=UITextBorderStyleRoundedRect;
    self.input.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];self.input.adjustsFontForContentSizeCategory=YES;
    self.input.returnKeyType=UIReturnKeySend;self.input.delegate=self;self.input.accessibilityIdentifier=@"danmaku-chat-input";
    self.input.clearButtonMode=UITextFieldViewModeWhileEditing;
    UIButton *send=[UIButton buttonWithType:UIButtonTypeSystem];
    [send setTitle:@"发送" forState:UIControlStateNormal];send.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    send.accessibilityIdentifier=@"danmaku-chat-send";[send addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
    [send setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    [send setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.input setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
    self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    UIStackView *bar=[[UIStackView alloc] initWithArrangedSubviews:@[self.input,self.spinner,send]];bar.spacing=12;bar.alignment=UIStackViewAlignmentCenter;
    for(UIView *view in @[self.transcript,bar]){view.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:view];}
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.transcript.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [self.transcript.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.transcript.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.transcript.bottomAnchor constraintEqualToAnchor:bar.topAnchor constant:-12],
        [bar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-12],
        [self.input.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [send.widthAnchor constraintGreaterThanOrEqualToConstant:44],
        [send.heightAnchor constraintGreaterThanOrEqualToConstant:44]]];
    [self append:@"弹幕助手" text:@"告诉我要找哪部剧、哪一季哪一集，例如：帮我找一人之下第六季第18集弹幕。也可以继续说“换第19集”。找到后会加载到当前视频。"];
}
- (void)append:(NSString *)role text:(NSString *)text {
    [self.messages addObject:@{@"role":role,@"text":[text substringToIndex:MIN(text.length,600)]}];
    while(self.messages.count>20)[self.messages removeObjectAtIndex:0];
    NSMutableAttributedString *display=[NSMutableAttributedString new];
    for(NSDictionary *message in self.messages){
        [display appendAttributedString:[[NSAttributedString alloc] initWithString:[message[@"role"] stringByAppendingString:@"\n"] attributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline],NSForegroundColorAttributeName:UIColor.secondaryLabelColor}]];
        [display appendAttributedString:[[NSAttributedString alloc] initWithString:[message[@"text"] stringByAppendingString:@"\n\n"] attributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleBody],NSForegroundColorAttributeName:UIColor.labelColor}]];
    }
    self.transcript.attributedText=display;
    __weak IFDChatPanel *weak=self;
    dispatch_async(dispatch_get_main_queue(),^{
        IFDChatPanel *panel=weak;if(!panel||panel.closed)return;
        [panel.transcript layoutIfNeeded];NSUInteger length=panel.transcript.text.length;
        if(length)[panel.transcript scrollRangeToVisible:NSMakeRange(length-1,1)];
    });
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {[self send];return NO;}
- (void)send {
    NSString *text=[self.input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!text.length||self.closed)return;
    if(text.length>200){[self append:@"弹幕助手" text:@"请把请求控制在200字以内，写清剧名和集数即可。"];return;}
    self.input.text=@"";[self append:@"你" text:text];NSUInteger request=++self.requestID;
    [self.spinner startAnimating];__weak IFDChatPanel *weak=self;
    if(!self.onSend){[self.spinner stopAnimating];[self append:@"弹幕助手" text:@"播放器已关闭，请重新播放视频后打开聊天。"];return;}
    self.onSend(text,^(NSString *reply){
        IFDChatPanel *panel=weak;if(!panel||panel.closed||panel.requestID!=request)return;
        [panel.spinner stopAnimating];[panel append:@"弹幕助手" text:reply?:@"未完成，请重试。"];
    });
}
- (void)cancelSearch {
    ++self.requestID;[self.spinner stopAnimating];if(self.onCancel)self.onCancel();
    [self append:@"弹幕助手" text:@"已取消查找，可以输入新的剧集。"];
}
- (void)finishClose {
    if(self.closed)return;self.closed=YES;++self.requestID;
    if(self.onCancel)self.onCancel();self.onSend=nil;self.onCancel=nil;
}
- (void)close {[self finishClose];[self dismissViewControllerAnimated:YES completion:nil];}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {[self finishClose];}
@end
