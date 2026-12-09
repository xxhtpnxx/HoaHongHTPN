#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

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
@property (nonatomic, copy) NSString *partnerNote;
@property (nonatomic, assign) BOOL collected;
@property (nonatomic, copy) NSString *signDateStr;

- (double)netCommission;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
- (NSDate *)signDate;
- (NSInteger)daysUntilSignDate;
- (BOOL)isOverdue;
@end

@implementation CTDeal

- (double)netCommission {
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
    return [[CTDeal dateFormatter] dateFromString:self.signDateStr];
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

@interface CTDataStore : NSObject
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

    self.checkButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.checkButton.layer.cornerRadius = 6;
    self.checkButton.layer.borderWidth = 1.5;
    self.checkButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkButton addTarget:self action:@selector(onCheckTap) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:self.checkButton];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    self.titleLabel.numberOfLines = 2;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.titleLabel];

    self.subLabel = [[UILabel alloc] init];
    self.subLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    self.subLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subLabel];

    self.priceLabel = [[UILabel alloc] init];
    self.priceLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    self.priceLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.priceLabel.textAlignment = NSTextAlignmentRight;
    self.priceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.priceLabel];

    self.commissionLabel = [[UILabel alloc] init];
    self.commissionLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightBold];
    self.commissionLabel.textAlignment = NSTextAlignmentRight;
    self.commissionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.commissionLabel];

    self.shareSubLabel = [[UILabel alloc] init];
    self.shareSubLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
    self.shareSubLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    self.shareSubLabel.textAlignment = NSTextAlignmentRight;
    self.shareSubLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.shareSubLabel];

    self.signDateLabel = [[UILabel alloc] init];
    self.signDateLabel.textColor = [UIColor whiteColor];
    self.signDateLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.signDateLabel.textAlignment = NSTextAlignmentRight;
    self.signDateLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.signDateLabel];

    self.statusBadgeLabel = [[UILabel alloc] init];
    self.statusBadgeLabel.font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
    self.statusBadgeLabel.textAlignment = NSTextAlignmentCenter;
    self.statusBadgeLabel.layer.cornerRadius = 4;
    self.statusBadgeLabel.layer.masksToBounds = YES;
    self.statusBadgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.statusBadgeLabel];

    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLongPress:)];
    [self.contentView addGestureRecognizer:lp];

    [NSLayoutConstraint activateConstraints:@[
        [self.checkButton.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [self.checkButton.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
        [self.checkButton.widthAnchor constraintEqualToConstant:24],
        [self.checkButton.heightAnchor constraintEqualToConstant:24],

        [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.checkButton.trailingAnchor constant:10],
        [self.titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
        [self.titleLabel.trailingAnchor constraintEqualToAnchor:self.priceLabel.leadingAnchor constant:-6],

        [self.subLabel.leadingAnchor constraintEqualToAnchor:self.titleLabel.leadingAnchor],
        [self.subLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:3],
        [self.subLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-10],

        [self.priceLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
        [self.priceLabel.trailingAnchor constraintEqualToAnchor:self.commissionLabel.leadingAnchor constant:-6],
        [self.priceLabel.widthAnchor constraintEqualToConstant:50],

        [self.commissionLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
        [self.commissionLabel.trailingAnchor constraintEqualToAnchor:self.signDateLabel.leadingAnchor constant:-8],
        [self.commissionLabel.widthAnchor constraintEqualToConstant:62],

        [self.shareSubLabel.topAnchor constraintEqualToAnchor:self.commissionLabel.bottomAnchor constant:2],
        [self.shareSubLabel.trailingAnchor constraintEqualToAnchor:self.commissionLabel.trailingAnchor],
        [self.shareSubLabel.widthAnchor constraintEqualToConstant:62],

        [self.signDateLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:9],
        [self.signDateLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
        [self.signDateLabel.widthAnchor constraintEqualToConstant:66],

        [self.statusBadgeLabel.topAnchor constraintEqualToAnchor:self.signDateLabel.bottomAnchor constant:3],
        [self.statusBadgeLabel.trailingAnchor constraintEqualToAnchor:self.signDateLabel.trailingAnchor],
        [self.statusBadgeLabel.widthAnchor constraintGreaterThanOrEqualToConstant:58],
        [self.statusBadgeLabel.heightAnchor constraintEqualToConstant:17],

        [sep.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [sep.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
        [sep.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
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

    if (deal.sharePercent > 0 && fabs(deal.sharePercent - 100.0) > 0.1) {
        self.shareSubLabel.text = [NSString stringWithFormat:@"%.0f%%/%@", deal.sharePercent, CTFormatTr(deal.grossCommission)];
    } else {
        self.shareSubLabel.text = @"";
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

@interface CTCommissionViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, CTDealCellDelegate>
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
    self.dealsTableView.rowHeight = 66;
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
        [self.boardContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:132],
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
        [self.dealsTableView.leadingAnchor constraintEqualToAnchor:self.boardContainer.leadingAnchor],
        [self.dealsTableView.trailingAnchor constraintEqualToAnchor:self.boardContainer.trailingAnchor],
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
    self.statsDealsTableView.rowHeight = 66;
    self.statsDealsTableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statsContainer addSubview:self.statsDealsTableView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.statsContainer.topAnchor constraintEqualToAnchor:safe.topAnchor constant:132],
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
        [self.statsDealsTableView.leadingAnchor constraintEqualToAnchor:self.statsContainer.leadingAnchor],
        [self.statsDealsTableView.trailingAnchor constraintEqualToAnchor:self.statsContainer.trailingAnchor],
        [self.statsDealsTableView.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]
    ]];
}

- (void)onClose {
    [self dismissViewControllerAnimated:YES completion:nil];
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
    BOOL isEdit = (existing != nil);
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:isEdit ? @"Sửa căn chốt" : @"Thêm căn chốt"
                                                            message:@"Tiền tính theo triệu đồng · Ngày nhập dd/MM/yyyy"
                                                     preferredStyle:UIAlertControllerStyleAlert];

    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Tên căn (VD: Căn hộ 2PN Văn Khê)";
        tf.text = existing.title ?: @"";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Giá chốt (tr, VD: 12)";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = existing ? [NSString stringWithFormat:@"%g", existing.dealPrice] : @"";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Hoa hồng tổng của căn (tr, VD: 12)";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = existing ? [NSString stringWithFormat:@"%g", existing.grossCommission] : @"";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Tỷ lệ nhận của mình (%, mặc định 100)";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = existing ? [NSString stringWithFormat:@"%g", existing.sharePercent] : @"100";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Ngày cọc (dd/MM/yyyy, trống = chưa cọc)";
        tf.text = existing.depositDateStr ?: @"";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Hạn ký (dd/MM/yyyy)";
        tf.text = existing.signDateStr ?: @"";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Ghi chú chia hoa hồng / nguồn (tuỳ chọn)";
        tf.text = existing.partnerNote ?: @"";
    }];

    UIAlertAction *saveAct = [UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        NSString *t = [ac.textFields[0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (t.length == 0) t = @"Căn chốt mới";
        double pr = [[ac.textFields[1].text stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue];
        double cm = [[ac.textFields[2].text stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue];
        double pct = [[ac.textFields[3].text stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue];
        if (pct <= 0 || pct > 100) pct = 100.0;
        NSString *dep = [ac.textFields[4].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *sgn = [ac.textFields[5].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *note = [ac.textFields[6].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

        CTDeal *target = existing ?: [[CTDeal alloc] init];
        if (!existing) {
            target.dealId = [[NSUUID UUID] UUIDString];
            target.collected = NO;
            [[CTDataStore shared].deals insertObject:target atIndex:0];
        }
        target.title = t;
        target.dealPrice = pr;
        target.grossCommission = cm;
        target.sharePercent = pct;
        target.depositDateStr = dep;
        target.noDeposit = (dep.length == 0);
        target.signDateStr = sgn;
        target.partnerNote = note;

        [CTDataStore shared].isSampleData = NO;
        [[CTDataStore shared] saveSettings];
        [[CTDataStore shared] save];
        [self refreshAll];
    }];

    [ac addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:saveAct];
    [self presentViewController:ac animated:YES completion:nil];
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
    return cell;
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

@interface CTLauncherManager : NSObject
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

%hook SpringBoard

- (void)applicationDidFinishLaunching:(UIApplication *)application {
    %orig;
    [CTDataStore shared];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (UIWindowScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindow *targetWin = scene.windows.firstObject;
                for (UIWindow *w in scene.windows) {
                    if (w.isKeyWindow) { targetWin = w; break; }
                }
                [[CTLauncherManager shared] setupOnWindow:targetWin];
            }
        }
    });
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    if ([[url.scheme lowercaseString] isEqualToString:@"commissiontracker"]) {
        [[CTLauncherManager shared] presentTracker];
        return YES;
    }
    return %orig;
}

%end
