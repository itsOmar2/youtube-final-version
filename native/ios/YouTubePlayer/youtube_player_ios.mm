// UIKit side of the YouTubePlayer plugin. No Godot headers are included here.
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

#include "youtube_player_ios.h"

static UIViewController *g_player_controller = nil;

// Official YouTube IFrame Player + a small control API the native buttons call.
static NSString *const kYTPageTemplate =
    @"<!doctype html><html><head>"
    @"<meta name='viewport' content='width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover'>"
    @"<style>html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden}"
    @"#player{position:absolute;top:0;left:0;width:100%;height:100%;border:0}</style></head><body>"
    @"<div id='player'></div><script>"
    @"function post(n,v){try{window.webkit.messageHandlers.yt.postMessage({event:n,value:v});}catch(e){}}"
    @"var player=null;var t=document.createElement('script');t.src='https://www.youtube.com/iframe_api';"
    @"t.onerror=function(){post('error','network');};document.head.appendChild(t);"
    @"function ytCall(f){if(player&&player.getPlayerState){try{f();}catch(e){}}}"
    @"function ytSeek(d){ytCall(function(){var x=player.getCurrentTime()+d;var du=player.getDuration();"
    @"if(x<0)x=0;if(du>0&&x>du)x=du;player.seekTo(x,true);});}"
    @"function ytSeekTo(x){ytCall(function(){player.seekTo(x,true);});}"
    @"function ytToggle(){ytCall(function(){if(player.getPlayerState()==1){player.pauseVideo();}else{player.playVideo();}});}"
    @"function ytRate(r){ytCall(function(){player.setPlaybackRate(r);});}"
    @"function onYouTubeIframeAPIReady(){player=new YT.Player('player',{width:'100%',height:'100%',videoId:'__VIDEO_ID__',"
    @"playerVars:{playsinline:1,autoplay:1,controls:1,rel:0,fs:1,enablejsapi:1,origin:'https://www.youtube.com'},"
    @"events:{onReady:function(e){post('ready',0);e.target.playVideo();},"
    @"onError:function(e){post('error',e.data);},onStateChange:function(e){post('state',e.data);}}});}"
    @"setInterval(function(){ytCall(function(){post('tick',{t:player.getCurrentTime(),d:player.getDuration(),"
    @"s:player.getPlayerState(),r:player.getPlaybackRate()});});},500);"
    @"setTimeout(function(){if(!player){post('error','timeout');}},15000);"
    @"</script></body></html>";

static const double kRates[] = {1.0, 1.25, 1.5, 2.0, 0.75};
static const int kRateCount = 5;

static NSString *YTTime(double seconds) {
    if (isnan(seconds) || seconds < 0) {
        seconds = 0;
    }
    int total = (int)seconds;
    int h = total / 3600;
    int m = (total % 3600) / 60;
    int s = total % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%d:%02d:%02d", h, m, s];
    }
    return [NSString stringWithFormat:@"%d:%02d", m, s];
}

static UIButton *YTSymbolButton(NSString *symbol, CGFloat size) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    return button;
}

@interface YTPlayerController : UIViewController <WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler>
@property(nonatomic, copy) NSString *videoID;
@property(nonatomic, copy) NSString *videoTitle;
@property(nonatomic, strong) WKWebView *webView;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) UILabel *errorLabel;
@property(nonatomic, strong) UISlider *slider;
@property(nonatomic, strong) UILabel *elapsedLabel;
@property(nonatomic, strong) UILabel *durationLabel;
@property(nonatomic, strong) UIButton *playButton;
@property(nonatomic, strong) UIButton *speedButton;
@property(nonatomic, assign) BOOL scrubbing;
@property(nonatomic, assign) int rateIndex;
@end

@implementation YTPlayerController

- (instancetype)initWithVideoID:(NSString *)videoID title:(NSString *)title {
    self = [super init];
    if (self) {
        _videoID = [videoID copy];
        _videoTitle = [title copy];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskAll;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

- (UILabel *)makeLabel:(NSString *)text size:(CGFloat)size {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.text = text;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightMedium];
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIColor *panel = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];
    self.view.backgroundColor = UIColor.blackColor;

    // Audio keeps playing with the silent switch on, like the YouTube app.
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    configuration.allowsInlineMediaPlayback = YES;
    configuration.allowsPictureInPictureMediaPlayback = YES;
    configuration.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    [configuration.userContentController addScriptMessageHandler:self name:@"yt"];

    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.backgroundColor = UIColor.blackColor;
    self.webView.opaque = NO;
    self.webView.scrollView.scrollEnabled = NO;
    self.webView.scrollView.bounces = NO;
    self.webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.webView.UIDelegate = self;
    self.webView.navigationDelegate = self;
    [self.view addSubview:self.webView];

    // ── top bar: title + close
    UIView *topBar = [[UIView alloc] initWithFrame:CGRectZero];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    topBar.backgroundColor = panel;
    [self.view addSubview:topBar];

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.text = self.videoTitle.length > 0 ? self.videoTitle : @"YouTube";
    titleLabel.textColor = UIColor.whiteColor;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [topBar addSubview:titleLabel];

    UIButton *closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [closeButton setTitle:@"إغلاق  ✕" forState:UIControlStateNormal];
    [closeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    closeButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [closeButton addTarget:self action:@selector(closePlayer) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:closeButton];

    // ── bottom controls: seek bar + buttons
    UIView *controls = [[UIView alloc] initWithFrame:CGRectZero];
    controls.translatesAutoresizingMaskIntoConstraints = NO;
    controls.backgroundColor = panel;
    [self.view addSubview:controls];

    self.elapsedLabel = [self makeLabel:@"0:00" size:12];
    self.durationLabel = [self makeLabel:@"0:00" size:12];
    self.slider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.slider.translatesAutoresizingMaskIntoConstraints = NO;
    self.slider.minimumValue = 0;
    self.slider.maximumValue = 1;
    self.slider.minimumTrackTintColor = [UIColor colorWithRed:0.95 green:0.15 blue:0.15 alpha:1.0];
    [self.slider addTarget:self action:@selector(scrubBegan) forControlEvents:UIControlEventTouchDown];
    [self.slider addTarget:self action:@selector(scrubChanged) forControlEvents:UIControlEventValueChanged];
    [self.slider addTarget:self action:@selector(scrubEnded)
          forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    UIStackView *seekRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.elapsedLabel, self.slider, self.durationLabel]];
    seekRow.translatesAutoresizingMaskIntoConstraints = NO;
    seekRow.axis = UILayoutConstraintAxisHorizontal;
    seekRow.spacing = 10;
    seekRow.alignment = UIStackViewAlignmentCenter;
    [controls addSubview:seekRow];

    UIButton *back = YTSymbolButton(@"gobackward.5", 30);
    UIButton *forward = YTSymbolButton(@"goforward.5", 30);
    self.playButton = YTSymbolButton(@"pause.fill", 34);
    self.speedButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.speedButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.speedButton setTitle:@"1x" forState:UIControlStateNormal];
    [self.speedButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.speedButton.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightBold];
    [back addTarget:self action:@selector(seekBack) forControlEvents:UIControlEventTouchUpInside];
    [forward addTarget:self action:@selector(seekForward) forControlEvents:UIControlEventTouchUpInside];
    [self.playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
    [self.speedButton addTarget:self action:@selector(cycleSpeed) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *buttonRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.speedButton, back, self.playButton, forward]];
    buttonRow.translatesAutoresizingMaskIntoConstraints = NO;
    buttonRow.axis = UILayoutConstraintAxisHorizontal;
    buttonRow.distribution = UIStackViewDistributionFillEqually;
    buttonRow.alignment = UIStackViewAlignmentCenter;
    [controls addSubview:buttonRow];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.color = UIColor.whiteColor;
    [self.view addSubview:self.spinner];
    [self.spinner startAnimating];

    self.errorLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.errorLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.errorLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.errorLabel.textAlignment = NSTextAlignmentCenter;
    self.errorLabel.numberOfLines = 0;
    self.errorLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    self.errorLabel.hidden = YES;
    [self.view addSubview:self.errorLabel];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [topBar.heightAnchor constraintEqualToConstant:52.0],
        [titleLabel.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor constant:16.0],
        [titleLabel.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:closeButton.leadingAnchor constant:-12.0],
        [closeButton.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor constant:-16.0],
        [closeButton.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [closeButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],

        [controls.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [controls.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [controls.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [seekRow.topAnchor constraintEqualToAnchor:controls.topAnchor constant:12.0],
        [seekRow.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [seekRow.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
        [buttonRow.topAnchor constraintEqualToAnchor:seekRow.bottomAnchor constant:8.0],
        [buttonRow.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16.0],
        [buttonRow.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16.0],
        [buttonRow.heightAnchor constraintEqualToConstant:56.0],
        [buttonRow.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8.0],

        [self.webView.topAnchor constraintEqualToAnchor:topBar.bottomAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:controls.topAnchor],

        [self.spinner.centerXAnchor constraintEqualToAnchor:self.webView.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:self.webView.centerYAnchor],
        [self.errorLabel.centerYAnchor constraintEqualToAnchor:self.webView.centerYAnchor],
        [self.errorLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28.0],
        [self.errorLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28.0]
    ]];

    // videoID was validated to [A-Za-z0-9_-]{11} before reaching here.
    NSString *html = [kYTPageTemplate stringByReplacingOccurrencesOfString:@"__VIDEO_ID__" withString:self.videoID];
    [self.webView loadHTMLString:html baseURL:[NSURL URLWithString:@"https://www.youtube.com"]];
}

#pragma mark - Control actions

- (void)runJS:(NSString *)script {
    [self.webView evaluateJavaScript:script completionHandler:nil];
}

- (void)seekBack { [self runJS:@"ytSeek(-5)"]; }
- (void)seekForward { [self runJS:@"ytSeek(5)"]; }
- (void)togglePlay { [self runJS:@"ytToggle()"]; }

- (void)cycleSpeed {
    self.rateIndex = (self.rateIndex + 1) % kRateCount;
    double rate = kRates[self.rateIndex];
    [self.speedButton setTitle:[NSString stringWithFormat:@"%gx", rate] forState:UIControlStateNormal];
    [self runJS:[NSString stringWithFormat:@"ytRate(%g)", rate]];
}

- (void)scrubBegan { self.scrubbing = YES; }

- (void)scrubChanged {
    self.elapsedLabel.text = YTTime(self.slider.value);
}

- (void)scrubEnded {
    self.scrubbing = NO;
    [self runJS:[NSString stringWithFormat:@"ytSeekTo(%f)", self.slider.value]];
}

#pragma mark - Player events

- (void)userContentController:(WKUserContentController *)userContentController
      didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSDictionary *body = (NSDictionary *)message.body;
    NSString *event = [body[@"event"] isKindOfClass:[NSString class]] ? body[@"event"] : @"";
    id value = body[@"value"];

    if ([event isEqualToString:@"ready"]) {
        [self.spinner stopAnimating];
    } else if ([event isEqualToString:@"tick"] && [value isKindOfClass:[NSDictionary class]]) {
        double t = [value[@"t"] doubleValue];
        double d = [value[@"d"] doubleValue];
        NSInteger state = [value[@"s"] integerValue];
        if (d > 0 && !self.scrubbing) {
            self.slider.maximumValue = (float)d;
            self.slider.value = (float)t;
            self.elapsedLabel.text = YTTime(t);
        }
        if (d > 0) {
            self.durationLabel.text = YTTime(d);
        }
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightSemibold];
        NSString *symbol = (state == 1) ? @"pause.fill" : @"play.fill";
        [self.playButton setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
        if (state == 1 || state == 2 || state == 3) {
            [self.spinner stopAnimating];
        }
    } else if ([event isEqualToString:@"error"]) {
        [self.spinner stopAnimating];
        // 2 invalid id, 5 HTML5 error, 100 not found/private, 101/150 embedding disabled, 153 missing referrer
        NSString *code = [NSString stringWithFormat:@"%@", value];
        NSString *text = @"تعذر تشغيل الفيديو داخل التطبيق.";
        if ([code isEqualToString:@"101"] || [code isEqualToString:@"150"]) {
            text = @"صاحب الفيديو لا يسمح بتشغيله خارج YouTube.";
        } else if ([code isEqualToString:@"100"]) {
            text = @"الفيديو غير متوفر أو خاص.";
        } else if ([code isEqualToString:@"network"] || [code isEqualToString:@"timeout"]) {
            text = @"تحقق من اتصال الإنترنت ثم أعد المحاولة.";
        }
        self.errorLabel.text = [NSString stringWithFormat:@"%@\n(%@)", text, code];
        self.errorLabel.hidden = NO;
    }
}

#pragma mark - Never leave the app

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)navigationAction
    windowFeatures:(WKWindowFeatures *)windowFeatures {
    return nil; // ads / "watch on YouTube" popups are dropped instead of opening Safari
}

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.targetFrame.isMainFrame && navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

#pragma mark - Closing

- (void)closePlayer {
    [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"yt"];
    [self.webView loadHTMLString:@"" baseURL:nil]; // stop audio immediately
    [self dismissViewControllerAnimated:YES completion:^{
        g_player_controller = nil;
    }];
}

@end

static UIWindow *YTKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState != UISceneActivationStateForegroundActive) {
            continue;
        }
        for (UIWindow *window in windowScene.windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    return nil;
}

extern "C" bool yt_present_player(const char *video_id, const char *title) {
    if (video_id == NULL) {
        return false;
    }
    NSString *vid = [NSString stringWithUTF8String:video_id];
    NSString *name = title != NULL ? [NSString stringWithUTF8String:title] : @"";
    if (vid == nil || vid.length != 11) {
        return false;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (g_player_controller != nil) {
            return; // already showing
        }
        UIViewController *presenter = YTKeyWindow().rootViewController;
        if (presenter == nil) {
            return;
        }
        while (presenter.presentedViewController != nil) {
            presenter = presenter.presentedViewController;
        }
        YTPlayerController *controller = [[YTPlayerController alloc] initWithVideoID:vid title:name ?: @""];
        g_player_controller = controller;
        [presenter presentViewController:controller animated:YES completion:nil];
    });
    return true;
}

extern "C" void yt_close_player(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        YTPlayerController *controller = (YTPlayerController *)g_player_controller;
        if (controller != nil) {
            [controller closePlayer];
        }
    });
}
