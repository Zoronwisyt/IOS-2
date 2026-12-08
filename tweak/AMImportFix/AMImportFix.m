// AMImportFix.m
// Alight Motion 6.2.60 (Build 869) — Redesigned Dark-Mode Home UI + Direct Import & Media/Link Repair Tweak
// Uses pure libobjc swizzling (no CydiaSubstrate required — works on jailed sideloaded IPAs).
//
// Verified target symbols on Alight Motion 6.2.60 (Build 869), ARM64, UUID 83b26e67defe3ddb9f91482e576a3570:
//   - _TtC12AlightMotion6MainVC      (class @ 0x103299ef0)
//       - viewDidLoad                (IMP   @ 0x100509b4c)
//       - viewWillAppear:            (IMP   @ 0x10050bd94)
//       - onTapAdd:                  (IMP   @ 0x100513298)
//       - onTapAccount:              (IMP   @ 0x100514a58)
//       - onTapSettingButton:        (IMP   @ 0x10051324c)
//       - topBar                     (IMP   @ 0x100509080)
//       - tabBarView                 (IMP   @ 0x10050911c)
//       - settingButton              (IMP   @ 0x100508fe4)
//       - accountButton              (IMP   @ 0x100509018)
//   - _TtC12AlightMotion11AppDelegate (class @ 0x1032970a0)
//       - application:openURL:options:                       (IMP @ 0x1001ec6f4)
//       - application:continueUserActivity:restorationHandler: (IMP @ 0x1001ec81c)

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kAMHomeOverlayKey = &kAMHomeOverlayKey;
static const void *kAMImportCoordinatorKey = &kAMImportCoordinatorKey;
static IMP gOrigMainVCViewDidLoad = NULL;
static IMP gOrigMainVCViewWillAppear = NULL;
static IMP gOrigMainVCViewDidAppear = NULL;
static IMP gOrigMainVCViewDidLayoutSubviews = NULL;

#pragma mark - Color Palette (Dark Mode)

static UIColor *AMColorBg(void)          { return [UIColor colorWithRed:0.082 green:0.090 blue:0.102 alpha:1.0]; } // #15171A
static UIColor *AMColorCard(void)        { return [UIColor colorWithRed:0.118 green:0.129 blue:0.145 alpha:1.0]; } // #1E2125
static UIColor *AMColorCardBorder(void)  { return [UIColor colorWithRed:0.184 green:0.200 blue:0.227 alpha:1.0]; } // #2F333A
static UIColor *AMColorTabBar(void)      { return [UIColor colorWithRed:0.098 green:0.106 blue:0.122 alpha:1.0]; } // #191B1F
static UIColor *AMColorAccent(void)      { return [UIColor colorWithRed:0.161 green:0.780 blue:0.561 alpha:1.0]; } // #29C78F
static UIColor *AMColorTextPrimary(void) { return [UIColor colorWithWhite:0.96 alpha:1.0]; }
static UIColor *AMColorTextMuted(void)   { return [UIColor colorWithRed:0.58 green:0.61 blue:0.66 alpha:1.0]; }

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

#pragma mark - Local Project Scanner (Reads Real Projects from Sandbox)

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

static NSArray<AMRecentProjectItem *> *AMScanLocalProjects(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSURL *> *roots = [NSMutableArray array];
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *appSup = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    if (docs) [roots addObject:docs];
    if (appSup) [roots addObject:appSup];

    // Index cached thumbnails by stem/id if present
    NSMutableDictionary<NSString *, NSURL *> *thumbByStem = [NSMutableDictionary dictionary];
    NSURL *caches = [fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSArray<NSURL *> *thumbRoots = caches ? @[caches, docs ?: caches, appSup ?: caches] : @[];
    for (NSURL *tr in thumbRoots) {
        NSURL *thumbDir = [tr URLByAppendingPathComponent:@"projectThumbnails"];
        if ([fm fileExistsAtPath:thumbDir.path]) {
            NSArray<NSURL *> *imgs = [fm contentsOfDirectoryAtURL:thumbDir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
            for (NSURL *img in imgs) {
                NSString *stem = img.lastPathComponent.stringByDeletingPathExtension;
                if (stem.length > 0) thumbByStem[stem] = img;
            }
        }
    }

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
            NSString *ext = u.pathExtension.lowercaseString;
            if (!([ext isEqualToString:@"xml"] || [ext isEqualToString:@"amproj"])) continue;
            if ([u.path containsString:@"/BuiltinEffects/"] || [u.path containsString:@"/Inbox/"]) continue;

            NSString *title = u.lastPathComponent.stringByDeletingPathExtension;
            NSString *aspect = @"16:9";

            if ([ext isEqualToString:@"xml"]) {
                NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:u error:nil];
                NSData *head = [fh readDataOfLength:1024];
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

            NSDate *mod = nil;
            [u getResourceValue:&mod forKey:NSURLContentModificationDateKey error:nil];

            AMRecentProjectItem *item = [[AMRecentProjectItem alloc] init];
            item.title = title.length ? title : u.lastPathComponent;
            item.aspectRatio = aspect;
            item.modifiedDate = mod ?: [NSDate distantPast];
            item.relativeTime = AMRelativeTimeString(mod);
            item.fileURL = u;

            NSString *stem = u.lastPathComponent.stringByDeletingPathExtension;
            NSURL *tURL = thumbByStem[stem];
            if (tURL) {
                item.thumbnail = [UIImage imageWithContentsOfFile:tURL.path];
            }
            [items addObject:item];
            if (items.count >= 12) break;
        }
        if (items.count >= 12) break;
    }

    [items sortUsingComparator:^NSComparisonResult(AMRecentProjectItem *a, AMRecentProjectItem *b) {
        return [b.modifiedDate compare:a.modifiedDate];
    }];
    return items;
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
    } else {
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightRegular];
        _thumbView.image = [[UIImage systemImageNamed:@"film" withConfiguration:cfg] imageWithTintColor:AMColorTextMuted() renderingMode:UIImageRenderingModeAlwaysOriginal];
        _thumbView.contentMode = UIViewContentModeCenter;
    }
}

@end

#pragma mark - Redesigned Dark Home UI & Import Coordinator

@interface AMHomeOverlayView : UIView <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *mainVC;
@property (nonatomic, strong) UICollectionView *projectsGrid;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *importButton;
@property (nonatomic, strong) UIButton *returnHomePill;
@property (nonatomic, strong) NSArray<AMRecentProjectItem *> *projects;
- (instancetype)initWithMainVC:(UIViewController *)mainVC;
- (void)reloadProjects;
@end

@implementation AMHomeOverlayView

- (instancetype)initWithMainVC:(UIViewController *)mainVC {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _mainVC = mainVC;
        _projects = @[];
        self.backgroundColor = AMColorBg();
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self buildUI];
        [self reloadProjects];
    }
    return self;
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

- (UIButton *)makeTabButtonWithTitle:(NSString *)title symbol:(NSString *)symbol active:(BOOL)active action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIColor *c = active ? AMColorAccent() : AMColorTextMuted();
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:cfg]];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.tintColor = c;
    iv.userInteractionEnabled = NO;

    UILabel *lbl = [[UILabel alloc] init];
    lbl.translatesAutoresizingMaskIntoConstraints = NO;
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:10.5 weight:active ? UIFontWeightSemibold : UIFontWeightRegular];
    lbl.textColor = c;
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

- (void)buildUI {
    UILayoutGuide *safe = self.safeAreaLayoutGuide;

    // --- 1. Top Navigation Bar ---
    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:topBar];

    UIImageView *logoView = [[UIImageView alloc] init];
    logoView.translatesAutoresizingMaskIntoConstraints = NO;
    logoView.layer.cornerRadius = 16.0;
    logoView.clipsToBounds = YES;
    logoView.backgroundColor = AMColorCard();
    UIImage *appIcon = [UIImage imageNamed:@"AppIcon60x60"] ?: [UIImage systemImageNamed:@"circle.hexagongrid.fill"];
    logoView.image = appIcon;
    logoView.tintColor = AMColorAccent();

    UILabel *brandLabel = [[UILabel alloc] init];
    brandLabel.translatesAutoresizingMaskIntoConstraints = NO;
    brandLabel.text = @"Alight Motion+";
    brandLabel.font = [UIFont systemFontOfSize:19.0 weight:UIFontWeightBold];
    brandLabel.textColor = AMColorTextPrimary();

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

    [topBar addSubview:logoView];
    [topBar addSubview:brandLabel];
    [topBar addSubview:_importButton];
    [topBar addSubview:profileBtn];
    [topBar addSubview:settingsBtn];

    // --- 2. Quick Actions (Single Clean 3-Button Row: Create Project, Use Template, Tutorials) ---
    UILabel *quickHeader = [[UILabel alloc] init];
    quickHeader.translatesAutoresizingMaskIntoConstraints = NO;
    quickHeader.text = @"Quick Actions";
    quickHeader.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    quickHeader.textColor = AMColorTextPrimary();
    [self addSubview:quickHeader];

    UIStackView *quickRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self makeQuickActionCardWithTitle:@"Create Project" symbol:@"plus" tint:AMColorAccent() action:@selector(onTapCreate)],
        [self makeQuickActionCardWithTitle:@"Use Template" symbol:@"doc.badge.plus" tint:AMColorTextMuted() action:@selector(onTapTemplates)],
        [self makeQuickActionCardWithTitle:@"Tutorials" symbol:@"play.rectangle.fill" tint:AMColorTextMuted() action:@selector(onTapTutorials)],
    ]];
    quickRow.translatesAutoresizingMaskIntoConstraints = NO;
    quickRow.axis = UILayoutConstraintAxisHorizontal;
    quickRow.distribution = UIStackViewDistributionFillEqually;
    quickRow.spacing = 12.0;
    [self addSubview:quickRow];

    // --- 3. Recent Projects Header & 2-Column Grid ---
    UILabel *recentHeader = [[UILabel alloc] init];
    recentHeader.translatesAutoresizingMaskIntoConstraints = NO;
    recentHeader.text = @"Recent Projects";
    recentHeader.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    recentHeader.textColor = AMColorTextPrimary();
    [self addSubview:recentHeader];

    UIButton *seeAllBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    seeAllBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [seeAllBtn setTitle:@"See All" forState:UIControlStateNormal];
    seeAllBtn.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    [seeAllBtn setTitleColor:AMColorTextMuted() forState:UIControlStateNormal];
    [seeAllBtn addTarget:self action:@selector(onTapProjects) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:seeAllBtn];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 12.0;
    layout.sectionInset = UIEdgeInsetsMake(0, 16.0, 16.0, 16.0);

    _projectsGrid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _projectsGrid.translatesAutoresizingMaskIntoConstraints = NO;
    _projectsGrid.backgroundColor = [UIColor clearColor];
    _projectsGrid.dataSource = self;
    _projectsGrid.delegate = self;
    [_projectsGrid registerClass:[AMRecentProjectCell class] forCellWithReuseIdentifier:@"AMRecentProjectCell"];
    [self addSubview:_projectsGrid];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyLabel.text = @"No local projects found yet.\nTap Import or + to get started.";
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightRegular];
    _emptyLabel.textColor = AMColorTextMuted();
    _emptyLabel.hidden = YES;
    [self addSubview:_emptyLabel];

    // --- 4. Dark Bottom Tab Bar ---
    UIView *tabBar = [[UIView alloc] init];
    tabBar.translatesAutoresizingMaskIntoConstraints = NO;
    tabBar.backgroundColor = AMColorTabBar();
    [self addSubview:tabBar];

    UIView *tabSep = [[UIView alloc] init];
    tabSep.translatesAutoresizingMaskIntoConstraints = NO;
    tabSep.backgroundColor = AMColorCardBorder();
    [tabBar addSubview:tabSep];

    UIButton *homeTab = [self makeTabButtonWithTitle:@"Home" symbol:@"house.fill" active:YES action:@selector(onTapHome)];
    UIButton *tutTab = [self makeTabButtonWithTitle:@"Tutorials" symbol:@"play.rectangle.on.rectangle" active:NO action:@selector(onTapTutorials)];
    UIView *centerSpacer = [[UIView alloc] init];
    centerSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    UIButton *projTab = [self makeTabButtonWithTitle:@"Projects" symbol:@"folder.fill" active:NO action:@selector(onTapProjects)];
    UIButton *tmplTab = [self makeTabButtonWithTitle:@"Templates" symbol:@"rectangle.grid.2x2.fill" active:NO action:@selector(onTapTemplates)];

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
        // Top bar
        [topBar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:4.0],
        [topBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
        [topBar.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
        [topBar.heightAnchor constraintEqualToConstant:44.0],

        [logoView.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor],
        [logoView.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [logoView.widthAnchor constraintEqualToConstant:32.0],
        [logoView.heightAnchor constraintEqualToConstant:32.0],

        [brandLabel.leadingAnchor constraintEqualToAnchor:logoView.trailingAnchor constant:10.0],
        [brandLabel.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],

        [settingsBtn.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor],
        [settingsBtn.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [settingsBtn.widthAnchor constraintEqualToConstant:30.0],
        [settingsBtn.heightAnchor constraintEqualToConstant:30.0],

        [profileBtn.trailingAnchor constraintEqualToAnchor:settingsBtn.leadingAnchor constant:-10.0],
        [profileBtn.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [profileBtn.widthAnchor constraintEqualToConstant:30.0],
        [profileBtn.heightAnchor constraintEqualToConstant:30.0],

        [_importButton.trailingAnchor constraintEqualToAnchor:profileBtn.leadingAnchor constant:-12.0],
        [_importButton.centerYAnchor constraintEqualToAnchor:topBar.centerYAnchor],
        [_importButton.heightAnchor constraintEqualToConstant:32.0],

        // Quick Actions
        [quickHeader.topAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:16.0],
        [quickHeader.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],

        [quickRow.topAnchor constraintEqualToAnchor:quickHeader.bottomAnchor constant:12.0],
        [quickRow.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
        [quickRow.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],

        // Recent Projects
        [recentHeader.topAnchor constraintEqualToAnchor:quickRow.bottomAnchor constant:22.0],
        [recentHeader.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],

        [seeAllBtn.centerYAnchor constraintEqualToAnchor:recentHeader.centerYAnchor],
        [seeAllBtn.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],

        [_projectsGrid.topAnchor constraintEqualToAnchor:recentHeader.bottomAnchor constant:12.0],
        [_projectsGrid.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_projectsGrid.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_projectsGrid.bottomAnchor constraintEqualToAnchor:tabBar.topAnchor],

        [_emptyLabel.centerXAnchor constraintEqualToAnchor:_projectsGrid.centerXAnchor],
        [_emptyLabel.centerYAnchor constraintEqualToAnchor:_projectsGrid.centerYAnchor],

        // Bottom Tab Bar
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
}

- (void)reloadProjects {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<AMRecentProjectItem *> *scanned = AMScanLocalProjects();
        dispatch_async(dispatch_get_main_queue(), ^{
            self.projects = scanned;
            self.emptyLabel.hidden = (scanned.count > 0);
            [self.projectsGrid reloadData];
        });
    });
}

#pragma mark - Actions Wired to Native MainVC

- (void)showNativeWithReturnPill {
    self.hidden = YES;
    if (!self.mainVC || !self.mainVC.view) return;
    if (!_returnHomePill) {
        _returnHomePill = [UIButton buttonWithType:UIButtonTypeSystem];
        _returnHomePill.translatesAutoresizingMaskIntoConstraints = NO;
        [_returnHomePill setTitle:@"Home+" forState:UIControlStateNormal];
        _returnHomePill.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        [_returnHomePill setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        _returnHomePill.backgroundColor = AMColorAccent();
        _returnHomePill.layer.cornerRadius = 14.0;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        _returnHomePill.contentEdgeInsets = UIEdgeInsetsMake(5.0, 10.0, 5.0, 10.0);
#pragma clang diagnostic pop
        [_returnHomePill addTarget:self action:@selector(onTapHome) forControlEvents:UIControlEventTouchUpInside];
        [self.mainVC.view addSubview:_returnHomePill];
        [NSLayoutConstraint activateConstraints:@[
            [_returnHomePill.trailingAnchor constraintEqualToAnchor:self.mainVC.view.safeAreaLayoutGuide.trailingAnchor constant:-58.0],
            [_returnHomePill.topAnchor constraintEqualToAnchor:self.mainVC.view.safeAreaLayoutGuide.topAnchor constant:8.0],
            [_returnHomePill.heightAnchor constraintEqualToConstant:28.0],
        ]];
    }
    _returnHomePill.hidden = NO;
    [self.mainVC.view bringSubviewToFront:_returnHomePill];
}

- (void)onTapHome {
    self.hidden = NO;
    if (_returnHomePill) _returnHomePill.hidden = YES;
    [self.mainVC.view bringSubviewToFront:self];
    [self reloadProjects];
}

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

- (void)onTapTutorials {
    [self showNativeWithReturnPill];
}

- (void)onTapProjects {
    [self showNativeWithReturnPill];
}

- (void)onTapTemplates {
    [self showNativeWithReturnPill];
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

#pragma mark - MainVC Hooks

static void AMInstallRedesignedHomeUI(UIViewController *vc) {
    if (!vc || !vc.view) return;
    if (@available(iOS 13.0, *)) {
        vc.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }

    AMHomeOverlayView *existing = objc_getAssociatedObject(vc, kAMHomeOverlayKey);
    if (existing) {
        [existing reloadProjects];
        return;
    }

    AMHomeOverlayView *overlay = [[AMHomeOverlayView alloc] initWithMainVC:vc];
    [vc.view addSubview:overlay];
    [vc.view bringSubviewToFront:overlay];

    [NSLayoutConstraint activateConstraints:@[
        [overlay.topAnchor constraintEqualToAnchor:vc.view.topAnchor],
        [overlay.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor],
        [overlay.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor],
        [overlay.bottomAnchor constraintEqualToAnchor:vc.view.bottomAnchor],
    ]];

    objc_setAssociatedObject(vc, kAMHomeOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, kAMImportCoordinatorKey, overlay, OBJC_ASSOCIATION_ASSIGN);
}

static void AMHookedMainVCViewDidLoad(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLoad) {
        ((void (*)(id, SEL))gOrigMainVCViewDidLoad)(self, _cmd);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        AMInstallRedesignedHomeUI((UIViewController *)self);
    });
}

static void AMHookedMainVCViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewWillAppear) {
        ((void (*)(id, SEL, BOOL))gOrigMainVCViewWillAppear)(self, _cmd, animated);
    }
    AMInstallRedesignedHomeUI((UIViewController *)self);
    AMHomeOverlayView *overlay = objc_getAssociatedObject(self, kAMHomeOverlayKey);
    if (overlay && !overlay.hidden) {
        [((UIViewController *)self).view bringSubviewToFront:overlay];
        [overlay reloadProjects];
    }
}

static void AMHookedMainVCViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigMainVCViewDidAppear) {
        ((void (*)(id, SEL, BOOL))gOrigMainVCViewDidAppear)(self, _cmd, animated);
    }
    AMInstallRedesignedHomeUI((UIViewController *)self);
    AMHomeOverlayView *overlay = objc_getAssociatedObject(self, kAMHomeOverlayKey);
    if (overlay && !overlay.hidden) {
        [((UIViewController *)self).view bringSubviewToFront:overlay];
    }
}

static void AMHookedMainVCViewDidLayoutSubviews(id self, SEL _cmd) {
    if (gOrigMainVCViewDidLayoutSubviews) {
        ((void (*)(id, SEL))gOrigMainVCViewDidLayoutSubviews)(self, _cmd);
    }
    AMHomeOverlayView *overlay = objc_getAssociatedObject(self, kAMHomeOverlayKey);
    if (overlay && !overlay.hidden) {
        [((UIViewController *)self).view bringSubviewToFront:overlay];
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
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
        AMInstallRedesignedHomeUI(target);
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
