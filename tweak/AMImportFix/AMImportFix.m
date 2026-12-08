// AMImportFix.m
// Alight Motion 6.2.60 (Build 869) — Full Dark-Mode Shell UI + Direct Import & Media/Link Repair Tweak
// Pure libobjc swizzling (no CydiaSubstrate required — works on jailed sideloaded IPAs).
//
// Verified target symbols on Alight Motion 6.2.60 (Build 869), ARM64, UUID 83b26e67defe3ddb9f91482e576a3570:
//   - _TtC12AlightMotion6MainVC      (class @ 0x103299ef0)
//       - viewDidLoad                (IMP   @ 0x100509b4c)
//       - viewWillAppear:            (IMP   @ 0x10050bd94)
//       - viewDidAppear:             (IMP   @ 0x10050c184)
//       - viewDidLayoutSubviews      (IMP   @ 0x10050c32c)
//       - onTapAdd:                  (IMP   @ 0x100513298)
//       - onTapAccount:              (IMP   @ 0x100514a58)
//       - onTapSettingButton:        (IMP   @ 0x10051324c)
//       - topBar                     (IMP   @ 0x100509080)
//       - tabBarView                 (IMP   @ 0x10050911c)
//   - _TtC12AlightMotion11AppDelegate (class @ 0x1032970a0)
//       - application:openURL:options:                       (IMP @ 0x1001ec6f4)
//       - application:continueUserActivity:restorationHandler: (IMP @ 0x1001ec81c)

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kAMDarkShellKey = &kAMDarkShellKey;
static IMP gOrigMainVCViewDidLoad = NULL;
static IMP gOrigMainVCViewWillAppear = NULL;
static IMP gOrigMainVCViewDidAppear = NULL;
static IMP gOrigMainVCViewDidLayoutSubviews = NULL;

typedef NS_ENUM(NSInteger, AMTabIndex) {
    AMTabHome = 0,
    AMTabTutorials = 1,
    AMTabProjects = 2,
    AMTabTemplates = 3,
};

#pragma mark - Color Palette (Dark Mode)

static UIColor *AMColorBg(void)          { return [UIColor colorWithRed:0.082 green:0.090 blue:0.102 alpha:1.0]; } // #15171A
static UIColor *AMColorCard(void)        { return [UIColor colorWithRed:0.118 green:0.129 blue:0.145 alpha:1.0]; } // #1E2125
static UIColor *AMColorCardBorder(void)  { return [UIColor colorWithRed:0.184 green:0.200 blue:0.227 alpha:1.0]; } // #2F333A
static UIColor *AMColorTabBar(void)      { return [UIColor colorWithRed:0.098 green:0.106 blue:0.122 alpha:1.0]; } // #191B1F
static UIColor *AMColorAccent(void)      { return [UIColor colorWithRed:0.161 green:0.780 blue:0.561 alpha:1.0]; } // #29C78F
static UIColor *AMColorTextPrimary(void) { return [UIColor colorWithWhite:0.96 alpha:1.0]; }
static UIColor *AMColorTextMuted(void)   { return [UIColor colorWithRed:0.58 green:0.61 blue:0.66 alpha:1.0]; }

#pragma mark - Recursive Dark Theme Engine for Native Tabs

static CGFloat AMColorLuminance(UIColor *c, CGFloat *outAlpha) {
    if (!c) { if (outAlpha) *outAlpha = 0; return -1; }
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        if (outAlpha) *outAlpha = a;
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
    CGFloat w = 0;
    if ([c getWhite:&w alpha:&a]) {
        if (outAlpha) *outAlpha = a;
        return w;
    }
    if (outAlpha) *outAlpha = 0;
    return -1;
}

static void AMApplyDarkThemeToViewTree(UIView *view, UIView *skipSubtree, int depth) {
    if (!view || view == skipSubtree || depth > 14) return;
    if (@available(iOS 13.0, *)) {
        view.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }

    CGFloat alpha = 0;
    CGFloat lum = AMColorLuminance(view.backgroundColor, &alpha);
    if (alpha > 0.5 && lum > 0.70) {
        if ([view isKindOfClass:[UITableViewCell class]] || [view isKindOfClass:[UICollectionViewCell class]]) {
            view.backgroundColor = AMColorCard();
        } else {
            view.backgroundColor = AMColorBg();
        }
    }

    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        CGFloat ta = 0;
        CGFloat tl = AMColorLuminance(lbl.textColor, &ta);
        if (ta > 0.5 && tl >= 0 && tl < 0.30) {
            lbl.textColor = AMColorTextPrimary();
        }
    } else if ([view isKindOfClass:[UITableView class]]) {
        UITableView *tv = (UITableView *)view;
        tv.backgroundColor = AMColorBg();
        tv.separatorColor = AMColorCardBorder();
    } else if ([view isKindOfClass:[UICollectionView class]]) {
        UICollectionView *cv = (UICollectionView *)view;
        cv.backgroundColor = AMColorBg();
    }

    for (UIView *sub in view.subviews) {
        AMApplyDarkThemeToViewTree(sub, skipSubtree, depth + 1);
    }
}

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

static NSURL *AMNormalizeAlightLink(NSString *rawText) {
    if (!rawText) return nil;
    NSString *trimmed = [rawText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;

    if ([trimmed hasPrefix:@"alight.link/"] ||
        [trimmed hasPrefix:@"alight.page.link/"] ||
        [trimmed hasPrefix:@"alightcreative.page.link/"]) {
        trimmed = [@"https://" stringByAppendingString:trimmed];
    } else if ([trimmed hasPrefix:@"http://alight."]) {
        trimmed = [trimmed stringByReplacingCharactersInRange:NSMakeRange(0, 7) withString:@"https://"];
    }

    NSURL *url = [NSURL URLWithString:trimmed];
    if (!url || !url.scheme) return nil;
    return url;
}

static BOOL AMRouteURLToAppDelegate(NSURL *url) {
    if (!url) return NO;
    UIApplication *app = [UIApplication sharedApplication];
    id<UIApplicationDelegate> delegate = app.delegate;
    if (!delegate) return NO;

    NSString *scheme = url.scheme.lowercaseString;
    if ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) {
        if ([delegate respondsToSelector:@selector(application:continueUserActivity:restorationHandler:)]) {
            NSUserActivity *activity = [[NSUserActivity alloc] initWithActivityType:NSUserActivityTypeBrowsingWeb];
            activity.webpageURL = url;
            BOOL handled = [delegate application:app
                            continueUserActivity:activity
                              restorationHandler:^(NSArray<id<UIUserActivityRestoring>> * _Nullable restorableObjects) {
                                  (void)restorableObjects;
                              }];
            if (handled) return YES;
        }
    }

    if ([delegate respondsToSelector:@selector(application:openURL:options:)]) {
        return [delegate application:app openURL:url options:@{}];
    }
    return NO;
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

#pragma mark - Local Project Scanner (Scans Documents/, Library/, and Application Support/)

@interface AMRecentProjectItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *aspectRatio;
@property (nonatomic, copy) NSString *relativeTime;
@property (nonatomic, strong) NSDate *modifiedDate;
@property (nonatomic, strong) NSURL *fileURL;
@property (nonatomic, strong, nullable) UIImage *thumbnail;
@end

@implementation AMRecentProjectItem
@end

static NSString *AMFormatAspectRatio(NSInteger w, NSInteger h) {
    if (w <= 0 || h <= 0) return @"16:9";
    NSInteger a = w, b = h;
    while (b != 0) {
        NSInteger t = a % b;
        a = b;
        b = t;
    }
    NSInteger rw = w / a, rh = h / a;
    if (rw <= 21 && rh <= 21) {
        return [NSString stringWithFormat:@"%ld:%ld", (long)rw, (long)rh];
    }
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

    // Index cached thumbnails across projectThumbnails & thumbs folders
    NSMutableDictionary<NSString *, NSURL *> *thumbByStem = [NSMutableDictionary dictionary];
    NSMutableArray<NSURL *> *thumbSearchRoots = [NSMutableArray array];
    if (caches) [thumbSearchRoots addObject:[caches URLByAppendingPathComponent:@"projectThumbnails"]];
    if (lib)    [thumbSearchRoots addObject:[lib URLByAppendingPathComponent:@"projectThumbnails"]];
    if (docs)   [thumbSearchRoots addObject:[docs URLByAppendingPathComponent:@"projectThumbnails"]];
    for (NSURL *td in thumbSearchRoots) {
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
    if (lib)  [roots addObject:lib]; // Includes Library/projects & Library/Application Support

    NSMutableSet<NSString *> *seenPaths = [NSMutableSet set];
    NSMutableArray<AMRecentProjectItem *> *items = [NSMutableArray array];
    NSRegularExpression *titleRx = [NSRegularExpression regularExpressionWithPattern:@"title=\"([^\"]+)\"" options:0 error:nil];
    NSRegularExpression *wRx = [NSRegularExpression regularExpressionWithPattern:@"width=\"([0-9]+)\"" options:0 error:nil];
    NSRegularExpression *hRx = [NSRegularExpression regularExpressionWithPattern:@"height=\"([0-9]+)\"" options:0 error:nil];

    for (NSURL *root in roots) {
        NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:root
                                      includingPropertiesForKeys:@[NSURLContentModificationDateKey, NSURLIsRegularFileKey]
                                                         options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    errorHandler:nil];
        for (NSURL *u in en) {
            NSString *path = u.path;
            if (!path || AMShouldSkipPath(path)) continue;
            NSString *ext = u.pathExtension.lowercaseString;
            if (!([ext isEqualToString:@"xml"] || [ext isEqualToString:@"amproj"])) continue;
            if ([seenPaths containsObject:path]) continue;

            NSString *title = u.lastPathComponent.stringByDeletingPathExtension;
            NSString *aspect = @"16:9";

            if ([ext isEqualToString:@"xml"]) {
                NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:u error:nil];
                NSData *head = [fh readDataOfLength:4096];
                [fh closeFile];
                NSString *hdr = head.length ? [[NSString alloc] initWithData:head encoding:NSUTF8StringEncoding] : nil;
                if (!hdr || ![hdr containsString:@"<scene"]) continue;

                NSTextCheckingResult *tm = [titleRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                if (tm && tm.numberOfRanges > 1) {
                    title = [hdr substringWithRange:[tm rangeAtIndex:1]];
                }
                NSTextCheckingResult *wm = [wRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                NSTextCheckingResult *hm = [hRx firstMatchInString:hdr options:0 range:NSMakeRange(0, hdr.length)];
                if (wm && hm && wm.numberOfRanges > 1 && hm.numberOfRanges > 1) {
                    NSInteger w = [[hdr substringWithRange:[wm rangeAtIndex:1]] integerValue];
                    NSInteger h = [[hdr substringWithRange:[hm rangeAtIndex:1]] integerValue];
                    aspect = AMFormatAspectRatio(w, h);
                }
            }

            [seenPaths addObject:path];
            NSDate *mod = nil;
            [u getResourceValue:&mod forKey:NSURLContentModificationDateKey error:nil];

            AMRecentProjectItem *item = [[AMRecentProjectItem alloc] init];
            item.title = title.length ? title : u.lastPathComponent;
            item.aspectRatio = aspect;
            item.modifiedDate = mod ?: [NSDate distantPast];
            item.relativeTime = AMRelativeTimeString(mod);
            item.fileURL = u;

            NSString *stem = u.lastPathComponent.stringByDeletingPathExtension;
            NSString *parentName = u.URLByDeletingLastPathComponent.lastPathComponent;
            NSURL *tURL = thumbByStem[stem] ?: thumbByStem[parentName];
            if (!tURL) {
                // Also check sibling thumbnail images inside a project folder
                NSURL *sibPng = [[u URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"thumb.png"];
                NSURL *sibJpg = [[u URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"thumb.jpg"];
                if ([fm fileExistsAtPath:sibPng.path]) tURL = sibPng;
                else if ([fm fileExistsAtPath:sibJpg.path]) tURL = sibJpg;
            }
            if (tURL) {
                item.thumbnail = [UIImage imageWithContentsOfFile:tURL.path];
            }
            [items addObject:item];
            if (items.count >= 24) break;
        }
        if (items.count >= 24) break;
    }

    [items sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
        return [b.modifiedDate compare:a.modifiedDate];
    }];
    return items;
}

#pragma mark - Native Tab Bar Forwarder

static void AMTriggerNativeTabColumn(UIViewController *mainVC, NSInteger columnIndex0To4) {
    if (!mainVC || !mainVC.view) return;
    UIView *tabContainer = nil;
    SEL tabSel = NSSelectorFromString(@"tabBarView");
    if ([mainVC respondsToSelector:tabSel]) {
        UIView *v = ((UIView *(*)(id, SEL))objc_msgSend)(mainVC, tabSel);
        if ([v isKindOfClass:[UIView class]]) tabContainer = v;
    }
    if (!tabContainer) tabContainer = mainVC.view;

    // Collect interactive controls/buttons in the bottom 110pt of MainVC
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    CGFloat minY = mainVC.view.bounds.size.height - 115.0;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:tabContainer];
    while (queue.count > 0) {
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        CGRect fInMain = [cur convertRect:cur.bounds toView:mainVC.view];
        if (fInMain.origin.y >= minY && fInMain.size.width > 20 && fInMain.size.width < mainVC.view.bounds.size.width * 0.45 && fInMain.size.height >= 24) {
            if ([cur isKindOfClass:[UIControl class]] || cur.gestureRecognizers.count > 0) {
                [candidates addObject:cur];
            }
        }
        for (UIView *sub in cur.subviews) {
            if (![NSStringFromClass([sub class]) hasPrefix:@"AMDarkShell"]) {
                [queue addObject:sub];
            }
        }
    }

    CGFloat targetX = mainVC.view.bounds.size.width * ((columnIndex0To4 + 0.5) / 5.0);
    UIView *best = nil;
    CGFloat bestDist = 1e9;
    for (UIView *c in candidates) {
        CGRect f = [c convertRect:c.bounds toView:mainVC.view];
        CGFloat dist = fabs(CGRectGetMidX(f) - targetX);
        if (dist < bestDist) {
            bestDist = dist;
            best = c;
        }
    }

    if ([best isKindOfClass:[UIControl class]]) {
        [(UIControl *)best sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if (best) {
        [best accessibilityActivate];
    }
}

#pragma mark - Recent Project Cell

@interface AMRecentProjectCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UILabel *aspectBadge;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *moreLabel;
- (void)configureWithItem:(AMRecentProjectItem *)item;
@end

@implementation AMRecentProjectCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = AMColorCard();
        self.contentView.layer.cornerRadius = 14.0;
        self.contentView.layer.borderWidth = 1.0;
        self.contentView.layer.borderColor = AMColorCardBorder().CGColor;
        self.contentView.clipsToBounds = YES;

        _thumbView = [[UIImageView alloc] init];
        _thumbView.translatesAutoresizingMaskIntoConstraints = NO;
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
        _thumbView.clipsToBounds = YES;
        _thumbView.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.09 alpha:1.0];

        _aspectBadge = [[UILabel alloc] init];
        _aspectBadge.translatesAutoresizingMaskIntoConstraints = NO;
        _aspectBadge.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        _aspectBadge.textColor = [UIColor whiteColor];
        _aspectBadge.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
        _aspectBadge.textAlignment = NSTextAlignmentCenter;
        _aspectBadge.layer.cornerRadius = 6.0;
        _aspectBadge.clipsToBounds = YES;

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
        _titleLabel.textColor = AMColorTextPrimary();
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _dateLabel = [[UILabel alloc] init];
        _dateLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _dateLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
        _dateLabel.textColor = AMColorTextMuted();

        _moreLabel = [[UILabel alloc] init];
        _moreLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _moreLabel.text = @"•••";
        _moreLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightBold];
        _moreLabel.textColor = AMColorTextMuted();

        [self.contentView addSubview:_thumbView];
        [self.contentView addSubview:_aspectBadge];
        [self.contentView addSubview:_titleLabel];
        [self.contentView addSubview:_dateLabel];
        [self.contentView addSubview:_moreLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_thumbView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_thumbView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_thumbView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_thumbView.heightAnchor constraintEqualToAnchor:self.contentView.heightAnchor multiplier:0.63],

            [_aspectBadge.trailingAnchor constraintEqualToAnchor:_thumbView.trailingAnchor constant:-8.0],
            [_aspectBadge.bottomAnchor constraintEqualToAnchor:_thumbView.bottomAnchor constant:-8.0],
            [_aspectBadge.widthAnchor constraintGreaterThanOrEqualToConstant:38.0],
            [_aspectBadge.heightAnchor constraintEqualToConstant:20.0],

            [_titleLabel.topAnchor constraintEqualToAnchor:_thumbView.bottomAnchor constant:8.0],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10.0],
            [_titleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10.0],

            [_dateLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3.0],
            [_dateLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],

            [_moreLabel.centerYAnchor constraintEqualToAnchor:_dateLabel.centerYAnchor],
            [_moreLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10.0],
        ]];
    }
    return self;
}

- (void)configureWithItem:(AMRecentProjectItem *)item {
    _titleLabel.text = item.title;
    _dateLabel.text = item.relativeTime;
    _aspectBadge.text = [NSString stringWithFormat:@" %@ ", item.aspectRatio];
    if (item.thumbnail) {
        _thumbView.image = item.thumbnail;
        _thumbView.contentMode = UIViewContentModeScaleAspectFill;
    } else {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightRegular];
        _thumbView.image = [[UIImage systemImageNamed:@"film" withConfiguration:cfg] imageWithTintColor:AMColorTextMuted() renderingMode:UIImageRenderingModeAlwaysOriginal];
        _thumbView.contentMode = UIViewContentModeCenter;
    }
}

@end

#pragma mark - Persistent Dark Shell View (Top Bar + Home Content + Bottom Tab Bar)

@interface AMDarkShellView : UIView <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *mainVC;
@property (nonatomic, assign) AMTabIndex selectedTab;
@property (nonatomic, strong) UIView *topBarChrome;
@property (nonatomic, strong) UILabel *sectionTitleLabel;
@property (nonatomic, strong) UIView *homeContentView;
@property (nonatomic, strong) UIView *bottomTabBarChrome;
@property (nonatomic, strong) UICollectionView *projectsGrid;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *importButton;
@property (nonatomic, strong) NSArray<UIButton *> *tabButtons;
@property (nonatomic, strong) NSArray<AMRecentProjectItem *> *projects;
- (instancetype)initWithMainVC:(UIViewController *)mainVC;
- (void)reloadProjects;
@end

@implementation AMDarkShellView

- (instancetype)initWithMainVC:(UIViewController *)mainVC {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _mainVC = mainVC;
        _selectedTab = AMTabHome;
        _projects = @[];
        self.backgroundColor = [UIColor clearColor];
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self buildUI];
        [self reloadProjects];
    }
    return self;
}

// Pass touches in the middle area through to native dark-themed Tutorials/Projects/Templates
// whenever homeContentView is hidden, while always handling Top Bar & Bottom Tab Bar touches.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) {
        return nil;
    }
    return hit;
}

- (UIView *)makeQuickActionCardWithTitle:(NSString *)title symbol:(NSString *)symbol tint:(UIColor *)tint action:(SEL)action {
    UIButton *card = [UIButton buttonWithType:UIButtonTypeSystem];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = AMColorCard();
    card.layer.cornerRadius = 14.0;
    card.layer.borderWidth = 1.0;
    card.layer.borderColor = AMColorCardBorder().CGColor;
    [card addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightMedium];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.tintColor = tint;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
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
        [card.heightAnchor constraintEqualToConstant:88.0],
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

- (void)updateTabSelectionVisuals {
    NSArray<NSString *> *titles = @[@"", @"Tutorials", @"Projects", @"Templates"];
    _sectionTitleLabel.text = (self.selectedTab >= 0 && self.selectedTab < (NSInteger)titles.count) ? titles[self.selectedTab] : @"";

    for (UIButton *b in self.tabButtons) {
        BOOL active = (b.tag == self.selectedTab);
        UIColor *c = active ? AMColorAccent() : AMColorTextMuted();
        UIImageView *iv = (UIImageView *)[b viewWithTag:101];
        UILabel *lbl = (UILabel *)[b viewWithTag:102];
        iv.tintColor = c;
        lbl.textColor = c;
        lbl.font = [UIFont systemFontOfSize:10.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
    }
}

- (void)buildUI {
    UILayoutGuide *safe = self.safeAreaLayoutGuide;

    // --- 1. Persistent Dark Top Bar (NO "Alight Motion+" brand text on the left) ---
    _topBarChrome = [[UIView alloc] init];
    _topBarChrome.translatesAutoresizingMaskIntoConstraints = NO;
    _topBarChrome.backgroundColor = AMColorBg();
    [self addSubview:_topBarChrome];

    _sectionTitleLabel = [[UILabel alloc] init];
    _sectionTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _sectionTitleLabel.text = @"";
    _sectionTitleLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold];
    _sectionTitleLabel.textColor = AMColorTextPrimary();

    _importButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _importButton.translatesAutoresizingMaskIntoConstraints = NO;
    [_importButton setTitle:@"Import" forState:UIControlStateNormal];
    _importButton.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightSemibold];
    [_importButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _importButton.backgroundColor = AMColorAccent();
    _importButton.layer.cornerRadius = 16.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _importButton.contentEdgeInsets = UIEdgeInsetsMake(6.0, 14.0, 6.0, 14.0);
#pragma clang diagnostic pop
    [_importButton addTarget:self action:@selector(presentImportMenu) forControlEvents:UIControlEventTouchUpInside];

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

    [_topBarChrome addSubview:_sectionTitleLabel];
    [_topBarChrome addSubview:_importButton];
    [_topBarChrome addSubview:profileBtn];
    [_topBarChrome addSubview:settingsBtn];

    // --- 2. Home Content Panel (Visible only on Home tab; middle area reveals dark-themed native tabs otherwise) ---
    _homeContentView = [[UIView alloc] init];
    _homeContentView.translatesAutoresizingMaskIntoConstraints = NO;
    _homeContentView.backgroundColor = AMColorBg();
    [self addSubview:_homeContentView];

    UILabel *quickHeader = [[UILabel alloc] init];
    quickHeader.translatesAutoresizingMaskIntoConstraints = NO;
    quickHeader.text = @"Quick Actions";
    quickHeader.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    quickHeader.textColor = AMColorTextPrimary();
    [_homeContentView addSubview:quickHeader];

    UIStackView *quickRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self makeQuickActionCardWithTitle:@"Create Project" symbol:@"plus" tint:AMColorAccent() action:@selector(onTapCreate)],
        [self makeQuickActionCardWithTitle:@"Use Template" symbol:@"doc.badge.plus" tint:AMColorTextMuted() action:@selector(onTapTemplates)],
        [self makeQuickActionCardWithTitle:@"Tutorials" symbol:@"play.rectangle.fill" tint:AMColorTextMuted() action:@selector(onTapTutorials)],
    ]];
    quickRow.translatesAutoresizingMaskIntoConstraints = NO;
    quickRow.axis = UILayoutConstraintAxisHorizontal;
    quickRow.distribution = UIStackViewDistributionFillEqually;
    quickRow.spacing = 12.0;
    [_homeContentView addSubview:quickRow];

    UILabel *recentHeader = [[UILabel alloc] init];
    recentHeader.translatesAutoresizingMaskIntoConstraints = NO;
    recentHeader.text = @"Recent Projects";
    recentHeader.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    recentHeader.textColor = AMColorTextPrimary();
    [_homeContentView addSubview:recentHeader];

    UIButton *seeAllBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    seeAllBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [seeAllBtn setTitle:@"See All" forState:UIControlStateNormal];
    seeAllBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    [seeAllBtn setTitleColor:AMColorTextMuted() forState:UIControlStateNormal];
    [seeAllBtn addTarget:self action:@selector(onTapProjects) forControlEvents:UIControlEventTouchUpInside];
    [_homeContentView addSubview:seeAllBtn];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 12.0;
    layout.sectionInset = UIEdgeInsetsMake(0, 16.0, 16.0, 16.0);

    _projectsGrid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _projectsGrid.translatesAutoresizingMaskIntoConstraints = NO;
    _projectsGrid.backgroundColor = [UIColor clearColor];
    _projectsGrid.alwaysBounceVertical = YES;
    _projectsGrid.dataSource = self;
    _projectsGrid.delegate = self;
    [_projectsGrid registerClass:[AMRecentProjectCell class] forCellWithReuseIdentifier:@"AMRecentProjectCell"];

    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = AMColorAccent();
    [_refreshControl addTarget:self action:@selector(reloadProjects) forControlEvents:UIControlEventValueChanged];
    _projectsGrid.refreshControl = _refreshControl;
    [_homeContentView addSubview:_projectsGrid];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyLabel.text = @"No local projects yet.\nTap Import or + to create one.";
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
    _emptyLabel.textColor = AMColorTextMuted();
    _emptyLabel.hidden = YES;
    [_homeContentView addSubview:_emptyLabel];

    // --- 3. Persistent Dark Bottom Tab Bar (Always visible across Home, Tutorials, Projects, Templates) ---
    _bottomTabBarChrome = [[UIView alloc] init];
    _bottomTabBarChrome.translatesAutoresizingMaskIntoConstraints = NO;
    _bottomTabBarChrome.backgroundColor = AMColorTabBar();
    [self addSubview:_bottomTabBarChrome];

    UIView *tabSep = [[UIView alloc] init];
    tabSep.translatesAutoresizingMaskIntoConstraints = NO;
    tabSep.backgroundColor = AMColorCardBorder();
    [_bottomTabBarChrome addSubview:tabSep];

    UIButton *homeTab = [self makeTabButtonWithTag:AMTabHome title:@"Home" symbol:@"house.fill" action:@selector(onTapHome)];
    UIButton *tutTab = [self makeTabButtonWithTag:AMTabTutorials title:@"Tutorials" symbol:@"play.rectangle.on.rectangle" action:@selector(onTapTutorials)];
    UIView *centerSpacer = [[UIView alloc] init];
    centerSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *projTab = [self makeTabButtonWithTag:AMTabProjects title:@"Projects" symbol:@"folder.fill" action:@selector(onTapProjects)];
    UIButton *tmplTab = [self makeTabButtonWithTag:AMTabTemplates title:@"Templates" symbol:@"rectangle.grid.2x2.fill" action:@selector(onTapTemplates)];
    _tabButtons = @[homeTab, tutTab, projTab, tmplTab];

    UIStackView *tabStack = [[UIStackView alloc] initWithArrangedSubviews:@[homeTab, tutTab, centerSpacer, projTab, tmplTab]];
    tabStack.translatesAutoresizingMaskIntoConstraints = NO;
    tabStack.axis = UILayoutConstraintAxisHorizontal;
    tabStack.distribution = UIStackViewDistributionFillEqually;
    [_bottomTabBarChrome addSubview:tabStack];

    UIButton *addFAB = [UIButton buttonWithType:UIButtonTypeSystem];
    addFAB.translatesAutoresizingMaskIntoConstraints = NO;
    addFAB.backgroundColor = AMColorAccent();
    addFAB.layer.cornerRadius = 26.0;
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightBold];
    [addFAB setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
    addFAB.tintColor = [UIColor whiteColor];
    [addFAB addTarget:self action:@selector(onTapCreate) forControlEvents:UIControlEventTouchUpInside];
    [_bottomTabBarChrome addSubview:addFAB];

    [NSLayoutConstraint activateConstraints:@[
        // Top bar chrome
        [_topBarChrome.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_topBarChrome.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_topBarChrome.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_topBarChrome.bottomAnchor constraintEqualToAnchor:safe.topAnchor constant:48.0],

        [_sectionTitleLabel.leadingAnchor constraintEqualToAnchor:_topBarChrome.leadingAnchor constant:16.0],
        [_sectionTitleLabel.bottomAnchor constraintEqualToAnchor:_topBarChrome.bottomAnchor constant:-8.0],

        [settingsBtn.trailingAnchor constraintEqualToAnchor:_topBarChrome.trailingAnchor constant:-16.0],
        [settingsBtn.bottomAnchor constraintEqualToAnchor:_topBarChrome.bottomAnchor constant:-8.0],
        [settingsBtn.widthAnchor constraintEqualToConstant:30.0],
        [settingsBtn.heightAnchor constraintEqualToConstant:30.0],

        [profileBtn.trailingAnchor constraintEqualToAnchor:settingsBtn.leadingAnchor constant:-10.0],
        [profileBtn.centerYAnchor constraintEqualToAnchor:settingsBtn.centerYAnchor],
        [profileBtn.widthAnchor constraintEqualToConstant:30.0],
        [profileBtn.heightAnchor constraintEqualToConstant:30.0],

        [_importButton.trailingAnchor constraintEqualToAnchor:profileBtn.leadingAnchor constant:-12.0],
        [_importButton.centerYAnchor constraintEqualToAnchor:settingsBtn.centerYAnchor],
        [_importButton.heightAnchor constraintEqualToConstant:32.0],

        // Home content panel (between Top Bar and Bottom Tab Bar)
        [_homeContentView.topAnchor constraintEqualToAnchor:_topBarChrome.bottomAnchor],
        [_homeContentView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_homeContentView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_homeContentView.bottomAnchor constraintEqualToAnchor:_bottomTabBarChrome.topAnchor],

        [quickHeader.topAnchor constraintEqualToAnchor:_homeContentView.topAnchor constant:10.0],
        [quickHeader.leadingAnchor constraintEqualToAnchor:_homeContentView.leadingAnchor constant:16.0],

        [quickRow.topAnchor constraintEqualToAnchor:quickHeader.bottomAnchor constant:12.0],
        [quickRow.leadingAnchor constraintEqualToAnchor:_homeContentView.leadingAnchor constant:16.0],
        [quickRow.trailingAnchor constraintEqualToAnchor:_homeContentView.trailingAnchor constant:-16.0],

        [recentHeader.topAnchor constraintEqualToAnchor:quickRow.bottomAnchor constant:22.0],
        [recentHeader.leadingAnchor constraintEqualToAnchor:_homeContentView.leadingAnchor constant:16.0],

        [seeAllBtn.centerYAnchor constraintEqualToAnchor:recentHeader.centerYAnchor],
        [seeAllBtn.trailingAnchor constraintEqualToAnchor:_homeContentView.trailingAnchor constant:-16.0],

        [_projectsGrid.topAnchor constraintEqualToAnchor:recentHeader.bottomAnchor constant:12.0],
        [_projectsGrid.leadingAnchor constraintEqualToAnchor:_homeContentView.leadingAnchor],
        [_projectsGrid.trailingAnchor constraintEqualToAnchor:_homeContentView.trailingAnchor],
        [_projectsGrid.bottomAnchor constraintEqualToAnchor:_homeContentView.bottomAnchor],

        [_emptyLabel.centerXAnchor constraintEqualToAnchor:_projectsGrid.centerXAnchor],
        [_emptyLabel.centerYAnchor constraintEqualToAnchor:_projectsGrid.centerYAnchor],

        // Bottom tab bar chrome
        [_bottomTabBarChrome.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_bottomTabBarChrome.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_bottomTabBarChrome.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_bottomTabBarChrome.topAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-58.0],

        [tabSep.topAnchor constraintEqualToAnchor:_bottomTabBarChrome.topAnchor],
        [tabSep.leadingAnchor constraintEqualToAnchor:_bottomTabBarChrome.leadingAnchor],
        [tabSep.trailingAnchor constraintEqualToAnchor:_bottomTabBarChrome.trailingAnchor],
        [tabSep.heightAnchor constraintEqualToConstant:1.0],

        [tabStack.topAnchor constraintEqualToAnchor:_bottomTabBarChrome.topAnchor],
        [tabStack.leadingAnchor constraintEqualToAnchor:_bottomTabBarChrome.leadingAnchor],
        [tabStack.trailingAnchor constraintEqualToAnchor:_bottomTabBarChrome.trailingAnchor],
        [tabStack.heightAnchor constraintEqualToConstant:54.0],

        [addFAB.centerXAnchor constraintEqualToAnchor:_bottomTabBarChrome.centerXAnchor],
        [addFAB.centerYAnchor constraintEqualToAnchor:tabStack.centerYAnchor constant:-6.0],
        [addFAB.widthAnchor constraintEqualToConstant:52.0],
        [addFAB.heightAnchor constraintEqualToConstant:52.0],
    ]];

    [self updateTabSelectionVisuals];
}

- (void)reloadProjects {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<AMRecentProjectItem *> *scanned = AMScanLocalProjects();
        dispatch_async(dispatch_get_main_queue(), ^{
            self.projects = scanned;
            self.emptyLabel.hidden = (scanned.count > 0);
            [self.projectsGrid reloadData];
            [self.refreshControl endRefreshing];
        });
    });
}

#pragma mark - Tab & Native Navigation Actions

- (void)switchToTab:(AMTabIndex)tab nativeColumn:(NSInteger)nativeCol {
    self.selectedTab = tab;
    [self updateTabSelectionVisuals];

    if (tab == AMTabHome) {
        self.homeContentView.hidden = NO;
        [self reloadProjects];
        AMTriggerNativeTabColumn(self.mainVC, 0);
    } else {
        self.homeContentView.hidden = YES;
        AMTriggerNativeTabColumn(self.mainVC, nativeCol);
        // Dark-theme the newly switched native content immediately and after SwiftUI layout settles
        AMApplyDarkThemeToViewTree(self.mainVC.view, self, 0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AMApplyDarkThemeToViewTree(self.mainVC.view, self, 0);
            [self.mainVC.view bringSubviewToFront:self];
        });
    }
    [self.mainVC.view bringSubviewToFront:self];
}

- (void)onTapHome      { [self switchToTab:AMTabHome nativeColumn:0]; }
- (void)onTapTutorials { [self switchToTab:AMTabTutorials nativeColumn:1]; }
- (void)onTapProjects  { [self switchToTab:AMTabProjects nativeColumn:3]; }
- (void)onTapTemplates { [self switchToTab:AMTabTemplates nativeColumn:4]; }

- (void)onTapCreate {
    SEL sel = NSSelectorFromString(@"onTapAdd:");
    if ([self.mainVC respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(self.mainVC, sel, self);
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

#pragma mark - Import Menu & Pickers

- (void)presentImportMenu {
    UIViewController *host = self.mainVC;
    if (!host) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Import Project"
                                                                   message:@"Import .amproj / .xml / .ampreset files or open an Alight Motion link directly."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];

    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Import File (.amproj / .xml)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
                                                (void)action;
                                                [weakSelf presentDocumentPicker];
                                            }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Import from Link (alight.link)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
                                                (void)action;
                                                [weakSelf presentLinkPrompt];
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
        NSMutableArray<UTType *> *types = [NSMutableArray array];
        [types addObject:UTTypeXML];
        [types addObject:UTTypeZIP];
        [types addObject:UTTypeData];
        UTType *amproj = [UTType typeWithFilenameExtension:@"amproj"];
        if (amproj) [types addObject:amproj];
        UTType *ampreset = [UTType typeWithFilenameExtension:@"ampreset"];
        if (ampreset) [types addObject:ampreset];
        picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.xml", @"public.zip-archive", @"public.data"]
                                                                        inMode:UIDocumentPickerModeImport];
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
    BOOL clipLooksValid = (clip.length > 0 && ([clip containsString:@"alight.link"] ||
                                               [clip containsString:@"page.link"] ||
                                               [clip hasPrefix:@"alightmotion://"]));

    [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
        tf.placeholder = @"https://alight.link/...";
        tf.keyboardType = UIKeyboardTypeURL;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        if (clipLooksValid) {
            tf.text = [clip stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }];

    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Import"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull action) {
                                                (void)action;
                                                NSString *raw = alert.textFields.firstObject.text;
                                                NSURL *url = AMNormalizeAlightLink(raw);
                                                if (!url) {
                                                    AMShowAlert(host, @"Invalid Link", @"Please enter a valid Alight Motion project URL.");
                                                    return;
                                                }
                                                if (!AMRouteURLToAppDelegate(url)) {
                                                    AMShowAlert(host, @"Import Failed", @"Alight Motion could not open that link.");
                                                }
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

#pragma mark - UICollectionView DataSource & Delegate

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    (void)collectionView; (void)section;
    return self.projects.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    AMRecentProjectCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"AMRecentProjectCell" forIndexPath:indexPath];
    [cell configureWithItem:self.projects[indexPath.item]];
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    (void)collectionViewLayout; (void)indexPath;
    CGFloat w = floor((collectionView.bounds.size.width - 16.0 * 2 - 12.0) / 2.0);
    return CGSizeMake(MAX(120.0, w), 166.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    (void)collectionView;
    AMRecentProjectItem *item = self.projects[indexPath.item];
    if (item.fileURL) {
        AMRouteURLToAppDelegate(item.fileURL);
    }
}

@end

#pragma mark - MainVC Hooks & Global Dark Theme Attachment

static void AMInstallDarkShell(UIViewController *vc) {
    if (!vc || !vc.view) return;
    if (@available(iOS 13.0, *)) {
        vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        vc.navigationController.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        if (vc.view.window) {
            vc.view.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            vc.view.window.backgroundColor = AMColorBg();
        }
    }

    AMDarkShellView *shell = objc_getAssociatedObject(vc, kAMDarkShellKey);
    if (shell) {
        AMApplyDarkThemeToViewTree(vc.view, shell, 0);
        [vc.view bringSubviewToFront:shell];
        [shell reloadProjects];
        return;
    }

    shell = [[AMDarkShellView alloc] initWithMainVC:vc];
    [vc.view addSubview:shell];
    [vc.view bringSubviewToFront:shell];

    [NSLayoutConstraint activateConstraints:@[
        [shell.topAnchor constraintEqualToAnchor:vc.view.topAnchor],
        [shell.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor],
        [shell.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor],
        [shell.bottomAnchor constraintEqualToAnchor:vc.view.bottomAnchor],
    ]];

    objc_setAssociatedObject(vc, kAMDarkShellKey, shell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    AMApplyDarkThemeToViewTree(vc.view, shell, 0);
}

static void AMHookedMainVCViewDidLoad(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLoad) {
        ((void (*)(id, SEL))gOrigMainVCViewDidLoad)(self, _cmd);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        AMInstallDarkShell((UIViewController *)self);
    });
}

static void AMHookedMainVCViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewWillAppear) {
        ((void (*)(id, SEL, BOOL))gOrigMainVCViewWillAppear)(self, _cmd, animated);
    }
    AMInstallDarkShell((UIViewController *)self);
}

static void AMHookedMainVCViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewDidAppear) {
        ((void (*)(id, SEL, BOOL))gOrigMainVCViewDidAppear)(self, _cmd, animated);
    }
    AMInstallDarkShell((UIViewController *)self);
}

static void AMHookedMainVCViewDidLayoutSubviews(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLayoutSubviews) {
        ((void (*)(id, SEL))gOrigMainVCViewDidLayoutSubviews)(self, _cmd);
    }
    AMDarkShellView *shell = objc_getAssociatedObject(self, kAMDarkShellKey);
    if (shell) {
        AMApplyDarkThemeToViewTree(((UIViewController *)self).view, shell, 0);
        [((UIViewController *)self).view bringSubviewToFront:shell];
    }
}

static UIViewController *AMFindHostMainVC(UIViewController *root) {
    if (!root) return nil;
    Class mainVCCls = objc_getClass("_TtC12AlightMotion6MainVC");
    if (mainVCCls && [root isKindOfClass:mainVCCls]) return root;
    if ([root isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)root;
        for (UIViewController *c in nav.viewControllers) {
            UIViewController *found = AMFindHostMainVC(c);
            if (found) return found;
        }
    }
    for (UIViewController *child in root.childViewControllers) {
        UIViewController *found = AMFindHostMainVC(child);
        if (found) return found;
    }
    return nil;
}

static void AMEnsureAttachedToActiveWindow(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *win = nil;
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow) { win = w; break; }
                }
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
        AMInstallDarkShell(target);
    });
}

__attribute__((constructor))
static void AMImportFixInit(void) {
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

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification * _Nonnull note) {
                                                      (void)note;
                                                      AMEnsureAttachedToActiveWindow();
                                                  }];
}
