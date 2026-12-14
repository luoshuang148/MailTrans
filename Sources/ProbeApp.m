#import <AppKit/AppKit.h>
#import <MailKit/MailKit.h>
#import <Carbon/Carbon.h>
#import "MIMECore.h"
#import <NaturalLanguage/NaturalLanguage.h>
#import "MailLifecycle.h"
#import "MTProcessRunner.h"
#import "MTSetupController.h"
#import <os/log.h>

static NSString * const MTLastFailureCodeKey = @"MTLastFailureCode";
static NSString * const MTLastFailureMessageKey = @"MTLastFailureMessage";
static NSString * const MTLastFailureTimeKey = @"MTLastFailureTime";
static NSString * const MTLastFailureCacheKey = @"MTLastFailureCacheKey";
static NSString * const MTTranslationShortcut = @"⌃⌘T";
static const EventHotKeyID MTTranslationHotKey = {'MTrn', 1};

@interface ProbeAppDelegate : NSObject <NSApplicationDelegate, NSMenuItemValidation>
@property NSStatusItem *statusItem;
@property(nonatomic,copy) NSString *statusText;
@property MTCache *cache;
@property MTRequestGate *gate;
@property NSArray<NSDictionary *> *recent;
@property NSString *workingKey;
@property BOOL busy;
@property NSString *providerID;
@property MTTranslationQueue *automaticQueue;
@property BOOL stopping;
@property NSTask *translationTask;
@property NSTask *languageTask;
@property NSUserDefaults *lifecyclePreferences;
@property MTProcessRunner *translationRunner;
@property MTProcessRunner *languageRunner;
@property MTProcessRunner *modelCheckRunner;
@property BOOL modelStatusRefreshPending;
@property NSArray<NSDictionary *> *languageOptions;
@property NSMenu *otherLanguagesMenu;
@property BOOL languageStatusPending;
@property BOOL initialLanguageStatusHandled;
@property BOOL englishPreparationPending;
@property BOOL englishPreparationAttempted;
@property MTSetupController *setupController;
@property BOOL workingAutomatic;
@property BOOL hasFailure;
@property(copy) NSString *lastFailedKey;
@property(copy) NSString *lastFailureCode;
@property(copy) NSString *lastFailureMessage;
@property NSTimeInterval lastFailureTime;
@property NSMenu *statusMenu;
@property NSMenuItem *lastFailureItem;
@property NSMenuItem *downloadLanguageItem;
@property(copy) NSString *missingLanguage;
@property NSMenuItem *retryFailureItem;
@property NSMenuItem *dismissFailureItem;
@property BOOL scanScheduled;
@property BOOL scanAgain;
@property NSUInteger decodeRecoveryGeneration;
@property NSUInteger decodeRecoveryAttempts;
@property BOOL decodeRecoveryDone;
@property BOOL decodeRecoveryScheduled;
@property BOOL decodeRecoveryInFlight;
@property BOOL decodeRecoveryRepaired;
@property NSTimeInterval decodeRecoveryStartedAt;
@property BOOL mailWasRunning;
@property BOOL mailExitPending;
@property BOOL mailObserving;
@property NSUInteger mailLifetimeGeneration;
@property NSTimeInterval mailExitGracePeriod;
@property EventHotKeyRef translationHotKey;
@property EventHandlerRef translationHotKeyHandler;
@property MTProcessRunner *selectionRunner;
@property BOOL showWorkingTranslation;
- (void)toggleSelectedMessage:(id)sender;
@end
static OSStatus MTHandleTranslationHotKey(EventHandlerCallRef handler, EventRef event, void *context) {
    EventHotKeyID received;
    OSStatus status=GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(received),NULL,&received);
    if(status!=noErr||received.signature!=MTTranslationHotKey.signature||received.id!=MTTranslationHotKey.id)
        return eventNotHandledErr;
    ProbeAppDelegate *delegate=(__bridge ProbeAppDelegate *)context;
    [delegate toggleSelectedMessage:nil];
    return noErr;
}
static void *MTMailLifetimeContext=&MTMailLifetimeContext;
static os_log_t MTDiagnosticLog(void){
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once,^{log=os_log_create("local.codex.mailtranslationprobe","translation");});
    return log;
}
static NSString *MTKeyPrefix(NSString *key){
    return key.length?[key substringToIndex:MIN(key.length,(NSUInteger)10)]:@"-";
}
static dispatch_queue_t MTBackgroundWorkQueue(void){
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once,^{queue=dispatch_queue_create("local.codex.mailtranslationprobe.background",DISPATCH_QUEUE_SERIAL);});
    return queue;
}
@implementation ProbeAppDelegate
- (void)setStatusText:(NSString *)text {
    _statusText=[text copy]?:@"";
    [self updateStatusIcon];
}
- (NSURL *)cacheURL {return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Containers/local.codex.mailtranslationprobe.extension/Data/Library/Caches/MailTranslation"] isDirectory:YES];}
- (NSUserDefaults *)appPreferences {return [MTMailLifecycle preferencesForDomain:MTLifecycleDefaultsDomain];}
- (BOOL)automaticTranslationEnabled {
    id value=[self.lifecyclePreferences objectForKey:@"MTAutomaticTranslationEnabled"];
    return value?[value boolValue]:YES;
}
- (void)updateStatusIcon {
    NSString *symbol=self.hasFailure?@"exclamationmark.bubble":(self.automaticTranslationEnabled?@"character.bubble":@"pause.circle");
    NSImage *icon=[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:self.hasFailure?@"MailTrans · 请检查翻译状态":@"MailTrans"];
    icon.template=YES;if(icon)self.statusItem.button.image=icon;
    NSString *tooltip=self.statusText?:@"";
    if(self.hasFailure&&self.lastFailureMessage.length){
        tooltip=[NSString stringWithFormat:@"%@\n上次失败：%@（%@）",tooltip,self.lastFailureMessage,self.lastFailureCode?:@"unknown"];
    }
    self.statusItem.button.toolTip=tooltip;
}
- (void)updateFailureMenu {
    BOOL hasRecord=self.lastFailureMessage.length>0;
    if(![self.lastFailureCode isEqual:@"model_missing"])self.missingLanguage=nil;
    self.downloadLanguageItem.hidden=!self.missingLanguage.length;
    if(self.missingLanguage.length){
        NSLocale *locale=[NSLocale localeWithLocaleIdentifier:@"zh-Hans"];
        NSString *name=[locale localizedStringForLanguageCode:self.missingLanguage]?:self.missingLanguage;
        self.downloadLanguageItem.title=[NSString stringWithFormat:@"下载%@ → 中文语言包…",name];
    }
    self.lastFailureItem.hidden=!hasRecord;
    self.dismissFailureItem.hidden=!hasRecord;
    if(hasRecord){
        NSString *detail=self.lastFailureCode.length?self.lastFailureCode:@"unknown";
        if(self.lastFailureTime>0){
            NSDateFormatter *formatter=[NSDateFormatter new];
            formatter.dateFormat=@"MM-dd HH:mm";
            detail=[NSString stringWithFormat:@"%@ · %@",detail,[formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.lastFailureTime]]];
        }
        self.lastFailureItem.title=[NSString stringWithFormat:@"上次失败：%@（%@）",self.lastFailureMessage,detail];
        self.lastFailureItem.toolTip=self.lastFailureCode.length?[NSString stringWithFormat:@"错误代码：%@",self.lastFailureCode]:nil;
    }
    self.dismissFailureItem.enabled=hasRecord;
}
- (void)recordFailure:(NSString *)text key:(NSString *)key code:(NSString *)code {
    // Recoverable translation hiccups are notices, not alarms: keep the menu note without the error icon.
    static NSSet *softCodes;static dispatch_once_t once;dispatch_once(&once,^{softCodes=[NSSet setWithArray:@[@"model_missing",@"translation_failed",@"cancelled",@"source_missing"]];});
    BOOL soft=[softCodes containsObject:code];
    self.hasFailure=!soft;
    self.lastFailedKey=[MTCache isValidKey:key]?key:nil;
    self.lastFailureCode=code.length?code:@"unknown";
    self.lastFailureMessage=text.length?text:@"翻译未完成，原文已保留。";
    self.lastFailureTime=NSDate.date.timeIntervalSince1970;
    NSUserDefaults *preferences=self.lifecyclePreferences;
    [preferences setObject:self.lastFailureCode forKey:MTLastFailureCodeKey];
    [preferences setObject:self.lastFailureMessage forKey:MTLastFailureMessageKey];
    [preferences setDouble:self.lastFailureTime forKey:MTLastFailureTimeKey];
    if(self.lastFailedKey)[preferences setObject:self.lastFailedKey forKey:MTLastFailureCacheKey];
    else [preferences removeObjectForKey:MTLastFailureCacheKey];
    [preferences synchronize];
    os_log_error(MTDiagnosticLog(),"translation failed code=%{public}@ cache_key=%{public}@",self.lastFailureCode,MTKeyPrefix(self.lastFailedKey));
    [self updateFailureMenu];
    self.statusText=self.lastFailureMessage;
    [self updateStatusIcon];
}
- (void)clearFailureState {
    self.hasFailure=NO;self.lastFailedKey=nil;self.lastFailureCode=nil;self.lastFailureMessage=nil;self.lastFailureTime=0;
    NSUserDefaults *preferences=self.lifecyclePreferences;
    for(NSString *key in @[MTLastFailureCodeKey,MTLastFailureMessageKey,MTLastFailureTimeKey,MTLastFailureCacheKey])[preferences removeObjectForKey:key];
    [preferences synchronize];
    [self updateFailureMenu];
    [self updateStatusIcon];
}
- (void)dismissFailure:(id)sender {
    [self clearFailureState];
    self.statusText=@"已忽略上次失败提示。其中详细错误已清除。";
}
- (void)restoreLastFailure {
    NSUserDefaults *preferences=self.lifecyclePreferences;
    NSString *message=[preferences stringForKey:MTLastFailureMessageKey];
    if(!message.length){[self updateFailureMenu];return;}
    self.lastFailureMessage=message;
    self.lastFailureCode=[preferences stringForKey:MTLastFailureCodeKey]?:@"unknown";
    self.lastFailureTime=[preferences doubleForKey:MTLastFailureTimeKey];
    NSString *key=[preferences stringForKey:MTLastFailureCacheKey];
    BOOL recent=self.lastFailureTime>0&&NSDate.date.timeIntervalSince1970-self.lastFailureTime<=1800;
    if([MTCache isValidKey:key]&&recent&&[self.cache hasSourceForKey:key]){
        self.lastFailedKey=key;self.hasFailure=YES;
    }
    [self updateFailureMenu];
    [self updateStatusIcon];
}
- (void)cancelTranslationForKey:(NSString *)key {
    if(!key.length)return;
    [self.gate invalidateKey:key];[self.automaticQueue cancelKey:key];
    @synchronized(self){if([self.workingKey isEqual:key]){[self.translationRunner cancel];if(self.translationTask.running)[self.translationTask terminate];}}
}
- (void)cancelCurrentTranslation:(id)sender {
    [self cancelTranslationForKey:self.workingKey];
    self.statusText=@"已取消当前翻译，原文已保留。";
}
- (void)toggleAutomaticTranslation:(id)sender {
    BOOL enabled=!self.automaticTranslationEnabled;
    [self.lifecyclePreferences setBool:enabled forKey:@"MTAutomaticTranslationEnabled"];[self.lifecyclePreferences synchronize];
    if(!enabled){
        self.automaticQueue=[MTTranslationQueue new];
        if(self.workingAutomatic)[self cancelTranslationForKey:self.workingKey];
    }
    self.statusText=enabled?@"英文自动翻译已开启。":@"自动翻译已暂停，仍可按 ⌃⌘T 手动翻译。";
    if(enabled){self.automaticQueue=[MTTranslationQueue new];[self scheduleAutomaticTranslations];}
}
- (void)retryLastFailure:(id)sender {
    NSString *key=self.lastFailedKey.copy;
    if(!key.length||![self.cache hasSourceForKey:key]){[self recordFailure:@"这封邮件缓存已过期，请在 Mail 中重新打开后再翻译。" key:nil code:@"cache_expired"];return;}
    [self translateKey:key];
}
- (void)downloadMissingLanguage:(id)sender {
    if(!self.missingLanguage.length||self.busy)return;
    [self prepareLanguage:self.missingLanguage completion:^(BOOL ready){
        if(ready)self.statusText=@"语言包已安装。按 ⌃⌘T 翻译当前邮件。";
        [self startNextAutomaticTranslation];
    }];
}
- (void)rebuildOtherLanguagesMenu {
    NSMenu *menu=self.otherLanguagesMenu;
    if(!menu)return;
    [menu removeAllItems];
    if(!self.languageOptions){
        NSMenuItem *item=[[NSMenuItem alloc]initWithTitle:@"正在检查可用语言…" action:nil keyEquivalent:@""];
        item.enabled=NO;[menu addItem:item];return;
    }
    NSLocale *locale=[NSLocale localeWithLocaleIdentifier:@"zh-Hans"];
    NSMutableArray<NSMenuItem *> *items=[NSMutableArray new];
    for(NSDictionary *entry in self.languageOptions){
        NSString *source=entry[@"source"];NSString *status=entry[@"status"];
        if(![source isKindOfClass:NSString.class]||[source isEqual:@"en"]||
           !([status isEqual:@"installed"]||[status isEqual:@"supported"]))continue;
        NSString *name=[locale displayNameForKey:NSLocaleIdentifier value:source]?:source;
        NSString *title=[NSString stringWithFormat:@"%@ → 中文%@",name,[status isEqual:@"installed"]?@"（已安装）":@"…"];
        NSMenuItem *item=[[NSMenuItem alloc]initWithTitle:title action:@selector(prepareMenuLanguage:) keyEquivalent:@""];
        item.target=self;item.representedObject=source;item.toolTip=[status isEqual:@"installed"]?@"打开语言准备窗口可重新准备此语言包。":@"打开苹果原生语言准备窗口，按需下载此语言包。";
        [items addObject:item];
    }
    [items sortUsingComparator:^NSComparisonResult(NSMenuItem *left,NSMenuItem *right){
        return [left.title localizedStandardCompare:right.title];
    }];
    for(NSMenuItem *item in items)[menu addItem:item];
    if(!items.count){
        NSMenuItem *item=[[NSMenuItem alloc]initWithTitle:@"暂无可下载的其他语言包" action:nil keyEquivalent:@""];
        item.enabled=NO;[menu addItem:item];
    }
}
- (void)applyLanguageStatus:(NSDictionary *)result {
    if(self.stopping)return;
    BOOL first=!self.initialLanguageStatusHandled;
    NSString *englishStatus=nil;NSMutableArray<NSDictionary *> *options=[NSMutableArray new];
    if([result isKindOfClass:NSDictionary.class]&&[result[@"source"] isEqual:@"en"]&&[result[@"target"] isEqual:@"zh-Hans"]){
        englishStatus=[result[@"status"] isKindOfClass:NSString.class]?result[@"status"]:nil;
        NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"];
        for(id raw in [result[@"languages"] isKindOfClass:NSArray.class]?result[@"languages"]:@[]){
            if(![raw isKindOfClass:NSDictionary.class])continue;
            NSString *source=raw[@"source"];NSString *status=raw[@"status"];
            if(![source isKindOfClass:NSString.class]||!source.length||source.length>35||
               [source rangeOfCharacterFromSet:allowed.invertedSet].location!=NSNotFound||
               !([status isEqual:@"installed"]||[status isEqual:@"supported"]))continue;
            [options addObject:@{@"source":source,@"status":status}];
        }
    }
    self.languageOptions=options;
    [self rebuildOtherLanguagesMenu];
    if(first){
        self.initialLanguageStatusHandled=YES;self.languageStatusPending=NO;
        if([englishStatus isEqual:@"supported"]&&!self.englishPreparationAttempted)self.englishPreparationPending=YES;
    }
    [self startPendingEnglishPreparation];
    [self startNextAutomaticTranslation];
}
- (void)refreshLanguageOptions {
    if(self.stopping)return;
    if(self.modelCheckRunner){self.modelStatusRefreshPending=YES;return;}
    NSURL *worker=[self workerURL];
    if(!worker){[self applyLanguageStatus:nil];return;}
    NSTask *task=[NSTask new];task.executableURL=worker;task.arguments=@[@"--model-status"];
    MTProcessRunner *runner=[[MTProcessRunner alloc]initWithTask:task];runner.timeout=15;runner.outputLimit=512*1024;
    self.modelCheckRunner=runner;
    __weak ProbeAppDelegate *weakSelf=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSDictionary *raw=[runner runWithInput:NSData.data];
        NSDictionary *status=nil;
        if(!raw[@"errorCode"]&&[raw[@"exitStatus"]intValue]==0){
            id value=[NSJSONSerialization JSONObjectWithData:raw[@"output"]?:NSData.data options:0 error:nil];
            if([value isKindOfClass:NSDictionary.class])status=value;
        }
        dispatch_async(dispatch_get_main_queue(),^{
            ProbeAppDelegate *strongSelf=weakSelf;if(!strongSelf)return;
            if(strongSelf.modelCheckRunner==runner)strongSelf.modelCheckRunner=nil;
            if(strongSelf.stopping)return;
            BOOL refreshAgain=strongSelf.modelStatusRefreshPending;strongSelf.modelStatusRefreshPending=NO;
            [strongSelf applyLanguageStatus:status];
            if(refreshAgain&&!strongSelf.stopping)[strongSelf refreshLanguageOptions];
        });
    });
}
- (void)startPendingEnglishPreparation {
    if(self.englishPreparationPending){
        if(self.englishPreparationAttempted)self.englishPreparationPending=NO;
        else if(self.busy)return;
        else {
            self.englishPreparationPending=NO;self.englishPreparationAttempted=YES;
            __weak ProbeAppDelegate *weakSelf=self;
            [self prepareLanguage:@"en" completion:^(BOOL ready){
                ProbeAppDelegate *strongSelf=weakSelf;if(!strongSelf||strongSelf.stopping)return;
                if(ready)strongSelf.statusText=@"英中语言包已准备好。";
                [strongSelf startNextAutomaticTranslation];
            }];
            return;
        }
    }
}
- (void)prepareMenuLanguage:(NSMenuItem *)sender {
    NSString *language=[sender.representedObject isKindOfClass:NSString.class]?sender.representedObject:nil;
    if(!language.length)return;
    [self prepareLanguage:language completion:^(BOOL ready){
        if(ready)self.statusText=@"语言包已安装。按 ⌃⌘T 翻译当前邮件。";
    }];
}
- (void)showSetup {
    if(!self.setupController){
        self.setupController=[[MTSetupController alloc]initWithPreferences:self.lifecyclePreferences];
        __weak ProbeAppDelegate *weakSelf=self;
        self.setupController.languagePreparationHandler=^{[weakSelf prepareLanguage:@"en" completion:^(BOOL ready){if(ready)[weakSelf scheduleAutomaticTranslations];}];};
        self.setupController.cacheClearHandler=^{[weakSelf clearCache:nil];};
        self.setupController.quitHandler=^{[weakSelf quitManually:nil];};
        // Closing settings after Mail has quit must end a deferred exit.
        self.setupController.closeHandler=^{[weakSelf evaluateMailLifetime];};
    }
    [self.setupController showWindow];
}
- (void)showSetupAction:(id)sender {[self showSetup];}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if(item.action==@selector(toggleAutomaticTranslation:)){item.state=self.automaticTranslationEnabled?NSControlStateValueOn:NSControlStateValueOff;return YES;}
    if(item.action==@selector(cancelCurrentTranslation:))return self.busy&&self.workingKey.length;
    if(item.action==@selector(downloadMissingLanguage:))return !self.busy&&self.missingLanguage.length;
    if(item.action==@selector(retryLastFailure:))return !self.busy&&self.lastFailedKey.length;
    if(item.action==@selector(dismissFailure:))return self.lastFailureMessage.length>0;
    return YES;
}
- (NSMenu *)makeStatusMenu {
    NSMenu *menu=[NSMenu new];
    NSString *toggleTitle=[@"切换原文 / 中文译文    " stringByAppendingString:MTTranslationShortcut];
    NSMenuItem *toggle=[[NSMenuItem alloc]initWithTitle:toggleTitle action:@selector(toggleSelectedMessage:) keyEquivalent:@""];
    toggle.target=self;[menu addItem:toggle];
    NSMenuItem *clear=[[NSMenuItem alloc]initWithTitle:@"清空本地缓存" action:@selector(clearCache:) keyEquivalent:@""];clear.target=self;[menu addItem:clear];
    NSMenuItem *refresh=[[NSMenuItem alloc]initWithTitle:@"重新加载当前邮件" action:@selector(refreshAction:) keyEquivalent:@""];refresh.target=self;[menu addItem:refresh];
    [menu addItem:NSMenuItem.separatorItem];
    for(NSDictionary *entry in @[@{@"title":@"自动翻译英文邮件",@"action":NSStringFromSelector(@selector(toggleAutomaticTranslation:))},
                                @{@"title":@"取消当前翻译",@"action":NSStringFromSelector(@selector(cancelCurrentTranslation:))}]){
        NSMenuItem *item=[[NSMenuItem alloc]initWithTitle:entry[@"title"] action:NSSelectorFromString(entry[@"action"]) keyEquivalent:@""];item.target=self;[menu addItem:item];
    }
    NSMenuItem *languages=[[NSMenuItem alloc]initWithTitle:@"下载其他语言包" action:nil keyEquivalent:@""];
    self.otherLanguagesMenu=[NSMenu new];languages.submenu=self.otherLanguagesMenu;languages.toolTip=@"英中语言包自动准备；其他语言在此按需下载。";[menu addItem:languages];
    self.lastFailureItem=[[NSMenuItem alloc]initWithTitle:@"" action:nil keyEquivalent:@""];
    self.lastFailureItem.enabled=NO;self.lastFailureItem.hidden=YES;[menu addItem:self.lastFailureItem];
    self.downloadLanguageItem=[[NSMenuItem alloc]initWithTitle:@"" action:@selector(downloadMissingLanguage:) keyEquivalent:@""];
    self.downloadLanguageItem.target=self;[menu addItem:self.downloadLanguageItem];
    NSMenuItem *retry=[[NSMenuItem alloc]initWithTitle:@"重试上次失败的邮件" action:@selector(retryLastFailure:) keyEquivalent:@""];retry.target=self;self.retryFailureItem=retry;[menu addItem:retry];
    NSMenuItem *dismiss=[[NSMenuItem alloc]initWithTitle:@"忽略上次失败提示" action:@selector(dismissFailure:) keyEquivalent:@""];dismiss.target=self;self.dismissFailureItem=dismiss;[menu addItem:dismiss];
    NSMenuItem *setup=[[NSMenuItem alloc]initWithTitle:@"设置与帮助…" action:@selector(showSetupAction:) keyEquivalent:@""];setup.target=self;[menu addItem:setup];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit=[[NSMenuItem alloc]initWithTitle:@"退出 MailTrans" action:@selector(quitManually:) keyEquivalent:@""];quit.target=self;[menu addItem:quit];
    self.statusMenu=menu;
    [self rebuildOtherLanguagesMenu];
    [self updateFailureMenu];
    return menu;
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.lifecyclePreferences=[self appPreferences];
    if(!self.mailSessionToken.length&&[NSProcessInfo.processInfo.arguments containsObject:@"--mail-session"]){[NSApp terminate:nil];return;}
    [self.lifecyclePreferences removeObjectForKey:MTManualQuitMailSession];
    [self.lifecyclePreferences synchronize];
    self.providerID=@"apple-local";self.gate=[MTRequestGate new];self.automaticQueue=[MTTranslationQueue new];
    self.cache=[[MTCache alloc]initWithRoot:[self cacheURL]];
    // Invalidate old rendered controls once when upgrading from the two-action UI.
    if(![self.lifecyclePreferences boolForKey:@"MTMenuOnlyMigration5"]){[self.cache clear];[self.lifecyclePreferences setBool:YES forKey:@"MTMenuOnlyMigration5"];}
    self.statusItem=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSImage *icon=[NSImage imageWithSystemSymbolName:@"character.bubble" accessibilityDescription:@"MailTrans"];icon.template=YES;
    if(icon)self.statusItem.button.image=icon;else self.statusItem.button.title=@"译";
    self.statusItem.menu=[self makeStatusMenu];self.statusText=@"MailTrans · 就绪";[self restoreLastFailure];
    [NSDistributedNotificationCenter.defaultCenter addObserver:self selector:@selector(cacheChanged:) name:@"local.codex.mailtranslationprobe.cacheChanged" object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(mailActivated:) name:NSWorkspaceDidActivateApplicationNotification object:nil];
    [self updateTranslationHotKey];
    // The host follows Mail on its own, so a missing or disabled watcher can
    // never leave a resident menu-bar process behind after Mail quits.
    self.mailExitGracePeriod=3.0;
    self.mailWasRunning=self.mailSessionToken.length>0;
    [NSWorkspace.sharedWorkspace addObserver:self forKeyPath:@"runningApplications" options:0 context:MTMailLifetimeContext];
    self.mailObserving=YES;
    self.languageStatusPending=YES;
    [self refreshState];[self scheduleAutomaticTranslations];[self startDecodeRecovery];
    [NSTimer scheduledTimerWithTimeInterval:60 target:self selector:@selector(cleanExpired:) userInfo:nil repeats:YES];
    if(!self.mailSessionToken.length||![self.lifecyclePreferences boolForKey:@"MTSetupCompleted"])[self showSetup];
    [self refreshLanguageOptions];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if(context!=MTMailLifetimeContext){[super observeValueForKeyPath:keyPath ofObject:object change:change context:context];return;}
    dispatch_async(dispatch_get_main_queue(),^{[self evaluateMailLifetime];});
}
- (void)evaluateMailLifetime {
    if(self.stopping)return;
    BOOL running=self.mailSessionToken.length>0;
    BOOL wasRunning=self.mailWasRunning;
    self.mailWasRunning=running;
    if(running){self.mailExitPending=NO;self.mailLifetimeGeneration++;return;}
    // Keep a manually opened host alive when Mail was already closed, so the
    // user can finish setup; a later Mail exit still ends the session.
    if(!wasRunning&&!self.mailExitPending)return;
    self.mailExitPending=YES;
    [self scheduleMailExitCheck];
}
- (void)scheduleMailExitCheck {
    self.mailLifetimeGeneration++;
    NSUInteger generation=self.mailLifetimeGeneration;
    __weak ProbeAppDelegate *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(self.mailExitGracePeriod*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        ProbeAppDelegate *strongSelf=weakSelf;if(!strongSelf||strongSelf.stopping)return;
        if(generation!=strongSelf.mailLifetimeGeneration)return;
        if(strongSelf.mailSessionToken.length||strongSelf.setupController.window.isVisible)return;
        strongSelf.mailExitPending=NO;
        // A Mail-driven exit must not suppress the next Mail launch.
        [NSApp terminate:nil];
    });
}
- (void)refreshState {self.recent=self.cache.recentMessages;}
- (void)cleanExpired:(NSTimer *)timer {[self refreshState];[self scheduleAutomaticTranslations];}
- (NSString *)mailSessionToken {return MTMailSessionToken([NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.mail"]);}
- (void)quitManually:(id)sender {
    NSString *session=self.mailSessionToken;
    if(session.length)[self.lifecyclePreferences setObject:session forKey:MTManualQuitMailSession];
    else [self.lifecyclePreferences removeObjectForKey:MTManualQuitMailSession];
    [self.lifecyclePreferences synchronize];
    [NSApp terminate:sender];
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    [self removeTranslationHotKey];
    [self.selectionRunner cancelAndWait];
    self.decodeRecoveryGeneration++;
    self.mailLifetimeGeneration++;
    self.mailExitPending=NO;
    if(self.mailObserving){[NSWorkspace.sharedWorkspace removeObserver:self forKeyPath:@"runningApplications" context:MTMailLifetimeContext];self.mailObserving=NO;}
    @synchronized(self){
        self.stopping=YES;[self.translationRunner cancel];[self.languageRunner cancel];
        [self.modelCheckRunner cancel];if(self.modelCheckRunner.task.running)[self.modelCheckRunner.task terminate];
        if(self.translationTask.running)[self.translationTask terminate];
        if(self.languageTask.running)[self.languageTask terminate];
    }
    [self.translationRunner cancelAndWait];[self.languageRunner cancelAndWait];[self.modelCheckRunner cancelAndWait];
    [self.cache clear];
    if(self.mailSessionToken.length)[self reloadMail];
}
- (void)cacheChanged:(NSNotification *)note {dispatch_async(dispatch_get_main_queue(),^{if(!self.stopping){[self refreshState];[self scheduleAutomaticTranslations];}});}
- (BOOL)hasFreshDecodeMarker {
    NSURL *marker=[self.cache.root URLByAppendingPathComponent:@".last-handled"];
    NSData *data=[NSData dataWithContentsOfURL:marker];
    if(!data.length)return NO;
    NSString *text=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
    NSTimeInterval stamp=text.doubleValue;
    if(stamp<=0)return NO;
    // Compare against Mail's launch time so a marker left by a previous Mail
    // session can never suppress recovery for this one.
    NSRunningApplication *mail=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.mail"].firstObject;
    NSTimeInterval sessionStart=mail.launchDate?mail.launchDate.timeIntervalSince1970:self.decodeRecoveryStartedAt;
    return stamp>=sessionStart-1;
}
- (BOOL)extensionProcessRunning {
    NSTask *task=[NSTask new];task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/pgrep"];
    task.arguments=@[@"-f",@"MailTranslationProbeExtension"];
    task.standardOutput=[NSFileHandle fileHandleWithNullDevice];
    task.standardError=[NSFileHandle fileHandleWithNullDevice];
    if(![task launchAndReturnError:nil])return NO;
    [task waitUntilExit];
    return task.terminationStatus==0;
}
- (void)repairExtensionRegistration {
    NSString *identifier=@"local.codex.mailtranslationprobe.extension";
    NSString *pluginkit=@"/usr/bin/pluginkit";
    NSTask *check=[NSTask new];check.executableURL=[NSURL fileURLWithPath:pluginkit];
    check.arguments=@[@"-m",@"-i",identifier];
    NSPipe *output=[NSPipe pipe];check.standardOutput=output;check.standardError=[NSPipe pipe];
    if(![check launchAndReturnError:nil])return;
    NSData *data=[output.fileHandleForReading readDataToEndOfFile];[check waitUntilExit];
    NSString *status=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];
    // Never override an extension the user has explicitly disabled.
    if(![status containsString:@"+"])return;
    for(NSString *mode in @[@"ignore",@"use"]){
        NSTask *task=[NSTask new];task.executableURL=[NSURL fileURLWithPath:pluginkit];
        task.arguments=@[@"-e",mode,@"-i",identifier];
        task.standardOutput=[NSPipe pipe];task.standardError=[NSPipe pipe];
        if(![task launchAndReturnError:nil])return;
        [task waitUntilExit];
    }
    os_log_info(MTDiagnosticLog(),"re-registered Mail extension after a missed decode");
}
- (void)startDecodeRecovery {
    if(self.stopping||!self.mailSessionToken.length)return;
    self.decodeRecoveryGeneration++;
    self.decodeRecoveryAttempts=0;
    self.decodeRecoveryDone=NO;
    self.decodeRecoveryScheduled=NO;
    self.decodeRecoveryInFlight=NO;
    self.decodeRecoveryRepaired=NO;
    self.decodeRecoveryStartedAt=NSDate.date.timeIntervalSince1970;
    [self scheduleDecodeRecoveryAfter:2.0];
}
- (void)scheduleDecodeRecoveryAfter:(NSTimeInterval)delay {
    if(self.stopping||self.decodeRecoveryDone||self.decodeRecoveryScheduled||self.decodeRecoveryInFlight)return;
    self.decodeRecoveryScheduled=YES;
    NSUInteger generation=self.decodeRecoveryGeneration;
    __weak ProbeAppDelegate *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        ProbeAppDelegate *strongSelf=weakSelf;if(!strongSelf)return;
        strongSelf.decodeRecoveryScheduled=NO;
        if(generation!=strongSelf.decodeRecoveryGeneration)return;
        [strongSelf attemptDecodeRecovery];
    });
}
- (void)attemptDecodeRecovery {
    if(self.stopping||self.decodeRecoveryDone||self.decodeRecoveryInFlight)return;
    if(!self.mailSessionToken.length){self.decodeRecoveryDone=YES;return;}
    if([self hasFreshDecodeMarker]&&[self extensionProcessRunning]){self.decodeRecoveryDone=YES;return;}
    if(self.decodeRecoveryAttempts>=6){self.decodeRecoveryDone=YES;return;}
    if(self.decodeRecoveryAttempts>=1&&!self.decodeRecoveryRepaired){
        // A terminated extension process is not relaunched by Mail's reload
        // request alone. Re-registering the enabled extension revives it.
        self.decodeRecoveryRepaired=YES;
        [self repairExtensionRegistration];
    }
    self.decodeRecoveryAttempts++;
    self.decodeRecoveryInFlight=YES;
    [self reloadMail];
    NSUInteger generation=self.decodeRecoveryGeneration;
    __weak ProbeAppDelegate *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        ProbeAppDelegate *strongSelf=weakSelf;if(!strongSelf)return;
        strongSelf.decodeRecoveryInFlight=NO;
        if(generation!=strongSelf.decodeRecoveryGeneration||strongSelf.decodeRecoveryDone||strongSelf.stopping)return;
        if([strongSelf hasFreshDecodeMarker]&&[strongSelf extensionProcessRunning]){strongSelf.decodeRecoveryDone=YES;return;}
        [strongSelf scheduleDecodeRecoveryAfter:0.5];
    });
}
- (void)mailActivated:(NSNotification *)note {
    [self updateTranslationHotKey];
    NSRunningApplication *application=note.userInfo[NSWorkspaceApplicationKey];
    if(![application.bundleIdentifier isEqual:@"com.apple.mail"])return;
    if(self.decodeRecoveryDone||self.decodeRecoveryScheduled||self.decodeRecoveryInFlight)return;
    if(self.decodeRecoveryAttempts>=6)return;
    [self scheduleDecodeRecoveryAfter:0.8];
}
- (BOOL)mailIsFrontmost {
    return [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqual:@"com.apple.mail"];
}
- (void)removeTranslationHotKey {
    if(self.translationHotKey){UnregisterEventHotKey(self.translationHotKey);self.translationHotKey=NULL;}
    if(self.translationHotKeyHandler){RemoveEventHandler(self.translationHotKeyHandler);self.translationHotKeyHandler=NULL;}
}
- (void)updateTranslationHotKey {
    if(![self mailIsFrontmost]){[self removeTranslationHotKey];return;}
    if(self.translationHotKey||self.stopping)return;
    EventTypeSpec event={kEventClassKeyboard,kEventHotKeyReleased};
    EventHandlerRef handler=NULL;
    EventHotKeyRef hotKey=NULL;
    OSStatus status=InstallEventHandler(GetApplicationEventTarget(),MTHandleTranslationHotKey,1,&event,(__bridge void *)self,&handler);
    if(status==noErr){
        self.translationHotKeyHandler=handler;
        status=RegisterEventHotKey(kVK_ANSI_T,controlKey|cmdKey,MTTranslationHotKey,GetApplicationEventTarget(),0,&hotKey);
    }
    if(status==noErr){self.translationHotKey=hotKey;return;}
    [self removeTranslationHotKey];
    self.statusText=@"无法注册 ⌃⌘T，可从 MailTrans 菜单切换原文和译文。";
}
- (void)toggleSelectedMessage:(id)sender {
    if(self.stopping||self.selectionRunner)return;
    if(![self mailIsFrontmost]){
        self.statusText=@"请先在“邮件”的阅读窗口中选中一封邮件。";
        return;
    }
    [self resolveSelectionAfterReloadForMessageID:nil];
}
- (void)resolveSelectionAfterReloadForMessageID:(NSString *)expectedMessageID {
    // MailKit reloads the visible views, but does not identify the selection.
    // Ask Mail only for the Message-ID in the focused viewer with a single selection.
    NSString *script=@"tell application id \"com.apple.mail\"\n"
                     "try\n"
                     "if (count of windows) is 0 then return \"\"\n"
                     "set frontWindowID to id of front window\n"
                     "repeat with viewer in message viewers\n"
                     "if (id of window of viewer) is frontWindowID then\n"
                     "if not (preview pane is visible of viewer) then return \"\"\n"
                     "set selectedMail to selected messages of viewer\n"
                     "if (count of selectedMail) is 1 then return message id of item 1 of selectedMail\n"
                     "return \"\"\n"
                     "end if\n"
                     "end repeat\n"
                     "on error number -1743\n"
                     "return \"!permission\"\n"
                     "end try\n"
                     "end tell";
    NSTask *task=[NSTask new];
    task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/osascript"];
    task.arguments=@[@"-e",script];
    MTProcessRunner *runner=[[MTProcessRunner alloc]initWithTask:task];
    runner.timeout=60;runner.outputLimit=4096;
    self.selectionRunner=runner;
    dispatch_async(MTBackgroundWorkQueue(),^{
        NSDictionary *result=[runner runWithInput:NSData.data];
        NSString *response=[[NSString alloc]initWithData:result[@"output"]?:NSData.data encoding:NSUTF8StringEncoding];
        NSString *messageID=[response stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.stopping)return;
            self.selectionRunner=nil;
            [self handleSelectedMessageID:messageID expectedMessageID:expectedMessageID];
        });
    });
}
- (void)handleSelectedMessageID:(NSString *)messageID expectedMessageID:(NSString *)expectedMessageID {
    if([messageID isEqual:@"!permission"]){
        self.statusText=@"请在系统设置的“隐私与安全性 → 自动化”中允许 MailTrans 控制“邮件”。";
        return;
    }
    if(![self mailIsFrontmost])return;
    if(!messageID.length){self.statusText=@"请在“邮件”的阅读窗口中选中一封邮件。";return;}
    if(expectedMessageID&&![messageID isEqual:expectedMessageID])return;
    NSString *key=[self.cache translationKeyForMessageID:messageID];
    if(key){[self toggleTranslationForKey:key];return;}
    if(expectedMessageID){self.statusText=@"此邮件无法切换译文。请确认 MailTrans 扩展已启用。";return;}
    [self reloadMail];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(!self.stopping&&!self.selectionRunner&&[self mailIsFrontmost])[self resolveSelectionAfterReloadForMessageID:messageID];
    });
}
- (void)toggleTranslationForKey:(NSString *)key {
    if([self.cache hasTranslatedDisplayForKey:key]){[self restoreKey:key];return;}
    if(self.busy&&[self.workingKey isEqual:key]){
        self.showWorkingTranslation=!self.showWorkingTranslation;
        self.statusText=self.showWorkingTranslation?@"译文准备好后会自动显示。":@"继续显示原文。";
        return;
    }
    [self translateKey:key];
}
- (void)reloadMail {
    [MEExtensionManager reloadVisibleMessagesWithCompletionHandler:^(NSError *error){
        if(error)dispatch_async(dispatch_get_main_queue(),^{self.statusText=@"Mail 暂未刷新。请重新打开这封邮件，译文已保存在本地。";});
    }];
}
- (void)refreshAction:(id)sender {[self reloadMail];[self refreshState];if(!self.recent.count)self.statusText=@"请先启用 Mail 的“MailTrans”扩展，再切换或重新打开一封普通邮件。";}
- (void)scheduleAutomaticTranslations {
    if(self.stopping||!self.automaticTranslationEnabled||!self.mailSessionToken.length)return;
    if(self.scanScheduled){self.scanAgain=YES;return;}
    self.scanScheduled=YES;
    dispatch_async(MTBackgroundWorkQueue(),^{
        // The extension already detected the source language and recorded a
        // durable request. Re-parsing every cached message here duplicated that
        // work and lost requests whenever the host was not yet resident.
        NSMutableArray *keys=[NSMutableArray new];
        for(NSDictionary *entry in [self.cache pendingRequests]){
            if(self.stopping||!self.automaticTranslationEnabled)break;
            if([[entry[@"language"] lowercaseString] hasPrefix:@"en"])[keys addObject:entry[@"key"]];
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.stopping)return;
            self.scanScheduled=NO;
            for(NSString *key in keys)[self.automaticQueue enqueueKey:key];
            [self startNextAutomaticTranslation];
            if(self.scanAgain){self.scanAgain=NO;[self scheduleAutomaticTranslations];}
        });
    });
}
- (void)startNextAutomaticTranslation {
    if(self.busy||self.stopping||!self.automaticTranslationEnabled||self.languageStatusPending||self.englishPreparationPending)return;
    NSString *key=nil;
    while((key=[self.automaticQueue takeNextKey])){
        if([self.cache prefersOriginalForKey:key]||[self.cache hasStoredDisplayForKey:key]||![self.cache hasSourceForKey:key]){[self.cache clearPendingForKey:key];continue;}
        [self translateKey:key automatic:YES];return;
    }
}
- (void)restoreKey:(NSString *)key {
    if(![MTCache isValidKey:key]){self.statusText=@"请先选择一封邮件。";return;}
    [self cancelTranslationForKey:key];[self.cache clearPendingForKey:key];[self.cache restoreKey:key];[self refreshState];[self reloadMail];
    self.statusText=@"已显示原文，按 ⌃⌘T 可切回中文译文。";
}
- (NSURL *)workerURL {return [[NSBundle mainBundle] URLForAuxiliaryExecutable:@"TranslationWorker"];}
- (NSTimeInterval)workerTimeout {return 120;}
- (NSDictionary *)runWorker:(MTMessage *)message {
    MTProcessRunner *runner=nil;NSTask *task=nil;
    @synchronized(self){runner=self.translationRunner;task=self.translationTask;}
    if(!runner||self.stopping)return @{@"errorCode":@"cancelled"};
    if(!task.executableURL)return @{@"errorCode":@"launch_failed",@"message":@"本地翻译程序未能启动，请检查安装。"};
    NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"texts":message.texts,@"target":@"zh-Hans",@"provider":self.providerID?:@"apple-local"} options:0 error:nil];
    NSDictionary *result=[runner runWithInput:data?:NSData.data];
    @synchronized(self){if(self.translationRunner==runner){self.translationRunner=nil;self.translationTask=nil;}}
    NSString *error=result[@"errorCode"];
    if(error){NSString *text=[error isEqual:@"timeout"]?@"翻译超时，原文已保留。可从菜单重试上次失败的邮件。":([error isEqual:@"cancelled"]?@"翻译已取消，原文已保留。":@"本地翻译未完成，原文已保留。可从菜单重试。");return @{@"errorCode":error,@"message":text};}
    id value=[NSJSONSerialization JSONObjectWithData:result[@"output"]?:NSData.data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class]?value:@{@"errorCode":@"worker_failed",@"message":@"本地翻译未完成，原文已保留。可从菜单重试。"};
}
- (void)translateKey:(NSString *)key {[self translateKey:key automatic:NO];}
- (void)translateKey:(NSString *)key automatic:(BOOL)automatic {
    if(self.stopping||(automatic&&!self.automaticTranslationEnabled))return;
    if(![MTCache isValidKey:key]){if(!automatic){self.statusText=@"请在“邮件”中选中一封邮件，然后按 ⌃⌘T。";}else [self startNextAutomaticTranslation];return;}
    if(!automatic&&[self.cache hasStoredDisplayForKey:key]&&[self.cache activateStoredDisplayForKey:key]){
        [self.gate invalidateKey:key];[self.automaticQueue completeKey:key];[self.cache clearPendingForKey:key];
        self.statusText=[NSString stringWithFormat:@"已切回中文：%@",[self.cache subjectForKey:key]?:@"邮件"];
        [self reloadMail];return;
    }
    if(self.busy){if(!automatic){self.statusText=@"正在翻译，请等待当前任务完成。";}return;}
    [self.automaticQueue cancelKey:key];
    NSString *requestKey=key.copy;NSUUID *token=[self.gate beginKey:requestKey];
    NSString *subject=[self.cache subjectForKey:requestKey]?:@"邮件";
    NSTask *task=[NSTask new];NSURL *workerURL=[self workerURL];if(workerURL)task.executableURL=workerURL;
    MTProcessRunner *runner=[[MTProcessRunner alloc]initWithTask:task];runner.timeout=[self workerTimeout];
    @synchronized(self){self.translationTask=task;self.translationRunner=runner;}
    self.busy=YES;self.workingKey=requestKey;self.workingAutomatic=automatic;self.showWorkingTranslation=!automatic;
    self.statusText=[NSString stringWithFormat:@"正在本地翻译：%@",subject];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        // Never hash or parse the full message on the main thread.
        NSData *source=[self.cache sourceForKey:requestKey];MTMessage *message=source?[MTMessage messageWithData:source]:nil;
        NSDictionary *result=message.eligible?[self runWorker:message]:@{@"errorCode":@"source_missing",@"message":@"邮件缓存已过期或类型暂不支持，请重新打开邮件。"};
        // Transient Translation framework errors should not surface as a failure on the first blip.
        if([result[@"errorCode"] isEqual:@"translation_failed"]&&message.eligible)result=[self runWorker:message];
        NSData *display=nil;
        if(message&&[result[@"translations"] isKindOfClass:NSArray.class])display=[message renderTranslations:result[@"translations"]];
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.stopping)return;
            @synchronized(self){self.translationTask=nil;self.translationRunner=nil;}
            BOOL showTranslation=self.showWorkingTranslation;
            self.busy=NO;self.workingKey=nil;self.workingAutomatic=NO;self.showWorkingTranslation=NO;
            [self startPendingEnglishPreparation];
            if(![self.gate isCurrent:token forKey:requestKey]){self.statusText=@"已保留原文，取消了迟到的翻译结果。";[self startNextAutomaticTranslation];return;}
            if(automatic&&[result[@"errorCode"] isEqual:@"source_missing"]){[self.cache clearPendingForKey:requestKey];[self startNextAutomaticTranslation];return;}
            if([result[@"errorCode"] isEqual:@"model_missing"]){
                // Requesting a translation never implies consent to open the download window.
                [self.cache clearPendingForKey:requestKey];
                self.missingLanguage=[result[@"source"] isKindOfClass:NSString.class]?result[@"source"]:nil;
                [self recordFailure:@"缺少本地语言包，已保留原文。" key:requestKey code:@"model_missing"];
                [self startNextAutomaticTranslation];return;
            }
            if(!display || ![self.cache setDisplay:display forKey:requestKey activate:showTranslation]){
                NSString *failureCode=[result[@"errorCode"] isKindOfClass:NSString.class]?result[@"errorCode"]:@"display_failed";[self recordFailure:([result[@"message"] isKindOfClass:NSString.class]?result[@"message"]:@"译文未能显示，原文已保留。") key:requestKey code:failureCode];[self startNextAutomaticTranslation];return;
            }
            [self.automaticQueue completeKey:requestKey];
            [self.cache clearPendingForKey:requestKey];
            if(self.lastFailedKey||self.lastFailureCode.length)[self clearFailureState];
            self.statusText=showTranslation?[NSString stringWithFormat:@"已翻译：%@。按 ⌃⌘T 可显示原文。",subject]:[NSString stringWithFormat:@"译文已就绪：%@。按 ⌃⌘T 查看。",subject];
            [self refreshState];if(showTranslation)[self reloadMail];[self startNextAutomaticTranslation];
        });
    });
}
- (void)prepareLanguage:(NSString *)language completion:(void (^)(BOOL))completion {
    if(self.stopping)return;
    if(self.busy){self.statusText=@"请先取消或等待当前翻译，再准备语言包。";completion(NO);return;}
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"];
    if(language.length>35||[language rangeOfCharacterFromSet:allowed.invertedSet].location!=NSNotFound){completion(NO);return;}
    if([language isEqual:@"en"]){self.englishPreparationAttempted=YES;self.englishPreparationPending=NO;}
    NSLocale *locale=[NSLocale localeWithLocaleIdentifier:@"zh-Hans"];
    NSString *languageName=[locale displayNameForKey:NSLocaleIdentifier value:language]?:language;
    NSURL *helper=[[NSBundle mainBundle].bundleURL URLByAppendingPathComponent:@"Contents/Helpers/LanguageSetup.app/Contents/MacOS/LanguageSetup"];
    self.busy=YES;
    self.statusText=[NSString stringWithFormat:@"正在准备%@ → 中文语言包…",languageName];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSTask *task=[NSTask new];task.executableURL=helper;task.arguments=@[language];
        MTProcessRunner *runner=[[MTProcessRunner alloc]initWithTask:task];runner.timeout=900;runner.outputLimit=1024*1024;
        BOOL ready=NO;
        @synchronized(self){if(self.stopping)[runner cancel];else{self.languageTask=task;self.languageRunner=runner;}}
        NSDictionary *result=[runner runWithInput:NSData.data];
        NSString *text=[[NSString alloc]initWithData:result[@"output"]?:NSData.data encoding:NSUTF8StringEncoding];
        ready=!result[@"errorCode"]&&[result[@"exitStatus"]intValue]==0&&[text containsString:@"MAIL_TRANSLATION_MODELS_READY"];
        @synchronized(self){if(self.languageTask==task){self.languageTask=nil;self.languageRunner=nil;}}
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.stopping)return;
            self.busy=NO;self.statusText=ready?@"本地语言包已准备好。":@"语言包准备未完成，原文已保留。";
            if(ready&&self.lastFailureCode.length)[self clearFailureState];
            [self startPendingEnglishPreparation];
            [self refreshLanguageOptions];
            if(self.setupController.window.visible)[self.setupController refresh:self];
            completion(ready);
        });
    });
}
- (void)clearCache:(id)sender {
    for(NSDictionary *mail in self.cache.recentMessages){[self.gate invalidateKey:mail[@"key"]];[self.automaticQueue cancelKey:mail[@"key"]];}
    if(self.workingKey)[self cancelTranslationForKey:self.workingKey];
    [self clearFailureState];
    [self.cache clear];[self refreshState];[self reloadMail];self.statusText=@"本地缓存已清空，原邮箱中的邮件未改动。";
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return NO; }
@end
#ifndef MT_APP_TEST
int main(int argc,const char *argv[]) {
 @autoreleasepool {
    NSApplication *app=NSApplication.sharedApplication;
    ProbeAppDelegate *delegate=[ProbeAppDelegate new];app.delegate=delegate;
    [app setActivationPolicy:NSApplicationActivationPolicyAccessory];[app run];
 }
}


#endif
