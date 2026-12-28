// Included after FreeScene's native round button and typography definitions.
#import <WebKit/WebKit.h>
#import "FSProviderPlayback.h"
#import "FSWatched.h"
#import "FSWatchHistory.h"
#import "FSPlayerKeyboard.h"
#import "FSWebFullscreen.h"
#import "FSPlayerPresentation.h"
NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, FSWebPlayerStatus) {
    FSWebLoading, FSWebReady, FSWebBuffering, FSWebTimedOut, FSWebUnavailable, FSWebNeedsControls
};

@interface FSProviderView : NSView <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property(nullable) WKWebView *web;
@property(nullable) FSWatchedClock *watchedClock;
@property(nullable) FSWatchLaunch *watchLaunch;
@property NSString *providerName;
@property FSRoundButton *playButton, *backButton, *forwardButton, *audioButton, *nativeButton, *fullButton;
@property FSProgressSlider *position;
@property NSTextField *timeLabel;
@property(nullable) NSTimer *playbackTimer;
@property NSDictionary *playbackState;
@property double lastPlaybackReport;
@property BOOL nativeControls;
@property NSURL *source;
@property NSTextField *message;
@property(nonatomic) FSWebPlayerStatus playerStatus;
@property NSView *toolbar;
@property FSRoundButton *retryButton;
@property FSRoundButton *episodesButton;
@property FSRoundButton *scaleButton;
@property FSPlayerScaleMode scaleMode;
@property NSArray<NSDictionary *> *episodes;
@property NSInteger webPlayer;
@property BOOL selectsPlayer;
@property BOOL pendingPlayback;
@property FSWebPlaybackContext *context;
@property BOOL contentRulesReady;
@property NSView *loadingCover;
@property(nullable) NSTimer *readiness;
@property BOOL inspectingPlayer;
@property NSUInteger loadGeneration;
@property NSTimeInterval loadStarted;
@property(nullable) FSWebFullscreen *fullscreen;
@property(nullable) NSTrackingArea *pointerTracking;
@property NSDate *lastActivity;
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame;
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame player:(NSInteger)player episodes:(NSArray<NSDictionary *> *)episodes;
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame player:(NSInteger)player episodes:(NSArray<NSDictionary *> *)episodes context:(nullable FSWebPlaybackContext *)context;
- (void)applyAppearance;
- (void)selectHistoryEpisode;
- (void)requestPlayback;
- (void)showControls;
- (void)hideControls;
- (void)stop;
@end

@implementation FSProviderView
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame {
    return [self initWithURL:url frame:frame player:0 episodes:@[]];
}
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame player:(NSInteger)player episodes:(NSArray<NSDictionary *> *)episodes {
    return [self initWithURL:url frame:frame player:player episodes:episodes context:[FSProviderHost.adapter contextForURL:url provider:nil player:player episodes:episodes]];
}
- (instancetype)initWithURL:(NSURL *)url frame:(NSRect)frame player:(NSInteger)player episodes:(NSArray<NSDictionary *> *)episodes context:(nullable FSWebPlaybackContext *)context {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.source=url; self.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    if(!context)return nil;self.context=context;
    self.selectsPlayer=context.selectionScript.length>0;self.webPlayer=player;self.episodes=episodes;
    self.wantsLayer=YES;self.layer.backgroundColor=NSColor.blackColor.CGColor;
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];
    self.nativeControls=YES;
    [config.userContentController addScriptMessageHandler:self name:@"FreeSceneControls"];
    NSString *controlsPath=[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"App.framework/Resources/flutter_assets/assets/player/web_controls.js"];
    NSString *controls=[NSString stringWithContentsOfFile:controlsPath encoding:NSUTF8StringEncoding error:nil];
    NSString *audio=[NSString stringWithContentsOfFile:[controlsPath stringByReplacingOccurrencesOfString:@"web_controls.js" withString:@"audio_preference.js"] encoding:NSUTF8StringEncoding error:nil];
    if(audio.length)[config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:[NSString stringWithFormat:@"(%@)(%@);",audio,fsEnglish ? @"true" : @"false"] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    NSData *settings=[NSJSONSerialization dataWithJSONObject:@{@"englishAudio":@(fsEnglish),@"rootSelector":context.progressRootSelector ?: NSNull.null} options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:settings encoding:NSUTF8StringEncoding];
    NSString *controlConfig=[NSString stringWithFormat:@"Object.assign(%@,{prepare:%@})",json,context.mediaPreparationScript ?: @"null"];
    if(controls.length)[config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:[NSString stringWithFormat:@"(%@)(%@);",controls,controlConfig] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:FSPlayerKeyboardScript() injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:FSPlayerPresentationScript(self.scaleMode) injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    config.websiteDataStore=context.store ? (WKWebsiteDataStore * _Nonnull)context.store : WKWebsiteDataStore.nonPersistentDataStore;
    if(self.selectsPlayer) [config.userContentController addUserScript:[[WKUserScript alloc] initWithSource:context.selectionScript injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:[WKContentWorld worldWithName:@"FreeScene.Provider.player"]]];
    config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeNone;
    config.preferences.javaScriptCanOpenWindowsAutomatically=NO;
    config.preferences.elementFullscreenEnabled=YES;
    WKWebView *web=[[WKWebView alloc] initWithFrame:self.bounds configuration:config];
    self.web=web;
    self.fullscreen=[[FSWebFullscreen alloc] initWithWebView:web container:self];
    web.underPageBackgroundColor=NSColor.blackColor;
    self.web.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    self.web.navigationDelegate=self; self.web.UIDelegate=self;
    [self addSubview:web];
    self.loadingCover=[[NSView alloc] initWithFrame:web.frame];self.loadingCover.wantsLayer=YES;self.loadingCover.layer.backgroundColor=NSColor.blackColor.CGColor;
    self.loadingCover.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;self.loadingCover.hidden=!self.selectsPlayer;[self addSubview:self.loadingCover];
    self.toolbar=[[NSView alloc] initWithFrame:NSMakeRect(0,0,frame.size.width,112)];
    self.toolbar.wantsLayer=YES; self.toolbar.autoresizingMask=NSViewWidthSizable;
    [self addSubview:self.toolbar];
    self.lastActivity=NSDate.date;
    self.message=[NSTextField labelWithString:@""]; self.message.font=FSFont(12); self.message.maximumNumberOfLines=2;
    self.message.lineBreakMode=NSLineBreakByTruncatingTail;
    self.retryButton=[FSRoundButton new]; self.retryButton.target=self; self.retryButton.action=@selector(retry:);
    self.episodesButton=[FSRoundButton new];self.episodesButton.target=self;self.episodesButton.action=@selector(chooseEpisode:);self.episodesButton.hidden=!self.selectsPlayer || episodes.count<2;
    self.scaleButton=[FSRoundButton new];self.scaleButton.target=self;self.scaleButton.action=@selector(chooseScale:);
    self.playButton=[FSRoundButton new];self.playButton.primary=YES;self.playButton.target=self;self.playButton.action=@selector(togglePlayback:);
    self.backButton=[FSRoundButton new];self.backButton.target=self;self.backButton.action=@selector(skipBack:);
    self.forwardButton=[FSRoundButton new];self.forwardButton.target=self;self.forwardButton.action=@selector(skipForward:);
    self.audioButton=[FSRoundButton new];self.audioButton.target=self;self.audioButton.action=@selector(showAudio:);
    self.nativeButton=[FSRoundButton new];self.nativeButton.target=self;self.nativeButton.action=@selector(toggleNative:);
    self.fullButton=[FSRoundButton new];self.fullButton.target=self;self.fullButton.action=@selector(toggleFullscreen:);
    self.position=[FSProgressSlider sliderWithValue:0 minValue:0 maxValue:1 target:self action:@selector(seek:)];self.position.enabled=NO;
    self.timeLabel=[NSTextField labelWithString:@"0:00 / 0:00"];self.timeLabel.font=FSFont(12);
    [self.timeLabel setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *upper=[NSStackView stackViewWithViews:@[self.position,self.timeLabel]];upper.spacing=12;
    self.message.alignment=NSTextAlignmentCenter;
    [self.message setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self.message setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *lower=[NSStackView stackViewWithViews:@[self.playButton,self.backButton,self.forwardButton,self.message,self.episodesButton,self.audioButton,self.nativeButton,self.scaleButton,self.fullButton,self.retryButton]];
    lower.spacing=8;lower.alignment=NSLayoutAttributeCenterY;
    NSStackView *stack=[NSStackView stackViewWithViews:@[upper,lower]];stack.orientation=NSUserInterfaceLayoutOrientationVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.toolbar addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:self.toolbar.leadingAnchor constant:24],
      [stack.trailingAnchor constraintEqualToAnchor:self.toolbar.trailingAnchor constant:-24],
      [stack.centerYAnchor constraintEqualToAnchor:self.toolbar.centerYAnchor],
      [upper.widthAnchor constraintEqualToAnchor:stack.widthAnchor],[lower.widthAnchor constraintEqualToAnchor:stack.widthAnchor]]];
    __weak FSProviderView *playbackOwner=self;
    self.playbackTimer=[NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){[playbackOwner updatePlaybackControls];}];
    [self layoutPlayerViews];
    [self applyAppearance];
    if(context.contentRules.length) {
        self.playerStatus=FSWebLoading;
        __weak FSProviderView *weakSelf=self;
        [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:@"FreeScene.Provider.contentRules" encodedContentRuleList:context.contentRules completionHandler:^(WKContentRuleList *rules,NSError *error){
            FSProviderView *owner=weakSelf;
            if(!owner || !owner.web) return;
            if(rules) [owner.web.configuration.userContentController addContentRuleList:rules];
            // A filter compilation failure must not prevent video playback.
            owner.contentRulesReady=YES;[owner retry:nil];
        }];
    } else {self.contentRulesReady=YES;[self retry:nil];}
    return self;
}
- (void)layoutPlayerViews {
    // Controls are an overlay: showing or hiding the panel must never resize
    // or reflow the provider's video.
    NSRect bounds=self.bounds;
    self.web.frame=bounds;
    self.loadingCover.frame=bounds;
    self.toolbar.frame=NSMakeRect(0,0,bounds.size.width,112);
}
- (void)showControls {
    self.lastActivity=NSDate.date;
    self.toolbar.hidden=NO;
}
- (void)hideControls {
    self.toolbar.hidden=YES;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    // WKWebView consumes pointer movement over the video. The window must
    // deliver those events to this view's tracking area so hidden controls
    // can wake without a click.
    self.window.acceptsMouseMovedEvents=YES;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if(self.pointerTracking)[self removeTrackingArea:self.pointerTracking];
    self.pointerTracking=[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseMoved|NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.pointerTracking];
}
- (void)mouseMoved:(NSEvent *)event { [self showControls]; }
- (void)mouseEntered:(NSEvent *)event { [self showControls]; }
- (BOOL)webIsInline {
    if(!self.web) return YES;
    // Native tests replace the WebKit view with a script spy.
    if(![self.web isKindOfClass:NSView.class]) return YES;
    return self.web.window==self.window;
}
- (void)setPlayerStatus:(FSWebPlayerStatus)status {
    BOOL changed=_playerStatus!=status;
    _playerStatus = status;
    [self updateStatusText];
    if(!changed || ![self webIsInline]) return;
    if(status==FSWebReady) self.lastActivity=NSDate.date;
    else if(status!=FSWebBuffering) [self showControls];
}
- (void)updateStatusText {
    switch (self.playerStatus) {
        case FSWebLoading: self.message.stringValue = fsEnglish ? @"Loading video…" : @"Загрузка видео…"; break;
        case FSWebReady: self.message.stringValue = [self officialLabel]; break;
        case FSWebBuffering: self.message.stringValue = FSL(@"Буферизация…"); break;
        case FSWebTimedOut: self.message.stringValue = fsEnglish ? @"The player did not respond. Retry or select another source." : @"Плеер не ответил. Повторите или выберите другой источник."; break;
        case FSWebUnavailable: self.message.stringValue = fsEnglish ? @"Player unavailable. Retry or choose another source." : @"Плеер недоступен. Повторите или выберите другой источник."; break;
        case FSWebNeedsControls: self.message.stringValue = fsEnglish ? @"Open provider controls to continue" : @"Откройте управление провайдера для продолжения"; break;
    }
}
- (void)applyAppearance {
    [self updateStatusText];
    self.toolbar.layer.backgroundColor=FSThemePanel(fsDark).CGColor;
    self.message.textColor=FSThemeText(fsDark);self.timeLabel.textColor=FSThemeText(fsDark);
    self.position.trackFillColor=FSThemeAccent(fsDark);[self.position updateBusyAppearance];
    [self.position setAccessibilityLabel:fsEnglish ? @"Playback position" : @"Позиция воспроизведения"];
    [self.playButton symbol:@"play.fill" label:fsEnglish ? @"Play / pause" : @"Смотреть / пауза"];
    [self.backButton symbol:@"gobackward.10" label:fsEnglish ? @"Rewind 10 seconds" : @"Назад на 10 секунд"];
    [self.forwardButton symbol:@"goforward.10" label:fsEnglish ? @"Forward 10 seconds" : @"Вперёд на 10 секунд"];
    [self.audioButton symbol:@"speaker.wave.2" label:FSL(@"Аудио")];
    [self.nativeButton symbol:@"slider.horizontal.3" label:fsEnglish ? @"Provider controls / FreeScene controls" : @"Управление провайдера / FreeScene"];
    [self.fullButton symbol:@"arrow.up.left.and.arrow.down.right" label:FSL(@"На весь экран")];
    for(FSRoundButton *button in @[self.playButton,self.backButton,self.forwardButton,self.audioButton,self.nativeButton,self.fullButton])[button applyAppearance];
    [self.retryButton symbol:@"arrow.clockwise" label:fsEnglish ? @"Retry" : @"Повторить"];
    [self.episodesButton symbol:@"list.bullet" label:fsEnglish ? @"Seasons and episodes" : @"Сезоны и серии"];
    [self.scaleButton symbol:@"aspectratio" label:fsEnglish ? @"Video scale" : @"Масштаб видео"];
    [self.scaleButton applyAppearance];
    [self.episodesButton applyAppearance];
    [self.retryButton applyAppearance];
}
- (void)retry:(nullable id)sender {
    self.pendingPlayback=NO;
    [self showControls];
    [self.watchedClock sample:NO at:NSProcessInfo.processInfo.systemUptime];[self.watchLaunch sample:NO at:NSProcessInfo.processInfo.systemUptime];
    [self.watchLaunch flush];
    self.watchLaunch.resumeChecked=NO;
    if(self.selectsPlayer && !self.contentRulesReady) return;
    self.playerStatus=FSWebLoading;
    self.lastPlaybackReport=0;self.playbackState=nil;self.position.busy=YES;self.nativeControls=YES;self.loadStarted=NSDate.timeIntervalSinceReferenceDate;
    [self.readiness invalidate];self.readiness=nil;++self.loadGeneration;self.inspectingPlayer=NO;
    if(self.selectsPlayer) {
        self.loadingCover.hidden=NO;self.loadStarted=NSDate.timeIntervalSinceReferenceDate;
        __weak FSProviderView *weakSelf=self;
        self.readiness=[NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer){[weakSelf inspectPlayer];}];
    }
    [self.web loadRequest:[NSURLRequest requestWithURL:self.source cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:25]];
}
- (void)inspectPlayer {
    if(!self.selectsPlayer || !self.web || self.inspectingPlayer) return;
    self.inspectingPlayer=YES;NSUInteger generation=self.loadGeneration;WKWebView *web=self.web;
    [web evaluateJavaScript:self.context.selectionScript inFrame:nil inContentWorld:[WKContentWorld worldWithName:@"FreeScene.Provider.player"] completionHandler:^(id value,NSError *error){
        if(self.web!=web || generation!=self.loadGeneration) return;
        self.inspectingPlayer=NO;
        if([value isEqual:@YES]) {
            self.loadingCover.hidden=YES;[self.readiness invalidate];self.readiness=nil;
            self.playerStatus=FSWebReady;
        } else if(NSDate.timeIntervalSinceReferenceDate-self.loadStarted>30) {
            // A fullscreen/Space transition can delay the timer. Inspect the
            // current document before declaring a player that is ready timed out.
            [self.readiness invalidate];self.readiness=nil;
            self.playerStatus=FSWebTimedOut;
        }
    }];
}
- (void)chooseEpisode:(id)sender {
    [self showControls];
    NSMenu *menu=[NSMenu new];
    for(NSUInteger i=0;i<self.episodes.count;i++) {
        NSDictionary *episode=self.episodes[i];NSMenuItem *item=[menu addItemWithTitle:episode[@"title"] ?: @"" action:@selector(episodeChanged:) keyEquivalent:@""];
        item.target=self;item.tag=i;item.state=[episode[@"url"] isEqual:self.source.absoluteString] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    FSPopUpAboveLeft(menu,self.episodesButton);
    [self showControls];
}
- (void)chooseScale:(NSButton *)sender {
    [self showControls];
    NSMenu *menu=[NSMenu new];menu.font=FSFont(13);
    NSArray<NSString *> *labels=FSPlayerScaleLabels(fsEnglish);
    for(NSInteger i=0;i<labels.count;i++) {
        NSMenuItem *item=[menu addItemWithTitle:labels[i] action:@selector(scaleChanged:) keyEquivalent:@""];
        item.target=self;item.tag=i;item.state=i==self.scaleMode ? NSControlStateValueOn : NSControlStateValueOff;
    }
    FSPopUpAboveLeft(menu,sender);
    [self showControls];
}
- (void)scaleChanged:(NSMenuItem *)item {
    if(item.tag<FSPlayerScaleFit || item.tag>FSPlayerScaleStretch) return;
    self.scaleMode=(FSPlayerScaleMode)item.tag;
    [self.web evaluateJavaScript:FSPlayerPresentationScript(self.scaleMode) completionHandler:nil];
}
- (void)selectHistoryEpisode {
    if(!self.watchLaunch)return;
    NSMutableDictionary *metadata=[self.watchLaunch.metadata mutableCopy];metadata[@"webPlayer"]=@(self.webPlayer);self.watchLaunch.metadata=metadata;
    if(!self.episodes.count)return;
    NSUInteger index=[self.episodes indexOfObjectPassingTest:^BOOL(NSDictionary *episode,NSUInteger i,BOOL *stop){return [episode[@"url"] isEqual:self.source.absoluteString];}];
    if(index==NSNotFound)return;
    metadata[@"webEpisodeIndex"]=@(index);metadata[@"subtitle"]=self.episodes[index][@"title"] ?: @"";
    [metadata removeObjectForKey:@"episode"];[metadata removeObjectForKey:@"season"];
    [self.watchLaunch select:[NSString stringWithFormat:@"%@:episode:%lu:%@",self.watchLaunch.baseKey,(unsigned long)index,metadata[@"subtitle"]] metadata:metadata];
}
- (void)episodeChanged:(NSMenuItem *)item {
    if(item.tag<0 || item.tag>=self.episodes.count) return;
    NSDictionary *episode=self.episodes[item.tag];NSURL *url=[NSURL URLWithString:episode[@"url"] ?: @""];
    if(!url || !self.context.sameTitle(url,self.source)) return;
    self.source=url;[self selectHistoryEpisode];self.window.title=episode[@"title"] ?: @"Video";[self retry:nil];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    NSURL *url=action.request.URL;
    BOOL main=action.targetFrame.isMainFrame;
    BOOL allowed=self.context.navigation(url,self.source,main);
    if (!action.targetFrame) allowed=NO;
    handler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (nullable WKWebView *)webView:(WKWebView *)web createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features { return nil; }
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation * _Null_unspecified)navigation {
    [web evaluateJavaScript:FSPlayerPresentationScript(self.scaleMode) completionHandler:nil];
    if(self.selectsPlayer) {
        [self inspectPlayer];return;
    }
    self.playerStatus=FSWebReady;
}
- (void)failure:(NSError *)error {
    if (error.code==NSURLErrorCancelled) return;
    self.pendingPlayback=NO;
    [self.readiness invalidate];self.readiness=nil;
    self.playerStatus=FSWebUnavailable;
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation * _Null_unspecified)navigation withError:(NSError *)error { [self failure:error]; }
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation * _Null_unspecified)navigation withError:(NSError *)error { [self failure:error]; }
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { [self failure:[NSError errorWithDomain:@"FreeScene" code:1 userInfo:nil]]; }
- (NSString *)officialLabel {
    NSString *name=self.providerName.length ? self.providerName : self.source.host;
    return [NSString stringWithFormat:fsEnglish ? @"Official player “%@”" : @"Официальный плеер «%@»",name ?: @""];
}
- (void)sendAction:(NSString *)action value:(id)value {
    NSMutableDictionary *command=[@{@"action":action} mutableCopy];if(value)command[@"value"]=value;
    NSData *data=[NSJSONSerialization dataWithJSONObject:command options:0 error:nil];
    NSString *json=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"window.__freesceneControls?.command(%@);",json] completionHandler:nil];
}
- (void)requestPlayback {
    // A provider with its own player selection script manages startup itself.
    self.pendingPlayback=self.web && !self.selectsPlayer;
}
- (void)togglePlayback:(id)sender { self.pendingPlayback=NO;[self sendAction:@"toggle" value:nil]; }
- (void)skipBack:(id)sender { [self sendAction:@"skip" value:@(-10)]; }
- (void)skipForward:(id)sender { [self sendAction:@"skip" value:@10]; }
- (void)seek:(id)sender { [self showControls]; [self sendAction:@"seek" value:@(self.position.doubleValue*[self.playbackState[@"duration"] doubleValue])]; }
- (void)toggleFullscreen:(id)sender { [self.window toggleFullScreen:nil]; }
- (void)toggleNative:(id)sender {
    self.pendingPlayback=NO;
    [self showControls];
    self.nativeControls=!self.nativeControls;[self sendAction:@"native" value:@(self.nativeControls)];
    [self.nativeButton symbol:self.nativeControls ? @"slider.horizontal.3" : @"rectangle.bottomthird.inset.filled" label:fsEnglish ? @"Provider controls / FreeScene controls" : @"Управление провайдера / FreeScene"];
}
- (void)mute:(id)sender { [self sendAction:@"mute" value:nil]; }
- (void)volume:(NSSlider *)slider { [self sendAction:@"volume" value:@(slider.doubleValue)]; }
- (void)selectAudio:(NSMenuItem *)sender { [self sendAction:@"audio" value:@(sender.tag)]; }
- (void)providerAudio:(id)sender { if(self.nativeControls)[self toggleNative:sender]; }
- (void)showAudio:(id)sender {
    [self showControls];
    NSMenu *menu=[NSMenu new];menu.font=FSFont(13);
    NSArray *tracks=[self.playbackState[@"audio"] isKindOfClass:NSArray.class] ? self.playbackState[@"audio"] : @[];
    for(NSUInteger i=0;i<MIN(tracks.count,32);i++) {
        NSDictionary *track=tracks[i];if(![track isKindOfClass:NSDictionary.class])continue;
        NSString *label=[track[@"label"] isKindOfClass:NSString.class] ? track[@"label"] : @"";
        if(label.length>128)label=[label substringToIndex:128];
        NSString *language = [track[@"language"] isKindOfClass:NSString.class] ? track[@"language"] : nil;
        if ([label isEqual:[@(i + 1) stringValue]]) label = @"";
        NSString *name = FSLocalizedTrackName(language, label, fsEnglish);
        NSMenuItem *item=[menu addItemWithTitle:name.length ? name : FSNumberedTrack(i+1, fsEnglish) action:@selector(selectAudio:) keyEquivalent:@""];
        item.target=self;item.tag=i;item.state=[track[@"selected"] isEqual:@YES] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSMenuItem *provider=[menu addItemWithTitle:fsEnglish ? @"Choose audio in provider player…" : @"Выбрать аудиодорожку в плеере провайдера…" action:@selector(providerAudio:) keyEquivalent:@""];provider.target=self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *mute=[menu addItemWithTitle:fsEnglish ? @"Mute / unmute" : @"Выключить / включить звук" action:@selector(mute:) keyEquivalent:@""];mute.target=self;
    NSMenuItem *volume=[NSMenuItem new];NSSlider *slider=[NSSlider sliderWithValue:[self.playbackState[@"volume"] doubleValue] minValue:0 maxValue:1 target:self action:@selector(volume:)];slider.frame=NSMakeRect(12,0,150,30);slider.continuous=YES;slider.trackFillColor=FSThemeAccent(fsDark);[slider setAccessibilityLabel:fsEnglish ? @"Volume" : @"Громкость"];
    NSView *view=[[NSView alloc] initWithFrame:NSMakeRect(0,0,174,30)];[view addSubview:slider];volume.view=view;[menu addItem:volume];FSPopUpAboveLeft(menu,self.audioButton);
    [self showControls];
}
- (void)updatePlaybackControls {
    BOOL ready=self.lastPlaybackReport>0 && NSProcessInfo.processInfo.systemUptime-self.lastPlaybackReport<3;
    BOOL buffering=ready && [self.playbackState[@"buffering"] boolValue];
    self.playButton.enabled=ready;self.audioButton.enabled=ready;
    self.position.enabled=ready && [self.playbackState[@"seekable"] boolValue] && [self.playbackState[@"duration"] doubleValue]>0;
    self.backButton.enabled=self.forwardButton.enabled=self.position.enabled;
    if(ready) {
        self.loadingCover.hidden=YES;self.position.busy=buffering;
        BOOL paused=[self.playbackState[@"paused"] boolValue];
        [self.playButton symbol:paused ? @"play.fill" : @"pause.fill" label:paused ? FSL(@"Продолжить") : FSL(@"Пауза")];
        self.playerStatus=buffering ? FSWebBuffering : FSWebReady;
    } else if(self.lastPlaybackReport>0 || NSDate.timeIntervalSinceReferenceDate-self.loadStarted>10) {
        [self.watchedClock sample:NO at:NSProcessInfo.processInfo.systemUptime];[self.watchLaunch sample:NO at:NSProcessInfo.processInfo.systemUptime];self.position.busy=NO;
        self.playerStatus=FSWebNeedsControls;
    }
    // WebKit fullscreen moves the view into another window. Hide/show actions
    // must not resize it there; the next tick after it returns restores state.
    if(![self webIsInline]) return;
    BOOL playing=ready && [self.playbackState[@"playing"] boolValue] && ![self.playbackState[@"paused"] boolValue] && !buffering;
    if(!playing) [self showControls];
    else if(-[self.lastActivity timeIntervalSinceNow]>=3.0) [self hideControls];
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if(!self.web || ![message.body isKindOfClass:NSDictionary.class])return;
    NSDictionary *value=message.body;
    for(NSString *key in @[@"position",@"duration",@"volume",@"paused",@"ended",@"buffering",@"playing",@"muted",@"seekable"])if(![value[key] isKindOfClass:NSNumber.class] || !isfinite([value[key] doubleValue]))return;
    double p=[value[@"position"] doubleValue],d=[value[@"duration"] doubleValue],v=[value[@"volume"] doubleValue];
    if(p<0 || d<0 || d>604800 || p>604800 || v<0 || v>1)return;
    self.playbackState=value;self.lastPlaybackReport=NSProcessInfo.processInfo.systemUptime;
    if(self.pendingPlayback && (d>0 || [value[@"playing"] boolValue])) {
        self.pendingPlayback=NO;
        if([value[@"paused"] boolValue] && ![value[@"ended"] boolValue]) {
            // Only the frame which reported this video can consume the request.
            [self.web evaluateJavaScript:@"window.__freesceneControls?.command({action:'playOnce'})"
                inFrame:message.frameInfo inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
        }
    }
    if(d>0)self.position.doubleValue=MIN(1,p/d);
    NSInteger position=(NSInteger)p,duration=(NSInteger)d;
    self.timeLabel.stringValue=[NSString stringWithFormat:@"%ld:%02ld / %ld:%02ld",position/60,position%60,duration/60,duration%60];
    [self.watchedClock sample:[value[@"playing"] isEqual:@YES] at:self.lastPlaybackReport];
    if(self.watchLaunch) {
        BOOL playing=[value[@"playing"] isEqual:@YES];
        BOOL ended=[value[@"ended"] isEqual:@YES];
        BOOL seekable=d>0 && [value[@"seekable"] isEqual:@YES];
        long long durationMs=llround(d*1000),positionMs=llround(p*1000);
        long long target=playing && seekable ? [self.watchLaunch takeResumeForDuration:durationMs] : 0;
        BOOL preroll=self.watchLaunch.resumeDurationMs>0 && durationMs<self.watchLaunch.resumeDurationMs*0.8;
        [self.watchLaunch sample:playing && !preroll at:self.lastPlaybackReport];
        if(target>0 && positionMs<=5000) {
            NSString *seek=[NSString stringWithFormat:@"window.__freesceneControls?.command({action:'seek',value:%lld/1000})",target];
            [self.web evaluateJavaScript:seek inFrame:message.frameInfo inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
        } else if(!preroll && (seekable || ended)) {
            [self.watchLaunch observePosition:positionMs duration:durationMs ended:ended];
        }
    }
    [self updatePlaybackControls];
}
- (void)stop {
    self.pendingPlayback=NO;
    [self.watchedClock sample:NO at:NSProcessInfo.processInfo.systemUptime];[self.watchLaunch sample:NO at:NSProcessInfo.processInfo.systemUptime];
    [self.watchLaunch flush];
    [self.playbackTimer invalidate];self.playbackTimer=nil;
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"FreeSceneControls"];
    ++self.loadGeneration;[self.readiness invalidate];self.readiness=nil;
    [self.fullscreen stop];self.fullscreen=nil;
    WKWebView *web=self.web;self.web=nil;
    web.navigationDelegate=nil;web.UIDelegate=nil;[web stopLoading];
    void (^detach)(void)=^{[web loadHTMLString:@"" baseURL:nil];[web removeFromSuperview];};
    if(web.fullscreenState!=WKFullscreenStateNotInFullscreen) {
        [web pauseAllMediaPlaybackWithCompletionHandler:nil];
        [web closeAllMediaPresentationsWithCompletionHandler:detach];
    } else detach();
}
@end
NS_ASSUME_NONNULL_END
