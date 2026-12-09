// AMImportFix.m
// Alight Motion 6.2.60 (Build 869) — Fully Redesigned 4-Tab Dark Studio UI + Direct Import & Project Bridge
// Pure libobjc swizzling (no CydiaSubstrate required — works on jailed sideloaded IPAs).
//
// Verified target symbols on Alight Motion 6.2.60 (Build 869), ARM64, UUID 83b26e67defe3ddb9f91482e576a3570:
//   - _TtC12AlightMotion6MainVC       (class @ 0x103299ef0)
//       - viewDidLoad                 (IMP   @ 0x100509b4c)
//       - viewWillAppear:             (IMP   @ 0x10050bd94)
//       - viewDidAppear:              (IMP   @ 0x10050c184)
//       - viewDidLayoutSubviews       (IMP   @ 0x10050c32c)
//       - onTapAdd:                   (IMP   @ 0x100513298)
//       - onTapAccount:               (IMP   @ 0x100514a58)
//       - onTapSettingButton:         (IMP   @ 0x10051324c)
//   - _TtC12AlightMotion10ProjectsVC  (class @ 0x10329b768)
//       - pCollectionView             (IMP   @ 0x100538010)
//       - collectionView:didSelectItemAtIndexPath: (IMP @ 0x10053a220)
//   - _TtC12AlightMotion11AppDelegate (class @ 0x1032970a0)
//       - application:openURL:options:                       (IMP @ 0x1001ec6f4)
//       - application:continueUserActivity:restorationHandler: (IMP @ 0x1001ec81c)

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <mach-o/dyld.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kAMStudioShellKey = &kAMStudioShellKey;
static IMP gOrigMainVCViewDidLoad = NULL;
static IMP gOrigMainVCViewWillAppear = NULL;
static IMP gOrigMainVCViewDidAppear = NULL;
static IMP gOrigMainVCViewDidLayoutSubviews = NULL;
static IMP gOrigVCPresentVC = NULL;
static IMP gOrigAppDelegateOpenURL = NULL;
static IMP gOrigAppDelegateContinueUA = NULL;
static IMP gOrigReqSetHeader = NULL;
static IMP gOrigReqAddHeader = NULL;
static IMP gOrigReqSetAllHeaders = NULL;
static IMP gOrigSessionDataTask = NULL;
static IMP gOrigSessionDataTaskComp = NULL;
static IMP gOrigSessionDownloadTask = NULL;
static IMP gOrigSessionDownloadTaskComp = NULL;
static CFTimeInterval gAMLinkImportActiveUntil = 0.0;

// Cached Firebase anonymous ID token for sideloaded Cloud Functions (prevents HTTP 500 "INTERNAL")
static NSString *gAMOrigBundleID = @"com.alightcreative.motion";
static NSString *gAMAnonIDToken = nil;
static CFAbsoluteTime gAMAnonTokenExpiry = 0.0;
static NSObject *gAMTokenLock = nil;

// In-memory ring-buffer debug logger (viewable from top-left "Logs" button)
static NSMutableArray<NSString *> *gAMLogLines = nil;
static NSObject *gAMLogLock = nil;

static void AMLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
static void AMLog(NSString *fmt, ...) {
    if (!fmt) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    static NSDateFormatter *df = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"HH:mm:ss.SSS";
    });
    NSString *line = [NSString stringWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], msg];
    if (!gAMLogLock) gAMLogLock = [[NSObject alloc] init];
    @synchronized (gAMLogLock) {
        if (!gAMLogLines) gAMLogLines = [NSMutableArray arrayWithCapacity:300];
        [gAMLogLines addObject:line];
        if (gAMLogLines.count > 400) {
            [gAMLogLines removeObjectsInRange:NSMakeRange(0, gAMLogLines.count - 400)];
        }
    }
}

static NSString *AMGetAllLogsText(void) {
    if (!gAMLogLock) return @"(no logs yet)";
    @synchronized (gAMLogLock) {
        if (gAMLogLines.count == 0) return @"(no logs yet)";
        return [gAMLogLines componentsJoinedByString:@"\n"];
    }
}

static void AMClearLogs(void) {
    if (!gAMLogLock) return;
    @synchronized (gAMLogLock) {
        [gAMLogLines removeAllObjects];
    }
}

typedef NS_ENUM(NSInteger, AMTabIndex) {
    AMTabHome = 0,
    AMTabTutorials = 1,
    AMTabProjects = 2,
    AMTabTemplates = 3,
};

typedef NS_ENUM(NSInteger, AMSortMode) {
    AMSortNewest = 0,
    AMSortName = 1,
    AMSortSize = 2,
};

#pragma mark - Studio Dark Palette

static UIColor *AMColorBg(void)          { return [UIColor colorWithRed:0.063 green:0.071 blue:0.082 alpha:1.0]; } // #101215
static UIColor *AMColorCard(void)        { return [UIColor colorWithRed:0.098 green:0.110 blue:0.129 alpha:1.0]; } // #191C21
static UIColor *AMColorElevated(void)    { return [UIColor colorWithRed:0.133 green:0.149 blue:0.176 alpha:1.0]; } // #22262D
static UIColor *AMColorBorder(void)      { return [UIColor colorWithRed:0.165 green:0.184 blue:0.216 alpha:1.0]; } // #2A2F37
static UIColor *AMColorTabBar(void)      { return [UIColor colorWithRed:0.082 green:0.090 blue:0.106 alpha:1.0]; } // #15171B
static UIColor *AMColorAccent(void)      { return [UIColor colorWithRed:0.161 green:0.780 blue:0.561 alpha:1.0]; } // #29C78F
static UIColor *AMColorViolet(void)      { return [UIColor colorWithRed:0.620 green:0.440 blue:1.000 alpha:1.0]; } // #9E70FF
static UIColor *AMColorBlue(void)        { return [UIColor colorWithRed:0.380 green:0.560 blue:1.000 alpha:1.0]; } // #618FFF
static UIColor *AMColorAmber(void)       { return [UIColor colorWithRed:1.000 green:0.710 blue:0.280 alpha:1.0]; } // #FFB547
static UIColor *AMColorTextPrimary(void) { return [UIColor colorWithWhite:0.96 alpha:1.0]; }
static UIColor *AMColorTextMuted(void)   { return [UIColor colorWithRed:0.56 green:0.60 blue:0.66 alpha:1.0]; }

#pragma mark - Helpers & URL/File Import Logic

static UIViewController *AMTopMostViewController(UIViewController *root) {
    UIViewController *cur = root;
    while (cur.presentedViewController != nil && !cur.presentedViewController.isBeingDismissed) {
        cur = cur.presentedViewController;
    }
    return cur;
}

static void AMShowAlert(UIViewController *presenter, NSString *title, NSString *message) {
    if (!presenter) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                    message:message
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [AMTopMostViewController(presenter) presentViewController:ac animated:YES completion:nil];
    });
}

static BOOL AMIsAlightLinkURL(NSURL *url) {
    if (!url) return NO;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    NSString *host = url.host.lowercaseString ?: @"";
    if ([scheme isEqualToString:@"alightmotion"] ||
        [scheme isEqualToString:@"com.alightcreative.motion"] ||
        [scheme isEqualToString:@"com.alightcreative.motion.enginefix"]) {
        return YES;
    }
    if ([host isEqualToString:@"alight.link"] ||
        [host hasSuffix:@".alight.link"] ||
        [host isEqualToString:@"alight.page.link"] ||
        [host isEqualToString:@"alightcreative.page.link"] ||
        [host isEqualToString:@"alightcreativestaging.page.link"] ||
        [host isEqualToString:@"alightcreative.com"] ||
        [host isEqualToString:@"www.alightcreative.com"]) {
        return YES;
    }
    return NO;
}

static void AMMarkLinkImportActive(CFTimeInterval seconds) {
    CFTimeInterval until = CACurrentMediaTime() + seconds;
    if (until > gAMLinkImportActiveUntil) {
        gAMLinkImportActiveUntil = until;
    }
}

static BOOL AMIsLinkImportActive(void) {
    return CACurrentMediaTime() < gAMLinkImportActiveUntil;
}

static NSString *AMExtractAlightLinkString(NSString *rawText) {
    if (!rawText || rawText.length == 0) return nil;
    // Strip zero-width / invisible characters commonly copied from TikTok/YouTube/Discord
    NSCharacterSet *zwSet = [NSCharacterSet characterSetWithCharactersInString:@"\u200B\u200C\u200D\uFEFF\u2060"];
    NSString *cleaned = [[rawText componentsSeparatedByCharactersInSet:zwSet] componentsJoinedByString:@""];
    NSString *trimmed = [cleaned stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;

    // Extract first URL or bare Alight domain even if surrounded by caption text
    static NSRegularExpression *urlRx = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        urlRx = [NSRegularExpression
            regularExpressionWithPattern:@"((?:https?://|alightmotion://|com\\.alightcreative\\.motion(?:\\.enginefix)?://)[^\\s<>\"'\\)\\]]+|(?:www\\.)?(?:alight\\.link|alight\\.page\\.link|alightcreative\\.page\\.link|alightcreativestaging\\.page\\.link|alightcreative\\.com/am/share)/[^\\s<>\"'\\)\\]]+)"
                                 options:NSRegularExpressionCaseInsensitive
                                   error:nil];
    });
    NSTextCheckingResult *m = [urlRx firstMatchInString:trimmed options:0 range:NSMakeRange(0, trimmed.length)];
    NSString *candidate = (m && m.range.location != NSNotFound) ? [trimmed substringWithRange:m.range] : trimmed;

    // Strip trailing sentence punctuation
    NSCharacterSet *trailPunct = [NSCharacterSet characterSetWithCharactersInString:@".,;:!?)>\"']"];
    while (candidate.length > 0 && [trailPunct characterIsMember:[candidate characterAtIndex:candidate.length - 1]]) {
        candidate = [candidate substringToIndex:candidate.length - 1];
    }
    return candidate.length > 0 ? candidate : nil;
}

static NSURL *AMNormalizeAlightLink(NSString *rawText) {
    NSString *trimmed = AMExtractAlightLinkString(rawText);
    if (trimmed.length == 0) return nil;

    NSString *lower = trimmed.lowercaseString;
    if ([lower hasPrefix:@"www.alight.link/"]) {
        trimmed = [@"https://" stringByAppendingString:[trimmed substringFromIndex:4]];
    } else if ([lower hasPrefix:@"alight.link/"] ||
               [lower hasPrefix:@"alight.page.link/"] ||
               [lower hasPrefix:@"alightcreative.page.link/"] ||
               [lower hasPrefix:@"alightcreativestaging.page.link/"] ||
               [lower hasPrefix:@"alightcreative.com/"] ||
               [lower hasPrefix:@"www.alightcreative.com/"]) {
        trimmed = [@"https://" stringByAppendingString:trimmed];
    } else if ([lower hasPrefix:@"http://alight."] || [lower hasPrefix:@"http://alightcreative."] || [lower hasPrefix:@"http://www.alightcreative."]) {
        trimmed = [trimmed stringByReplacingCharactersInRange:NSMakeRange(0, 7) withString:@"https://"];
    } else if ([lower hasPrefix:@"https://www.alight.link/"]) {
        trimmed = [@"https://alight.link/" stringByAppendingString:[trimmed substringFromIndex:24]];
    }

    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url) {
        NSString *encoded = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLFragmentAllowedCharacterSet]];
        if (encoded) url = [NSURL URLWithString:encoded];
    }
    if (!url || !url.scheme) return nil;
    return url;
}

static NSString *AMFirebaseAPIKey(void) {
    static NSString *cachedKey = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *plistPath = [[NSBundle mainBundle] pathForResource:@"GoogleService-Info" ofType:@"plist"];
        if (plistPath) {
            NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:plistPath];
            NSString *k = dict[@"API_KEY"];
            if ([k isKindOfClass:[NSString class]] && k.length > 10) {
                cachedKey = [k copy];
            }
        }
        if (!cachedKey) {
            // Verified API_KEY from GoogleService-Info.plist in Alight Motion 6.2.60 (Build 869)
            cachedKey = @"AIzaSyCVtn-wKgkQmkVclv4iV4Vm8gK95InfFHQ";
        }
    });
    return cachedKey;
}

static NSString *AMGetCachedAnonToken(void) {
    @synchronized (gAMTokenLock) {
        if (gAMAnonIDToken.length > 0 && CFAbsoluteTimeGetCurrent() < (gAMAnonTokenExpiry - 120.0)) {
            return gAMAnonIDToken;
        }
    }
    return nil;
}

static void AMFetchAnonTokenAsync(void (^ _Nullable completion)(NSString * _Nullable token)) {
    NSString *existing = AMGetCachedAnonToken();
    if (existing) {
        if (completion) completion(existing);
        return;
    }

    NSString *apiKey = AMFirebaseAPIKey();
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=%@", apiKey]];
    if (!url) {
        if (completion) completion(nil);
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:gAMOrigBundleID forHTTPHeaderField:@"X-Ios-Bundle-Identifier"];
    req.HTTPBody = [@"{\"returnSecureToken\":true}" dataUsingEncoding:NSUTF8StringEncoding];

    NSURLSession *sess = [NSURLSession sharedSession];
    NSURLSessionDataTask *task = nil;
    void (^handler)(NSData *, NSURLResponse *, NSError *) = ^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger code = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : -1;
        NSString *tok = nil;
        if (!error && data.length > 0) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:[NSDictionary class]]) {
                NSString *idToken = json[@"idToken"];
                NSString *expStr = json[@"expiresIn"];
                if ([idToken isKindOfClass:[NSString class]] && idToken.length > 20) {
                    double ttl = ([expStr isKindOfClass:[NSString class]] && expStr.doubleValue > 60.0) ? expStr.doubleValue : 3600.0;
                    @synchronized (gAMTokenLock) {
                        gAMAnonIDToken = [idToken copy];
                        gAMAnonTokenExpiry = CFAbsoluteTimeGetCurrent() + ttl;
                    }
                    tok = idToken;
                    AMLog(@"AnonToken OK (HTTP %ld, len=%lu, ttl=%.0fs)", (long)code, (unsigned long)tok.length, ttl);
                } else {
                    NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
                    AMLog(@"AnonToken missing idToken (HTTP %ld): %@", (long)code, [body substringToIndex:MIN(body.length, (NSUInteger)180)]);
                }
            }
        } else {
            AMLog(@"AnonToken ERR (HTTP %ld): %@", (long)code, error.localizedDescription ?: @"empty");
        }
        if (completion) completion(tok);
    };

    if (gOrigSessionDataTaskComp) {
        task = ((NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)))gOrigSessionDataTaskComp)(
            sess, @selector(dataTaskWithRequest:completionHandler:), req, handler);
    } else {
        task = [sess dataTaskWithRequest:req completionHandler:handler];
    }
    [task resume];
}

static NSString *AMGetOrFetchAnonTokenSyncIfBg(void) {
    NSString *tok = AMGetCachedAnonToken();
    if (tok) return tok;

    if ([NSThread isMainThread]) {
        // Never block main thread; trigger async prefetch and return stale token if any
        AMFetchAnonTokenAsync(nil);
        @synchronized (gAMTokenLock) { return gAMAnonIDToken; }
    }

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSString *fetched = nil;
    AMFetchAnonTokenAsync(^(NSString * _Nullable t) {
        fetched = t;
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)));
    if (fetched.length > 0) return fetched;
    @synchronized (gAMTokenLock) { return gAMAnonIDToken; }
}

static NSURLRequest *AMRewriteFirebaseRequest(NSURLRequest *request) {
    if (!request || !request.URL) return request;
    NSString *host = request.URL.host.lowercaseString ?: @"";
    BOOL isCloudFunc = [host hasSuffix:@"cloudfunctions.net"];
    BOOL isStorage = [host isEqualToString:@"firebasestorage.googleapis.com"];
    BOOL isGoogleAPI = [host hasSuffix:@"googleapis.com"] || [host hasSuffix:@"firebaseio.com"] || [host hasSuffix:@"firebaseapp.com"];
    if (!isCloudFunc && !isStorage && !isGoogleAPI) return request;

    NSMutableURLRequest *mut = [request mutableCopy];
    // Always spoof original bundle ID so Google API key restrictions accept sideloaded builds
    NSString *existingBid = [mut valueForHTTPHeaderField:@"X-Ios-Bundle-Identifier"];
    if (isCloudFunc || isStorage || (existingBid && ![existingBid isEqualToString:gAMOrigBundleID])) {
        [mut setValue:gAMOrigBundleID forHTTPHeaderField:@"X-Ios-Bundle-Identifier"];
    }

    // Inject anonymous Firebase ID token when Authorization is absent (fixes HTTP 500 "INTERNAL" on getProjectMetadata/requestProjectDownload)
    BOOL injectedAuth = NO;
    if ((isCloudFunc || isStorage) && [mut valueForHTTPHeaderField:@"Authorization"].length == 0) {
        NSString *tok = AMGetOrFetchAnonTokenSyncIfBg();
        if (tok.length > 0) {
            NSString *prefix = isStorage ? @"Firebase " : @"Bearer ";
            [mut setValue:[prefix stringByAppendingString:tok] forHTTPHeaderField:@"Authorization"];
            injectedAuth = YES;
        }
    }
    if (isCloudFunc || isStorage) {
        AMLog(@"HTTP %@ %@%@ [authInjected=%d, hasAuth=%d]",
              mut.HTTPMethod ?: @"GET",
              host,
              request.URL.path ?: @"",
              injectedAuth ? 1 : 0,
              [mut valueForHTTPHeaderField:@"Authorization"].length > 0 ? 1 : 0);
    }
    return mut;
}

static void AMHookedReqSetHeader(id self, SEL _cmd, NSString *value, NSString *field) {
    if (field && [field caseInsensitiveCompare:@"X-Ios-Bundle-Identifier"] == NSOrderedSame && value.length > 0) {
        value = gAMOrigBundleID;
    }
    if (gOrigReqSetHeader) {
        ((void (*)(id, SEL, NSString *, NSString *))gOrigReqSetHeader)(self, _cmd, value, field);
    }
}

static void AMHookedReqAddHeader(id self, SEL _cmd, NSString *value, NSString *field) {
    if (field && [field caseInsensitiveCompare:@"X-Ios-Bundle-Identifier"] == NSOrderedSame && value.length > 0) {
        value = gAMOrigBundleID;
    }
    if (gOrigReqAddHeader) {
        ((void (*)(id, SEL, NSString *, NSString *))gOrigReqAddHeader)(self, _cmd, value, field);
    }
}

static void AMHookedReqSetAllHeaders(id self, SEL _cmd, NSDictionary<NSString *, NSString *> *headers) {
    if (headers) {
        NSMutableDictionary<NSString *, NSString *> *fixed = nil;
        for (NSString *k in headers) {
            if ([k caseInsensitiveCompare:@"X-Ios-Bundle-Identifier"] == NSOrderedSame) {
                if (!fixed) fixed = [headers mutableCopy];
                fixed[k] = gAMOrigBundleID;
            }
        }
        if (fixed) headers = fixed;
    }
    if (gOrigReqSetAllHeaders) {
        ((void (*)(id, SEL, NSDictionary<NSString *, NSString *> *))gOrigReqSetAllHeaders)(self, _cmd, headers);
    }
}

static NSURLSessionDataTask *AMHookedSessionDataTask(id self, SEL _cmd, NSURLRequest *request) {
    NSURLRequest *rewritten = AMRewriteFirebaseRequest(request);
    return ((NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *))gOrigSessionDataTask)(self, _cmd, rewritten);
}

static NSURLSessionDataTask *AMHookedSessionDataTaskComp(id self, SEL _cmd, NSURLRequest *request, void (^completionHandler)(NSData *, NSURLResponse *, NSError *)) {
    NSURLRequest *rewritten = AMRewriteFirebaseRequest(request);
    return ((NSURLSessionDataTask *(*)(id, SEL, NSURLRequest *, void (^)(NSData *, NSURLResponse *, NSError *)))gOrigSessionDataTaskComp)(self, _cmd, rewritten, completionHandler);
}

static NSURLSessionDownloadTask *AMHookedSessionDownloadTask(id self, SEL _cmd, NSURLRequest *request) {
    NSURLRequest *rewritten = AMRewriteFirebaseRequest(request);
    return ((NSURLSessionDownloadTask *(*)(id, SEL, NSURLRequest *))gOrigSessionDownloadTask)(self, _cmd, rewritten);
}

static NSURLSessionDownloadTask *AMHookedSessionDownloadTaskComp(id self, SEL _cmd, NSURLRequest *request, void (^completionHandler)(NSURL *, NSURLResponse *, NSError *)) {
    NSURLRequest *rewritten = AMRewriteFirebaseRequest(request);
    return ((NSURLSessionDownloadTask *(*)(id, SEL, NSURLRequest *, void (^)(NSURL *, NSURLResponse *, NSError *)))gOrigSessionDownloadTaskComp)(self, _cmd, rewritten, completionHandler);
}

static BOOL AMRouteURLToAppDelegateNow(NSURL *url) {
    if (!url) return NO;
    UIApplication *app = [UIApplication sharedApplication];
    id<UIApplicationDelegate> delegate = app.delegate;
    if (!delegate) return NO;

    if (AMIsAlightLinkURL(url)) {
        AMMarkLinkImportActive(15.0);
    }

    NSString *scheme = url.scheme.lowercaseString;
    AMLog(@"RouteURLNow: %@", url.absoluteString);
    if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) {
        if ([delegate respondsToSelector:@selector(application:continueUserActivity:restorationHandler:)]) {
            NSUserActivity *activity = [[NSUserActivity alloc] initWithActivityType:NSUserActivityTypeBrowsingWeb];
            activity.webpageURL = url;
            BOOL handled = [delegate application:app
                            continueUserActivity:activity
                              restorationHandler:^(NSArray<id<UIUserActivityRestoring>> * _Nullable restorableObjects) {
                                  (void)restorableObjects;
                              }];
            AMLog(@"  continueUserActivity -> %d", handled ? 1 : 0);
            if (handled) return YES;
        }
    }

    if ([delegate respondsToSelector:@selector(application:openURL:options:)]) {
        BOOL handledOpen = [delegate application:app openURL:url options:@{}];
        AMLog(@"  openURL -> %d", handledOpen ? 1 : 0);
        if (handledOpen) {
            return YES;
        }
        // Fallback: convert canonical https://alightcreative.com/am/share/... into native scheme
        NSString *abs = url.absoluteString;
        NSRange r = [abs rangeOfString:@"alightcreative.com/am/share/" options:NSCaseInsensitiveSearch];
        if (r.location != NSNotFound && ![scheme isEqualToString:@"com.alightcreative.motion"]) {
            NSURL *schemeURL = [NSURL URLWithString:[@"com.alightcreative.motion://" stringByAppendingString:[abs substringFromIndex:r.location]]];
            BOOL handledScheme = (schemeURL && [delegate application:app openURL:schemeURL options:@{}]);
            AMLog(@"  openURL(scheme fallback) -> %d", handledScheme ? 1 : 0);
            if (handledScheme) {
                return YES;
            }
        }
    }
    AMLog(@"  RouteURLNow FAILED for %@", url.absoluteString);
    return NO;
}

static BOOL AMRouteURLToAppDelegate(NSURL *url) {
    if (!url) return NO;
    if (AMIsAlightLinkURL(url)) {
        AMMarkLinkImportActive(15.0);
        // Ensure anonymous Firebase ID token is ready before Cloud Functions run (prevents HTTP 500 "INTERNAL")
        if (!AMGetCachedAnonToken()) {
            AMFetchAnonTokenAsync(^(NSString * _Nullable token) {
                (void)token;
                dispatch_async(dispatch_get_main_queue(), ^{
                    AMRouteURLToAppDelegateNow(url);
                });
            });
            return YES;
        }
    }
    return AMRouteURLToAppDelegateNow(url);
}

static NSURL *AMPrepareImportFile(NSURL *pickedURL, NSError **outError) {
    BOOL didStart = [pickedURL startAccessingSecurityScopedResource];
    NSFileManager *fm = [NSFileManager defaultManager];

    NSURL *docsDir = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *inboxDir = [docsDir URLByAppendingPathComponent:@"Inbox" isDirectory:YES];
    if (![fm fileExistsAtPath:inboxDir.path]) {
        [fm createDirectoryAtURL:inboxDir withIntermediateDirectories:YES attributes:nil error:nil];
    }

    NSString *fileName = pickedURL.lastPathComponent.length > 0 ? pickedURL.lastPathComponent : @"ImportedProject.amproj";
    NSURL *destURL = [inboxDir URLByAppendingPathComponent:fileName];
    if ([fm fileExistsAtPath:destURL.path]) {
        NSString *stem = [fileName stringByDeletingPathExtension];
        NSString *ext = [fileName pathExtension];
        NSString *unique = [NSString stringWithFormat:@"%@_%lld.%@", stem, (long long)([[NSDate date] timeIntervalSince1970]), ext];
        destURL = [inboxDir URLByAppendingPathComponent:unique];
    }

    NSError *copyErr = nil;
    BOOL copied = [fm copyItemAtURL:pickedURL toURL:destURL error:&copyErr];
    if (didStart) {
        [pickedURL stopAccessingSecurityScopedResource];
    }
    if (!copied) {
        if (outError) *outError = copyErr;
        return nil;
    }

    NSString *extLower = destURL.pathExtension.lowercaseString;
    if ([extLower isEqualToString:@"xml"]) {
        NSError *readErr = nil;
        NSString *xml = [NSString stringWithContentsOfURL:destURL encoding:NSUTF8StringEncoding error:&readErr];
        if (xml.length > 0 && !readErr) {
            NSRegularExpression *rx = [NSRegularExpression
                regularExpressionWithPattern:@"(media|src)=\"(?:file://[^\"/]*(?:/[^\"/]+)*/|content://[^\"]*/)?([^\"]+)\""
                                     options:NSRegularExpressionCaseInsensitive
                                       error:nil];
            if (rx) {
                NSMutableString *mutableXML = [xml mutableCopy];
                NSArray<NSTextCheckingResult *> *matches = [rx matchesInString:xml options:0 range:NSMakeRange(0, xml.length)];
                for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
                    if (m.numberOfRanges >= 3) {
                        NSString *full = [xml substringWithRange:m.range];
                        if ([full containsString:@"file://"] || [full containsString:@"content://"]) {
                            NSString *attr = [xml substringWithRange:[m rangeAtIndex:1]];
                            NSString *base = [xml substringWithRange:[m rangeAtIndex:2]];
                            NSString *decoded = [base stringByRemovingPercentEncoding] ?: base;
                            NSString *replacement = [NSString stringWithFormat:@"%@=\"amproj:%@\"", attr, decoded];
                            [mutableXML replaceCharactersInRange:m.range withString:replacement];
                        }
                    }
                }
                [mutableXML writeToURL:destURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }
        }
    }

    return destURL;
}

#pragma mark - Native Project Opener Bridge (Direct Swift ABI Call to 0x100244ed8 + MainVC ProjectOpenDelegate)
// Verified on Alight Motion 6.2.60 (Build 869), ARM64, UUID 83b26e67defe3ddb9f91482e576a3570:
//   0x1025b2098 : Foundation.URL type metadata accessor
//   0x1025b2020 : Foundation.URL._unconditionallyBridgeFromObjectiveC(_:)
//   0x1003c5d54 : AlightMotion.SceneInfo type metadata accessor
//   0x100244ed8 : FileManagerExt loadSceneInfo(url:isElement:) throws -> SceneInfo
//   0x1025bb68c : swift_getObjectType
//   0x102ca7804 : ProjectOpenDelegate protocol descriptor
//   0x1025bb440 : swift_conformsToProtocol
//   0x1025bb56c : swift_errorRelease

static BOOL AMDirectOpenSceneFromURL(UIViewController *mainVC, NSURL *fileURL, NSString **outReason) {
#if defined(__arm64__) || defined(__aarch64__)
    if (!mainVC) {
        if (outReason) *outReason = @"MainVC is nil";
        return NO;
    }
    if (!fileURL || !fileURL.isFileURL) {
        if (outReason) *outReason = @"Invalid file URL";
        return NO;
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:fileURL.path]) {
        if (outReason) *outReason = [NSString stringWithFormat:@"File missing: %@", fileURL.lastPathComponent];
        return NO;
    }

    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    uintptr_t fnURLMeta       = (uintptr_t)(0x1025b2098ULL + slide);
    uintptr_t fnURLBridge     = (uintptr_t)(0x1025b2020ULL + slide);
    uintptr_t fnSceneInfoMeta = (uintptr_t)(0x1003c5d54ULL + slide);
    uintptr_t fnLoadSceneInfo = (uintptr_t)(0x100244ed8ULL + slide);
    uintptr_t fnGetObjType    = (uintptr_t)(0x1025bb68cULL + slide);
    uintptr_t protoDesc       = (uintptr_t)(0x102ca7804ULL + slide);
    uintptr_t fnConforms      = (uintptr_t)(0x1025bb440ULL + slide);
    uintptr_t fnErrRelease    = (uintptr_t)(0x1025bb56cULL + slide);

    typedef void *(*MetadataAccessorFn)(uintptr_t);
    typedef void *(*GetObjTypeFn)(void *);
    typedef void *(*ConformsFn)(void *, void *);
    typedef void  (*VWTDestroyFn)(void *, void *);
    typedef void  (*ErrReleaseFn)(void *);

    void *mainVCType = ((GetObjTypeFn)fnGetObjType)((__bridge void *)mainVC);
    void *witnessTable = mainVCType ? ((ConformsFn)fnConforms)(mainVCType, (void *)protoDesc) : NULL;
    if (!witnessTable) {
        if (outReason) *outReason = [NSString stringWithFormat:@"%@ does not conform to ProjectOpenDelegate", NSStringFromClass([mainVC class])];
        return NO;
    }
    uintptr_t fnOpenDelegate = *(uintptr_t *)((uintptr_t)witnessTable + 8);
    if (!fnOpenDelegate) {
        if (outReason) *outReason = @"ProjectOpenDelegate witness method is nil";
        return NO;
    }

    void *urlMeta = ((MetadataAccessorFn)fnURLMeta)(0);
    void *sceneMeta = ((MetadataAccessorFn)fnSceneInfoMeta)(0);
    if (!urlMeta || !sceneMeta) {
        if (outReason) *outReason = @"Metadata accessor returned nil";
        return NO;
    }

    uintptr_t urlVWT = *(uintptr_t *)((uintptr_t)urlMeta - 8);
    uintptr_t sceneVWT = *(uintptr_t *)((uintptr_t)sceneMeta - 8);
    size_t urlSize = *(size_t *)(urlVWT + 0x40);
    size_t sceneSize = *(size_t *)(sceneVWT + 0x40);
    if (urlSize == 0 || urlSize > 4096 || sceneSize == 0 || sceneSize > 8192) {
        if (outReason) *outReason = [NSString stringWithFormat:@"Bad VWT size (url=%zu, scene=%zu)", urlSize, sceneSize];
        return NO;
    }

    void *urlBuf = calloc(1, urlSize + 32);
    void *sceneBuf = calloc(1, sceneSize + 32);
    if (!urlBuf || !sceneBuf) {
        free(urlBuf);
        free(sceneBuf);
        if (outReason) *outReason = @"Allocation failed";
        return NO;
    }

    // 1. Bridge NSURL -> Swift Foundation.URL into urlBuf (x8 = urlBuf, x0 = fileURL)
    {
        register void *r_x0 __asm__("x0") = (__bridge void *)fileURL;
        register void *r_x8 __asm__("x8") = urlBuf;
        register uintptr_t r_fn __asm__("x16") = fnURLBridge;
        __asm__ volatile(
            "blr %2\n"
            : "+r"(r_x0), "+r"(r_x8)
            : "r"(r_fn)
            : "x1", "x2", "x3", "x4", "x5", "x6", "x7", "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x17", "x30", "memory", "cc"
        );
    }

    // 2. Parse SceneInfo from Swift URL (x8 = sceneBuf, x0 = urlBuf, x1 = 0, x21 = 0 -> swifterror in x21)
    void *loadErr = NULL;
    {
        register void *r_x0 __asm__("x0") = urlBuf;
        register uintptr_t r_x1 __asm__("x1") = 0;
        register void *r_x8 __asm__("x8") = sceneBuf;
        register void *r_x21 __asm__("x21") = NULL;
        register uintptr_t r_fn __asm__("x16") = fnLoadSceneInfo;
        __asm__ volatile(
            "blr %4\n"
            : "+r"(r_x0), "+r"(r_x1), "+r"(r_x8), "+r"(r_x21)
            : "r"(r_fn)
            : "x2", "x3", "x4", "x5", "x6", "x7", "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x17", "x30", "memory", "cc"
        );
        loadErr = r_x21;
    }

    VWTDestroyFn urlDestroy = *(VWTDestroyFn *)(urlVWT + 0x08);
    if (urlDestroy) urlDestroy(urlBuf, urlMeta);
    free(urlBuf);

    if (loadErr != NULL) {
        ((ErrReleaseFn)fnErrRelease)(loadErr);
        free(sceneBuf);
        if (outReason) *outReason = [NSString stringWithFormat:@"loadSceneInfo threw error for %@", fileURL.lastPathComponent];
        return NO;
    }

    // 3. Call MainVC's ProjectOpenDelegate.openProject directly (exact sequence from 0x100508124..0x100508148)
    {
        register void *r_x0 __asm__("x0") = sceneBuf;
        register uintptr_t r_x1 __asm__("x1") = 0;
        register uintptr_t r_x2 __asm__("x2") = 1;
        register uintptr_t r_x3 __asm__("x3") = 0;
        register uintptr_t r_x4 __asm__("x4") = 0;
        register uintptr_t r_x5 __asm__("x5") = 0;
        register void *r_x6 __asm__("x6") = mainVCType;
        register void *r_x7 __asm__("x7") = witnessTable;
        register void *r_x20 __asm__("x20") = (__bridge void *)mainVC;
        register uintptr_t r_fn __asm__("x16") = fnOpenDelegate;
        __asm__ volatile(
            "blr %9\n"
            : "+r"(r_x0), "+r"(r_x1), "+r"(r_x2), "+r"(r_x3), "+r"(r_x4), "+r"(r_x5), "+r"(r_x6), "+r"(r_x7), "+r"(r_x20)
            : "r"(r_fn)
            : "x8", "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x17", "x30", "memory", "cc"
        );
    }

    VWTDestroyFn sceneDestroy = *(VWTDestroyFn *)(sceneVWT + 0x08);
    if (sceneDestroy) sceneDestroy(sceneBuf, sceneMeta);
    free(sceneBuf);
    return YES;
#else
    (void)mainVC; (void)fileURL;
    if (outReason) *outReason = @"Unsupported architecture";
    return NO;
#endif
}

static BOOL AMOpenNativeProject(UIViewController *mainVC, UIView *skipShell, NSString *title, NSURL *fileURL, NSString **outReason) {
    (void)skipShell;
    (void)title;
    if (!fileURL) {
        if (outReason) *outReason = @"No file URL";
        return NO;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"xml"]) {
        return AMDirectOpenSceneFromURL(mainVC, fileURL, outReason);
    }
    return AMRouteURLToAppDelegate(fileURL);
}

#pragma mark - Models

@interface AMRecentProjectItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *aspectRatio;
@property (nonatomic, copy) NSString *resolutionText;
@property (nonatomic, copy) NSString *fpsText;
@property (nonatomic, copy) NSString *sizeText;
@property (nonatomic, copy) NSString *relativeTime;
@property (nonatomic, assign) unsigned long long fileSizeBytes;
@property (nonatomic, strong) NSDate *modifiedDate;
@property (nonatomic, strong) NSURL *fileURL;
@property (nonatomic, strong, nullable) UIImage *thumbnail;
@end
@implementation AMRecentProjectItem @end

@interface AMTutorialItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, copy) NSString *duration;
@property (nonatomic, copy) NSString *level;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *steps;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, copy) NSString *youtubeURL;
@property (nonatomic, strong) UIColor *accent;
@end
@implementation AMTutorialItem @end

@interface AMTemplateItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, copy) NSString *aspect;
@property (nonatomic, assign) NSInteger width;
@property (nonatomic, assign) NSInteger height;
@property (nonatomic, assign) NSInteger fps;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, strong) UIColor *accent;
@end
@implementation AMTemplateItem @end

#pragma mark - Local Project Scanner

static NSString *AMFormatAspectRatio(NSInteger w, NSInteger h) {
    if (w <= 0 || h <= 0) return @"16:9";
    NSInteger a = w, b = h;
    while (b != 0) { NSInteger t = a % b; a = b; b = t; }
    NSInteger rw = w / a, rh = h / a;
    if (rw <= 21 && rh <= 21) return [NSString stringWithFormat:@"%ld:%ld", (long)rw, (long)rh];
    double r = (double)w / (double)h;
    if (fabs(r - 16.0 / 9.0) < 0.08) return @"16:9";
    if (fabs(r - 9.0 / 16.0) < 0.08) return @"9:16";
    if (fabs(r - 4.0 / 5.0) < 0.08) return @"4:5";
    if (fabs(r - 1.0) < 0.05) return @"1:1";
    return [NSString stringWithFormat:@"%ldx%ld", (long)w, (long)h];
}

static NSString *AMRelativeTimeString(NSDate *date) {
    if (!date) return @"Recently";
    NSTimeInterval diff = MAX(0, [[NSDate date] timeIntervalSinceDate:date]);
    if (diff < 60) return @"Just now";
    if (diff < 3600) return [NSString stringWithFormat:@"%dm ago", (int)(diff / 60)];
    if (diff < 86400) return [NSString stringWithFormat:@"%dh ago", (int)(diff / 3600)];
    if (diff < 172800) return @"Yesterday";
    return [NSString stringWithFormat:@"%dd ago", (int)(diff / 86400)];
}

static NSString *AMFormatBytes(unsigned long long bytes) {
    if (bytes < 1024) return [NSString stringWithFormat:@"%llu B", bytes];
    if (bytes < 1024 * 1024) return [NSString stringWithFormat:@"%.0f KB", (double)bytes / 1024.0];
    return [NSString stringWithFormat:@"%.1f MB", (double)bytes / (1024.0 * 1024.0)];
}

static BOOL AMShouldSkipPath(NSString *path) {
    static NSArray<NSString *> *skipTokens = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        skipTokens = @[
            @"/BuiltinEffects/", @"/Inbox/", @"/Preferences/", @"/Cookies/",
            @"/WebKit/", @"/SplashBoard/", @"/HTTPStorages/", @"/Saved Application State/",
            @"/Caches/com.apple.", @"/Caches/Snapshots/", @"/Application Support/Google/"
        ];
    });
    for (NSString *tok in skipTokens) {
        if ([path containsString:tok]) return YES;
    }
    return NO;
}

static NSArray<AMRecentProjectItem *> *AMScanLocalProjects(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *lib = [fm URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *caches = [fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;

    NSMutableDictionary<NSString *, NSURL *> *thumbByStem = [NSMutableDictionary dictionary];
    NSMutableArray<NSURL *> *thumbRoots = [NSMutableArray array];
    if (caches) [thumbRoots addObject:[caches URLByAppendingPathComponent:@"projectThumbnails"]];
    if (lib)    [thumbRoots addObject:[lib URLByAppendingPathComponent:@"projectThumbnails"]];
    if (docs)   [thumbRoots addObject:[docs URLByAppendingPathComponent:@"projectThumbnails"]];
    for (NSURL *td in thumbRoots) {
        if ([fm fileExistsAtPath:td.path]) {
            NSArray<NSURL *> *imgs = [fm contentsOfDirectoryAtURL:td includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
            for (NSURL *img in imgs) {
                NSString *stem = img.lastPathComponent.stringByDeletingPathExtension;
                if (stem.length > 0) thumbByStem[stem] = img;
            }
        }
    }

    NSMutableArray<NSURL *> *roots = [NSMutableArray array];
    if (docs) [roots addObject:docs];
    if (lib)  [roots addObject:lib];

    NSMutableSet<NSString *> *seenPaths = [NSMutableSet set];
    NSMutableArray<AMRecentProjectItem *> *items = [NSMutableArray array];
    NSRegularExpression *titleRx = [NSRegularExpression regularExpressionWithPattern:@"title=\"([^\"]+)\"" options:0 error:nil];
    NSRegularExpression *wRx = [NSRegularExpression regularExpressionWithPattern:@"width=\"([0-9]+)\"" options:0 error:nil];
    NSRegularExpression *hRx = [NSRegularExpression regularExpressionWithPattern:@"height=\"([0-9]+)\"" options:0 error:nil];
    NSRegularExpression *fpsRx = [NSRegularExpression regularExpressionWithPattern:@"fps=\"([0-9]+)\"" options:0 error:nil];

    for (NSURL *root in roots) {
        NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:root
                                      includingPropertiesForKeys:@[NSURLContentModificationDateKey, NSURLFileSizeKey]
                                                         options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    errorHandler:nil];
        for (NSURL *u in en) {
            NSString *path = u.path;
            if (!path || AMShouldSkipPath(path)) continue;
            NSString *ext = u.pathExtension.lowercaseString;
            if (!([ext isEqualToString:@"xml"] || [ext isEqualToString:@"amproj"])) continue;
            if ([seenPaths containsObject:path]) continue;

            NSString *title = u.lastPathComponent.stringByDeletingPathExtension;
            NSInteger w = 1080, h = 1920, fps = 60;

            if ([ext isEqualToString:@"xml"]) {
                NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:u error:nil];
                NSData *head = [fh readDataOfLength:4096];
                [fh closeFile];
                NSString *hdr = head.length ? [[NSString alloc] initWithData:head encoding:NSUTF8StringEncoding] : nil;
                if (!hdr || ![hdr containsString:@"<scene"]) continue;

                NSTextCheckingResult *tm = [titleRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                if (tm && tm.numberOfRanges > 1) title = [hdr substringWithRange:[tm rangeAtIndex:1]];
                NSTextCheckingResult *wm = [wRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                NSTextCheckingResult *hm = [hRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                NSTextCheckingResult *fmMatch = [fpsRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                if (wm && hm && wm.numberOfRanges > 1 && hm.numberOfRanges > 1) {
                    w = [[hdr substringWithRange:[wm rangeAtIndex:1]] integerValue];
                    h = [[hdr substringWithRange:[hm rangeAtIndex:1]] integerValue];
                }
                if (fmMatch && fmMatch.numberOfRanges > 1) {
                    fps = [[hdr substringWithRange:[fmMatch rangeAtIndex:1]] integerValue];
                }
            }

            [seenPaths addObject:path];
            NSDate *mod = nil;
            NSNumber *szNum = nil;
            [u getResourceValue:&mod forKey:NSURLContentModificationDateKey error:nil];
            [u getResourceValue:&szNum forKey:NSURLFileSizeKey error:nil];

            AMRecentProjectItem *item = [[AMRecentProjectItem alloc] init];
            item.title = title.length ? title : u.lastPathComponent;
            item.aspectRatio = AMFormatAspectRatio(w, h);
            item.resolutionText = [NSString stringWithFormat:@"%ldx%ld", (long)w, (long)h];
            item.fpsText = [NSString stringWithFormat:@"%ldfps", (long)fps];
            item.fileSizeBytes = szNum.unsignedLongLongValue;
            item.sizeText = AMFormatBytes(item.fileSizeBytes);
            item.modifiedDate = mod ?: [NSDate distantPast];
            item.relativeTime = AMRelativeTimeString(mod);
            item.fileURL = u;

            NSString *stem = u.lastPathComponent.stringByDeletingPathExtension;
            NSString *parentName = u.URLByDeletingLastPathComponent.lastPathComponent;
            NSURL *tURL = thumbByStem[stem] ?: thumbByStem[parentName];
            if (!tURL) {
                NSURL *sibPng = [[u URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"thumb.png"];
                NSURL *sibJpg = [[u URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"thumb.jpg"];
                if ([fm fileExistsAtPath:sibPng.path]) tURL = sibPng;
                else if ([fm fileExistsAtPath:sibJpg.path]) tURL = sibJpg;
            }
            if (tURL) item.thumbnail = [UIImage imageWithContentsOfFile:tURL.path];
            [items addObject:item];
            if (items.count >= 60) break;
        }
        if (items.count >= 60) break;
    }

    [items sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
        return [b.modifiedDate compare:a.modifiedDate];
    }];
    return items;
}

static NSURL *AMCreateStarterTemplateXML(AMTemplateItem *tmpl) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *inbox = [docs URLByAppendingPathComponent:@"Inbox" isDirectory:YES];
    if (![fm fileExistsAtPath:inbox.path]) {
        [fm createDirectoryAtURL:inbox withIntermediateDirectories:YES attributes:nil error:nil];
    }

    NSString *safeName = [[tmpl.title stringByReplacingOccurrencesOfString:@" " withString:@"_"] stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    NSURL *dest = [inbox URLByAppendingPathComponent:[NSString stringWithFormat:@"%@_%lld.xml", safeName, (long long)[[NSDate date] timeIntervalSince1970]]];
    NSString *xml = [NSString stringWithFormat:
        @"<?xml version='1.0' encoding='UTF-8' ?>\n"
        @"<scene title=\"%@\" width=\"%ld\" height=\"%ld\" exportWidth=\"%ld\" exportHeight=\"%ld\" precompose=\"dynamicResolution\" bgcolor=\"#ff101215\" totalTime=\"10000\" fps=\"%ld\" modifiedTime=\"%lld\" amver=\"869\" ffver=\"107\" am=\"com.alightcreative.motion/6.2.60\" ambuild=\"869\">\n"
        @"</scene>\n",
        tmpl.title, (long)tmpl.width, (long)tmpl.height, (long)tmpl.width, (long)tmpl.height, (long)tmpl.fps, (long long)([[NSDate date] timeIntervalSince1970] * 1000.0)];

    NSError *err = nil;
    if (![xml writeToURL:dest atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
        return nil;
    }
    return dest;
}

#pragma mark - Project Card Cell

@interface AMProjectCardCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UILabel *aspectBadge;
@property (nonatomic, strong) UILabel *fpsBadge;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, copy) void (^onMoreTap)(void);
- (void)configureWithItem:(AMRecentProjectItem *)item compact:(BOOL)compact;
@end

@implementation AMProjectCardCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = AMColorCard();
        self.contentView.layer.cornerRadius = 15.0;
        self.contentView.layer.borderWidth = 1.0;
        self.contentView.layer.borderColor = AMColorBorder().CGColor;
        self.contentView.clipsToBounds = YES;

        _thumbView = [[UIImageView alloc] init];
        _thumbView.translatesAutoresizingMaskIntoConstraints = NO;
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
        _thumbView.clipsToBounds = YES;
        _thumbView.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.08 alpha:1.0];

        _aspectBadge = [[UILabel alloc] init];
        _aspectBadge.translatesAutoresizingMaskIntoConstraints = NO;
        _aspectBadge.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
        _aspectBadge.textColor = [UIColor whiteColor];
        _aspectBadge.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
        _aspectBadge.textAlignment = NSTextAlignmentCenter;
        _aspectBadge.layer.cornerRadius = 6.0;
        _aspectBadge.clipsToBounds = YES;

        _fpsBadge = [[UILabel alloc] init];
        _fpsBadge.translatesAutoresizingMaskIntoConstraints = NO;
        _fpsBadge.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightSemibold];
        _fpsBadge.textColor = AMColorAccent();
        _fpsBadge.backgroundColor = [UIColor colorWithRed:0.07 green:0.17 blue:0.13 alpha:0.85];
        _fpsBadge.textAlignment = NSTextAlignmentCenter;
        _fpsBadge.layer.cornerRadius = 6.0;
        _fpsBadge.clipsToBounds = YES;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
        _titleLabel.textColor = AMColorTextPrimary();
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _metaLabel = [[UILabel alloc] init];
        _metaLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _metaLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        _metaLabel.textColor = AMColorTextMuted();
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _moreButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _moreButton.translatesAutoresizingMaskIntoConstraints = NO;
        [_moreButton setTitle:@"•••" forState:UIControlStateNormal];
        _moreButton.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightBold];
        [_moreButton setTitleColor:AMColorTextMuted() forState:UIControlStateNormal];
        [_moreButton addTarget:self action:@selector(didTapMore) forControlEvents:UIControlEventTouchUpInside];

        [self.contentView addSubview:_thumbView];
        [self.contentView addSubview:_aspectBadge];
        [self.contentView addSubview:_fpsBadge];
        [self.contentView addSubview:_titleLabel];
        [self.contentView addSubview:_metaLabel];
        [self.contentView addSubview:_moreButton];

        [NSLayoutConstraint activateConstraints:@[
            [_thumbView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_thumbView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_thumbView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_thumbView.heightAnchor constraintEqualToAnchor:self.contentView.heightAnchor multiplier:0.62],

            [_fpsBadge.leadingAnchor constraintEqualToAnchor:_thumbView.leadingAnchor constant:8.0],
            [_fpsBadge.bottomAnchor constraintEqualToAnchor:_thumbView.bottomAnchor constant:-8.0],
            [_fpsBadge.heightAnchor constraintEqualToConstant:19.0],

            [_aspectBadge.trailingAnchor constraintEqualToAnchor:_thumbView.trailingAnchor constant:-8.0],
            [_aspectBadge.bottomAnchor constraintEqualToAnchor:_thumbView.bottomAnchor constant:-8.0],
            [_aspectBadge.heightAnchor constraintEqualToConstant:19.0],

            [_titleLabel.topAnchor constraintEqualToAnchor:_thumbView.bottomAnchor constant:8.0],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10.0],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10.0],

            [_metaLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3.0],
            [_metaLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_metaLabel.trailingAnchor constraintEqualToAnchor:_moreButton.leadingAnchor constant:-4.0],

            [_moreButton.centerYAnchor constraintEqualToAnchor:_metaLabel.centerYAnchor],
            [_moreButton.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8.0],
            [_moreButton.widthAnchor constraintEqualToConstant:30.0],
            [_moreButton.heightAnchor constraintEqualToConstant:26.0],
        ]];
    }
    return self;
}

- (void)didTapMore {
    if (self.onMoreTap) self.onMoreTap();
}

- (void)configureWithItem:(AMRecentProjectItem *)item compact:(BOOL)compact {
    _titleLabel.text = item.title;
    _aspectBadge.text = [NSString stringWithFormat:@" %@ ", item.aspectRatio];
    _fpsBadge.text = [NSString stringWithFormat:@" %@ ", item.fpsText];
    _metaLabel.text = compact ? item.relativeTime : [NSString stringWithFormat:@"%@ • %@ • %@", item.resolutionText, item.sizeText, item.relativeTime];

    if (item.thumbnail) {
        _thumbView.image = item.thumbnail;
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
    } else {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightRegular];
        _thumbView.image = [[UIImage systemImageNamed:@"film.stack" withConfiguration:cfg] imageWithTintColor:AMColorTextMuted() renderingMode:UIImageRenderingModeAlwaysOriginal];
        _thumbView.contentMode = UIViewContentModeCenter;
    }
}

@end

#pragma mark - Full 4-Tab Studio Shell View

@interface AMStudioShellView : UIView <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UISearchBarDelegate, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *mainVC;
@property (nonatomic, assign) AMTabIndex selectedTab;
@property (nonatomic, assign) AMSortMode sortMode;
@property (nonatomic, assign) BOOL projectsListLayout;
@property (nonatomic, copy) NSString *projectSearchQuery;
@property (nonatomic, copy) NSString *selectedTutorialCat;
@property (nonatomic, copy) NSString *selectedTemplateCat;

@property (nonatomic, strong) UILabel *headerTitleLabel;
@property (nonatomic, strong) UIButton *importButton;
@property (nonatomic, strong) NSArray<UIButton *> *tabButtons;

// 4 Fully Redesigned Tab Containers
@property (nonatomic, strong) UIView *homeTabView;
@property (nonatomic, strong) UIView *tutorialsTabView;
@property (nonatomic, strong) UIView *projectsTabView;
@property (nonatomic, strong) UIView *templatesTabView;

// Home & Projects Grids
@property (nonatomic, strong) UICollectionView *homeGrid;
@property (nonatomic, strong) UILabel *homeEmptyLabel;
@property (nonatomic, strong) UICollectionView *allProjectsGrid;
@property (nonatomic, strong) UILabel *projectsStatsLabel;
@property (nonatomic, strong) UIButton *sortButton;
@property (nonatomic, strong) UIButton *layoutToggleButton;
@property (nonatomic, strong) UILabel *projectsEmptyLabel;

// Dynamic stacks for Tutorials & Templates
@property (nonatomic, strong) UIStackView *tutorialsListStack;
@property (nonatomic, strong) UIStackView *templatesGridStack;

// Data
@property (nonatomic, strong) NSArray<AMRecentProjectItem *> *allProjects;
@property (nonatomic, strong) NSArray<AMRecentProjectItem *> *filteredProjects;
@property (nonatomic, strong) NSArray<AMTutorialItem *> *tutorials;
@property (nonatomic, strong) NSArray<AMTemplateItem *> *templates;

- (instancetype)initWithMainVC:(UIViewController *)mainVC;
- (void)reloadProjects;
@end

@implementation AMStudioShellView

- (instancetype)initWithMainVC:(UIViewController *)mainVC {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _mainVC = mainVC;
        _selectedTab = AMTabHome;
        _sortMode = AMSortNewest;
        _projectsListLayout = NO;
        _projectSearchQuery = @"";
        _selectedTutorialCat = @"All";
        _selectedTemplateCat = @"All";
        _allProjects = @[];
        _filteredProjects = @[];
        self.backgroundColor = AMColorBg();
        self.translatesAutoresizingMaskIntoConstraints = NO;

        [self seedTutorialsAndTemplates];
        [self buildChromeAndTabs];
        [self reloadProjects];
    }
    return self;
}

- (void)seedTutorialsAndTemplates {
    AMTutorialItem *(^mkTut)(NSString *, NSString *, NSString *, NSString *, NSString *, NSString *, NSString *, NSString *, UIColor *) =
    ^AMTutorialItem *(NSString *t, NSString *cat, NSString *dur, NSString *lvl, NSString *sum, NSString *steps, NSString *sym, NSString *yt, UIColor *acc) {
        AMTutorialItem *i = [[AMTutorialItem alloc] init];
        i.title = t; i.category = cat; i.duration = dur; i.level = lvl;
        i.summary = sum; i.steps = steps; i.symbol = sym; i.youtubeURL = yt; i.accent = acc;
        return i;
    };

    _tutorials = @[
        mkTut(@"Keyframe Graphs & Velocity Curves", @"Keyframes", @"5 min", @"Essential",
              @"Craft buttery-smooth speed ramps and cubic bezier motion curves.",
              @"1. Add two keyframes on Move & Transform.\n2. Open the Graph icon between keyframes.\n3. Pull the left handle down-right for snappy ease-out, or use an S-curve for smooth velocity.",
              @"waveform.path.ecg", @"https://www.youtube.com/results?search_query=alight+motion+keyframe+graph+tutorial", AMColorAccent()),
        mkTut(@"Clean Masking & Layer Grouping", @"Basics", @"4 min", @"Beginner",
              @"Isolate subjects, build nested precomps, and keep timelines tidy.",
              @"1. Place your mask shape directly above the media layer.\n2. Select both layers in the timeline.\n3. Tap the Group & Mask icon (middle button) in the top toolbar.",
              @"square.on.square.intersection.dashed", @"https://www.youtube.com/results?search_query=alight+motion+masking+grouping+tutorial", AMColorBlue()),
        mkTut(@"3D Camera, Nulls & Smooth Shake", @"VFX & 3D", @"7 min", @"Pro",
              @"Parent layers to a Null Object and drive parallax depth with a Camera.",
              @"1. Add a Null Object (+ > Object > Null).\n2. Parent your clips to the Null.\n3. Add Oscillate + Swing on the Null for cinematic camera motion without edge streaks (Tiles Fix enabled!).",
              @"cube.transparent.fill", @"https://www.youtube.com/results?search_query=alight+motion+camera+null+object+tutorial", AMColorViolet()),
        mkTut(@"Beat Sync & Audio Markers", @"Audio", @"3 min", @"Beginner",
              @"Snap transitions and shakes directly onto the music waveform.",
              @"1. Import your audio track and expand the waveform.\n2. Play the track and tap the bookmark icon on every beat.\n3. Trim clips and align transition keyframes directly to the markers.",
              @"music.note.list", @"https://www.youtube.com/results?search_query=alight+motion+beat+sync+markers+tutorial", AMColorAmber()),
        mkTut(@"Glow Chains & Color Grading", @"VFX & 3D", @"6 min", @"Intermediate",
              @"Build crisp CC adjustment layers without FP16 flicker or black boxes.",
              @"1. Add a full-screen Rectangle shape above all layers.\n2. Add Copy Background first, then Exposure/Gamma + Saturation + Gaussian Blur.\n3. Engine stability patch keeps mod() & FP16 outputs flicker-free.",
              @"sparkles", @"https://www.youtube.com/results?search_query=alight+motion+color+grading+cc+tutorial", AMColorAccent()),
    ];

    AMTemplateItem *(^mkTmpl)(NSString *, NSString *, NSString *, NSInteger, NSInteger, NSInteger, NSString *, NSString *, UIColor *) =
    ^AMTemplateItem *(NSString *t, NSString *cat, NSString *asp, NSInteger w, NSInteger h, NSInteger fps, NSString *sub, NSString *sym, UIColor *acc) {
        AMTemplateItem *x = [[AMTemplateItem alloc] init];
        x.title = t; x.category = cat; x.aspect = asp; x.width = w; x.height = h; x.fps = fps; x.subtitle = sub; x.symbol = sym; x.accent = acc;
        return x;
    };

    _templates = @[
        mkTmpl(@"Velocity AMV Starter", @"Velocity / AMV", @"9:16", 1080, 1920, 60, @"Vertical 60fps • Reels / TikTok", @"bolt.fill", AMColorAccent()),
        mkTmpl(@"Portrait Edit 4:5", @"Velocity / AMV", @"4:5", 1080, 1350, 60, @"Instagram 60fps • Crisp Framing", @"rectangle.portrait.fill", AMColorViolet()),
        mkTmpl(@"3D Widescreen Intro", @"3D Intro", @"16:9", 1920, 1080, 60, @"Full HD 60fps • YouTube", @"cube.fill", AMColorBlue()),
        mkTmpl(@"Square Seamless Loop", @"Loops", @"1:1", 1080, 1080, 60, @"1:1 60fps • Motion Graphics", @"repeat.circle.fill", AMColorAmber()),
        mkTmpl(@"Cinematic 24fps Film", @"3D Intro", @"16:9", 1920, 1080, 24, @"24fps Widescreen • Grading Ready", @"film.fill", AMColorAccent()),
        mkTmpl(@"Vertical Story / Shorts", @"Social / Reels", @"9:16", 1080, 1920, 30, @"Lightweight 30fps • Fast Render", @"play.square.stack.fill", AMColorViolet()),
    ];
}

#pragma mark - UI Building Helpers

- (UIButton *)makePillButton:(NSString *)title bg:(UIColor *)bg fg:(UIColor *)fg action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    [b setTitleColor:fg forState:UIControlStateNormal];
    b.backgroundColor = bg;
    b.layer.cornerRadius = 15.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    b.contentEdgeInsets = UIEdgeInsetsMake(6.0, 13.0, 6.0, 13.0);
#pragma clang diagnostic pop
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)makeQuickActionCardWithTitle:(NSString *)title symbol:(NSString *)symbol tint:(UIColor *)tint action:(SEL)action {
    UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = AMColorCard();
    card.layer.cornerRadius = 16.0;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = AMColorBorder().CGColor;
    [card addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightMedium];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = tint;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    lbl.textColor = AMColorTextPrimary();
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.8;
    lbl.userInteractionEnabled = NO;

    [card addSubview:icon];
    [card addSubview:lbl];

    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:card.centerXAnchor],
        [icon.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [icon.widthAnchor constraintEqualToConstant:28.0],
        [icon.heightAnchor constraintEqualToConstant:28.0],
        [lbl.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:8.0],
        [lbl.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:6.0],
        [lbl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-6.0],
        [card.heightAnchor constraintEqualToConstant:86.0],
    ]];
    return card;
}

- (UIButton *)makeTabButtonWithTag:(NSInteger)tag title:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.tag = tag;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.tag = 101;
    iv.userInteractionEnabled = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.tag = 102;
    lbl.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.userInteractionEnabled = NO;

    [b addSubview:iv];
    [b addSubview:lbl];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:b.centerXAnchor],
        [iv.topAnchor constraintEqualToAnchor:b.topAnchor constant:8.0],
        [lbl.centerXAnchor constraintEqualToAnchor:b.centerXAnchor],
        [lbl.topAnchor constraintEqualToAnchor:iv.bottomAnchor constant:4.0],
    ]];
    return b;
}

#pragma mark - Build Chrome & All 4 Redesigned Tabs

- (void)buildChromeAndTabs {
    UILayoutGuide *safe = self.safeAreaLayoutGuide;

    // 1. Top Bar (NO "Alight Motion+" brand text; clean section title on left, Import + Profile + Settings on right)
    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    topBar.backgroundColor = AMColorBg();
    [self addSubview:topBar];

    _headerTitleLabel = [[UILabel alloc] init];
    _headerTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _headerTitleLabel.text = @"Home";
    _headerTitleLabel.font = [UIFont systemFontOfSize:22.0 weight:UIFontWeightBold];
    _headerTitleLabel.textColor = AMColorTextPrimary();

    UIButton *logsBtn = [self makePillButton:@"Logs" bg:AMColorElevated() fg:AMColorAmber() action:@selector(onTapLogs)];
    logsBtn.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    logsBtn.layer.borderWidth = 1.0;
    logsBtn.layer.borderColor = [AMColorAmber() colorWithAlphaComponent:0.45].CGColor;

    _importButton = [self makePillButton:@"Import" bg:AMColorAccent() fg:[UIColor whiteColor] action:@selector(presentImportMenu)];

    UIImageSymbolConfiguration *barIconCfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
    UIButton *profileBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    profileBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [profileBtn setImage:[UIImage systemImageNamed:@"person.circle.fill" withConfiguration:barIconCfg] forState:UIControlStateNormal];
    profileBtn.tintColor = AMColorTextMuted();
    [profileBtn addTarget:self action:@selector(onTapAccount) forControlEvents:UIControlEventTouchUpInside];

    UIButton *settingsBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    settingsBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [settingsBtn setImage:[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:barIconCfg] forState:UIControlStateNormal];
    settingsBtn.tintColor = AMColorTextMuted();
    [settingsBtn addTarget:self action:@selector(onTapSettings) forControlEvents:UIControlEventTouchUpInside];

    [topBar addSubview:_headerTitleLabel];
    [topBar addSubview:logsBtn];
    [topBar addSubview:_importButton];
    [topBar addSubview:profileBtn];
    [topBar addSubview:settingsBtn];

    // 2. Content Host for all 4 fully redesigned tabs
    UIView *contentHost = [[UIView alloc] init];
    contentHost.translatesAutoresizingMaskIntoConstraints = NO;
    contentHost.backgroundColor = AMColorBg();
    [self addSubview:contentHost];

    // 3. Bottom Tab Bar
    UIView *tabBar = [[UIView alloc] init];
    tabBar.translatesAutoresizingMaskIntoConstraints = NO;
    tabBar.backgroundColor = AMColorTabBar();
    [self addSubview:tabBar];

    UIView *tabSep = [[UIView alloc] init];
    tabSep.translatesAutoresizingMaskIntoConstraints = NO;
    tabSep.backgroundColor = AMColorBorder();
    [tabBar addSubview:tabSep];

    UIButton *homeTab = [self makeTabButtonWithTag:AMTabHome title:@"Home" symbol:@"house.fill" action:@selector(onTapTab:)];
    UIButton *tutTab = [self makeTabButtonWithTag:AMTabTutorials title:@"Tutorials" symbol:@"play.rectangle.on.rectangle" action:@selector(onTapTab:)];
    UIView *centerSpacer = [[UIView alloc] init];
    centerSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *projTab = [self makeTabButtonWithTag:AMTabProjects title:@"Projects" symbol:@"folder.fill" action:@selector(onTapTab:)];
    UIButton *tmplTab = [self makeTabButtonWithTag:AMTabTemplates title:@"Templates" symbol:@"rectangle.grid.2x2.fill" action:@selector(onTapTab:)];
    _tabButtons = @[homeTab, tutTab, projTab, tmplTab];

    UIStackView *tabStack = [[UIStackView alloc] initWithArrangedSubviews:@[homeTab, tutTab, centerSpacer, projTab, tmplTab]];
    tabStack.translatesAutoresizingMaskIntoConstraints = NO;
    tabStack.axis = UILayoutConstraintAxisHorizontal;
    tabStack.distribution = UIStackViewDistributionFillEqually;
    [tabBar addSubview:tabStack];

    UIButton *addFAB = [UIButton buttonWithType:UIButtonTypeSystem];
    addFAB.translatesAutoresizingMaskIntoConstraints = NO;
    addFAB.backgroundColor = AMColorAccent();
    addFAB.layer.cornerRadius = 26.0;
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightBold];
    [addFAB setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
    addFAB.tintColor = [UIColor whiteColor];
    [addFAB addTarget:self action:@selector(onTapCreate) forControlEvents:UIControlEventTouchUpInside];
    [tabBar addSubview:addFAB];

    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:self.topAnchor],
        [topBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [topBar.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [topBar.bottomAnchor constraintEqualToAnchor:safe.topAnchor constant:50.0],

        [_headerTitleLabel.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor constant:16.0],
        [_headerTitleLabel.bottomAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:-8.0],

        [logsBtn.leadingAnchor constraintEqualToAnchor:_headerTitleLabel.trailingAnchor constant:10.0],
        [logsBtn.centerYAnchor constraintEqualToAnchor:_headerTitleLabel.centerYAnchor],
        [logsBtn.heightAnchor constraintEqualToConstant:28.0],

        [settingsBtn.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor constant:-16.0],
        [settingsBtn.bottomAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:-8.0],
        [settingsBtn.widthAnchor constraintEqualToConstant:30.0],
        [settingsBtn.heightAnchor constraintEqualToConstant:30.0],

        [profileBtn.trailingAnchor constraintEqualToAnchor:settingsBtn.leadingAnchor constant:-10.0],
        [profileBtn.centerYAnchor constraintEqualToAnchor:settingsBtn.centerYAnchor],
        [profileBtn.widthAnchor constraintEqualToConstant:30.0],
        [profileBtn.heightAnchor constraintEqualToConstant:30.0],

        [_importButton.trailingAnchor constraintEqualToAnchor:profileBtn.leadingAnchor constant:-12.0],
        [_importButton.centerYAnchor constraintEqualToAnchor:settingsBtn.centerYAnchor],
        [_importButton.heightAnchor constraintEqualToConstant:32.0],

        [contentHost.topAnchor constraintEqualToAnchor:topBar.bottomAnchor],
        [contentHost.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [contentHost.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [contentHost.bottomAnchor constraintEqualToAnchor:tabBar.topAnchor],

        [tabBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [tabBar.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [tabBar.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [tabBar.topAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-58.0],

        [tabSep.topAnchor constraintEqualToAnchor:tabBar.topAnchor],
        [tabSep.leadingAnchor constraintEqualToAnchor:tabBar.leadingAnchor],
        [tabSep.trailingAnchor constraintEqualToAnchor:tabBar.trailingAnchor],
        [tabSep.heightAnchor constraintEqualToConstant:1.0],

        [tabStack.topAnchor constraintEqualToAnchor:tabBar.topAnchor],
        [tabStack.leadingAnchor constraintEqualToAnchor:tabBar.leadingAnchor],
        [tabStack.trailingAnchor constraintEqualToAnchor:tabBar.trailingAnchor],
        [tabStack.heightAnchor constraintEqualToConstant:54.0],

        [addFAB.centerXAnchor constraintEqualToAnchor:tabBar.centerXAnchor],
        [addFAB.centerYAnchor constraintEqualToAnchor:tabStack.centerYAnchor constant:-6.0],
        [addFAB.widthAnchor constraintEqualToConstant:52.0],
        [addFAB.heightAnchor constraintEqualToConstant:52.0],
    ]];

    // Build all 4 redesigned tab views inside contentHost
    _homeTabView = [self buildHomeTab];
    _tutorialsTabView = [self buildTutorialsTab];
    _projectsTabView = [self buildProjectsTab];
    _templatesTabView = [self buildTemplatesTab];

    for (UIView *tv in @[_homeTabView, _tutorialsTabView, _projectsTabView, _templatesTabView]) {
        [contentHost addSubview:tv];
        [NSLayoutConstraint activateConstraints:@[
            [tv.topAnchor constraintEqualToAnchor:contentHost.topAnchor],
            [tv.leadingAnchor constraintEqualToAnchor:contentHost.leadingAnchor],
            [tv.trailingAnchor constraintEqualToAnchor:contentHost.trailingAnchor],
            [tv.bottomAnchor constraintEqualToAnchor:contentHost.bottomAnchor],
        ]];
    }

    [self selectTab:AMTabHome];
}

#pragma mark - Tab 0: Home

- (UIView *)buildHomeTab {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = AMColorBg();

    UILabel *quickHeader = [[UILabel alloc] init];
    quickHeader.translatesAutoresizingMaskIntoConstraints = NO;
    quickHeader.text = @"Quick Actions";
    quickHeader.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    quickHeader.textColor = AMColorTextPrimary();
    [v addSubview:quickHeader];

    UIStackView *quickRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self makeQuickActionCardWithTitle:@"Create Project" symbol:@"plus.circle.fill" tint:AMColorAccent() action:@selector(onTapCreate)],
        [self makeQuickActionCardWithTitle:@"Use Template" symbol:@"sparkles.rectangle.stack.fill" tint:AMColorViolet() action:@selector(onQuickTemplates)],
        [self makeQuickActionCardWithTitle:@"Tutorials" symbol:@"play.circle.fill" tint:AMColorAmber() action:@selector(onQuickTutorials)],
    ]];
    quickRow.translatesAutoresizingMaskIntoConstraints = NO;
    quickRow.axis = UILayoutConstraintAxisHorizontal;
    quickRow.distribution = UIStackViewDistributionFillEqually;
    quickRow.spacing = 12.0;
    [v addSubview:quickRow];

    UILabel *recentHeader = [[UILabel alloc] init];
    recentHeader.translatesAutoresizingMaskIntoConstraints = NO;
    recentHeader.text = @"Recent Projects";
    recentHeader.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    recentHeader.textColor = AMColorTextPrimary();
    [v addSubview:recentHeader];

    UIButton *seeAll = [UIButton buttonWithType:UIButtonTypeSystem];
    seeAll.translatesAutoresizingMaskIntoConstraints = NO;
    [seeAll setTitle:@"See All" forState:UIControlStateNormal];
    seeAll.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    [seeAll setTitleColor:AMColorAccent() forState:UIControlStateNormal];
    [seeAll addTarget:self action:@selector(onQuickProjects) forControlEvents:UIControlEventTouchUpInside];
    [v addSubview:seeAll];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 12.0;
    layout.sectionInset = UIEdgeInsetsMake(0, 16.0, 16.0, 16.0);

    _homeGrid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _homeGrid.translatesAutoresizingMaskIntoConstraints = NO;
    _homeGrid.backgroundColor = [UIColor clearColor];
    _homeGrid.alwaysBounceVertical = YES;
    _homeGrid.tag = 1;
    _homeGrid.dataSource = self;
    _homeGrid.delegate = self;
    [_homeGrid registerClass:[AMProjectCardCell class] forCellWithReuseIdentifier:@"AMProjectCardCell"];

    UIRefreshControl *rc = [[UIRefreshControl alloc] init];
    rc.tintColor = AMColorAccent();
    [rc addTarget:self action:@selector(reloadProjects) forControlEvents:UIControlEventValueChanged];
    _homeGrid.refreshControl = rc;
    [v addSubview:_homeGrid];

    _homeEmptyLabel = [[UILabel alloc] init];
    _homeEmptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _homeEmptyLabel.text = @"No local projects yet.\nTap + or Import to start editing.";
    _homeEmptyLabel.numberOfLines = 2;
    _homeEmptyLabel.textAlignment = NSTextAlignmentCenter;
    _homeEmptyLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
    _homeEmptyLabel.textColor = AMColorTextMuted();
    _homeEmptyLabel.hidden = YES;
    [v addSubview:_homeEmptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [quickHeader.topAnchor constraintEqualToAnchor:v.topAnchor constant:8.0],
        [quickHeader.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16.0],

        [quickRow.topAnchor constraintEqualToAnchor:quickHeader.bottomAnchor constant:10.0],
        [quickRow.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16.0],
        [quickRow.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-16.0],

        [recentHeader.topAnchor constraintEqualToAnchor:quickRow.bottomAnchor constant:20.0],
        [recentHeader.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16.0],

        [seeAll.centerYAnchor constraintEqualToAnchor:recentHeader.centerYAnchor],
        [seeAll.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-16.0],

        [_homeGrid.topAnchor constraintEqualToAnchor:recentHeader.bottomAnchor constant:12.0],
        [_homeGrid.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
        [_homeGrid.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [_homeGrid.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],

        [_homeEmptyLabel.centerXAnchor constraintEqualToAnchor:_homeGrid.centerXAnchor],
        [_homeEmptyLabel.centerYAnchor constraintEqualToAnchor:_homeGrid.centerYAnchor],
    ]];
    return v;
}

#pragma mark - Tab 1: Tutorials (Fully Redesigned Learning Hub)

- (UIView *)buildTutorialsTab {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = AMColorBg();

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [v addSubview:scroll];

    UIStackView *rootStack = [[UIStackView alloc] init];
    rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    rootStack.axis = UILayoutConstraintAxisVertical;
    rootStack.spacing = 14.0;
    [scroll addSubview:rootStack];

    // Hero Featured Card
    UIView *hero = [[UIView alloc] init];
    hero.translatesAutoresizingMaskIntoConstraints = NO;
    hero.backgroundColor = [UIColor colorWithRed:0.08 green:0.16 blue:0.14 alpha:1.0];
    hero.layer.cornerRadius = 18.0;
    hero.layer.borderWidth = 1.0;
    hero.layer.borderColor = [AMColorAccent() colorWithAlphaComponent:0.45].CGColor;

    UILabel *heroBadge = [[UILabel alloc] init];
    heroBadge.translatesAutoresizingMaskIntoConstraints = NO;
    heroBadge.text = @"  FEATURED GUIDE  ";
    heroBadge.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];
    heroBadge.textColor = AMColorBg();
    heroBadge.backgroundColor = AMColorAccent();
    heroBadge.layer.cornerRadius = 8.0;
    heroBadge.clipsToBounds = YES;

    UILabel *heroTitle = [[UILabel alloc] init];
    heroTitle.translatesAutoresizingMaskIntoConstraints = NO;
    heroTitle.text = @"Pro Motion & Velocity Workflow";
    heroTitle.font = [UIFont systemFontOfSize:18.0 weight:UIFontWeightBold];
    heroTitle.textColor = AMColorTextPrimary();

    UILabel *heroSub = [[UILabel alloc] init];
    heroSub.translatesAutoresizingMaskIntoConstraints = NO;
    heroSub.text = @"Tap any lesson below for instant in-app step cards or jump straight to video guides.";
    heroSub.numberOfLines = 2;
    heroSub.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    heroSub.textColor = AMColorTextMuted();

    [hero addSubview:heroBadge];
    [hero addSubview:heroTitle];
    [hero addSubview:heroSub];
    [NSLayoutConstraint activateConstraints:@[
        [heroBadge.topAnchor constraintEqualToAnchor:hero.topAnchor constant:16.0],
        [heroBadge.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:16.0],
        [heroBadge.heightAnchor constraintEqualToConstant:20.0],
        [heroTitle.topAnchor constraintEqualToAnchor:heroBadge.bottomAnchor constant:10.0],
        [heroTitle.leadingAnchor constraintEqualToAnchor:hero.leadingAnchor constant:16.0],
        [heroTitle.trailingAnchor constraintEqualToAnchor:hero.trailingAnchor constant:-16.0],
        [heroSub.topAnchor constraintEqualToAnchor:heroTitle.bottomAnchor constant:5.0],
        [heroSub.leadingAnchor constraintEqualToAnchor:heroTitle.leadingAnchor],
        [heroSub.trailingAnchor constraintEqualToAnchor:heroTitle.trailingAnchor],
        [heroSub.bottomAnchor constraintEqualToAnchor:hero.bottomAnchor constant:-16.0],
    ]];
    [rootStack addArrangedSubview:hero];

    // Category Filter Chips
    UIScrollView *chipScroll = [[UIScrollView alloc] init];
    chipScroll.translatesAutoresizingMaskIntoConstraints = NO;
    chipScroll.showsHorizontalScrollIndicator = NO;
    UIStackView *chipRow = [[UIStackView alloc] init];
    chipRow.translatesAutoresizingMaskIntoConstraints = NO;
    chipRow.axis = UILayoutConstraintAxisHorizontal;
    chipRow.spacing = 8.0;
    [chipScroll addSubview:chipRow];

    NSArray<NSString *> *cats = @[@"All", @"Basics", @"Keyframes", @"VFX & 3D", @"Audio"];
    for (NSInteger idx = 0; idx < (NSInteger)cats.count; idx++) {
        UIButton *chip = [self makePillButton:cats[idx]
                                           bg:(idx == 0 ? AMColorAccent() : AMColorElevated())
                                           fg:(idx == 0 ? [UIColor whiteColor] : AMColorTextMuted())
                                       action:@selector(onTapTutorialCategory:)];
        chip.tag = 300 + idx;
        [chipRow addArrangedSubview:chip];
    }
    [NSLayoutConstraint activateConstraints:@[
        [chipScroll.heightAnchor constraintEqualToConstant:34.0],
        [chipRow.topAnchor constraintEqualToAnchor:chipScroll.topAnchor],
        [chipRow.bottomAnchor constraintEqualToAnchor:chipScroll.bottomAnchor],
        [chipRow.leadingAnchor constraintEqualToAnchor:chipScroll.leadingAnchor],
        [chipRow.trailingAnchor constraintEqualToAnchor:chipScroll.trailingAnchor],
        [chipRow.heightAnchor constraintEqualToAnchor:chipScroll.heightAnchor],
    ]];
    [rootStack addArrangedSubview:chipScroll];

    _tutorialsListStack = [[UIStackView alloc] init];
    _tutorialsListStack.translatesAutoresizingMaskIntoConstraints = NO;
    _tutorialsListStack.axis = UILayoutConstraintAxisVertical;
    _tutorialsListStack.spacing = 12.0;
    [rootStack addArrangedSubview:_tutorialsListStack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:v.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],

        [rootStack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:8.0],
        [rootStack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16.0],
        [rootStack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16.0],
        [rootStack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20.0],
        [rootStack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32.0],
    ]];

    [self rebuildTutorialsList];
    return v;
}

- (void)rebuildTutorialsList {
    for (UIView *s in _tutorialsListStack.arrangedSubviews) {
        [_tutorialsListStack removeArrangedSubview:s];
        [s removeFromSuperview];
    }
    for (NSInteger idx = 0; idx < (NSInteger)_tutorials.count; idx++) {
        AMTutorialItem *item = _tutorials[idx];
        if (![_selectedTutorialCat isEqualToString:@"All"] && ![item.category isEqualToString:_selectedTutorialCat]) continue;

        UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.backgroundColor = AMColorCard();
        card.layer.cornerRadius = 16.0;
        card.layer.borderWidth = 1.0;
        card.layer.borderColor = AMColorBorder().CGColor;
        card.tag = idx;
        [card addTarget:self action:@selector(onTapTutorialCard:) forControlEvents:UIControlEventTouchUpInside];

        UIView *iconBox = [[UIView alloc] init];
        iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        iconBox.backgroundColor = [item.accent colorWithAlphaComponent:0.16];
        iconBox.layer.cornerRadius = 12.0;
        iconBox.userInteractionEnabled = NO;

        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
        UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:item.symbol withConfiguration:cfg]];
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        iv.tintColor = item.accent;
        iv.userInteractionEnabled = NO;
        [iconBox addSubview:iv];

        UILabel *tLbl = [[UILabel alloc] init];
        tLbl.translatesAutoresizingMaskIntoConstraints = NO;
        tLbl.text = item.title;
        tLbl.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        tLbl.textColor = AMColorTextPrimary();
        tLbl.numberOfLines = 1;
        tLbl.userInteractionEnabled = NO;

        UILabel *sLbl = [[UILabel alloc] init];
        sLbl.translatesAutoresizingMaskIntoConstraints = NO;
        sLbl.text = item.summary;
        sLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        sLbl.textColor = AMColorTextMuted();
        sLbl.numberOfLines = 2;
        sLbl.userInteractionEnabled = NO;

        UILabel *meta = [[UILabel alloc] init];
        meta.translatesAutoresizingMaskIntoConstraints = NO;
        meta.text = [NSString stringWithFormat:@"%@  •  %@  •  %@", item.category, item.duration, item.level];
        meta.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        meta.textColor = item.accent;
        meta.userInteractionEnabled = NO;

        [card addSubview:iconBox];
        [card addSubview:tLbl];
        [card addSubview:sLbl];
        [card addSubview:meta];

        [NSLayoutConstraint activateConstraints:@[
            [iconBox.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
            [iconBox.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [iconBox.widthAnchor constraintEqualToConstant:46.0],
            [iconBox.heightAnchor constraintEqualToConstant:46.0],
            [iv.centerXAnchor constraintEqualToAnchor:iconBox.centerXAnchor],
            [iv.centerYAnchor constraintEqualToAnchor:iconBox.centerYAnchor],

            [tLbl.topAnchor constraintEqualToAnchor:card.topAnchor constant:14.0],
            [tLbl.leadingAnchor constraintEqualToAnchor:iconBox.trailingAnchor constant:12.0],
            [tLbl.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],

            [sLbl.topAnchor constraintEqualToAnchor:tLbl.bottomAnchor constant:4.0],
            [sLbl.leadingAnchor constraintEqualToAnchor:tLbl.leadingAnchor],
            [sLbl.trailingAnchor constraintEqualToAnchor:tLbl.trailingAnchor],

            [meta.topAnchor constraintEqualToAnchor:sLbl.bottomAnchor constant:6.0],
            [meta.leadingAnchor constraintEqualToAnchor:tLbl.leadingAnchor],
            [meta.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14.0],
        ]];
        [_tutorialsListStack addArrangedSubview:card];
    }
}

#pragma mark - Tab 2: Projects (Fully Redesigned Manager with Search, Sort, Grid/List & Actions)

- (UIView *)buildProjectsTab {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = AMColorBg();

    UISearchBar *search = [[UISearchBar alloc] init];
    search.translatesAutoresizingMaskIntoConstraints = NO;
    search.searchBarStyle = UISearchBarStyleMinimal;
    search.placeholder = @"Search projects...";
    search.delegate = self;
    search.tintColor = AMColorAccent();
    search.searchTextField.textColor = AMColorTextPrimary();
    search.searchTextField.backgroundColor = AMColorCard();
    [v addSubview:search];

    _projectsStatsLabel = [[UILabel alloc] init];
    _projectsStatsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _projectsStatsLabel.text = @"0 projects";
    _projectsStatsLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    _projectsStatsLabel.textColor = AMColorTextMuted();
    [v addSubview:_projectsStatsLabel];

    _sortButton = [self makePillButton:@"Sort: Newest" bg:AMColorElevated() fg:AMColorTextPrimary() action:@selector(onTapCycleSort)];
    _layoutToggleButton = [self makePillButton:@"List" bg:AMColorElevated() fg:AMColorAccent() action:@selector(onTapToggleLayout)];
    [v addSubview:_sortButton];
    [v addSubview:_layoutToggleButton];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 12.0;
    layout.sectionInset = UIEdgeInsetsMake(0, 16.0, 16.0, 16.0);

    _allProjectsGrid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _allProjectsGrid.translatesAutoresizingMaskIntoConstraints = NO;
    _allProjectsGrid.backgroundColor = [UIColor clearColor];
    _allProjectsGrid.alwaysBounceVertical = YES;
    _allProjectsGrid.tag = 2;
    _allProjectsGrid.dataSource = self;
    _allProjectsGrid.delegate = self;
    [_allProjectsGrid registerClass:[AMProjectCardCell class] forCellWithReuseIdentifier:@"AMProjectCardCell"];

    UIRefreshControl *rc = [[UIRefreshControl alloc] init];
    rc.tintColor = AMColorAccent();
    [rc addTarget:self action:@selector(reloadProjects) forControlEvents:UIControlEventValueChanged];
    _allProjectsGrid.refreshControl = rc;
    [v addSubview:_allProjectsGrid];

    _projectsEmptyLabel = [[UILabel alloc] init];
    _projectsEmptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _projectsEmptyLabel.text = @"No matching projects.\nCreate a new project or tap Import.";
    _projectsEmptyLabel.numberOfLines = 2;
    _projectsEmptyLabel.textAlignment = NSTextAlignmentCenter;
    _projectsEmptyLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
    _projectsEmptyLabel.textColor = AMColorTextMuted();
    _projectsEmptyLabel.hidden = YES;
    [v addSubview:_projectsEmptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [search.topAnchor constraintEqualToAnchor:v.topAnchor constant:2.0],
        [search.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:8.0],
        [search.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-8.0],

        [_projectsStatsLabel.topAnchor constraintEqualToAnchor:search.bottomAnchor constant:6.0],
        [_projectsStatsLabel.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:16.0],

        [_layoutToggleButton.centerYAnchor constraintEqualToAnchor:_projectsStatsLabel.centerYAnchor],
        [_layoutToggleButton.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-16.0],
        [_layoutToggleButton.heightAnchor constraintEqualToConstant:28.0],

        [_sortButton.centerYAnchor constraintEqualToAnchor:_projectsStatsLabel.centerYAnchor],
        [_sortButton.trailingAnchor constraintEqualToAnchor:_layoutToggleButton.leadingAnchor constant:-8.0],
        [_sortButton.heightAnchor constraintEqualToConstant:28.0],

        [_allProjectsGrid.topAnchor constraintEqualToAnchor:_projectsStatsLabel.bottomAnchor constant:14.0],
        [_allProjectsGrid.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
        [_allProjectsGrid.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [_allProjectsGrid.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],

        [_projectsEmptyLabel.centerXAnchor constraintEqualToAnchor:_allProjectsGrid.centerXAnchor],
        [_projectsEmptyLabel.centerYAnchor constraintEqualToAnchor:_allProjectsGrid.centerYAnchor],
    ]];
    return v;
}

#pragma mark - Tab 3: Templates (Fully Redesigned Template Studio)

- (UIView *)buildTemplatesTab {
    UIView *v = [[UIView alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.backgroundColor = AMColorBg();

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    [v addSubview:scroll];

    UIStackView *rootStack = [[UIStackView alloc] init];
    rootStack.translatesAutoresizingMaskIntoConstraints = NO;
    rootStack.axis = UILayoutConstraintAxisVertical;
    rootStack.spacing = 14.0;
    [scroll addSubview:rootStack];

    // Community Link / Package Import Banner
    UIView *banner = [[UIView alloc] init];
    banner.translatesAutoresizingMaskIntoConstraints = NO;
    banner.backgroundColor = AMColorCard();
    banner.layer.cornerRadius = 18.0;
    banner.layer.borderWidth = 1.0;
    banner.layer.borderColor = [AMColorViolet() colorWithAlphaComponent:0.5].CGColor;

    UILabel *bTitle = [[UILabel alloc] init];
    bTitle.translatesAutoresizingMaskIntoConstraints = NO;
    bTitle.text = @"Import Community Template";
    bTitle.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
    bTitle.textColor = AMColorTextPrimary();

    UILabel *bSub = [[UILabel alloc] init];
    bSub.translatesAutoresizingMaskIntoConstraints = NO;
    bSub.text = @"Open any alight.link URL, .amproj package, or .xml template with compatibility & media fixes active.";
    bSub.numberOfLines = 2;
    bSub.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    bSub.textColor = AMColorTextMuted();

    UIButton *pasteBtn = [self makePillButton:@"Paste Link" bg:AMColorAccent() fg:[UIColor whiteColor] action:@selector(presentLinkPrompt)];
    UIButton *fileBtn = [self makePillButton:@"Pick .amproj / .xml" bg:AMColorElevated() fg:AMColorTextPrimary() action:@selector(presentDocumentPicker)];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[pasteBtn, fileBtn]];
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10.0;
    btnRow.distribution = UIStackViewDistributionFillEqually;

    [banner addSubview:bTitle];
    [banner addSubview:bSub];
    [banner addSubview:btnRow];
    [NSLayoutConstraint activateConstraints:@[
        [bTitle.topAnchor constraintEqualToAnchor:banner.topAnchor constant:16.0],
        [bTitle.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor constant:16.0],
        [bTitle.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor constant:-16.0],
        [bSub.topAnchor constraintEqualToAnchor:bTitle.bottomAnchor constant:4.0],
        [bSub.leadingAnchor constraintEqualToAnchor:bTitle.leadingAnchor],
        [bSub.trailingAnchor constraintEqualToAnchor:bTitle.trailingAnchor],
        [btnRow.topAnchor constraintEqualToAnchor:bSub.bottomAnchor constant:12.0],
        [btnRow.leadingAnchor constraintEqualToAnchor:bTitle.leadingAnchor],
        [btnRow.trailingAnchor constraintEqualToAnchor:bTitle.trailingAnchor],
        [btnRow.heightAnchor constraintEqualToConstant:36.0],
        [btnRow.bottomAnchor constraintEqualToAnchor:banner.bottomAnchor constant:-16.0],
    ]];
    [rootStack addArrangedSubview:banner];

    // Category Filter Chips
    UIScrollView *chipScroll = [[UIScrollView alloc] init];
    chipScroll.translatesAutoresizingMaskIntoConstraints = NO;
    chipScroll.showsHorizontalScrollIndicator = NO;
    UIStackView *chipRow = [[UIStackView alloc] init];
    chipRow.translatesAutoresizingMaskIntoConstraints = NO;
    chipRow.axis = UILayoutConstraintAxisHorizontal;
    chipRow.spacing = 8.0;
    [chipScroll addSubview:chipRow];

    NSArray<NSString *> *cats = @[@"All", @"Velocity / AMV", @"3D Intro", @"Social / Reels", @"Loops"];
    for (NSInteger idx = 0; idx < (NSInteger)cats.count; idx++) {
        UIButton *chip = [self makePillButton:cats[idx]
                                           bg:(idx == 0 ? AMColorAccent() : AMColorElevated())
                                           fg:(idx == 0 ? [UIColor whiteColor] : AMColorTextMuted())
                                       action:@selector(onTapTemplateCategory:)];
        chip.tag = 400 + idx;
        [chipRow addArrangedSubview:chip];
    }
    [NSLayoutConstraint activateConstraints:@[
        [chipScroll.heightAnchor constraintEqualToConstant:34.0],
        [chipRow.topAnchor constraintEqualToAnchor:chipScroll.topAnchor],
        [chipRow.bottomAnchor constraintEqualToAnchor:chipScroll.bottomAnchor],
        [chipRow.leadingAnchor constraintEqualToAnchor:chipScroll.leadingAnchor],
        [chipRow.trailingAnchor constraintEqualToAnchor:chipScroll.trailingAnchor],
        [chipRow.heightAnchor constraintEqualToAnchor:chipScroll.heightAnchor],
    ]];
    [rootStack addArrangedSubview:chipScroll];

    _templatesGridStack = [[UIStackView alloc] init];
    _templatesGridStack.translatesAutoresizingMaskIntoConstraints = NO;
    _templatesGridStack.axis = UILayoutConstraintAxisVertical;
    _templatesGridStack.spacing = 12.0;
    [rootStack addArrangedSubview:_templatesGridStack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:v.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],

        [rootStack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:8.0],
        [rootStack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16.0],
        [rootStack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16.0],
        [rootStack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-20.0],
        [rootStack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32.0],
    ]];

    [self rebuildTemplatesList];
    return v;
}

- (void)rebuildTemplatesList {
    for (UIView *s in _templatesGridStack.arrangedSubviews) {
        [_templatesGridStack removeArrangedSubview:s];
        [s removeFromSuperview];
    }

    NSMutableArray<NSNumber *> *matchingIndices = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)_templates.count; i++) {
        if ([_selectedTemplateCat isEqualToString:@"All"] || [_templates[i].category isEqualToString:_selectedTemplateCat]) {
            [matchingIndices addObject:@(i)];
        }
    }

    for (NSInteger i = 0; i < (NSInteger)matchingIndices.count; i += 2) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.distribution = UIStackViewDistributionFillEqually;
        row.spacing = 12.0;

        for (NSInteger c = 0; c < 2; c++) {
            if (i + c < (NSInteger)matchingIndices.count) {
                NSInteger idx = matchingIndices[i + c].integerValue;
                AMTemplateItem *t = _templates[idx];

                UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
                card.translatesAutoresizingMaskIntoConstraints = NO;
                card.backgroundColor = AMColorCard();
                card.layer.cornerRadius = 16.0;
                card.layer.borderWidth = 1.0;
                card.layer.borderColor = AMColorBorder().CGColor;
                card.tag = idx;
                [card addTarget:self action:@selector(onTapTemplateCard:) forControlEvents:UIControlEventTouchUpInside];

                UIView *topBanner = [[UIView alloc] init];
                topBanner.translatesAutoresizingMaskIntoConstraints = NO;
                topBanner.backgroundColor = [t.accent colorWithAlphaComponent:0.15];
                topBanner.layer.cornerRadius = 12.0;
                topBanner.userInteractionEnabled = NO;

                UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
                UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:t.symbol withConfiguration:cfg]];
                iv.translatesAutoresizingMaskIntoConstraints = NO;
                iv.tintColor = t.accent;
                iv.userInteractionEnabled = NO;
                [topBanner addSubview:iv];

                UILabel *badge = [[UILabel alloc] init];
                badge.translatesAutoresizingMaskIntoConstraints = NO;
                badge.text = [NSString stringWithFormat:@" %@ • %ldfps ", t.aspect, (long)t.fps];
                badge.font = [UIFont systemFontOfSize:10.0 weight:UIFontWeightBold];
                badge.textColor = [UIColor whiteColor];
                badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
                badge.layer.cornerRadius = 6.0;
                badge.clipsToBounds = YES;
                badge.userInteractionEnabled = NO;
                [topBanner addSubview:badge];

                UILabel *title = [[UILabel alloc] init];
                title.translatesAutoresizingMaskIntoConstraints = NO;
                title.text = t.title;
                title.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
                title.textColor = AMColorTextPrimary();
                title.userInteractionEnabled = NO;

                UILabel *sub = [[UILabel alloc] init];
                sub.translatesAutoresizingMaskIntoConstraints = NO;
                sub.text = t.subtitle;
                sub.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
                sub.textColor = AMColorTextMuted();
                sub.numberOfLines = 2;
                sub.userInteractionEnabled = NO;

                [card addSubview:topBanner];
                [card addSubview:title];
                [card addSubview:sub];

                [NSLayoutConstraint activateConstraints:@[
                    [topBanner.topAnchor constraintEqualToAnchor:card.topAnchor constant:10.0],
                    [topBanner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10.0],
                    [topBanner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10.0],
                    [topBanner.heightAnchor constraintEqualToConstant:72.0],
                    [iv.centerXAnchor constraintEqualToAnchor:topBanner.centerXAnchor],
                    [iv.centerYAnchor constraintEqualToAnchor:topBanner.centerYAnchor constant:-6.0],
                    [badge.trailingAnchor constraintEqualToAnchor:topBanner.trailingAnchor constant:-6.0],
                    [badge.bottomAnchor constraintEqualToAnchor:topBanner.bottomAnchor constant:-6.0],
                    [badge.heightAnchor constraintEqualToConstant:18.0],

                    [title.topAnchor constraintEqualToAnchor:topBanner.bottomAnchor constant:10.0],
                    [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10.0],
                    [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10.0],

                    [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3.0],
                    [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
                    [sub.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],
                    [sub.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12.0],
                ]];
                [row addArrangedSubview:card];
            } else {
                UIView *spacer = [[UIView alloc] init];
                [row addArrangedSubview:spacer];
            }
        }
        [_templatesGridStack addArrangedSubview:row];
    }
}

#pragma mark - Tab Switching & Data Reload

- (void)selectTab:(AMTabIndex)tab {
    _selectedTab = tab;
    NSArray<NSString *> *titles = @[@"Home", @"Tutorials", @"Projects", @"Templates"];
    _headerTitleLabel.text = titles[tab];

    _homeTabView.hidden = (tab != AMTabHome);
    _tutorialsTabView.hidden = (tab != AMTabTutorials);
    _projectsTabView.hidden = (tab != AMTabProjects);
    _templatesTabView.hidden = (tab != AMTabTemplates);

    for (UIButton *b in _tabButtons) {
        BOOL active = (b.tag == tab);
        UIColor *c = active ? AMColorAccent() : AMColorTextMuted();
        UIImageView *iv = (UIImageView *)[b viewWithTag:101];
        UILabel *lbl = (UILabel *)[b viewWithTag:102];
        iv.tintColor = c;
        lbl.textColor = c;
        lbl.font = [UIFont systemFontOfSize:10.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
    }

    if (tab == AMTabHome || tab == AMTabProjects) {
        [self reloadProjects];
    }
}

- (void)applyProjectFilterAndSort {
    NSMutableArray<AMRecentProjectItem *> *arr = [NSMutableArray array];
    NSString *q = _projectSearchQuery.lowercaseString;
    unsigned long long totalBytes = 0;

    for (AMRecentProjectItem *p in _allProjects) {
        totalBytes += p.fileSizeBytes;
        if (q.length == 0 || [p.title.lowercaseString containsString:q]) {
            [arr addObject:p];
        }
    }

    if (_sortMode == AMSortNewest) {
        [arr sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
            return [b.modifiedDate compare:a.modifiedDate];
        }];
    } else if (_sortMode == AMSortName) {
        [arr sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
            return [a.title localizedCaseInsensitiveCompare:b.title];
        }];
    } else {
        [arr sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
            if (a.fileSizeBytes == b.fileSizeBytes) return NSOrderedSame;
            return a.fileSizeBytes > b.fileSizeBytes ? NSOrderedAscending : NSOrderedDescending;
        }];
    }

    _filteredProjects = arr;
    _projectsStatsLabel.text = [NSString stringWithFormat:@"%lu project%@ • %@",
                                (unsigned long)_allProjects.count,
                                _allProjects.count == 1 ? @"" : @"s",
                                AMFormatBytes(totalBytes)];
    _homeEmptyLabel.hidden = (_allProjects.count > 0);
    _projectsEmptyLabel.hidden = (_filteredProjects.count > 0);
    [_homeGrid reloadData];
    [_allProjectsGrid reloadData];
}

- (void)reloadProjects {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<AMRecentProjectItem *> *scanned = AMScanLocalProjects();
        dispatch_async(dispatch_get_main_queue(), ^{
            self.allProjects = scanned;
            [self applyProjectFilterAndSort];
            [self.homeGrid.refreshControl endRefreshing];
            [self.allProjectsGrid.refreshControl endRefreshing];
        });
    });
}

#pragma mark - Button & Card Actions

- (void)onTapTab:(UIButton *)sender { [self selectTab:(AMTabIndex)sender.tag]; }
- (void)onQuickTemplates { [self selectTab:AMTabTemplates]; }
- (void)onQuickTutorials { [self selectTab:AMTabTutorials]; }
- (void)onQuickProjects  { [self selectTab:AMTabProjects]; }

- (void)onTapLogs {
    UIViewController *host = self.mainVC;
    if (!host) return;
    UIViewController *logVC = [[UIViewController alloc] init];
    logVC.view.backgroundColor = AMColorBg();
    if (@available(iOS 13.0, *)) {
        logVC.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }

    UILayoutGuide *safe = logVC.view.safeAreaLayoutGuide;
    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    titleLbl.text = @"AMImportFix Logs";
    titleLbl.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
    titleLbl.textColor = AMColorTextPrimary();

    UITextView *tv = [[UITextView alloc] init];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.backgroundColor = AMColorCard();
    tv.textColor = AMColorAccent();
    tv.font = [UIFont monospacedSystemFontOfSize:11.0 weight:UIFontWeightRegular];
    tv.editable = NO;
    tv.layer.cornerRadius = 12.0;
    tv.layer.borderWidth = 1.0;
    tv.layer.borderColor = AMColorBorder().CGColor;
    tv.text = AMGetAllLogsText();

    __weak UIViewController *weakLogVC = logVC;
    __weak UITextView *weakTV = tv;

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [copyBtn setTitle:@"Copy" forState:UIControlStateNormal];
    copyBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    [copyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    copyBtn.backgroundColor = AMColorAccent();
    copyBtn.layer.cornerRadius = 10.0;
    [copyBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull a) {
        (void)a;
        [UIPasteboard generalPasteboard].string = AMGetAllLogsText();
        [copyBtn setTitle:@"Copied!" forState:UIControlStateNormal];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [copyBtn setTitle:@"Copy" forState:UIControlStateNormal];
        });
    }] forControlEvents:UIControlEventTouchUpInside];

    UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    clearBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [clearBtn setTitle:@"Clear" forState:UIControlStateNormal];
    clearBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    [clearBtn setTitleColor:AMColorAmber() forState:UIControlStateNormal];
    clearBtn.backgroundColor = AMColorElevated();
    clearBtn.layer.cornerRadius = 10.0;
    [clearBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull a) {
        (void)a;
        AMClearLogs();
        weakTV.text = AMGetAllLogsText();
    }] forControlEvents:UIControlEventTouchUpInside];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setTitle:@"Done" forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    [closeBtn setTitleColor:AMColorTextPrimary() forState:UIControlStateNormal];
    closeBtn.backgroundColor = AMColorElevated();
    closeBtn.layer.cornerRadius = 10.0;
    [closeBtn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull a) {
        (void)a;
        [weakLogVC dismissViewControllerAnimated:YES completion:nil];
    }] forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[copyBtn, clearBtn, closeBtn]];
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 8.0;
    btnRow.distribution = UIStackViewDistributionFillEqually;

    [logVC.view addSubview:titleLbl];
    [logVC.view addSubview:btnRow];
    [logVC.view addSubview:tv];

    [NSLayoutConstraint activateConstraints:@[
        [titleLbl.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16.0],
        [titleLbl.leadingAnchor constraintEqualToAnchor:logVC.view.leadingAnchor constant:16.0],
        [titleLbl.trailingAnchor constraintEqualToAnchor:logVC.view.trailingAnchor constant:-16.0],

        [btnRow.topAnchor constraintEqualToAnchor:titleLbl.bottomAnchor constant:10.0],
        [btnRow.leadingAnchor constraintEqualToAnchor:logVC.view.leadingAnchor constant:16.0],
        [btnRow.trailingAnchor constraintEqualToAnchor:logVC.view.trailingAnchor constant:-16.0],
        [btnRow.heightAnchor constraintEqualToConstant:36.0],

        [tv.topAnchor constraintEqualToAnchor:btnRow.bottomAnchor constant:12.0],
        [tv.leadingAnchor constraintEqualToAnchor:logVC.view.leadingAnchor constant:12.0],
        [tv.trailingAnchor constraintEqualToAnchor:logVC.view.trailingAnchor constant:-12.0],
        [tv.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12.0],
    ]];

    logVC.modalPresentationStyle = UIModalPresentationPageSheet;
    [AMTopMostViewController(host) presentViewController:logVC animated:YES completion:^{
        if (tv.text.length > 0) {
            [tv scrollRangeToVisible:NSMakeRange(tv.text.length - 1, 1)];
        }
    }];
}

- (void)presentFallbackNewProjectSheet {
    UIViewController *host = self.mainVC;
    if (!host) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"New Project"
                                                                   message:@"Choose a canvas preset to create and open immediately."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    NSArray<NSDictionary *> *presets = @[
        @{@"t": @"9:16 Vertical (1080x1920 • 60fps)", @"w": @1080, @"h": @1920, @"fps": @60},
        @{@"t": @"16:9 Widescreen (1920x1080 • 60fps)", @"w": @1920, @"h": @1080, @"fps": @60},
        @{@"t": @"1:1 Square (1080x1080 • 60fps)", @"w": @1080, @"h": @1080, @"fps": @60},
        @{@"t": @"4:5 Portrait (1080x1350 • 60fps)", @"w": @1080, @"h": @1350, @"fps": @60},
    ];
    for (NSDictionary *p in presets) {
        [sheet addAction:[UIAlertAction actionWithTitle:p[@"t"] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            (void)a;
            AMTemplateItem *ti = [[AMTemplateItem alloc] init];
            ti.title = [NSString stringWithFormat:@"New Project %ld", (long)(weakSelf.allProjects.count + 1)];
            ti.width = [p[@"w"] integerValue];
            ti.height = [p[@"h"] integerValue];
            ti.fps = [p[@"fps"] integerValue];
            NSURL *xmlURL = AMCreateStarterTemplateXML(ti);
            AMLog(@"FallbackNewProject XML: %@", xmlURL.path ?: @"nil");
            if (xmlURL) {
                NSString *reason = nil;
                BOOL ok = AMDirectOpenSceneFromURL(weakSelf.mainVC, xmlURL, &reason);
                AMLog(@"FallbackNewProject AMDirectOpenSceneFromURL -> %d (%@)", ok ? 1 : 0, reason ?: @"ok");
                if (!ok) AMShowAlert(weakSelf.mainVC, @"Could Not Open Project", reason ?: @"Unknown error");
                [weakSelf reloadProjects];
            }
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.bounds.size.width / 2.0, self.bounds.size.height - 60.0, 1, 1);
    }
    [AMTopMostViewController(host) presentViewController:sheet animated:YES completion:nil];
}

- (void)onTapCreate {
    UIViewController *host = self.mainVC;
    SEL sel = NSSelectorFromString(@"onTapAdd:");
    AMLog(@"onTapCreate: host=%@ responds=%d presented=%@",
          NSStringFromClass([host class]),
          [host respondsToSelector:sel] ? 1 : 0,
          host.presentedViewController ? NSStringFromClass([host.presentedViewController class]) : @"nil");
    if (!host) return;

    void (^invokeAdd)(void) = ^{
        if ([host respondsToSelector:sel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(host, sel, self);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                BOOL hasPresented = (host.presentedViewController != nil) || (host.navigationController.topViewController != host);
                AMLog(@"onTapCreate post-check: presented=%@ navTop=%@",
                      host.presentedViewController ? NSStringFromClass([host.presentedViewController class]) : @"nil",
                      host.navigationController ? NSStringFromClass([host.navigationController.topViewController class]) : @"nil");
                if (!hasPresented) {
                    [self presentFallbackNewProjectSheet];
                }
            });
        } else {
            [self presentFallbackNewProjectSheet];
        }
    };

    if (host.presentedViewController) {
        [host dismissViewControllerAnimated:NO completion:invokeAdd];
    } else {
        invokeAdd();
    }
}

- (void)onTapAccount {
    SEL sel = NSSelectorFromString(@"onTapAccount:");
    if ([self.mainVC respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(self.mainVC, sel, self);
    }
}

- (void)onTapSettings {
    SEL sel = NSSelectorFromString(@"onTapSettingButton:");
    if ([self.mainVC respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(self.mainVC, sel, self);
    }
}

- (void)onTapCycleSort {
    _sortMode = (AMSortMode)((_sortMode + 1) % 3);
    NSArray<NSString *> *labels = @[@"Sort: Newest", @"Sort: A-Z", @"Sort: Size"];
    [_sortButton setTitle:labels[_sortMode] forState:UIControlStateNormal];
    [self applyProjectFilterAndSort];
}

- (void)onTapToggleLayout {
    _projectsListLayout = !_projectsListLayout;
    [_layoutToggleButton setTitle:(_projectsListLayout ? @"Grid" : @"List") forState:UIControlStateNormal];
    [_allProjectsGrid.collectionViewLayout invalidateLayout];
    [_allProjectsGrid reloadData];
}

- (void)onTapTutorialCategory:(UIButton *)sender {
    NSArray<NSString *> *cats = @[@"All", @"Basics", @"Keyframes", @"VFX & 3D", @"Audio"];
    NSInteger idx = sender.tag - 300;
    if (idx < 0 || idx >= (NSInteger)cats.count) return;
    _selectedTutorialCat = cats[idx];
    for (UIView *sub in sender.superview.subviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            BOOL act = (sub == sender);
            sub.backgroundColor = act ? AMColorAccent() : AMColorElevated();
            [(UIButton *)sub setTitleColor:(act ? [UIColor whiteColor] : AMColorTextMuted()) forState:UIControlStateNormal];
        }
    }
    [self rebuildTutorialsList];
}

- (void)onTapTemplateCategory:(UIButton *)sender {
    NSArray<NSString *> *cats = @[@"All", @"Velocity / AMV", @"3D Intro", @"Social / Reels", @"Loops"];
    NSInteger idx = sender.tag - 400;
    if (idx < 0 || idx >= (NSInteger)cats.count) return;
    _selectedTemplateCat = cats[idx];
    for (UIView *sub in sender.superview.subviews) {
        if ([sub isKindOfClass:[UIButton class]]) {
            BOOL act = (sub == sender);
            sub.backgroundColor = act ? AMColorAccent() : AMColorElevated();
            [(UIButton *)sub setTitleColor:(act ? [UIColor whiteColor] : AMColorTextMuted()) forState:UIControlStateNormal];
        }
    }
    [self rebuildTemplatesList];
}

- (void)onTapTutorialCard:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)_tutorials.count) return;
    AMTutorialItem *t = _tutorials[sender.tag];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:t.title
                                                                message:t.steps
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"Watch Video Guide" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        (void)action;
        NSURL *u = [NSURL URLWithString:t.youtubeURL];
        if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [AMTopMostViewController(self.mainVC) presentViewController:ac animated:YES completion:nil];
}

- (void)onTapTemplateCard:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)_templates.count) return;
    AMTemplateItem *t = _templates[sender.tag];
    NSURL *xmlURL = AMCreateStarterTemplateXML(t);
    if (!xmlURL) {
        AMShowAlert(self.mainVC, @"Template Error", @"Could not create starter template XML.");
        return;
    }
    if (!AMRouteURLToAppDelegate(xmlURL)) {
        AMShowAlert(self.mainVC, @"Template Created", @"Saved starter template in Documents/Inbox.");
    } else {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self reloadProjects];
        });
    }
}

- (void)presentProjectOptions:(AMRecentProjectItem *)item sourceView:(UIView *)src {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.title
                                                                   message:[NSString stringWithFormat:@"%@ • %@ • %@", item.resolutionText, item.fpsText, item.sizeText]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Open Project" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        (void)a;
        [weakSelf openProjectItem:item];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Share / Export File" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        (void)a;
        if (!item.fileURL) return;
        UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[item.fileURL] applicationActivities:nil];
        if (avc.popoverPresentationController) {
            avc.popoverPresentationController.sourceView = src ?: weakSelf;
            avc.popoverPresentationController.sourceRect = src ? src.bounds : CGRectMake(weakSelf.bounds.size.width / 2, weakSelf.bounds.size.height / 2, 1, 1);
        }
        [AMTopMostViewController(weakSelf.mainVC) presentViewController:avc animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Delete File" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
        (void)a;
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"Delete Project?"
                                                                         message:[NSString stringWithFormat:@"Remove \"%@\" from local storage?", item.title]
                                                                  preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull da) {
            (void)da;
            if (item.fileURL) [[NSFileManager defaultManager] removeItemAtURL:item.fileURL error:nil];
            [weakSelf reloadProjects];
        }]];
        [AMTopMostViewController(weakSelf.mainVC) presentViewController:confirm animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = src ?: self;
        sheet.popoverPresentationController.sourceRect = src ? src.bounds : CGRectMake(self.bounds.size.width / 2, self.bounds.size.height / 2, 1, 1);
    }
    [AMTopMostViewController(self.mainVC) presentViewController:sheet animated:YES completion:nil];
}

- (void)openProjectItem:(AMRecentProjectItem *)item {
    if (!item) return;
    NSString *reason = nil;
    if (!AMOpenNativeProject(self.mainVC, self, item.title, item.fileURL, &reason)) {
        AMShowAlert(self.mainVC, @"Could Not Open Project", reason ?: @"Unknown error opening project.");
    }
}

#pragma mark - Import Menu & Pickers

- (void)presentImportMenu {
    UIViewController *host = self.mainVC;
    if (!host) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Import Project"
                                                                   message:@"Import .amproj / .xml / .ampreset files or open an Alight Motion link directly."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Import File (.amproj / .xml)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        (void)a; [weakSelf presentDocumentPicker];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Import from Link (alight.link)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        (void)a; [weakSelf presentLinkPrompt];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.importButton;
        sheet.popoverPresentationController.sourceRect = self.importButton.bounds;
    }
    [AMTopMostViewController(host) presentViewController:sheet animated:YES completion:nil];
}

- (void)presentDocumentPicker {
    UIViewController *host = self.mainVC;
    if (!host) return;
    UIDocumentPickerViewController *picker = nil;
    if (@available(iOS 14.0, *)) {
        NSMutableArray<UTType *> *types = [NSMutableArray arrayWithObjects:UTTypeXML, UTTypeZIP, UTTypeData, nil];
        UTType *amproj = [UTType typeWithFilenameExtension:@"amproj"];
        if (amproj) [types addObject:amproj];
        UTType *ampreset = [UTType typeWithFilenameExtension:@"ampreset"];
        if (ampreset) [types addObject:ampreset];
        picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.xml", @"public.zip-archive", @"public.data"] inMode:UIDocumentPickerModeImport];
#pragma clang diagnostic pop
    }
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [AMTopMostViewController(host) presentViewController:picker animated:YES completion:nil];
}

- (void)presentLinkPrompt {
    UIViewController *host = self.mainVC;
    if (!host) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Import Alight Motion Link"
                                                                   message:@"Paste an alight.link, alight.page.link, or alightmotion:// project link."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    NSString *clip = [UIPasteboard generalPasteboard].string;
    NSURL *clipURL = AMNormalizeAlightLink(clip);
    BOOL clipLooksValid = (clipURL != nil && AMIsAlightLinkURL(clipURL));
    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"https://alight.link/...";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        if (clipLooksValid) tf.text = clipURL.absoluteString;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Import" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
        (void)a;
        NSString *raw = alert.textFields.firstObject.text ?: @"";
        NSURL *url = AMNormalizeAlightLink(raw);
        AMLog(@"LinkPrompt tap Import: raw=%@ normalized=%@", raw, url.absoluteString ?: @"nil");
        if (!url) { AMShowAlert(host, @"Invalid Link", @"Please enter a valid Alight Motion project URL."); return; }
        // Defer routing until UIAlertController dismissal finishes so UIKit never drops Alight Motion's native import modal
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!AMRouteURLToAppDelegate(url)) {
                AMShowAlert(host, @"Import Failed", @"Alight Motion could not open that link. Tap Logs at top-left for details.");
            }
        });
    }]];
    [AMTopMostViewController(host) presentViewController:alert animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *picked = urls.firstObject;
    if (!picked) return;
    NSError *err = nil;
    NSURL *readyURL = AMPrepareImportFile(picked, &err);
    if (!readyURL) {
        AMShowAlert(self.mainVC, @"Import Failed", err.localizedDescription ?: @"Could not copy project file into Inbox.");
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!AMRouteURLToAppDelegate(readyURL)) {
            AMShowAlert(self.mainVC, @"Import Failed", @"Alight Motion did not accept the selected project file.");
        } else {
            [self reloadProjects];
        }
    });
}

#pragma mark - UISearchBarDelegate

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    (void)searchBar;
    _projectSearchQuery = searchText ?: @"";
    [self applyProjectFilterAndSort];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - UICollectionView DataSource & Delegate

- (NSArray<AMRecentProjectItem *> *)itemsForCollectionView:(UICollectionView *)cv {
    return (cv.tag == 1) ? _allProjects : _filteredProjects;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    (void)section;
    NSArray *arr = [self itemsForCollectionView:collectionView];
    return (collectionView.tag == 1) ? MIN((NSInteger)arr.count, 10) : (NSInteger)arr.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    AMProjectCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"AMProjectCardCell" forIndexPath:indexPath];
    AMRecentProjectItem *item = [self itemsForCollectionView:collectionView][indexPath.item];
    BOOL compact = (collectionView.tag == 1 || !_projectsListLayout);
    [cell configureWithItem:item compact:compact];
    __weak typeof(self) weakSelf = self;
    __weak AMProjectCardCell *weakCell = cell;
    cell.onMoreTap = ^{
        [weakSelf presentProjectOptions:item sourceView:weakCell.moreButton];
    };
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    (void)collectionViewLayout; (void)indexPath;
    if (collectionView.tag == 2 && _projectsListLayout) {
        return CGSizeMake(MAX(200.0, collectionView.bounds.size.width - 32.0), 148.0);
    }
    CGFloat w = floor((collectionView.bounds.size.width - 32.0 - 12.0) / 2.0);
    return CGSizeMake(MAX(120.0, w), 168.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    AMRecentProjectItem *item = [self itemsForCollectionView:collectionView][indexPath.item];
    [self openProjectItem:item];
}

@end

#pragma mark - MainVC Hooks & Attachment

static void AMInstallStudioShell(UIViewController *vc) {
    if (!vc || !vc.view) return;
    if (@available(iOS 13.0, *)) {
        vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        vc.navigationController.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        if (vc.view.window) {
            vc.view.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            vc.view.window.backgroundColor = AMColorBg();
        }
    }

    AMStudioShellView *shell = objc_getAssociatedObject(vc, kAMStudioShellKey);
    if (shell) {
        [vc.view bringSubviewToFront:shell];
        [shell reloadProjects];
        return;
    }

    shell = [[AMStudioShellView alloc] initWithMainVC:vc];
    [vc.view addSubview:shell];
    [vc.view bringSubviewToFront:shell];

    [NSLayoutConstraint activateConstraints:@[
        [shell.topAnchor constraintEqualToAnchor:vc.view.topAnchor],
        [shell.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor],
        [shell.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor],
        [shell.bottomAnchor constraintEqualToAnchor:vc.view.bottomAnchor],
    ]];

    objc_setAssociatedObject(vc, kAMStudioShellKey, shell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void AMHookedMainVCViewDidLoad(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLoad) ((void (*)(id, SEL))gOrigMainVCViewDidLoad)(self, _cmd);
    dispatch_async(dispatch_get_main_queue(), ^{ AMInstallStudioShell((UIViewController *)self); });
}

static void AMHookedMainVCViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewWillAppear) ((void (*)(id, SEL, BOOL))gOrigMainVCViewWillAppear)(self, _cmd, animated);
    AMInstallStudioShell((UIViewController *)self);
}

static void AMHookedMainVCViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewDidAppear) ((void (*)(id, SEL, BOOL))gOrigMainVCViewDidAppear)(self, _cmd, animated);
    AMInstallStudioShell((UIViewController *)self);
}

static void AMHookedMainVCViewDidLayoutSubviews(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLayoutSubviews) ((void (*)(id, SEL))gOrigMainVCViewDidLayoutSubviews)(self, _cmd);
    AMStudioShellView *shell = objc_getAssociatedObject(self, kAMStudioShellKey);
    if (shell && !AMIsLinkImportActive()) {
        [((UIViewController *)self).view bringSubviewToFront:shell];
    }
}

static BOOL AMIsSignInOrSignUpPromptVC(UIViewController *vc) {
    if (!vc) return NO;
    NSString *clsName = NSStringFromClass([vc class]) ?: @"";
    if ([clsName containsString:@"LoginViewController"] ||
        [clsName containsString:@"FUIAuth"] ||
        [clsName containsString:@"FUIPasswordSignUp"] ||
        [clsName containsString:@"FUIPasswordSignIn"] ||
        [clsName containsString:@"SignIn"] ||
        [clsName containsString:@"SignUp"]) {
        return YES;
    }
    if ([vc isKindOfClass:[UINavigationController class]]) {
        UIViewController *root = ((UINavigationController *)vc).viewControllers.firstObject;
        if (root && AMIsSignInOrSignUpPromptVC(root)) return YES;
    }
    if ([vc isKindOfClass:[UIAlertController class]]) {
        UIAlertController *ac = (UIAlertController *)vc;
        NSString *combined = [NSString stringWithFormat:@"%@ %@", ac.title ?: @"", ac.message ?: @""].lowercaseString;
        if ([combined containsString:@"sign-in required"] ||
            [combined containsString:@"sign in required"] ||
            [combined containsString:@"must be signed in"] ||
            [combined containsString:@"must sign in to import"] ||
            [combined containsString:@"create account"] ||
            [combined containsString:@"sign up"] ||
            [combined containsString:@"account mismatch"] ||
            [combined containsString:@"membership is required to download"]) {
            return YES;
        }
    }
    return NO;
}

static void AMHookedVCPresentVC(id self, SEL _cmd, UIViewController *vcToPresent, BOOL flag, void (^completion)(void)) {
    NSString *clsName = vcToPresent ? NSStringFromClass([vcToPresent class]) : @"nil";
    NSString *extra = @"";
    if ([vcToPresent isKindOfClass:[UIAlertController class]]) {
        UIAlertController *ac = (UIAlertController *)vcToPresent;
        extra = [NSString stringWithFormat:@" title=\"%@\" msg=\"%@\"", ac.title ?: @"", ac.message ?: @""];
    }
    BOOL linkActive = AMIsLinkImportActive();
    BOOL blocked = (linkActive && AMIsSignInOrSignUpPromptVC(vcToPresent));
    AMLog(@"presentVC on %@ -> %@%@ [linkActive=%d blocked=%d]",
          NSStringFromClass([self class]), clsName, extra, linkActive ? 1 : 0, blocked ? 1 : 0);
    if (blocked) {
        if (completion) completion();
        return;
    }
    if (gOrigVCPresentVC) {
        ((void (*)(id, SEL, UIViewController *, BOOL, void (^)(void)))gOrigVCPresentVC)(self, _cmd, vcToPresent, flag, completion);
    }
}

static BOOL AMHookedAppDelegateOpenURL(id self, SEL _cmd, UIApplication *app, NSURL *url, NSDictionary *options) {
    AMLog(@"AppDelegate openURL: %@", url.absoluteString ?: @"nil");
    if (AMIsAlightLinkURL(url)) {
        AMMarkLinkImportActive(15.0);
    }
    if (gOrigAppDelegateOpenURL) {
        BOOL r = ((BOOL (*)(id, SEL, UIApplication *, NSURL *, NSDictionary *))gOrigAppDelegateOpenURL)(self, _cmd, app, url, options);
        AMLog(@"  orig openURL -> %d", r ? 1 : 0);
        return r;
    }
    return NO;
}

static BOOL AMHookedAppDelegateContinueUA(id self, SEL _cmd, UIApplication *app, NSUserActivity *userActivity, void (^restorationHandler)(NSArray<id<UIUserActivityRestoring>> * _Nullable)) {
    AMLog(@"AppDelegate continueUA: %@", userActivity.webpageURL.absoluteString ?: @"nil");
    if (userActivity.webpageURL && AMIsAlightLinkURL(userActivity.webpageURL)) {
        AMMarkLinkImportActive(15.0);
    }
    if (gOrigAppDelegateContinueUA) {
        BOOL r = ((BOOL (*)(id, SEL, UIApplication *, NSUserActivity *, void (^)(NSArray<id<UIUserActivityRestoring>> * _Nullable)))gOrigAppDelegateContinueUA)(self, _cmd, app, userActivity, restorationHandler);
        AMLog(@"  orig continueUA -> %d", r ? 1 : 0);
        return r;
    }
    return NO;
}

static UIViewController *AMFindHostMainVC(UIViewController *root) {
    if (!root) return nil;
    Class mainVCCls = objc_getClass("_TtC12AlightMotion6MainVC");
    if (mainVCCls && [root isKindOfClass:mainVCCls]) return root;
    if ([root isKindOfClass:[UINavigationController class]]) {
        for (UIViewController *c in ((UINavigationController *)root).viewControllers) {
            UIViewController *f = AMFindHostMainVC(c);
            if (f) return f;
        }
    }
    for (UIViewController *child in root.childViewControllers) {
        UIViewController *f = AMFindHostMainVC(child);
        if (f) return f;
    }
    return nil;
}

static void AMEnsureAttachedToActiveWindow(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) { if (w.isKeyWindow) { win = w; break; } }
                if (!win && ws.windows.count > 0) win = ws.windows.firstObject;
            }
        }
        if (!win) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            win = [UIApplication sharedApplication].keyWindow;
#pragma clang diagnostic pop
        }
        if (!win || !win.rootViewController) return;
        UIViewController *target = AMFindHostMainVC(win.rootViewController);
        if (!target && [win.rootViewController isKindOfClass:[UINavigationController class]]) {
            target = ((UINavigationController *)win.rootViewController).viewControllers.firstObject;
        }
        if (!target) target = win.rootViewController;
        AMInstallStudioShell(target);
    });
}

__attribute__((constructor))
static void AMImportFixInit(void) {
    gAMTokenLock = [[NSObject alloc] init];
    gAMLogLock = [[NSObject alloc] init];
    AMLog(@"AMImportFixInit start (bundle=%@)", [[NSBundle mainBundle] bundleIdentifier] ?: @"nil");

    // Spoof X-Ios-Bundle-Identifier -> com.alightcreative.motion on Firebase/Google requests
    Class reqCls = [NSMutableURLRequest class];
    Method mSetH = class_getInstanceMethod(reqCls, @selector(setValue:forHTTPHeaderField:));
    if (mSetH) gOrigReqSetHeader = method_setImplementation(mSetH, (IMP)AMHookedReqSetHeader);
    Method mAddH = class_getInstanceMethod(reqCls, @selector(addValue:forHTTPHeaderField:));
    if (mAddH) gOrigReqAddHeader = method_setImplementation(mAddH, (IMP)AMHookedReqAddHeader);
    Method mAllH = class_getInstanceMethod(reqCls, @selector(setAllHTTPHeaderFields:));
    if (mAllH) gOrigReqSetAllHeaders = method_setImplementation(mAllH, (IMP)AMHookedReqSetAllHeaders);

    // Swizzle concrete NSURLSession class (__NSURLSessionLocal on iOS) to inject anon Firebase Bearer token
    Class sessCls = object_getClass([NSURLSession sharedSession]);
    AMLog(@"NSURLSession concrete class=%@", sessCls ? NSStringFromClass(sessCls) : @"nil");
    if (sessCls) {
        Method mDT = class_getInstanceMethod(sessCls, @selector(dataTaskWithRequest:));
        if (mDT) gOrigSessionDataTask = method_setImplementation(mDT, (IMP)AMHookedSessionDataTask);
        Method mDTC = class_getInstanceMethod(sessCls, @selector(dataTaskWithRequest:completionHandler:));
        if (mDTC) gOrigSessionDataTaskComp = method_setImplementation(mDTC, (IMP)AMHookedSessionDataTaskComp);
        Method mDL = class_getInstanceMethod(sessCls, @selector(downloadTaskWithRequest:));
        if (mDL) gOrigSessionDownloadTask = method_setImplementation(mDL, (IMP)AMHookedSessionDownloadTask);
        Method mDLC = class_getInstanceMethod(sessCls, @selector(downloadTaskWithRequest:completionHandler:));
        if (mDLC) gOrigSessionDownloadTaskComp = method_setImplementation(mDLC, (IMP)AMHookedSessionDownloadTaskComp);
        AMLog(@"NSURLSession hooks: dt=%d dtc=%d dl=%d dlc=%d",
              gOrigSessionDataTask != NULL, gOrigSessionDataTaskComp != NULL,
              gOrigSessionDownloadTask != NULL, gOrigSessionDownloadTaskComp != NULL);
    }

    // Pre-warm anonymous Firebase ID token in background at launch
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        AMFetchAnonTokenAsync(nil);
    });

    Class mainVCCls = objc_getClass("_TtC12AlightMotion6MainVC");
    if (mainVCCls) {
        Method mLoad = class_getInstanceMethod(mainVCCls, @selector(viewDidLoad));
        if (mLoad) gOrigMainVCViewDidLoad = method_setImplementation(mLoad, (IMP)AMHookedMainVCViewDidLoad);
        Method mWill = class_getInstanceMethod(mainVCCls, @selector(viewWillAppear:));
        if (mWill) gOrigMainVCViewWillAppear = method_setImplementation(mWill, (IMP)AMHookedMainVCViewWillAppear);
        Method mDid = class_getInstanceMethod(mainVCCls, @selector(viewDidAppear:));
        if (mDid) gOrigMainVCViewDidAppear = method_setImplementation(mDid, (IMP)AMHookedMainVCViewDidAppear);
        Method mLay = class_getInstanceMethod(mainVCCls, @selector(viewDidLayoutSubviews));
        if (mLay) gOrigMainVCViewDidLayoutSubviews = method_setImplementation(mLay, (IMP)AMHookedMainVCViewDidLayoutSubviews);
    }
    Method mPresent = class_getInstanceMethod([UIViewController class], @selector(presentViewController:animated:completion:));
    if (mPresent) gOrigVCPresentVC = method_setImplementation(mPresent, (IMP)AMHookedVCPresentVC);

    Class appDelCls = objc_getClass("_TtC12AlightMotion11AppDelegate");
    if (appDelCls) {
        Method mOpen = class_getInstanceMethod(appDelCls, @selector(application:openURL:options:));
        if (mOpen) gOrigAppDelegateOpenURL = method_setImplementation(mOpen, (IMP)AMHookedAppDelegateOpenURL);
        Method mCont = class_getInstanceMethod(appDelCls, @selector(application:continueUserActivity:restorationHandler:));
        if (mCont) gOrigAppDelegateContinueUA = method_setImplementation(mCont, (IMP)AMHookedAppDelegateContinueUA);
    }

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification * _Nonnull note) {
                                                      (void)note;
                                                      AMEnsureAttachedToActiveWindow();
                                                  }];
}
