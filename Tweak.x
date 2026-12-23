// CarClock: ô giờ - ngày - pin đè lên màn CarPlay, không móc vào tweak nào khác
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// ===== Chỉnh vị trí và kích thước (tỉ lệ theo màn hình xe) =====
static const CGFloat kPosX  = 0.015;  // cách mép trái
static const CGFloat kPosY  = 0.015;  // cách mép trên
static const CGFloat kWidth = 0.265;  // bề ngang ô

static UIWindow *gWindow;
static NSString *gScreenID;
static UILabel *gTime, *gDate, *gPercent;
static UIView *gFill;
static CGFloat gFillMax;
static CGSize gScreenSize;
static id gDrag;

static id DDSend(id target, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (![target respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(target, sel);
}

// Mã màn hình CarPlay đang cắm, nil nếu chưa kết nối
static NSString *DDCarScreenID(void) {
    id device = DDSend(NSClassFromString(@"AVExternalDevice"), @"currentCarPlayExternalDevice");
    return [DDSend(device, @"screenIDs") firstObject];
}

static UILabel *DDLabel(UIView *card, CGRect frame, CGFloat size, UIFontWeight weight) {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.textColor = UIColor.whiteColor;
    label.textAlignment = NSTextAlignmentCenter;
    label.font = [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.6;
    [card addSubview:label];
    return label;
}

// Kéo ô bằng một ngón, thả ra thì ghi nhớ vị trí
@interface DDDrag : NSObject
- (void)pan:(UIPanGestureRecognizer *)gesture;
@end

@implementation DDDrag
- (void)pan:(UIPanGestureRecognizer *)gesture {
    if (!gWindow) return;
    CGSize screen = gScreenSize;
    CGPoint move = [gesture translationInView:gWindow];
    CGRect frame = gWindow.frame;
    frame.origin.x = MAX(0, MIN(frame.origin.x + move.x, screen.width - frame.size.width));
    frame.origin.y = MAX(0, MIN(frame.origin.y + move.y, screen.height - frame.size.height));
    gWindow.frame = frame;
    [gesture setTranslation:CGPointZero inView:gWindow];

    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults setDouble:frame.origin.x / screen.width forKey:@"CarClockX"];
        [defaults setDouble:frame.origin.y / screen.height forKey:@"CarClockY"];
    }
}
@end

static void DDRemove(void) {
    gWindow.hidden = YES;
    gWindow = nil;
    gScreenID = nil;
}

static void DDBuild(NSString *screenID) {
    id carDisplay = nil;
    for (id display in DDSend(NSClassFromString(@"CADisplay"), @"displays")) {
        if ([DDSend(display, @"uniqueId") isEqual:screenID]) carDisplay = display;
    }
    Class configClass = NSClassFromString(@"FBSDisplayConfiguration");
    Class windowClass = NSClassFromString(@"UIRootSceneWindow");
    SEL initConfig = NSSelectorFromString(@"initWithCADisplay:isMainDisplay:");
    SEL initWindow = NSSelectorFromString(@"initWithDisplayConfiguration:");
    if (!carDisplay || ![configClass instancesRespondToSelector:initConfig]
        || ![windowClass instancesRespondToSelector:initWindow]) {
        NSLog(@"[CarClock] Khong tao duoc cua so tren man xe");
        return;
    }
    id config = ((id (*)(id, SEL, id, BOOL))objc_msgSend)([configClass alloc], initConfig, carDisplay, NO);
    if (!config) return;
    gWindow = ((id (*)(id, SEL, id))objc_msgSend)([windowClass alloc], initWindow, config);
    if (!gWindow) return;
    gScreenID = [screenID copy];

    CGSize screen = gWindow.bounds.size;
    CGFloat w = screen.width * kWidth, h = w * 0.25;
    gScreenSize = screen;
    // Dùng vị trí đã kéo lần trước nếu có
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL saved = [defaults objectForKey:@"CarClockX"] != nil;
    CGFloat x = screen.width * (saved ? [defaults doubleForKey:@"CarClockX"] : kPosX);
    CGFloat y = screen.height * (saved ? [defaults doubleForKey:@"CarClockY"] : kPosY);
    x = MAX(0, MIN(x, screen.width - w));
    y = MAX(0, MIN(y, screen.height - h));
    gWindow.frame = CGRectMake(x, y, w, h);
    gWindow.windowLevel = 100000;
    gWindow.userInteractionEnabled = YES; // nhận thao tác kéo
    gWindow.backgroundColor = UIColor.clearColor;

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    card.backgroundColor = [UIColor colorWithRed:0.04 green:0.07 blue:0.12 alpha:0.86];
    card.layer.cornerRadius = h * 0.28;
    card.layer.borderWidth = 1;
    card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.2].CGColor;
    [gWindow addSubview:card];
    if (!gDrag) gDrag = [DDDrag new];
    [card addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:gDrag action:@selector(pan:)]];

    // Trái: giờ cỡ lớn. Phải: thứ ngày ở trên, pin ở dưới
    gTime = DDLabel(card, CGRectMake(w * 0.03, 0, w * 0.43, h), h * 0.66, UIFontWeightHeavy);

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(w * 0.48, h * 0.18, 1, h * 0.64)];
    line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.3];
    [card addSubview:line];

    gDate = DDLabel(card, CGRectMake(w * 0.51, h * 0.06, w * 0.46, h * 0.48), h * 0.34, UIFontWeightBold);

    CGFloat bw = w * 0.16, bh = h * 0.27;
    UIView *body = [[UIView alloc] initWithFrame:CGRectMake(w * 0.55, h * 0.6, bw, bh)];
    body.layer.borderWidth = 1;
    body.layer.borderColor = UIColor.whiteColor.CGColor;
    body.layer.cornerRadius = bh * 0.25;
    gFillMax = bw - 4;
    gFill = [[UIView alloc] initWithFrame:CGRectMake(2, 2, 0, bh - 4)];
    [body addSubview:gFill];
    [card addSubview:body];
    UIView *tip = [[UIView alloc] initWithFrame:CGRectMake(w * 0.55 + bw + 1, h * 0.6 + bh * 0.3, 2, bh * 0.4)];
    tip.backgroundColor = UIColor.whiteColor;
    [card addSubview:tip];

    gPercent = DDLabel(card, CGRectMake(w * 0.73, h * 0.55, w * 0.23, h * 0.37), h * 0.28, UIFontWeightBold);

    gWindow.hidden = NO;
}

static NSInteger DDBattery(void) {
    id ui = DDSend(NSClassFromString(@"SBUIController"), @"sharedInstance");
    SEL sel = NSSelectorFromString(@"batteryCapacityAsPercentage");
    if ([ui respondsToSelector:sel]) return ((int (*)(id, SEL))objc_msgSend)(ui, sel);
    return lroundf(UIDevice.currentDevice.batteryLevel * 100);
}

static void DDTick(void) {
    NSString *screenID = DDCarScreenID();
    if (!screenID) {
        DDRemove();
        return;
    }
    if (!gWindow || ![gScreenID isEqualToString:screenID]) {
        DDRemove();
        DDBuild(screenID);
    }
    if (!gWindow) return;

    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    }
    formatter.timeZone = NSTimeZone.localTimeZone;
    NSDate *now = [NSDate date];
    formatter.dateFormat = @"HH:mm";
    gTime.text = [formatter stringFromDate:now];
    formatter.dateFormat = @"EEE, dd/MM";
    gDate.text = [[formatter stringFromDate:now] stringByReplacingOccurrencesOfString:@"Th " withString:@"Thứ "];

    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    NSInteger percent = MAX(0, MIN(DDBattery(), 100));
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;
    BOOL charging = state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull;
    gPercent.text = [NSString stringWithFormat:@"%ld%%%@", (long)percent, charging ? @"⚡" : @""];
    CGRect fill = gFill.frame;
    fill.size.width = gFillMax * percent / 100.0;
    gFill.frame = fill;
    gFill.backgroundColor = percent <= 20 && !charging ? UIColor.systemRedColor : UIColor.systemGreenColor;
}

%ctor {
    // Đợi SpringBoard khởi động xong rồi mới bắt đầu
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
            DDTick();
        }];
    });
}
