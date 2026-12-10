#import "CTCore.h"

static NSString *const kCTDataPath   = @"/var/jb/var/mobile/Library/Preferences/com.huynh.commissiontracker.json";
static NSString *const kCTBackupPath = @"/var/jb/var/mobile/Library/Preferences/com.huynh.commissiontracker.bak.json";
static NSString *const kCTPrefsPath  = @"/var/jb/var/mobile/Library/Preferences/com.huynh.commissiontracker.settings.plist";

typedef NS_ENUM(NSInteger, CTFilterType) {
    CTFilterAll = 0,
    CTFilterPending,
    CTFilterCollected,
    CTFilterOverdue,
    CTFilterNoDeposit
};

typedef NS_ENUM(NSInteger, CTStatsPeriodType) {
    CTStatsByDay = 0,
    CTStatsByMonth,
    CTStatsByYear
};

@interface CTDeal : NSObject
@property (nonatomic, copy) NSString *dealId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *depositDateStr;
@property (nonatomic, assign) BOOL noDeposit;
@property (nonatomic, assign) double dealPrice;
@property (nonatomic, assign) double grossCommission;
@property (nonatomic, assign) double sharePercent;
@property (nonatomic, assign) double netAmount; // > 0: so tien thuc nhan tu dien (tr)
@property (nonatomic, copy) NSString *partnerNote;
@property (nonatomic, assign) BOOL collected;
@property (nonatomic, copy) NSString *signDateStr;

- (double)netCommission;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
- (NSDate *)signDate;
+ (NSDateFormatter *)dateFormatter;
- (NSInteger)daysUntilSignDate;
- (BOOL)isOverdue;
@end

// Doc ngay linh hoat: dd/MM/yyyy, d/M/yyyy, d/M/yy, d/M (lay nam hien tai)
static NSDate *CTParseFlexibleDate(NSString *raw) {
    NSString *s = [[raw ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
                   stringByReplacingOccurrencesOfString:@"-" withString:@"/"];
    s = [s stringByReplacingOccurrencesOfString:@"." withString:@"/"];
    NSArray<NSString *> *parts = [s componentsSeparatedByString:@"/"];
    if (parts.count < 2 || parts.count > 3) return nil;
    NSInteger day = parts[0].integerValue, month = parts[1].integerValue;
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSInteger year = [cal component:NSCalendarUnitYear fromDate:[NSDate date]];
    if (parts.count == 3 && parts[2].length > 0) {
        year = parts[2].integerValue;
        if (year < 100) year += 2000;
    }
    if (day < 1 || day > 31 || month < 1 || month > 12 || year < 2000 || year > 2100) return nil;
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.day = day; c.month = month; c.year = year; c.hour = 12;
    NSDate *d = [cal dateFromComponents:c];
    if (!d) return nil;
    if ([cal component:NSCalendarUnitMonth fromDate:d] != month) return nil;
    return d;
}

@implementation CTDeal

- (double)netCommission {
    if (self.netAmount > 0.0) return self.netAmount;
    double pct = (self.sharePercent > 0.0) ? self.sharePercent : 100.0;
    return self.grossCommission * (pct / 100.0);
}

- (NSDictionary *)toDictionary {
    return @{
        @"dealId": self.dealId ?: [[NSUUID UUID] UUIDString],
        @"title": self.title ?: @"",
        @"depositDateStr": self.depositDateStr ?: @"",
        @"noDeposit": @(self.noDeposit),
        @"dealPrice": @(self.dealPrice),
        @"grossCommission": @(self.grossCommission),
        @"sharePercent": @(self.sharePercent > 0 ? self.sharePercent : 100.0),
        @"netAmount": @(self.netAmount > 0 ? self.netAmount : 0.0),
        @"partnerNote": self.partnerNote ?: @"",
        @"collected": @(self.collected),
        @"signDateStr": self.signDateStr ?: @""
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    CTDeal *d = [[CTDeal alloc] init];
    d.dealId = dict[@"dealId"] ?: [[NSUUID UUID] UUIDString];
    d.title = dict[@"title"] ?: @"";
    d.depositDateStr = dict[@"depositDateStr"] ?: @"";
    d.noDeposit = [dict[@"noDeposit"] boolValue];
    d.dealPrice = [dict[@"dealPrice"] doubleValue];
    if (dict[@"grossCommission"] != nil) {
        d.grossCommission = [dict[@"grossCommission"] doubleValue];
    } else {
        d.grossCommission = [dict[@"commission"] doubleValue];
    }
    d.sharePercent = (dict[@"sharePercent"] != nil) ? [dict[@"sharePercent"] doubleValue] : 100.0;
    if (d.sharePercent <= 0) d.sharePercent = 100.0;
    d.netAmount = [dict[@"netAmount"] doubleValue];
    if (d.netAmount < 0) d.netAmount = 0;
    d.partnerNote = dict[@"partnerNote"] ?: @"";
    d.collected = [dict[@"collected"] boolValue];
    d.signDateStr = dict[@"signDateStr"] ?: @"";
    return d;
}

+ (NSDateFormatter *)dateFormatter {
    static NSDateFormatter *fmt;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"dd/MM/yyyy";
        fmt.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    });
    return fmt;
}

- (NSDate *)signDate {
    if (self.signDateStr.length == 0) return nil;
    return CTParseFlexibleDate(self.signDateStr);
}

- (NSInteger)daysUntilSignDate {
    NSDate *target = [self signDate];
    if (!target) return 9999;
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *startToday = [cal startOfDayForDate:[NSDate date]];
    NSDate *startTarget = [cal startOfDayForDate:target];
    NSDateComponents *comps = [cal components:NSCalendarUnitDay fromDate:startToday toDate:startTarget options:0];
    return comps.day;
}

- (BOOL)isOverdue {
    if (self.collected || [self signDate] == nil) return NO;
    return [self daysUntilSignDate] < 0;
}

@end

static NSString *CTFormatTr(double val) {
    double rounded = round(val * 100.0) / 100.0;
    if (fabs(rounded - floor(rounded)) < 0.005) {
        return [NSString stringWithFormat:@"%.0f tr", rounded];
    }
    double oneDec = round(rounded * 10.0) / 10.0;
    NSString *str = (fabs(rounded - oneDec) < 0.005)
        ? [NSString stringWithFormat:@"%.1f tr", oneDec]
        : [NSString stringWithFormat:@"%.2f tr", rounded];
    return [str stringByReplacingOccurrencesOfString:@"." withString:@","];
}

static NSString *CTShortDate(NSString *ddMMyyyy) {
    if (ddMMyyyy.length < 5) return ddMMyyyy ?: @"";
    return [ddMMyyyy substringToIndex:5];
}

@interface CTDataStore ()
@property (nonatomic, strong) NSMutableArray<CTDeal *> *deals;
@property (nonatomic, assign) BOOL showFloatingButton;
@property (nonatomic, assign) BOOL isSampleData;
+ (instancetype)shared;
- (void)save;
- (void)reload;
- (void)clearAllDealsAndMarkReal;
- (NSString *)exportJSONString;
- (BOOL)importJSONString:(NSString *)jsonStr error:(NSString **)outErr;
@end

@implementation CTDataStore

+ (instancetype)shared {
    static CTDataStore *store;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        store = [[CTDataStore alloc] init];
        [store loadSettings];
        [store reload];
    });
    return store;
}

- (void)loadSettings {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kCTPrefsPath];
    if (prefs) {
        self.showFloatingButton = (prefs[@"showFloatingButton"] != nil) ? [prefs[@"showFloatingButton"] boolValue] : YES;
        self.isSampleData = [prefs[@"isSampleData"] boolValue];
    } else {
        self.showFloatingButton = YES;
        self.isSampleData = YES;
        [self saveSettings];
    }
}

- (void)saveSettings {
    NSString *dir = [kCTPrefsPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSDictionary *prefs = @{
        @"showFloatingButton": @(self.showFloatingButton),
        @"isSampleData": @(self.isSampleData)
    };
    [prefs writeToFile:kCTPrefsPath atomically:YES];
}

- (NSArray<CTDeal *> *)sampleDeals {
    NSArray<NSDictionary *> *raw = @[
        @{@"title": @"Phòng trọ Hà Cầu 2T", @"depositDateStr": @"11/11/2026", @"noDeposit": @NO, @"dealPrice": @9.0, @"grossCommission": @9.0, @"sharePercent": @100.0, @"partnerNote": @"", @"collected": @NO, @"signDateStr": @"16/11/2026"},
        @{@"title": @"Căn hộ 2PN Văn Khê full đồ", @"depositDateStr": @"03/12/2026", @"noDeposit": @NO, @"dealPrice": @9.0, @"grossCommission": @9.0, @"sharePercent": @100.0, @"partnerNote": @"", @"collected": @NO, @"signDateStr": @"07/12/2026"},
        @{@"title": @"Nhà Yên Bình Văn Quán 5T", @"depositDateStr": @"06/12/2026", @"noDeposit": @NO, @"dealPrice": @18.0, @"grossCommission": @18.0, @"sharePercent": @100.0, @"partnerNote": @"", @"collected": @NO, @"signDateStr": @"10/12/2026"},
        @{@"title": @"MP Nguyễn Sơn Hà 4T - 65m²", @"depositDateStr": @"09/12/2026", @"noDeposit": @NO, @"dealPrice": @22.0, @"grossCommission": @22.0, @"sharePercent": @50.0, @"partnerNote": @"Chia 50% nguồn", @"collected": @NO, @"signDateStr": @"12/12/2026"},
        @{@"title": @"MBKD Mỗ Lao làm spa", @"depositDateStr": @"", @"noDeposit": @YES, @"dealPrice": @28.0, @"grossCommission": @28.0, @"sharePercent": @100.0, @"partnerNote": @"", @"collected": @NO, @"signDateStr": @"15/12/2026"},
        @{@"title": @"MBKD Mỗ Lao 5T", @"depositDateStr": @"15/07/2026", @"noDeposit": @NO, @"dealPrice": @13.0, @"grossCommission": @13.0, @"sharePercent": @50.0, @"partnerNote": @"Chia 50%", @"collected": @YES, @"signDateStr": @"20/07/2026"},
        @{@"title": @"MBKD Mỗ Lao 2T", @"depositDateStr": @"14/08/2026", @"noDeposit": @NO, @"dealPrice": @9.0, @"grossCommission": @9.0, @"sharePercent": @100.0, @"partnerNote": @"", @"collected": @YES, @"signDateStr": @"19/08/2026"},
        @{@"title": @"Căn hộ 3PN Dương Nội", @"depositDateStr": @"02/12/2026", @"noDeposit": @NO, @"dealPrice": @16.2, @"grossCommission": @16.2, @"sharePercent": @50.0, @"partnerNote": @"Chia 50%", @"collected": @YES, @"signDateStr": @"05/12/2026"}
    ];
    NSMutableArray *arr = [NSMutableArray array];
    for (NSDictionary *d in raw) {
        [arr addObject:[CTDeal fromDictionary:d]];
    }
    return arr;
}

- (void)reload {
    self.deals = [NSMutableArray array];
    NSData *data = [NSData dataWithContentsOfFile:kCTDataPath];
    if (!data) data = [NSData dataWithContentsOfFile:kCTBackupPath];

    if (data) {
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([json isKindOfClass:[NSArray class]]) {
            for (NSDictionary *item in json) {
                if ([item isKindOfClass:[NSDictionary class]]) {
                    [self.deals addObject:[CTDeal fromDictionary:item]];
                }
            }
            return;
        }
    }
    self.deals = [[self sampleDeals] mutableCopy];
    self.isSampleData = YES;
    [self saveSettings];
    [self save];
}

- (void)save {
    NSString *dir = [kCTDataPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableArray *raw = [NSMutableArray arrayWithCapacity:self.deals.count];
    for (CTDeal *d in self.deals) {
        [raw addObject:[d toDictionary]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:raw options:NSJSONWritingPrettyPrinted error:nil];
    if (data) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:kCTDataPath]) {
            [[NSFileManager defaultManager] copyItemAtPath:kCTDataPath toPath:kCTBackupPath error:nil];
        }
        [data writeToFile:kCTDataPath atomically:YES];
    }
}

- (void)clearAllDealsAndMarkReal {
    [self.deals removeAllObjects];
    self.isSampleData = NO;
    [self saveSettings];
    [self save];
}

- (NSString *)exportJSONString {
    NSMutableArray *raw = [NSMutableArray arrayWithCapacity:self.deals.count];
    for (CTDeal *d in self.deals) {
        [raw addObject:[d toDictionary]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:raw options:NSJSONWritingPrettyPrinted error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"[]";
}

- (BOOL)importJSONString:(NSString *)jsonStr error:(NSString **)outErr {
    NSData *data = [jsonStr dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        if (outErr) *outErr = @"Chuỗi dữ liệu không hợp lệ.";
        return NO;
    }
    NSError *err = nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (err || ![parsed isKindOfClass:[NSArray class]]) {
        if (outErr) *outErr = @"Không đúng định dạng JSON mảng căn chốt.";
        return NO;
    }
    NSMutableArray<CTDeal *> *imported = [NSMutableArray array];
    for (id obj in parsed) {
        if ([obj isKindOfClass:[NSDictionary class]]) {
            [imported addObject:[CTDeal fromDictionary:obj]];
        }
    }
    self.deals = imported;
    self.isSampleData = NO;
    [self saveSettings];
    [self save];
    return YES;
}

@end

// Do rong cac cot bang chot
static const CGFloat CTColCheck = 32.0;
static const CGFloat CTColPrice = 46.0;
static const CGFloat CTColComm  = 58.0;
static const CGFloat CTColDate  = 84.0;

static UIView *CTMakeColumnLine(UIView *parent) {
    UIView *line = [[UIView alloc] init];
    line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [parent addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
        [line.topAnchor constraintEqualToAnchor:parent.topAnchor],
        [line.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor],
        [line.widthAnchor constraintEqualToConstant:0.5]
    ]];
    return line;
}

static UIView *CTMakeColumnHeader(void) {
    UIView *h = [[UIView alloc] init];
    h.backgroundColor = [UIColor colorWithRed:0.133 green:0.157 blue:0.145 alpha:1.0];
    UIView *v1 = CTMakeColumnLine(h), *v2 = CTMakeColumnLine(h), *v3 = CTMakeColumnLine(h), *v4 = CTMakeColumnLine(h);
    UIView *bottom = [[UIView alloc] init];
    bottom.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    bottom.translatesAutoresizingMaskIntoConstraints = NO;
    [h addSubview:bottom];
    NSArray *titles = @[@"✓", @"CĂN · CỌC", @"TỔNG", @"NHẬN", @"HẠN KÝ"];
    NSMutableArray *labels = [NSMutableArray array];
    for (NSString *t in titles) {
        UILabel *l = [[UILabel alloc] init];
        l.text = t;
        l.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightBold];
        l.textColor = [UIColor colorWithWhite:0.66 alpha:1.0];
        l.adjustsFontSizeToFitWidth = YES;
        l.minimumScaleFactor = 0.8;
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [h addSubview:l];
        [labels addObject:l];
    }
    UILabel *lc = labels[0], *ln = labels[1], *lp = labels[2], *lm = labels[3], *ld = labels[4];
    lc.textAlignment = NSTextAlignmentCenter;
    lp.textAlignment = NSTextAlignmentRight;
    lm.textAlignment = NSTextAlignmentRight;
    ld.textAlignment = NSTextAlignmentCenter;
    [NSLayoutConstraint activateConstraints:@[
        [v1.leadingAnchor constraintEqualToAnchor:h.leadingAnchor constant:CTColCheck],
        [v4.trailingAnchor constraintEqualToAnchor:h.trailingAnchor constant:-CTColDate],
        [v3.trailingAnchor constraintEqualToAnchor:v4.leadingAnchor constant:-CTColComm],
        [v2.trailingAnchor constraintEqualToAnchor:v3.leadingAnchor constant:-CTColPrice],
        [lc.leadingAnchor constraintEqualToAnchor:h.leadingAnchor],
        [lc.trailingAnchor constraintEqualToAnchor:v1.leadingAnchor],
        [ln.leadingAnchor constraintEqualToAnchor:v1.trailingAnchor constant:8],
        [ln.trailingAnchor constraintEqualToAnchor:v2.leadingAnchor constant:-6],
        [lp.leadingAnchor constraintEqualToAnchor:v2.trailingAnchor constant:3],
        [lp.trailingAnchor constraintEqualToAnchor:v3.leadingAnchor constant:-6],
        [lm.leadingAnchor constraintEqualToAnchor:v3.trailingAnchor constant:3],
        [lm.trailingAnchor constraintEqualToAnchor:v4.leadingAnchor constant:-6],
        [ld.leadingAnchor constraintEqualToAnchor:v4.trailingAnchor constant:2],
        [ld.trailingAnchor constraintEqualToAnchor:h.trailingAnchor constant:-2],
        [lc.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
        [ln.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
        [lp.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
        [lm.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
        [ld.centerYAnchor constraintEqualToAnchor:h.centerYAnchor],
        [bottom.leadingAnchor constraintEqualToAnchor:h.leadingAnchor],
        [bottom.trailingAnchor constraintEqualToAnchor:h.trailingAnchor],
        [bottom.bottomAnchor constraintEqualToAnchor:h.bottomAnchor],
        [bottom.heightAnchor constraintEqualToConstant:0.5]
    ]];
    return h;
}

static void CTStyleColumnTable(UITableView *tv) {
    tv.backgroundColor = [UIColor colorWithRed:0.082 green:0.094 blue:0.086 alpha:1.0];
    tv.rowHeight = UITableViewAutomaticDimension;
    tv.estimatedRowHeight = 56;
    tv.sectionHeaderHeight = 30;
    tv.estimatedSectionHeaderHeight = 30;
    if (@available(iOS 15.0, *)) tv.sectionHeaderTopPadding = 0;
    tv.layer.cornerRadius = 12;
    tv.layer.borderWidth = 1;
    tv.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.10].CGColor;
    tv.clipsToBounds = YES;
}

@protocol CTDealCellDelegate <NSObject>
- (void)dealCellDidToggleCollected:(CTDeal *)deal;
- (void)dealCellDidTapEdit:(CTDeal *)deal;
@end

@interface CTDealCell : UITableViewCell
@property (nonatomic, weak) id<CTDealCellDelegate> delegate;
@property (nonatomic, strong) CTDeal *deal;
@property (nonatomic, strong) UIButton *checkButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *priceLabel;
@property (nonatomic, strong) UILabel *commissionLabel;
@property (nonatomic, strong) UILabel *shareSubLabel;
@property (nonatomic, strong) UILabel *signDateLabel;
@property (nonatomic, strong) UILabel *statusBadgeLabel;
- (void)configureWithDeal:(CTDeal *)deal;
@end

@implementation CTDealCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;

    self.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.085 alpha:1.0];
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    UIView *sep = [[UIView alloc] init];
    sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
    sep.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:sep];

    // Duong ke doc giua cac cot
    UIView *v1 = CTMakeColumnLine(self.contentView);
    UIView *v2 = CTMakeColumnLine(self.contentView);
    UIView *v3 = CTMakeColumnLine(self.contentView);
    UIView *v4 = CTMakeColumnLine(self.contentView);

    self.checkButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.checkButton.layer.cornerRadius = 5;
    self.checkButton.layer.borderWidth = 2;
    self.checkButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkButton addTarget:self action:@selector(onCheckTap) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.checkButton];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightBold];
    self.titleLabel.numberOfLines = 2;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.titleLabel];

    self.subLabel = [[UILabel alloc] init];
    self.subLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    self.subLabel.numberOfLines = 2;
    self.subLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subLabel];

    self.priceLabel = [[UILabel alloc] init];
    self.priceLabel.textColor = [UIColor colorWithWhite:0.80 alpha:1.0];
    self.priceLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    self.priceLabel.textAlignment = NSTextAlignmentRight;
    self.priceLabel.adjustsFontSizeToFitWidth = YES;
    self.priceLabel.minimumScaleFactor = 0.7;
    self.priceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.priceLabel];

    self.commissionLabel = [[UILabel alloc] init];
    self.commissionLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightHeavy];
    self.commissionLabel.textAlignment = NSTextAlignmentRight;
    self.commissionLabel.adjustsFontSizeToFitWidth = YES;
    self.commissionLabel.minimumScaleFactor = 0.7;

    self.shareSubLabel = [[UILabel alloc] init];
    self.shareSubLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    self.shareSubLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    self.shareSubLabel.textAlignment = NSTextAlignmentRight;

    UIStackView *commStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.commissionLabel, self.shareSubLabel]];
    commStack.axis = UILayoutConstraintAxisVertical;
    commStack.alignment = UIStackViewAlignmentFill;
    commStack.spacing = 1;
    commStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:commStack];

    self.signDateLabel = [[UILabel alloc] init];
    self.signDateLabel.textColor = [UIColor whiteColor];
    self.signDateLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    self.signDateLabel.textAlignment = NSTextAlignmentCenter;

    self.statusBadgeLabel = [[UILabel alloc] init];
    self.statusBadgeLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
    self.statusBadgeLabel.textAlignment = NSTextAlignmentCenter;
    self.statusBadgeLabel.adjustsFontSizeToFitWidth = YES;
    self.statusBadgeLabel.minimumScaleFactor = 0.75;
    self.statusBadgeLabel.layer.cornerRadius = 5;
    self.statusBadgeLabel.layer.masksToBounds = YES;

    UIStackView *dateStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.signDateLabel, self.statusBadgeLabel]];
    dateStack.axis = UILayoutConstraintAxisVertical;
    dateStack.alignment = UIStackViewAlignmentCenter;
    dateStack.spacing = 3;
    dateStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:dateStack];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    [self.contentView addGestureRecognizer:lp];

    UIView *cv = self.contentView;
    NSLayoutConstraint *minH = [cv.heightAnchor constraintGreaterThanOrEqualToConstant:52];
    minH.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        minH,
        [v1.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor constant:CTColCheck],
        [v4.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-CTColDate],
        [v3.trailingAnchor constraintEqualToAnchor:v4.leadingAnchor constant:-CTColComm],
        [v2.trailingAnchor constraintEqualToAnchor:v3.leadingAnchor constant:-CTColPrice],

        [self.checkButton.centerXAnchor constraintEqualToAnchor:cv.leadingAnchor constant:CTColCheck / 2.0],
        [self.checkButton.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],
        [self.checkButton.widthAnchor constraintEqualToConstant:20],
        [self.checkButton.heightAnchor constraintEqualToConstant:20],

        [self.titleLabel.leadingAnchor constraintEqualToAnchor:v1.trailingAnchor constant:8],
        [self.titleLabel.trailingAnchor constraintEqualToAnchor:v2.leadingAnchor constant:-6],
        [self.titleLabel.topAnchor constraintEqualToAnchor:cv.topAnchor constant:8],
        [self.subLabel.leadingAnchor constraintEqualToAnchor:self.titleLabel.leadingAnchor],
        [self.subLabel.trailingAnchor constraintEqualToAnchor:self.titleLabel.trailingAnchor],
        [self.subLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:2],
        [self.subLabel.bottomAnchor constraintLessThanOrEqualToAnchor:cv.bottomAnchor constant:-8],

        [self.priceLabel.leadingAnchor constraintEqualToAnchor:v2.trailingAnchor constant:3],
        [self.priceLabel.trailingAnchor constraintEqualToAnchor:v3.leadingAnchor constant:-6],
        [self.priceLabel.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],

        [commStack.leadingAnchor constraintEqualToAnchor:v3.trailingAnchor constant:3],
        [commStack.trailingAnchor constraintEqualToAnchor:v4.leadingAnchor constant:-6],
        [commStack.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],

        [dateStack.leadingAnchor constraintEqualToAnchor:v4.trailingAnchor constant:4],
        [dateStack.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor constant:-4],
        [dateStack.centerYAnchor constraintEqualToAnchor:cv.centerYAnchor],
        [dateStack.topAnchor constraintGreaterThanOrEqualToAnchor:cv.topAnchor constant:6],
        [dateStack.bottomAnchor constraintLessThanOrEqualToAnchor:cv.bottomAnchor constant:-6],
        [self.statusBadgeLabel.widthAnchor constraintEqualToConstant:CTColDate - 10],
        [self.statusBadgeLabel.heightAnchor constraintEqualToConstant:17],

        [sep.leadingAnchor constraintEqualToAnchor:cv.leadingAnchor],
        [sep.trailingAnchor constraintEqualToAnchor:cv.trailingAnchor],
        [sep.bottomAnchor constraintEqualToAnchor:cv.bottomAnchor],
        [sep.heightAnchor constraintEqualToConstant:0.5]
    ]];

    return self;
}

- (void)onCheckTap {
    [self.delegate dealCellDidToggleCollected:self.deal];
}

- (void)onLongPress:(UILongPressGestureRecognizer *)ges {
    if (ges.state == UIGestureRecognizerStateBegan) {
        [self.delegate dealCellDidTapEdit:self.deal];
    }
}

- (void)configureWithDeal:(CTDeal *)deal {
    self.deal = deal;
    self.titleLabel.text = deal.title;
    self.priceLabel.text = CTFormatTr(deal.dealPrice);
    self.commissionLabel.text = CTFormatTr([deal netCommission]);
    self.commissionLabel.textColor = deal.collected
        ? [UIColor colorWithRed:0.18 green:0.83 blue:0.52 alpha:1.0]
        : [UIColor colorWithRed:0.96 green:0.56 blue:0.25 alpha:1.0];

    if (deal.netAmount > 0) {
        self.shareSubLabel.text = @"tự điền";
        self.shareSubLabel.hidden = NO;
    } else if (deal.sharePercent > 0 && fabs(deal.sharePercent - 100.0) > 0.1) {
        self.shareSubLabel.text = [NSString stringWithFormat:@"%.0f%%", deal.sharePercent];
        self.shareSubLabel.hidden = NO;
    } else {
        self.shareSubLabel.text = @"";
        self.shareSubLabel.hidden = YES;
    }

    NSMutableArray *subParts = [NSMutableArray array];
    if (deal.noDeposit || deal.depositDateStr.length == 0) {
        [subParts addObject:@"Chưa cọc"];
        self.subLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    } else {
        [subParts addObject:[NSString stringWithFormat:@"Cọc %@", CTShortDate(deal.depositDateStr)]];
        self.subLabel.textColor = [UIColor colorWithRed:0.95 green:0.75 blue:0.25 alpha:1.0];
    }
    if (deal.partnerNote.length > 0) {
        [subParts addObject:deal.partnerNote];
    }
    self.subLabel.text = [subParts componentsJoinedByString:@" · "];

    self.signDateLabel.text = CTShortDate(deal.signDateStr);

    if (deal.collected) {
        self.checkButton.backgroundColor = [UIColor colorWithRed:0.12 green:0.65 blue:0.40 alpha:1.0];
        self.checkButton.layer.borderColor = [UIColor colorWithRed:0.12 green:0.65 blue:0.40 alpha:1.0].CGColor;
        [self.checkButton setTitle:@"✓" forState:UIControlStateNormal];
        [self.checkButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        self.checkButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];

        self.statusBadgeLabel.text = @"Đã lấy";
        self.statusBadgeLabel.textColor = [UIColor colorWithRed:0.20 green:0.85 blue:0.55 alpha:1.0];
        self.statusBadgeLabel.backgroundColor = [UIColor colorWithRed:0.08 green:0.28 blue:0.18 alpha:0.9];
    } else {
        self.checkButton.backgroundColor = [UIColor clearColor];
        self.checkButton.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:1.0].CGColor;
        [self.checkButton setTitle:@"" forState:UIControlStateNormal];

        NSInteger days = [deal daysUntilSignDate];
        if ([deal signDate] == nil) {
            self.statusBadgeLabel.text = @"Chưa hẹn";
            self.statusBadgeLabel.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
            self.statusBadgeLabel.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.7];
        } else if (days < 0) {
            self.statusBadgeLabel.text = [NSString stringWithFormat:@"Quá %ld ngày", (long)(-days)];
            self.statusBadgeLabel.textColor = [UIColor colorWithRed:1.0 green:0.42 blue:0.45 alpha:1.0];
            self.statusBadgeLabel.backgroundColor = [UIColor colorWithRed:0.36 green:0.10 blue:0.14 alpha:0.9];
        } else if (days == 0) {
            self.statusBadgeLabel.text = @"Hôm nay";
            self.statusBadgeLabel.textColor = [UIColor colorWithRed:0.98 green:0.72 blue:0.24 alpha:1.0];
            self.statusBadgeLabel.backgroundColor = [UIColor colorWithRed:0.34 green:0.22 blue:0.06 alpha:0.9];
        } else {
            self.statusBadgeLabel.text = [NSString stringWithFormat:@"Còn %ld ngày", (long)days];
            self.statusBadgeLabel.textColor = [UIColor colorWithRed:0.35 green:0.72 blue:1.0 alpha:1.0];
            self.statusBadgeLabel.backgroundColor = [UIColor colorWithRed:0.10 green:0.20 blue:0.35 alpha:0.9];
        }
    }
}

@end

@interface CTDailyChartView : UIView
@property (nonatomic, strong) NSArray<NSDictionary *> *dayItems;
@property (nonatomic, assign) NSInteger selectedDay;
@property (nonatomic, copy) void (^onSelectDay)(NSInteger day);
@end

@implementation CTDailyChartView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = [UIColor colorWithRed:0.11 green:0.125 blue:0.12 alpha:1.0];
    self.layer.cornerRadius = 12;
    self.selectedDay = -1;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    [self addGestureRecognizer:tap];
    return self;
}

- (void)setDayItems:(NSArray<NSDictionary *> *)dayItems {
    _dayItems = dayItems;
    [self setNeedsDisplay];
}

- (void)handleTap:(UITapGestureRecognizer *)tap {
    CGPoint pt = [tap locationInView:self];
    CGFloat leftPad = 12, rightPad = 12;
    CGFloat chartW = self.bounds.size.width - leftPad - rightPad;
    NSInteger count = MAX((NSInteger)self.dayItems.count, 1);
    CGFloat slotW = chartW / count;
    NSInteger idx = (NSInteger)floor((pt.x - leftPad) / slotW);
    if (idx >= 0 && idx < (NSInteger)self.dayItems.count) {
        NSInteger day = [self.dayItems[idx][@"day"] integerValue];
        self.selectedDay = (self.selectedDay == day) ? -1 : day;
        [self setNeedsDisplay];
        if (self.onSelectDay) self.onSelectDay(self.selectedDay);
    }
}

- (void)drawRect:(CGRect)rect {
    [super drawRect:rect];
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || self.dayItems.count == 0) return;

    double maxVal = 1.0;
    for (NSDictionary *item in self.dayItems) {
        maxVal = MAX(maxVal, [item[@"collected"] doubleValue] + [item[@"pending"] doubleValue]);
    }

    CGFloat topY = 14, bottomY = rect.size.height - 22;
    CGFloat plotH = MAX(bottomY - topY, 20.0);
    CGFloat leftPad = 12, rightPad = 12;
    CGFloat plotW = rect.size.width - leftPad - rightPad;
    NSInteger count = self.dayItems.count;
    CGFloat slotW = plotW / count;
    CGFloat barW = MAX(slotW * 0.45, 3.0);

    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.08].CGColor);
    CGContextSetLineWidth(ctx, 1.0);
    for (int i = 0; i <= 2; i++) {
        CGFloat y = topY + (plotH * i / 2.0);
        CGContextMoveToPoint(ctx, leftPad, y);
        CGContextAddLineToPoint(ctx, rect.size.width - rightPad, y);
    }
    CGContextStrokePath(ctx);

    UIColor *greenCol = [UIColor colorWithRed:0.15 green:0.78 blue:0.48 alpha:1.0];
    UIColor *roseCol  = [UIColor colorWithRed:0.88 green:0.42 blue:0.45 alpha:1.0];

    for (NSInteger i = 0; i < count; i++) {
        NSDictionary *item = self.dayItems[i];
        NSInteger day = [item[@"day"] integerValue];
        double colVal = [item[@"collected"] doubleValue];
        double penVal = [item[@"pending"] doubleValue];
        CGFloat centerX = leftPad + slotW * (i + 0.5);
        CGFloat x = centerX - barW * 0.5;

        if (self.selectedDay == day) {
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.09].CGColor);
            CGContextFillRect(ctx, CGRectMake(leftPad + slotW * i, topY - 4, slotW, plotH + 22));
        }

        CGFloat currentBottom = bottomY;
        if (colVal > 0) {
            CGFloat h = MAX((CGFloat)(colVal / maxVal) * plotH, 3.0);
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, currentBottom - h, barW, h) cornerRadius:2.5];
            [greenCol setFill];
            [p fill];
            currentBottom -= h;
        }
        if (penVal > 0) {
            CGFloat h = MAX((CGFloat)(penVal / maxVal) * plotH, 3.0);
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, currentBottom - h, barW, h) cornerRadius:2.5];
            [roseCol setFill];
            [p fill];
        }

        if (day == 1 || day % 5 == 1 || day == count) {
            NSString *lbl = [NSString stringWithFormat:@"%ld", (long)day];
            NSDictionary *attrs = @{
                NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightMedium],
                NSForegroundColorAttributeName: [UIColor colorWithWhite:0.55 alpha:1.0]
            };
            CGSize s = [lbl sizeWithAttributes:attrs];
            [lbl drawAtPoint:CGPointMake(centerX - s.width * 0.5, bottomY + 5) withAttributes:attrs];
        }
    }
}

@end

// ===== Trang nhap/sua can chot (Mau A) =====
@interface CTDealEditorViewController : UIViewController <UITextFieldDelegate>
@property (nonatomic, strong) CTDeal *existing;
@property (nonatomic, copy) void (^onDone)(void);
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UITextField *titleField, *priceField, *grossField, *valueField, *noteField;
@property (nonatomic, strong) UILabel *valueUnitLabel, *previewLabel;
@property (nonatomic, strong) UIButton *modePctBtn, *modeAmtBtn;
@property (nonatomic, strong) NSArray<UIButton *> *chipButtons;
@property (nonatomic, strong) UIView *chipRow;
@property (nonatomic, strong) UISwitch *depositSwitch, *signSwitch;
@property (nonatomic, strong) UIDatePicker *depositPicker, *signPicker;
@property (nonatomic, strong) UIView *depositRow, *signRow;
@property (nonatomic, assign) BOOL amountMode;
@end

static UIColor *CTEdBg(void)    { return [UIColor colorWithRed:0.059 green:0.067 blue:0.059 alpha:1.0]; }
static UIColor *CTEdGroup(void) { return [UIColor colorWithRed:0.110 green:0.125 blue:0.118 alpha:1.0]; }
static UIColor *CTEdGreen(void) { return [UIColor colorWithRed:0.18 green:0.83 blue:0.52 alpha:1.0]; }
static UIColor *CTEdGold(void)  { return [UIColor colorWithRed:0.96 green:0.78 blue:0.28 alpha:1.0]; }
static UIColor *CTEdLabel(void) { return [UIColor colorWithRed:0.85 green:0.87 blue:0.85 alpha:1.0]; }

static double CTParseNumber(NSString *s) {
    NSString *t = [[s ?: @"" stringByReplacingOccurrencesOfString:@"," withString:@"."]
                   stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [t doubleValue];
}

@implementation CTDealEditorViewController

- (UILabel *)sectionHeader:(NSString *)text {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    l.textColor = [UIColor colorWithWhite:0.56 alpha:1.0];
    return l;
}

- (UIStackView *)groupWithRows:(NSArray<UIView *> *)rows {
    UIStackView *g = [[UIStackView alloc] init];
    g.axis = UILayoutConstraintAxisVertical;
    g.backgroundColor = CTEdGroup();
    g.layer.cornerRadius = 12;
    g.clipsToBounds = YES;
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (i > 0) {
            UIView *line = [[UIView alloc] init];
            line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
            [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
            [g addArrangedSubview:line];
        }
        [g addArrangedSubview:rows[i]];
    }
    return g;
}

- (UIView *)rowWithLabel:(NSString *)label right:(UIView *)right unit:(NSString *)unit height:(CGFloat)h {
    UIView *row = [[UIView alloc] init];
    [row.heightAnchor constraintEqualToConstant:h].active = YES;
    UILabel *l = [[UILabel alloc] init];
    l.text = label;
    l.font = [UIFont systemFontOfSize:15];
    l.textColor = CTEdLabel();
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [l setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addSubview:l];
    right.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:right];
    NSMutableArray *cs = [@[
        [l.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [l.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [right.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [right.leadingAnchor constraintGreaterThanOrEqualToAnchor:l.trailingAnchor constant:10]
    ] mutableCopy];
    if (unit) {
        UILabel *u = [[UILabel alloc] init];
        u.text = unit;
        u.font = [UIFont systemFontOfSize:14];
        u.textColor = [UIColor colorWithWhite:0.56 alpha:1.0];
        u.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:u];
        [cs addObjectsFromArray:@[
            [u.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
            [u.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [right.trailingAnchor constraintEqualToAnchor:u.leadingAnchor constant:-6]
        ]];
    } else {
        [cs addObject:[right.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14]];
    }
    [NSLayoutConstraint activateConstraints:cs];
    return row;
}

- (UITextField *)numberField:(NSString *)text color:(UIColor *)color bold:(BOOL)bold {
    UITextField *tf = [[UITextField alloc] init];
    tf.text = text;
    tf.textColor = color;
    tf.font = bold ? [UIFont systemFontOfSize:16 weight:UIFontWeightBold] : [UIFont systemFontOfSize:16];
    tf.textAlignment = NSTextAlignmentRight;
    tf.keyboardType = UIKeyboardTypeDecimalPad;
    tf.placeholder = @"0";
    tf.delegate = self;
    [tf addTarget:self action:@selector(updatePreview) forControlEvents:UIControlEventEditingChanged];
    [tf.widthAnchor constraintEqualToConstant:110].active = YES;
    return tf;
}

- (UIDatePicker *)makePicker:(NSDate *)date {
    UIDatePicker *p = [[UIDatePicker alloc] init];
    p.datePickerMode = UIDatePickerModeDate;
    if (@available(iOS 14.0, *)) p.preferredDatePickerStyle = UIDatePickerStyleCompact;
    p.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    p.date = date ?: [NSDate date];
    p.tintColor = CTEdGold();
    return p;
}

- (UIView *)switchRow:(NSString *)label sw:(UISwitch *)sw {
    sw.onTintColor = CTEdGreen();
    [sw addTarget:self action:@selector(onSwitchChanged) forControlEvents:UIControlEventValueChanged];
    return [self rowWithLabel:label right:sw unit:nil height:48];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = CTEdBg();
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    CTDeal *d = self.existing;

    // Thanh tren: Huy / tieu de / Luu
    UIView *bar = [[UIView alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:@"Huỷ" forState:UIControlStateNormal];
    [cancel setTitleColor:[UIColor colorWithWhite:0.66 alpha:1.0] forState:UIControlStateNormal];
    cancel.titleLabel.font = [UIFont systemFontOfSize:16];
    [cancel addTarget:self action:@selector(onCancel) forControlEvents:UIControlEventTouchUpInside];
    UIButton *save = [UIButton buttonWithType:UIButtonTypeSystem];
    [save setTitle:@"Lưu" forState:UIControlStateNormal];
    [save setTitleColor:CTEdGreen() forState:UIControlStateNormal];
    save.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    [save addTarget:self action:@selector(onSave) forControlEvents:UIControlEventTouchUpInside];
    UILabel *title = [[UILabel alloc] init];
    title.text = d ? @"Sửa căn chốt" : @"Thêm căn chốt";
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    title.textColor = [UIColor whiteColor];
    for (UIView *v in @[cancel, save, title]) { v.translatesAutoresizingMaskIntoConstraints = NO; [bar addSubview:v]; }

    self.scroll = [[UIScrollView alloc] init];
    self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 6;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:stack];

    // --- THONG TIN CAN ---
    self.titleField = [[UITextField alloc] init];
    self.titleField.text = d.title ?: @"";
    self.titleField.placeholder = @"Tên căn (VD: Căn hộ 2PN Văn Khê)";
    self.titleField.textColor = [UIColor whiteColor];
    self.titleField.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.titleField.returnKeyType = UIReturnKeyDone;
    self.titleField.delegate = self;
    self.titleField.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *titleRow = [[UIView alloc] init];
    [titleRow.heightAnchor constraintEqualToConstant:48].active = YES;
    [titleRow addSubview:self.titleField];
    [NSLayoutConstraint activateConstraints:@[
        [self.titleField.leadingAnchor constraintEqualToAnchor:titleRow.leadingAnchor constant:14],
        [self.titleField.trailingAnchor constraintEqualToAnchor:titleRow.trailingAnchor constant:-14],
        [self.titleField.topAnchor constraintEqualToAnchor:titleRow.topAnchor],
        [self.titleField.bottomAnchor constraintEqualToAnchor:titleRow.bottomAnchor]
    ]];
    self.priceField = [self numberField:(d ? [NSString stringWithFormat:@"%g", d.dealPrice] : @"") color:[UIColor whiteColor] bold:NO];
    self.grossField = [self numberField:(d ? [NSString stringWithFormat:@"%g", d.grossCommission] : @"") color:CTEdGold() bold:YES];
    [stack addArrangedSubview:[self sectionHeader:@"  THÔNG TIN CĂN"]];
    [stack addArrangedSubview:[self groupWithRows:@[
        titleRow,
        [self rowWithLabel:@"Giá chốt" right:self.priceField unit:@"tr" height:48],
        [self rowWithLabel:@"Hoa hồng tổng" right:self.grossField unit:@"tr" height:48]
    ]]];
    [stack setCustomSpacing:18 afterView:stack.arrangedSubviews.lastObject];

    // --- THUC NHAN ---
    UIView *modeBox = [[UIView alloc] init];
    UIView *seg = [[UIView alloc] init];
    seg.backgroundColor = CTEdBg();
    seg.layer.cornerRadius = 9;
    seg.translatesAutoresizingMaskIntoConstraints = NO;
    [modeBox addSubview:seg];
    self.modePctBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.modePctBtn setTitle:@"Theo %" forState:UIControlStateNormal];
    self.modeAmtBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.modeAmtBtn setTitle:@"Số tiền tự điền" forState:UIControlStateNormal];
    UIStackView *segStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.modePctBtn, self.modeAmtBtn]];
    segStack.distribution = UIStackViewDistributionFillEqually;
    segStack.spacing = 4;
    segStack.translatesAutoresizingMaskIntoConstraints = NO;
    [seg addSubview:segStack];
    for (UIButton *b in @[self.modePctBtn, self.modeAmtBtn]) {
        b.layer.cornerRadius = 7;
        b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
        [b addTarget:self action:@selector(onModeTap:) forControlEvents:UIControlEventTouchUpInside];
    }

    NSMutableArray *chips = [NSMutableArray array];
    for (NSNumber *p in @[@100, @70, @50, @30]) {
        UIButton *c = [UIButton buttonWithType:UIButtonTypeSystem];
        c.tag = p.integerValue;
        [c setTitle:[NSString stringWithFormat:@"%@%%", p] forState:UIControlStateNormal];
        c.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        c.layer.cornerRadius = 8;
        c.layer.borderWidth = 1;
        [c addTarget:self action:@selector(onChipTap:) forControlEvents:UIControlEventTouchUpInside];
        [chips addObject:c];
    }
    self.chipButtons = chips;
    UIStackView *chipStack = [[UIStackView alloc] initWithArrangedSubviews:chips];
    chipStack.distribution = UIStackViewDistributionFillEqually;
    chipStack.spacing = 6;
    chipStack.translatesAutoresizingMaskIntoConstraints = NO;
    [modeBox addSubview:chipStack];
    self.chipRow = chipStack;
    [NSLayoutConstraint activateConstraints:@[
        [seg.topAnchor constraintEqualToAnchor:modeBox.topAnchor constant:10],
        [seg.leadingAnchor constraintEqualToAnchor:modeBox.leadingAnchor constant:14],
        [seg.trailingAnchor constraintEqualToAnchor:modeBox.trailingAnchor constant:-14],
        [seg.heightAnchor constraintEqualToConstant:38],
        [segStack.topAnchor constraintEqualToAnchor:seg.topAnchor constant:3],
        [segStack.bottomAnchor constraintEqualToAnchor:seg.bottomAnchor constant:-3],
        [segStack.leadingAnchor constraintEqualToAnchor:seg.leadingAnchor constant:3],
        [segStack.trailingAnchor constraintEqualToAnchor:seg.trailingAnchor constant:-3],
        [chipStack.topAnchor constraintEqualToAnchor:seg.bottomAnchor constant:10],
        [chipStack.leadingAnchor constraintEqualToAnchor:seg.leadingAnchor],
        [chipStack.trailingAnchor constraintEqualToAnchor:seg.trailingAnchor],
        [chipStack.heightAnchor constraintEqualToConstant:32],
        [chipStack.bottomAnchor constraintEqualToAnchor:modeBox.bottomAnchor constant:-10]
    ]];

    self.amountMode = (d && d.netAmount > 0);
    NSString *valText = @"100";
    if (d && d.netAmount > 0) valText = [NSString stringWithFormat:@"%g", d.netAmount];
    else if (d) valText = [NSString stringWithFormat:@"%g", d.sharePercent > 0 ? d.sharePercent : 100.0];
    self.valueField = [self numberField:valText color:[UIColor whiteColor] bold:YES];
    UIView *valueRow = [self rowWithLabel:@"Giá trị" right:self.valueField unit:@"%" height:48];
    for (UIView *v in valueRow.subviews) {
        if ([v isKindOfClass:[UILabel class]] && [((UILabel *)v).text isEqualToString:@"%"]) {
            self.valueUnitLabel = (UILabel *)v;
            [self.valueUnitLabel.widthAnchor constraintEqualToConstant:20].active = YES;
        }
    }

    self.previewLabel = [[UILabel alloc] init];
    self.previewLabel.font = [UIFont systemFontOfSize:22 weight:UIFontWeightHeavy];
    self.previewLabel.textColor = CTEdGreen();
    UIView *previewRow = [self rowWithLabel:@"Mình nhận được" right:self.previewLabel unit:nil height:56];

    [stack addArrangedSubview:[self sectionHeader:@"  THỰC NHẬN"]];
    [stack addArrangedSubview:[self groupWithRows:@[modeBox, valueRow, previewRow]]];
    [stack setCustomSpacing:18 afterView:stack.arrangedSubviews.lastObject];

    // --- NGAY ---
    BOOL hasDeposit = d ? !(d.noDeposit || d.depositDateStr.length == 0) : YES;
    NSDate *depDate = d ? CTParseFlexibleDate(d.depositDateStr) : nil;
    NSDate *sgnDate = d ? CTParseFlexibleDate(d.signDateStr) : nil;
    BOOL hasSign = d ? (sgnDate != nil) : YES;
    if (!d) sgnDate = [[NSDate date] dateByAddingTimeInterval:7 * 86400];

    self.depositSwitch = [[UISwitch alloc] init];
    self.depositSwitch.on = hasDeposit;
    self.signSwitch = [[UISwitch alloc] init];
    self.signSwitch.on = hasSign;
    self.depositPicker = [self makePicker:depDate];
    self.signPicker = [self makePicker:sgnDate];
    self.depositRow = [self rowWithLabel:@"Ngày cọc" right:self.depositPicker unit:nil height:48];
    self.signRow = [self rowWithLabel:@"Hạn ký" right:self.signPicker unit:nil height:48];

    [stack addArrangedSubview:[self sectionHeader:@"  NGÀY"]];
    [stack addArrangedSubview:[self groupWithRows:@[
        [self switchRow:@"Đã cọc" sw:self.depositSwitch], self.depositRow,
        [self switchRow:@"Đã hẹn ngày ký" sw:self.signSwitch], self.signRow
    ]]];
    [stack setCustomSpacing:18 afterView:stack.arrangedSubviews.lastObject];

    // --- GHI CHU ---
    self.noteField = [[UITextField alloc] init];
    self.noteField.text = d.partnerNote ?: @"";
    self.noteField.placeholder = @"Chia hoa hồng / nguồn khách…";
    self.noteField.textColor = [UIColor whiteColor];
    self.noteField.font = [UIFont systemFontOfSize:15];
    self.noteField.returnKeyType = UIReturnKeyDone;
    self.noteField.delegate = self;
    self.noteField.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *noteRow = [[UIView alloc] init];
    [noteRow.heightAnchor constraintEqualToConstant:48].active = YES;
    [noteRow addSubview:self.noteField];
    [NSLayoutConstraint activateConstraints:@[
        [self.noteField.leadingAnchor constraintEqualToAnchor:noteRow.leadingAnchor constant:14],
        [self.noteField.trailingAnchor constraintEqualToAnchor:noteRow.trailingAnchor constant:-14],
        [self.noteField.topAnchor constraintEqualToAnchor:noteRow.topAnchor],
        [self.noteField.bottomAnchor constraintEqualToAnchor:noteRow.bottomAnchor]
    ]];
    [stack addArrangedSubview:[self sectionHeader:@"  GHI CHÚ"]];
    [stack addArrangedSubview:[self groupWithRows:@[noteRow]]];

    if (d) {
        [stack setCustomSpacing:22 afterView:stack.arrangedSubviews.lastObject];
        UIButton *del = [UIButton buttonWithType:UIButtonTypeSystem];
        [del setTitle:@"Xoá căn này" forState:UIControlStateNormal];
        [del setTitleColor:[UIColor colorWithRed:0.98 green:0.42 blue:0.45 alpha:1.0] forState:UIControlStateNormal];
        del.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        del.backgroundColor = CTEdGroup();
        del.layer.cornerRadius = 12;
        [del.heightAnchor constraintEqualToConstant:48].active = YES;
        [del addTarget:self action:@selector(onDelete) forControlEvents:UIControlEventTouchUpInside];
        [stack addArrangedSubview:del];
    }

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:4],
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [bar.heightAnchor constraintEqualToConstant:44],
        [cancel.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [cancel.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [save.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [save.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [title.centerXAnchor constraintEqualToAnchor:bar.centerXAnchor],
        [title.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],

        [self.scroll.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:4],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:10],
        [stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-40],
        [stack.leadingAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.trailingAnchor constant:-16]
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onKeyboard:)
                                                 name:UIKeyboardWillChangeFrameNotification object:nil];
    [self applyMode];
    [self onSwitchChanged];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onKeyboard:(NSNotification *)n {
    CGRect kb = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:kb fromView:nil];
    CGFloat overlap = MAX(0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(local));
    UIEdgeInsets ins = self.scroll.contentInset;
    ins.bottom = overlap;
    self.scroll.contentInset = ins;
    self.scroll.verticalScrollIndicatorInsets = ins;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (void)onModeTap:(UIButton *)b {
    BOOL toAmount = (b == self.modeAmtBtn);
    if (toAmount == self.amountMode) return;
    double net = [self currentNet];
    self.amountMode = toAmount;
    if (toAmount) {
        self.valueField.text = net > 0 ? [NSString stringWithFormat:@"%g", round(net * 100) / 100] : @"";
    } else {
        double gross = CTParseNumber(self.grossField.text);
        double pct = (gross > 0 && net > 0) ? round(net / gross * 100.0) : 100.0;
        if (pct <= 0 || pct > 100) pct = 100;
        self.valueField.text = [NSString stringWithFormat:@"%g", pct];
    }
    [self applyMode];
}

- (void)onChipTap:(UIButton *)c {
    self.valueField.text = [NSString stringWithFormat:@"%ld", (long)c.tag];
    [self updatePreview];
}

- (void)applyMode {
    UIColor *on = [UIColor colorWithRed:0.18 green:0.21 blue:0.196 alpha:1.0];
    self.modePctBtn.backgroundColor = self.amountMode ? [UIColor clearColor] : on;
    self.modeAmtBtn.backgroundColor = self.amountMode ? on : [UIColor clearColor];
    [self.modePctBtn setTitleColor:self.amountMode ? [UIColor colorWithWhite:0.62 alpha:1.0] : [UIColor whiteColor] forState:UIControlStateNormal];
    [self.modeAmtBtn setTitleColor:self.amountMode ? [UIColor whiteColor] : [UIColor colorWithWhite:0.62 alpha:1.0] forState:UIControlStateNormal];
    self.valueUnitLabel.text = self.amountMode ? @"tr" : @"%";
    self.chipRow.alpha = self.amountMode ? 0.3 : 1.0;
    self.chipRow.userInteractionEnabled = !self.amountMode;
    [self updatePreview];
}

- (double)currentNet {
    double v = CTParseNumber(self.valueField.text);
    if (self.amountMode) return MAX(0, v);
    double pct = (v > 0 && v <= 100) ? v : 100.0;
    return CTParseNumber(self.grossField.text) * pct / 100.0;
}

- (void)updatePreview {
    self.previewLabel.text = CTFormatTr([self currentNet]);
    double v = CTParseNumber(self.valueField.text);
    for (UIButton *c in self.chipButtons) {
        BOOL sel = !self.amountMode && fabs(v - (double)c.tag) < 0.01;
        c.layer.borderColor = sel ? CTEdGreen().CGColor : [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        c.backgroundColor = sel ? [CTEdGreen() colorWithAlphaComponent:0.14] : [UIColor clearColor];
        [c setTitleColor:sel ? CTEdGreen() : CTEdLabel() forState:UIControlStateNormal];
    }
}

- (void)onSwitchChanged {
    self.depositPicker.enabled = self.depositSwitch.on;
    self.depositRow.alpha = self.depositSwitch.on ? 1.0 : 0.35;
    self.signPicker.enabled = self.signSwitch.on;
    self.signRow.alpha = self.signSwitch.on ? 1.0 : 0.35;
}

- (void)onCancel {
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onSave {
    [self.view endEditing:YES];
    CTDeal *target = self.existing;
    if (!target) {
        target = [[CTDeal alloc] init];
        target.dealId = [[NSUUID UUID] UUIDString];
        target.collected = NO;
        [[CTDataStore shared].deals insertObject:target atIndex:0];
    }
    NSString *t = [self.titleField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    target.title = t.length ? t : @"Căn chốt mới";
    target.dealPrice = CTParseNumber(self.priceField.text);
    target.grossCommission = CTParseNumber(self.grossField.text);
    double v = CTParseNumber(self.valueField.text);
    if (self.amountMode) {
        target.netAmount = MAX(0, v);
        target.sharePercent = 100.0;
    } else {
        target.netAmount = 0;
        target.sharePercent = (v > 0 && v <= 100) ? v : 100.0;
    }
    NSDateFormatter *fmt = [CTDeal dateFormatter];
    target.noDeposit = !self.depositSwitch.on;
    target.depositDateStr = self.depositSwitch.on ? [fmt stringFromDate:self.depositPicker.date] : @"";
    target.signDateStr = self.signSwitch.on ? [fmt stringFromDate:self.signPicker.date] : @"";
    target.partnerNote = [self.noteField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";

    [CTDataStore shared].isSampleData = NO;
    [[CTDataStore shared] saveSettings];
    [[CTDataStore shared] save];
    void (^done)(void) = self.onDone;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(); }];
}

- (void)onDelete {
    UIAlertController *c = [UIAlertController alertControllerWithTitle:@"Xoá căn này?"
                                                               message:self.existing.title
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [c addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [c addAction:[UIAlertAction actionWithTitle:@"Xoá" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[CTDataStore shared].deals removeObject:self.existing];
        [[CTDataStore shared] save];
        void (^done)(void) = self.onDone;
        [self dismissViewControllerAnimated:YES completion:^{ if (done) done(); }];
    }]];
    [self presentViewController:c animated:YES completion:nil];
}

@end

@interface CTCommissionViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, CTDealCellDelegate>
@property (nonatomic, strong) UIView *tabRowView;
@property (nonatomic, assign) NSInteger activeTab;
@property (nonatomic, assign) CTFilterType activeFilter;
@property (nonatomic, assign) CTStatsPeriodType statsPeriod;
@property (nonatomic, strong) NSDate *statsAnchorDate;
@property (nonatomic, assign) NSInteger selectedChartDay;
@property (nonatomic, copy) NSString *searchKeyword;

@property (nonatomic, strong) UILabel *subtitleSummaryLabel;
@property (nonatomic, strong) UIView *boardContainer;
@property (nonatomic, strong) UIView *statsContainer;

@property (nonatomic, strong) UILabel *sumTotalValLabel;
@property (nonatomic, strong) UILabel *sumTotalCntLabel;
@property (nonatomic, strong) UILabel *sumColValLabel;
@property (nonatomic, strong) UILabel *sumColCntLabel;
@property (nonatomic, strong) UILabel *sumPenValLabel;
@property (nonatomic, strong) UILabel *sumPenCntLabel;
@property (nonatomic, strong) UIProgressView *progressBar;
@property (nonatomic, strong) UIScrollView *filterScrollView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *dealsTableView;
@property (nonatomic, strong) NSArray<CTDeal *> *filteredDeals;

@property (nonatomic, strong) UILabel *periodTitleLabel;
@property (nonatomic, strong) UILabel *stTotalLabel;
@property (nonatomic, strong) UILabel *stTotalCompareLabel;
@property (nonatomic, strong) UILabel *stColLabel;
@property (nonatomic, strong) UILabel *stColPctLabel;
@property (nonatomic, strong) UILabel *stPenLabel;
@property (nonatomic, strong) UILabel *stPenCntLabel;
@property (nonatomic, strong) UILabel *stCountLabel;
@property (nonatomic, strong) UILabel *stAvgLabel;
@property (nonatomic, strong) CTDailyChartView *chartView;
@property (nonatomic, strong) UILabel *chartPeakLabel;
@property (nonatomic, strong) UITableView *statsDealsTableView;
@property (nonatomic, strong) NSArray<CTDeal *> *periodDeals;

@property (nonatomic, copy) void (^onFloatingToggleChanged)(BOOL enabled);
@end

@implementation CTCommissionViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.068 blue:0.062 alpha:1.0];
    self.activeTab = 0;
    self.activeFilter = CTFilterAll;
    self.statsPeriod = CTStatsByMonth;
    self.statsAnchorDate = [NSDate date];
    self.selectedChartDay = -1;
    self.searchKeyword = @"";

    [self buildHeaderAndTabs];
    [self buildBoardView];
    [self buildStatsView];
    [self switchToTab:0];
    [self refreshAll];
}

- (void)buildHeaderAndTabs {
    UIView *topBar = [[UIView alloc] init];
    topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:topBar];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    closeBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    closeBtn.layer.cornerRadius = 18;
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:closeBtn];

    UIButton *menuBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [menuBtn setTitle:@"⚙️" forState:UIControlStateNormal];
    menuBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    menuBtn.layer.cornerRadius = 8;
    menuBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [menuBtn addTarget:self action:@selector(onOpenMenu) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:menuBtn];

    UIButton *copyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [copyBtn setTitle:@"📋" forState:UIControlStateNormal];
    copyBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    copyBtn.layer.cornerRadius = 8;
    copyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [copyBtn addTarget:self action:@selector(onCopySummary) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:copyBtn];

    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [doneBtn setTitle:@"Xong" forState:UIControlStateNormal];
    [doneBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    doneBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    doneBtn.backgroundColor = [UIColor colorWithRed:0.14 green:0.56 blue:0.35 alpha:1.0];
    doneBtn.layer.cornerRadius = 10;
    doneBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [doneBtn addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
    [topBar addSubview:doneBtn];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.text = @"💰 Chốt hoa hồng";
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    titleLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [topBar addSubview:titleLbl];

    self.subtitleSummaryLabel = [[UILabel alloc] init];
    self.subtitleSummaryLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.subtitleSummaryLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    self.subtitleSummaryLabel.numberOfLines = 2;
    self.subtitleSummaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [topBar addSubview:self.subtitleSummaryLabel];

    UIStackView *tabRow = [[UIStackView alloc] init];
    tabRow.axis = UILayoutConstraintAxisHorizontal;
    tabRow.distribution = UIStackViewDistributionFillEqually;
    tabRow.spacing = 8;
    tabRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:tabRow];
    self.tabRowView = tabRow;

    UIButton *tabBoard = [UIButton buttonWithType:UIButtonTypeSystem];
    tabBoard.tag = 0;
    [tabBoard setTitle:@"📋 Bảng chốt" forState:UIControlStateNormal];
    [tabBoard setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    tabBoard.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    tabBoard.backgroundColor = [UIColor colorWithRed:0.15 green:0.18 blue:0.16 alpha:1.0];
    tabBoard.layer.cornerRadius = 10;
    [tabBoard addTarget:self action:@selector(onTabTap:) forControlEvents:UIControlEventTouchUpInside];

    UIButton *tabStats = [UIButton buttonWithType:UIButtonTypeSystem];
    tabStats.tag = 1;
    [tabStats setTitle:@"📊 Thống kê" forState:UIControlStateNormal];
    [tabStats setTitleColor:[UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
    tabStats.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    tabStats.backgroundColor = [UIColor colorWithRed:0.10 green:0.11 blue:0.105 alpha:1.0];
    tabStats.layer.cornerRadius = 10;
    [tabStats addTarget:self action:@selector(onTabTap:) forControlEvents:UIControlEventTouchUpInside];

    [tabRow addArrangedSubview:tabBoard];
    [tabRow addArrangedSubview:tabStats];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [topBar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:6],
        [topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],

        [closeBtn.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor],
        [closeBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor],
        [closeBtn.widthAnchor constraintEqualToConstant:36],
        [closeBtn.heightAnchor constraintEqualToConstant:36],

        [doneBtn.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor],
        [doneBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor],
        [doneBtn.widthAnchor constraintEqualToConstant:62],
        [doneBtn.heightAnchor constraintEqualToConstant:36],

        [copyBtn.trailingAnchor constraintEqualToAnchor:doneBtn.leadingAnchor constant:-6],
        [copyBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor],
        [copyBtn.widthAnchor constraintEqualToConstant:36],
        [copyBtn.heightAnchor constraintEqualToConstant:36],

        [menuBtn.trailingAnchor constraintEqualToAnchor:copyBtn.leadingAnchor constant:-6],
        [menuBtn.topAnchor constraintEqualToAnchor:topBar.topAnchor],
        [menuBtn.widthAnchor constraintEqualToConstant:36],
        [menuBtn.heightAnchor constraintEqualToConstant:36],

        [titleLbl.topAnchor constraintEqualToAnchor:closeBtn.bottomAnchor constant:8],
        [titleLbl.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor],
        [titleLbl.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor],

        [self.subtitleSummaryLabel.topAnchor constraintEqualToAnchor:titleLbl.bottomAnchor constant:3],
        [self.subtitleSummaryLabel.leadingAnchor constraintEqualToAnchor:topBar.leadingAnchor],
        [self.subtitleSummaryLabel.trailingAnchor constraintEqualToAnchor:topBar.trailingAnchor],
        [topBar.bottomAnchor constraintEqualToAnchor:self.subtitleSummaryLabel.bottomAnchor],

        [tabRow.topAnchor constraintEqualToAnchor:topBar.bottomAnchor constant:8],
        [tabRow.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],
        [tabRow.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-14],
        [tabRow.heightAnchor constraintEqualToConstant:38]
    ]];
}

- (UIView *)makeSummaryCardWithTitle:(NSString *)title
                          valueLabel:(UILabel **)outVal
                          countLabel:(UILabel **)outCnt
                          valueColor:(UIColor *)vCol {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithRed:0.11 green:0.125 blue:0.12 alpha:1.0];
    card.layer.cornerRadius = 10;
    card.layer.borderWidth = 1;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    UILabel *t = [[UILabel alloc] init];
    t.text = title;
    t.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    t.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    t.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:t];

    UILabel *v = [[UILabel alloc] init];
    v.textColor = vCol;
    v.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:v];

    UILabel *c = [[UILabel alloc] init];
    c.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    c.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    c.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:c];

    [NSLayoutConstraint activateConstraints:@[
        [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:8],
        [t.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [t.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],

        [v.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],

        [c.topAnchor constraintEqualToAnchor:v.bottomAnchor constant:2],
        [c.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:10],
        [c.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-10],
        [c.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-8]
    ]];

    *outVal = v;
    *outCnt = c;
    return card;
}

- (void)buildBoardView {
    self.boardContainer = [[UIView alloc] init];
    self.boardContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.boardContainer];

    UILabel *val1, *cnt1, *val2, *cnt2, *val3, *cnt3;
    UIView *c1 = [self makeSummaryCardWithTitle:@"Tổng thực nhận" valueLabel:&val1 countLabel:&cnt1 valueColor:[UIColor colorWithRed:0.96 green:0.78 blue:0.28 alpha:1.0]];
    UIView *c2 = [self makeSummaryCardWithTitle:@"Đã lấy" valueLabel:&val2 countLabel:&cnt2 valueColor:[UIColor colorWithRed:0.18 green:0.83 blue:0.52 alpha:1.0]];
    UIView *c3 = [self makeSummaryCardWithTitle:@"Chưa lấy" valueLabel:&val3 countLabel:&cnt3 valueColor:[UIColor colorWithRed:0.98 green:0.42 blue:0.45 alpha:1.0]];
    self.sumTotalValLabel = val1; self.sumTotalCntLabel = cnt1;
    self.sumColValLabel = val2;   self.sumColCntLabel = cnt2;
    self.sumPenValLabel = val3;   self.sumPenCntLabel = cnt3;

    UIStackView *cardsRow = [[UIStackView alloc] initWithArrangedSubviews:@[c1, c2, c3]];
    cardsRow.axis = UILayoutConstraintAxisHorizontal;
    cardsRow.distribution = UIStackViewDistributionFillEqually;
    cardsRow.spacing = 8;
    cardsRow.translatesAutoresizingMaskIntoConstraints = NO;
    [self.boardContainer addSubview:cardsRow];

    self.progressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressBar.progressTintColor = [UIColor colorWithRed:0.18 green:0.83 blue:0.52 alpha:1.0];
    self.progressBar.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    self.progressBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.boardContainer addSubview:self.progressBar];

    self.filterScrollView = [[UIScrollView alloc] init];
    self.filterScrollView.showsHorizontalScrollIndicator = NO;
    self.filterScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.boardContainer addSubview:self.filterScrollView];

    self.searchBar = [[UISearchBar alloc] init];
    self.searchBar.placeholder = @"Tìm tên căn, ghi chú...";
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.barStyle = UIBarStyleBlack;
    self.searchBar.delegate = self;
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.boardContainer addSubview:self.searchBar];

    self.dealsTableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.dealsTableView.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.085 alpha:1.0];
    self.dealsTableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.dealsTableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.dealsTableView.dataSource = self;
    self.dealsTableView.delegate = self;
    CTStyleColumnTable(self.dealsTableView);
    self.dealsTableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.boardContainer addSubview:self.dealsTableView];

    UIButton *addBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [addBtn setTitle:@"+ Thêm căn chốt" forState:UIControlStateNormal];
    [addBtn setTitleColor:[UIColor colorWithRed:0.12 green:0.10 blue:0.02 alpha:1.0] forState:UIControlStateNormal];
    addBtn.titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold];
    addBtn.backgroundColor = [UIColor colorWithRed:0.96 green:0.74 blue:0.22 alpha:1.0];
    addBtn.layer.cornerRadius = 14;
    addBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [addBtn addTarget:self action:@selector(onAddDeal) forControlEvents:UIControlEventTouchUpInside];
    [self.boardContainer addSubview:addBtn];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.boardContainer.topAnchor constraintEqualToAnchor:self.tabRowView.bottomAnchor constant:4],
        [self.boardContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.boardContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.boardContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [cardsRow.topAnchor constraintEqualToAnchor:self.boardContainer.topAnchor constant:6],
        [cardsRow.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:14],
        [cardsRow.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-14],

        [self.progressBar.topAnchor constraintEqualToAnchor:cardsRow.bottomAnchor constant:8],
        [self.progressBar.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:14],
        [self.progressBar.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-14],
        [self.progressBar.heightAnchor constraintEqualToConstant:4],

        [self.filterScrollView.topAnchor constraintEqualToAnchor:self.progressBar.bottomAnchor constant:8],
        [self.filterScrollView.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:14],
        [self.filterScrollView.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-14],
        [self.filterScrollView.heightAnchor constraintEqualToConstant:34],

        [self.searchBar.topAnchor constraintEqualToAnchor:self.filterScrollView.bottomAnchor constant:2],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:6],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-6],
        [self.searchBar.heightAnchor constraintEqualToConstant:40],

        [self.dealsTableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor constant:2],
        [self.dealsTableView.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:14],
        [self.dealsTableView.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-14],
        [self.dealsTableView.bottomAnchor constraintEqualToAnchor:addBtn.topAnchor constant:-8],

        [addBtn.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor constant:16],
        [addBtn.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor constant:-16],
        [addBtn.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [addBtn.heightAnchor constraintEqualToConstant:48]
    ]];
}

- (void)buildStatsView {
    self.statsContainer = [[UIView alloc] init];
    self.statsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.statsContainer];

    UIStackView *periodSeg = [[UIStackView alloc] init];
    periodSeg.axis = UILayoutConstraintAxisHorizontal;
    periodSeg.distribution = UIStackViewDistributionFillEqually;
    periodSeg.spacing = 8;
    periodSeg.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statsContainer addSubview:periodSeg];

    NSArray *pTitles = @[@"Theo ngày", @"Theo tháng", @"Theo năm"];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = 100 + i;
        [b setTitle:pTitles[i] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        b.backgroundColor = (i == 1) ? [UIColor colorWithRed:0.24 green:0.18 blue:0.06 alpha:1.0] : [UIColor colorWithRed:0.11 green:0.12 blue:0.115 alpha:1.0];
        b.layer.cornerRadius = 8;
        b.layer.borderWidth = 1;
        b.layer.borderColor = (i == 1) ? [UIColor colorWithRed:0.96 green:0.74 blue:0.22 alpha:1.0].CGColor : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
        [b addTarget:self action:@selector(onPeriodTypeTap:) forControlEvents:UIControlEventTouchUpInside];
        [periodSeg addArrangedSubview:b];
    }

    UIView *navBar = [[UIView alloc] init];
    navBar.backgroundColor = [UIColor colorWithRed:0.11 green:0.125 blue:0.12 alpha:1.0];
    navBar.layer.cornerRadius = 10;
    navBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statsContainer addSubview:navBar];

    UIButton *prevBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [prevBtn setTitle:@"‹" forState:UIControlStateNormal];
    [prevBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    prevBtn.titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    prevBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [prevBtn addTarget:self action:@selector(onPrevPeriod) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:prevBtn];

    self.periodTitleLabel = [[UILabel alloc] init];
    self.periodTitleLabel.textColor = [UIColor whiteColor];
    self.periodTitleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.periodTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.periodTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [navBar addSubview:self.periodTitleLabel];

    UIButton *nextBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [nextBtn setTitle:@"›" forState:UIControlStateNormal];
    [nextBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    nextBtn.titleLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    nextBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [nextBtn addTarget:self action:@selector(onNextPeriod) forControlEvents:UIControlEventTouchUpInside];
    [navBar addSubview:nextBtn];

    UILabel *st1, *st1Sub, *st2, *st2Sub, *st3, *st3Sub, *st4, *st4Sub;
    UIView *g1 = [self makeSummaryCardWithTitle:@"Tổng thực nhận" valueLabel:&st1 countLabel:&st1Sub valueColor:[UIColor colorWithRed:0.96 green:0.78 blue:0.28 alpha:1.0]];
    UIView *g2 = [self makeSummaryCardWithTitle:@"Đã lấy" valueLabel:&st2 countLabel:&st2Sub valueColor:[UIColor colorWithRed:0.18 green:0.83 blue:0.52 alpha:1.0]];
    UIView *g3 = [self makeSummaryCardWithTitle:@"Chưa lấy" valueLabel:&st3 countLabel:&st3Sub valueColor:[UIColor colorWithRed:0.98 green:0.42 blue:0.45 alpha:1.0]];
    UIView *g4 = [self makeSummaryCardWithTitle:@"Số căn chốt" valueLabel:&st4 countLabel:&st4Sub valueColor:[UIColor whiteColor]];
    self.stTotalLabel = st1; self.stTotalCompareLabel = st1Sub;
    self.stColLabel = st2;   self.stColPctLabel = st2Sub;
    self.stPenLabel = st3;   self.stPenCntLabel = st3Sub;
    self.stCountLabel = st4; self.stAvgLabel = st4Sub;

    UIStackView *rowA = [[UIStackView alloc] initWithArrangedSubviews:@[g1, g2]];
    rowA.axis = UILayoutConstraintAxisHorizontal;
    rowA.distribution = UIStackViewDistributionFillEqually;
    rowA.spacing = 8;
    rowA.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *rowB = [[UIStackView alloc] initWithArrangedSubviews:@[g3, g4]];
    rowB.axis = UILayoutConstraintAxisHorizontal;
    rowB.distribution = UIStackViewDistributionFillEqually;
    rowB.spacing = 8;
    rowB.translatesAutoresizingMaskIntoConstraints = NO;

    [self.statsContainer addSubview:rowA];
    [self.statsContainer addSubview:rowB];

    self.chartView = [[CTDailyChartView alloc] init];
    self.chartView.translatesAutoresizingMaskIntoConstraints = NO;
    __weak typeof(self) weakSelf = self;
    self.chartView.onSelectDay = ^(NSInteger day) {
        weakSelf.selectedChartDay = day;
        [weakSelf reloadPeriodListAndPeak];
    };
    [self.statsContainer addSubview:self.chartView];

    self.chartPeakLabel = [[UILabel alloc] init];
    self.chartPeakLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.chartPeakLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    self.chartPeakLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statsContainer addSubview:self.chartPeakLabel];

    self.statsDealsTableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.statsDealsTableView.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.085 alpha:1.0];
    self.statsDealsTableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.statsDealsTableView.dataSource = self;
    self.statsDealsTableView.delegate = self;
    CTStyleColumnTable(self.statsDealsTableView);
    self.statsDealsTableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statsContainer addSubview:self.statsDealsTableView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.statsContainer.topAnchor constraintEqualToAnchor:self.tabRowView.bottomAnchor constant:4],
        [self.statsContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.statsContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.statsContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [periodSeg.topAnchor constraintEqualToAnchor:self.statsContainer.topAnchor constant:6],
        [periodSeg.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [periodSeg.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],
        [periodSeg.heightAnchor constraintEqualToConstant:34],

        [navBar.topAnchor constraintEqualToAnchor:periodSeg.bottomAnchor constant:8],
        [navBar.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [navBar.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],
        [navBar.heightAnchor constraintEqualToConstant:38],

        [prevBtn.leadingAnchor constraintEqualToAnchor:navBar.leadingAnchor constant:10],
        [prevBtn.centerYAnchor constraintEqualToAnchor:navBar.centerYAnchor],
        [prevBtn.widthAnchor constraintEqualToConstant:36],

        [nextBtn.trailingAnchor constraintEqualToAnchor:navBar.trailingAnchor constant:-10],
        [nextBtn.centerYAnchor constraintEqualToAnchor:navBar.centerYAnchor],
        [nextBtn.widthAnchor constraintEqualToConstant:36],

        [self.periodTitleLabel.centerXAnchor constraintEqualToAnchor:navBar.centerXAnchor],
        [self.periodTitleLabel.centerYAnchor constraintEqualToAnchor:navBar.centerYAnchor],

        [rowA.topAnchor constraintEqualToAnchor:navBar.bottomAnchor constant:8],
        [rowA.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [rowA.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],

        [rowB.topAnchor constraintEqualToAnchor:rowA.bottomAnchor constant:8],
        [rowB.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [rowB.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],

        [self.chartView.topAnchor constraintEqualToAnchor:rowB.bottomAnchor constant:8],
        [self.chartView.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [self.chartView.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],
        [self.chartView.heightAnchor constraintEqualToConstant:124],

        [self.chartPeakLabel.topAnchor constraintEqualToAnchor:self.chartView.bottomAnchor constant:4],
        [self.chartPeakLabel.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [self.chartPeakLabel.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],

        [self.statsDealsTableView.topAnchor constraintEqualToAnchor:self.chartPeakLabel.bottomAnchor constant:6],
        [self.statsDealsTableView.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor constant:14],
        [self.statsDealsTableView.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor constant:-14],
        [self.statsDealsTableView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8]
    ]];
}

- (void)onClose {
    if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else {
        // Chay trong app doc lap: ve man hinh chinh
        UIApplication *app = [UIApplication sharedApplication];
        SEL sus = NSSelectorFromString(@"suspend");
        if ([app respondsToSelector:sus]) {
            ((void (*)(id, SEL))[app methodForSelector:sus])(app, sus);
        }
    }
}

- (void)onTabTap:(UIButton *)sender {
    [self switchToTab:sender.tag];
}

- (void)switchToTab:(NSInteger)tab {
    self.activeTab = tab;
    self.boardContainer.hidden = (tab != 0);
    self.statsContainer.hidden = (tab != 1);

    for (UIView *sub in self.view.subviews) {
        if ([sub isKindOfClass:[UIStackView class]]) {
            for (UIView *btnView in ((UIStackView *)sub).arrangedSubviews) {
                if ([btnView isKindOfClass:[UIButton class]] && btnView.tag < 2) {
                    UIButton *b = (UIButton *)btnView;
                    BOOL sel = (b.tag == tab);
                    b.backgroundColor = sel ? [UIColor colorWithRed:0.16 green:0.20 blue:0.17 alpha:1.0] : [UIColor colorWithRed:0.10 green:0.11 blue:0.105 alpha:1.0];
                    [b setTitleColor:sel ? [UIColor whiteColor] : [UIColor colorWithWhite:0.65 alpha:1.0] forState:UIControlStateNormal];
                }
            }
        }
    }
    [self refreshAll];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.searchKeyword = searchText ?: @"";
    [self applyBoardFilter];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (void)refreshAll {
    NSArray<CTDeal *> *all = [CTDataStore shared].deals;
    double total = 0, col = 0, pen = 0;
    NSInteger colCnt = 0, penCnt = 0, todayCnt = 0, overdueCnt = 0, noDepCnt = 0;

    for (CTDeal *d in all) {
        double net = [d netCommission];
        total += net;
        if (d.collected) {
            col += net;
            colCnt++;
        } else {
            pen += net;
            penCnt++;
            if ([d signDate] != nil) {
                NSInteger days = [d daysUntilSignDate];
                if (days == 0) todayCnt++;
                else if (days < 0) overdueCnt++;
            }
        }
        if (d.noDeposit || d.depositDateStr.length == 0) {
            noDepCnt++;
        }
    }

    NSString *sampleTag = [CTDataStore shared].isSampleData ? @" · (Đang dùng dữ liệu mẫu)" : @"";
    self.subtitleSummaryLabel.text = [NSString stringWithFormat:@"%ld căn hẹn ký hôm nay · %ld quá hạn · %ld chưa cọc%@",
                                      (long)todayCnt, (long)overdueCnt, (long)noDepCnt, sampleTag];

    self.sumTotalValLabel.text = CTFormatTr(total);
    self.sumTotalCntLabel.text = [NSString stringWithFormat:@"%ld căn", (long)all.count];

    self.sumColValLabel.text = CTFormatTr(col);
    self.sumColCntLabel.text = [NSString stringWithFormat:@"%ld căn", (long)colCnt];

    self.sumPenValLabel.text = CTFormatTr(pen);
    self.sumPenCntLabel.text = [NSString stringWithFormat:@"%ld căn", (long)penCnt];

    self.progressBar.progress = (total > 0.01) ? (float)(col / total) : 0.0f;

    [self rebuildFilterChipsAllCount:all.count pendingCount:penCnt collectedCount:colCnt overdueCount:overdueCnt noDepositCount:noDepCnt];
    [self applyBoardFilter];
    [self refreshStats];
}

- (void)rebuildFilterChipsAllCount:(NSInteger)allC
                      pendingCount:(NSInteger)penC
                     collectedCount:(NSInteger)colC
                       overdueCount:(NSInteger)ovdC
                     noDepositCount:(NSInteger)noDC {
    for (UIView *v in self.filterScrollView.subviews) {
        [v removeFromSuperview];
    }

    NSArray *items = @[
        @{@"t": [NSString stringWithFormat:@"Tất cả %ld", (long)allC], @"f": @(CTFilterAll)},
        @{@"t": [NSString stringWithFormat:@"Chưa lấy %ld", (long)penC], @"f": @(CTFilterPending)},
        @{@"t": [NSString stringWithFormat:@"Đã lấy %ld", (long)colC], @"f": @(CTFilterCollected)},
        @{@"t": [NSString stringWithFormat:@"Quá hạn %ld", (long)ovdC], @"f": @(CTFilterOverdue)},
        @{@"t": [NSString stringWithFormat:@"Chưa cọc %ld", (long)noDC], @"f": @(CTFilterNoDeposit)}
    ];

    CGFloat x = 0;
    for (NSDictionary *it in items) {
        CTFilterType fType = [it[@"f"] integerValue];
        BOOL sel = (self.activeFilter == fType);
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        [btn setTitle:it[@"t"] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        [btn setTitleColor:sel ? [UIColor whiteColor] : [UIColor colorWithWhite:0.75 alpha:1.0] forState:UIControlStateNormal];
        btn.backgroundColor = sel ? [UIColor colorWithRed:0.13 green:0.55 blue:0.34 alpha:1.0] : [UIColor colorWithRed:0.12 green:0.135 blue:0.13 alpha:1.0];
        btn.layer.cornerRadius = 16;
        btn.tag = 200 + fType;
        [btn addTarget:self action:@selector(onFilterTap:) forControlEvents:UIControlEventTouchUpInside];

        CGSize s = [btn sizeThatFits:CGSizeMake(200, 32)];
        CGFloat w = MAX(s.width + 22, 74);
        btn.frame = CGRectMake(x, 1, w, 32);
        [self.filterScrollView addSubview:btn];
        x += w + 8;
    }
    self.filterScrollView.contentSize = CGSizeMake(x, 34);
}

- (void)onFilterTap:(UIButton *)sender {
    self.activeFilter = (CTFilterType)(sender.tag - 200);
    [self refreshAll];
}

- (void)applyBoardFilter {
    NSString *kw = [[self.searchKeyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSMutableArray<CTDeal *> *res = [NSMutableArray array];
    for (CTDeal *d in [CTDataStore shared].deals) {
        BOOL match = NO;
        switch (self.activeFilter) {
            case CTFilterAll: match = YES; break;
            case CTFilterPending: match = !d.collected; break;
            case CTFilterCollected: match = d.collected; break;
            case CTFilterOverdue: match = [d isOverdue]; break;
            case CTFilterNoDeposit: match = (d.noDeposit || d.depositDateStr.length == 0); break;
        }
        if (match && kw.length > 0) {
            NSString *haystack = [[NSString stringWithFormat:@"%@ %@", d.title ?: @"", d.partnerNote ?: @""] lowercaseString];
            match = [haystack containsString:kw];
        }
        if (match) [res addObject:d];
    }
    self.filteredDeals = res;
    [self.dealsTableView reloadData];
}

- (void)onPeriodTypeTap:(UIButton *)sender {
    self.statsPeriod = (CTStatsPeriodType)(sender.tag - 100);
    self.selectedChartDay = -1;
    for (UIView *sub in self.statsContainer.subviews) {
        if ([sub isKindOfClass:[UIStackView class]]) {
            for (UIView *bv in ((UIStackView *)sub).arrangedSubviews) {
                if ([bv isKindOfClass:[UIButton class]] && bv.tag >= 100 && bv.tag < 103) {
                    UIButton *b = (UIButton *)bv;
                    BOOL sel = ((b.tag - 100) == self.statsPeriod);
                    b.backgroundColor = sel ? [UIColor colorWithRed:0.24 green:0.18 blue:0.06 alpha:1.0] : [UIColor colorWithRed:0.11 green:0.12 blue:0.115 alpha:1.0];
                    b.layer.borderColor = sel ? [UIColor colorWithRed:0.96 green:0.74 blue:0.22 alpha:1.0].CGColor : [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
                }
            }
        }
    }
    [self refreshStats];
}

- (void)onPrevPeriod { [self shiftAnchorPeriodBy:-1]; }
- (void)onNextPeriod { [self shiftAnchorPeriodBy:1]; }

- (void)shiftAnchorPeriodBy:(NSInteger)delta {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *c = [[NSDateComponents alloc] init];
    if (self.statsPeriod == CTStatsByDay) c.day = delta;
    else if (self.statsPeriod == CTStatsByMonth) c.month = delta;
    else c.year = delta;
    NSDate *next = [cal dateByAddingComponents:c toDate:self.statsAnchorDate options:0];
    if (next) {
        self.statsAnchorDate = next;
        self.selectedChartDay = -1;
        [self refreshStats];
    }
}

- (BOOL)deal:(CTDeal *)deal matchesPeriod:(CTStatsPeriodType)period anchor:(NSDate *)anchor {
    NSDate *d = [deal signDate];
    if (!d) return NO;
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *aC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:anchor];
    NSDateComponents *dC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:d];
    if (period == CTStatsByDay) return aC.year == dC.year && aC.month == dC.month && aC.day == dC.day;
    if (period == CTStatsByMonth) return aC.year == dC.year && aC.month == dC.month;
    return aC.year == dC.year;
}

- (void)refreshStats {
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    if (self.statsPeriod == CTStatsByDay) {
        fmt.dateFormat = @"dd/MM/yyyy";
        self.periodTitleLabel.text = [fmt stringFromDate:self.statsAnchorDate];
    } else if (self.statsPeriod == CTStatsByMonth) {
        fmt.dateFormat = @"'Tháng' M/yyyy";
        self.periodTitleLabel.text = [fmt stringFromDate:self.statsAnchorDate];
    } else {
        fmt.dateFormat = @"'Năm' yyyy";
        self.periodTitleLabel.text = [fmt stringFromDate:self.statsAnchorDate];
    }

    NSDateComponents *prevC = [[NSDateComponents alloc] init];
    if (self.statsPeriod == CTStatsByDay) prevC.day = -1;
    else if (self.statsPeriod == CTStatsByMonth) prevC.month = -1;
    else prevC.year = -1;
    NSDate *prevAnchor = [cal dateByAddingComponents:prevC toDate:self.statsAnchorDate options:0];

    NSMutableArray<CTDeal *> *matched = [NSMutableArray array];
    double sumAll = 0, sumCol = 0, sumPen = 0, prevSumAll = 0;
    NSInteger colCnt = 0, penCnt = 0;

    for (CTDeal *d in [CTDataStore shared].deals) {
        double net = [d netCommission];
        if ([self deal:d matchesPeriod:self.statsPeriod anchor:self.statsAnchorDate]) {
            [matched addObject:d];
            sumAll += net;
            if (d.collected) { sumCol += net; colCnt++; }
            else { sumPen += net; penCnt++; }
        }
        if (prevAnchor && [self deal:d matchesPeriod:self.statsPeriod anchor:prevAnchor]) {
            prevSumAll += net;
        }
    }

    self.stTotalLabel.text = CTFormatTr(sumAll);
    if (prevSumAll > 0.01) {
        double diffPct = ((sumAll - prevSumAll) / prevSumAll) * 100.0;
        self.stTotalCompareLabel.text = [NSString stringWithFormat:@"%@ %.0f%% so với kỳ trước", diffPct >= 0 ? @"▲" : @"▼", fabs(diffPct)];
    } else {
        self.stTotalCompareLabel.text = @"Kỳ đang chọn";
    }

    self.stColLabel.text = CTFormatTr(sumCol);
    NSInteger pct = (sumAll > 0.01) ? (NSInteger)round((sumCol / sumAll) * 100.0) : 0;
    self.stColPctLabel.text = [NSString stringWithFormat:@"%ld%% tổng", (long)pct];
    self.stPenLabel.text = CTFormatTr(sumPen);
    self.stPenCntLabel.text = [NSString stringWithFormat:@"%ld căn", (long)penCnt];
    self.stCountLabel.text = [NSString stringWithFormat:@"%ld", (long)matched.count];
    double avg = (matched.count > 0) ? (sumAll / matched.count) : 0.0;
    self.stAvgLabel.text = [NSString stringWithFormat:@"TB %@/căn", CTFormatTr(avg)];

    NSRange daysRange = [cal rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:self.statsAnchorDate];
    NSInteger numDays = daysRange.length;
    NSDateComponents *aC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth) fromDate:self.statsAnchorDate];

    NSMutableArray<NSDictionary *> *chartArr = [NSMutableArray arrayWithCapacity:numDays];
    double peakVal = 0;
    NSInteger peakDay = -1;

    for (NSInteger day = 1; day <= numDays; day++) {
        double cDay = 0, pDay = 0;
        for (CTDeal *d in [CTDataStore shared].deals) {
            NSDate *sd = [d signDate];
            if (!sd) continue;
            NSDateComponents *sC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:sd];
            if (sC.year == aC.year && sC.month == aC.month && sC.day == day) {
                double net = [d netCommission];
                if (d.collected) cDay += net;
                else pDay += net;
            }
        }
        double totDay = cDay + pDay;
        if (totDay > peakVal) {
            peakVal = totDay;
            peakDay = day;
        }
        [chartArr addObject:@{@"day": @(day), @"collected": @(cDay), @"pending": @(pDay)}];
    }

    self.chartView.selectedDay = self.selectedChartDay;
    self.chartView.dayItems = chartArr;

    if (peakDay > 0) {
        self.chartPeakLabel.text = [NSString stringWithFormat:@"Cao nhất: Ngày %02ld/%02ld/%ld · %@ (Bấm cột để lọc)",
                                    (long)peakDay, (long)aC.month, (long)aC.year, CTFormatTr(peakVal)];
    } else {
        self.chartPeakLabel.text = @"Chưa có dữ liệu hoa hồng theo ngày trong kỳ này";
    }

    self.periodDeals = matched;
    [self reloadPeriodListAndPeak];
}

- (void)reloadPeriodListAndPeak {
    if (self.selectedChartDay > 0) {
        NSCalendar *cal = [NSCalendar currentCalendar];
        NSDateComponents *aC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth) fromDate:self.statsAnchorDate];
        NSMutableArray *dayFiltered = [NSMutableArray array];
        for (CTDeal *d in [CTDataStore shared].deals) {
            NSDate *sd = [d signDate];
            if (!sd) continue;
            NSDateComponents *sC = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:sd];
            if (sC.year == aC.year && sC.month == aC.month && sC.day == self.selectedChartDay) {
                [dayFiltered addObject:d];
            }
        }
        self.periodDeals = dayFiltered;
        self.chartPeakLabel.text = [NSString stringWithFormat:@"Đang lọc ngày %02ld/%02ld/%ld (%ld căn) · Bấm lại cột để bỏ lọc",
                                    (long)self.selectedChartDay, (long)aC.month, (long)aC.year, (long)dayFiltered.count];
    }
    [self.statsDealsTableView reloadData];
}

- (void)onAddDeal {
    [self presentDealEditor:nil];
}

- (void)dealCellDidToggleCollected:(CTDeal *)deal {
    deal.collected = !deal.collected;
    [CTDataStore shared].isSampleData = NO;
    [[CTDataStore shared] saveSettings];
    [[CTDataStore shared] save];
    [self refreshAll];
}

- (void)dealCellDidTapEdit:(CTDeal *)deal {
    [self presentDealEditor:deal];
}

- (void)presentDealEditor:(CTDeal *)existing {
    CTDealEditorViewController *ed = [[CTDealEditorViewController alloc] init];
    ed.existing = existing;
    __weak typeof(self) weakSelf = self;
    ed.onDone = ^{ [weakSelf refreshAll]; };
    ed.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:ed animated:YES completion:nil];
}

- (void)onOpenMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Tuỳ chọn & Dữ liệu"
                                                               message:@"Quản lý sổ hoa hồng và nút mở nhanh"
                                                        preferredStyle:UIAlertControllerStyleActionSheet];

    BOOL floatOn = [CTDataStore shared].showFloatingButton;
    NSString *floatTitle = floatOn ? @"Ẩn nút nổi trên màn hình chính" : @"Bật nút nổi trên màn hình chính";
    [sheet addAction:[UIAlertAction actionWithTitle:floatTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        BOOL next = ![CTDataStore shared].showFloatingButton;
        [CTDataStore shared].showFloatingButton = next;
        [[CTDataStore shared] saveSettings];
        if (self.onFloatingToggleChanged) self.onFloatingToggleChanged(next);
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Sao lưu JSON ra Clipboard" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [UIPasteboard generalPasteboard].string = [[CTDataStore shared] exportJSONString];
        [self showQuickAlert:@"Đã sao chép JSON" msg:@"Toàn bộ dữ liệu sổ hoa hồng đã copy vào Clipboard."];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Khôi phục JSON từ Clipboard" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *clip = [UIPasteboard generalPasteboard].string ?: @"";
        NSString *err = nil;
        if ([[CTDataStore shared] importJSONString:clip error:&err]) {
            [self refreshAll];
            [self showQuickAlert:@"Khôi phục thành công" msg:@"Đã nhập dữ liệu từ Clipboard."];
        } else {
            [self showQuickAlert:@"Lỗi khôi phục" msg:err ?: @"Dữ liệu không hợp lệ."];
        }
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Xoá toàn bộ / Xoá dữ liệu mẫu" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"Xác nhận xoá sổ?"
                                                                     message:@"Toàn bộ danh sách hiện tại sẽ được xoá sạch để bạn nhập sổ thật."
                                                              preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"Xoá sạch" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
            [[CTDataStore shared] clearAllDealsAndMarkReal];
            [self refreshAll];
        }]];
        [self presentViewController:confirm animated:YES completion:nil];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showQuickAlert:(NSString *)title msg:(NSString *)msg {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)onCopySummary {
    double total = 0, col = 0, pen = 0;
    NSMutableArray *pendingLines = [NSMutableArray array];
    for (CTDeal *d in [CTDataStore shared].deals) {
        double net = [d netCommission];
        total += net;
        if (d.collected) {
            col += net;
        } else {
            pen += net;
            [pendingLines addObject:[NSString stringWithFormat:@"- %@: %@ (hẹn %@)", d.title, CTFormatTr(net), CTShortDate(d.signDateStr)]];
        }
    }
    NSString *detail = pendingLines.count > 0 ? [NSString stringWithFormat:@"\n\nCác căn chưa lấy:\n%@", [pendingLines componentsJoinedByString:@"\n"]] : @"";
    NSString *txt = [NSString stringWithFormat:@"TỔNG HỢP HOA HỒNG (%ld căn)\n• Tổng thực nhận: %@\n• Đã lấy: %@\n• Chưa lấy: %@%@",
                     (long)[CTDataStore shared].deals.count, CTFormatTr(total), CTFormatTr(col), CTFormatTr(pen), detail];
    [UIPasteboard generalPasteboard].string = txt;
    [self showQuickAlert:@"Đã sao chép báo cáo" msg:txt];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (tableView == self.dealsTableView) ? self.filteredDeals.count : self.periodDeals.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellId = @"CTDealCellId";
    CTDealCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[CTDealCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellId];
        cell.delegate = self;
    }
    CTDeal *deal = (tableView == self.dealsTableView) ? self.filteredDeals[indexPath.row] : self.periodDeals[indexPath.row];
    [cell configureWithDeal:deal];
    cell.contentView.backgroundColor = (indexPath.row % 2 == 1)
        ? [UIColor colorWithRed:0.106 green:0.118 blue:0.110 alpha:1.0]
        : [UIColor colorWithRed:0.082 green:0.094 blue:0.086 alpha:1.0];
    return cell;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    return CTMakeColumnHeader();
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 30;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    CTDeal *deal = (tableView == self.dealsTableView) ? self.filteredDeals[indexPath.row] : self.periodDeals[indexPath.row];
    [self presentDealEditor:deal];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    CTDeal *deal = (tableView == self.dealsTableView) ? self.filteredDeals[indexPath.row] : self.periodDeals[indexPath.row];
    UIContextualAction *delAct = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                       title:@"Xoá"
                                                                     handler:^(UIContextualAction * _Nonnull action, __kindof UIView * _Nonnull sourceView, void (^ _Nonnull completionHandler)(BOOL)) {
        [[CTDataStore shared].deals removeObject:deal];
        [[CTDataStore shared] save];
        [self refreshAll];
        completionHandler(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[delAct]];
}

@end

@interface CTLauncherManager ()
@property (nonatomic, strong) UIButton *floatingButton;
+ (instancetype)shared;
- (void)setupOnWindow:(UIWindow *)window;
- (void)presentTracker;
- (void)updateFloatingVisibility:(BOOL)visible;
@end

@implementation CTLauncherManager

+ (instancetype)shared {
    static CTLauncherManager *mgr;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        mgr = [[CTLauncherManager alloc] init];
    });
    return mgr;
}

- (UIViewController *)topViewController {
    UIWindow *win = nil;
    for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
            for (UIWindow *w in scene.windows) {
                if (w.isKeyWindow) { win = w; break; }
            }
            if (!win) win = scene.windows.firstObject;
            break;
        }
    }
    UIViewController *top = win.rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    return top;
}

- (void)presentTracker {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = [self topViewController];
        if (!top || [top isKindOfClass:[CTCommissionViewController class]]) return;
        CTCommissionViewController *vc = [[CTCommissionViewController alloc] init];
        vc.modalPresentationStyle = UIModalPresentationFullScreen;
        __weak typeof(self) weakSelf = self;
        vc.onFloatingToggleChanged = ^(BOOL enabled) {
            [weakSelf updateFloatingVisibility:enabled];
        };
        [top presentViewController:vc animated:YES completion:nil];
    });
}

- (void)handleThreeFingerTap:(UITapGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateRecognized) {
        [self presentTracker];
    }
}

- (void)handlePanFloating:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    UIView *sup = v.superview;
    if (!v || !sup) return;
    CGPoint delta = [pan translationInView:sup];
    CGPoint center = CGPointMake(v.center.x + delta.x, v.center.y + delta.y);
    center.x = MAX(32, MIN(sup.bounds.size.width - 32, center.x));
    center.y = MAX(70, MIN(sup.bounds.size.height - 60, center.y));
    v.center = center;
    [pan setTranslation:CGPointZero inView:sup];
}

- (void)updateFloatingVisibility:(BOOL)visible {
    self.floatingButton.hidden = !visible;
}

- (void)setupOnWindow:(UIWindow *)window {
    if (!window) return;
    BOOL hasTap = NO;
    for (UIGestureRecognizer *r in window.gestureRecognizers) {
        if ([r isKindOfClass:[UITapGestureRecognizer class]] && ((UITapGestureRecognizer *)r).numberOfTouchesRequired == 3) {
            hasTap = YES;
            break;
        }
    }
    if (!hasTap) {
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleThreeFingerTap:)];
        tap.numberOfTouchesRequired = 3;
        tap.cancelsTouchesInView = NO;
        [window addGestureRecognizer:tap];
    }

    if (!self.floatingButton) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(window.bounds.size.width - 54, window.bounds.size.height * 0.42, 46, 46);
        btn.backgroundColor = [UIColor colorWithRed:0.10 green:0.14 blue:0.12 alpha:0.92];
        btn.layer.cornerRadius = 23;
        btn.layer.borderWidth = 1.5;
        btn.layer.borderColor = [UIColor colorWithRed:0.96 green:0.74 blue:0.22 alpha:0.9].CGColor;
        btn.layer.shadowColor = [UIColor blackColor].CGColor;
        btn.layer.shadowOpacity = 0.35;
        btn.layer.shadowOffset = CGSizeMake(0, 3);
        btn.layer.shadowRadius = 6;
        [btn setTitle:@"💰" forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:20];
        [btn addTarget:self action:@selector(presentTracker) forControlEvents:UIControlEventTouchUpInside];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePanFloating:)];
        [btn addGestureRecognizer:pan];

        self.floatingButton = btn;
        [window addSubview:btn];
    }
    self.floatingButton.hidden = ![CTDataStore shared].showFloatingButton;
}

@end
