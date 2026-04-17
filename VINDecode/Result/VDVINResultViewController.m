#import "VDVINResultViewController.h"
#import "VDDesignTokens.h"
#import "VDVINDecoder.h"
#import "VDStoreManager.h"

@interface VDVINResultViewController ()
@property (nonatomic, strong) VDVINResult *result;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIButton *backBtn;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) UIView *headerCard;
@property (nonatomic, strong) UIStackView *sectionsStack;
@end

@implementation VDVINResultViewController

- (instancetype)initWithResult:(VDVINResult *)result {
    self = [super init];
    if (self) {
        _result = result;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = VDDesignTokens.background;
    [self setupUI];

    // 成功显示结果页时才扣免费次数（打开扫描页不扣）
    if (!VDStoreManager.shared.isVIPUnlocked) {
        [VDStoreManager.shared recordFreeUsage];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = YES;
}

#pragma mark - UI

- (void)setupUI {
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scrollView];
    
    self.contentView = [[UIView alloc] init];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];
    
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.contentView.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.leadingAnchor constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor],
    ]];
    
    // 顶部栏
    [self setupTopBar];
    
    // 头部卡片
    [self setupHeaderCard];
    
    // 详情区
    self.sectionsStack = [[UIStackView alloc] init];
    self.sectionsStack.axis = UILayoutConstraintAxisVertical;
    self.sectionsStack.spacing = VDDesignTokens.paddingM;
    self.sectionsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.sectionsStack];
    
    [self.sectionsStack addArrangedSubview:[self createSection:@"基本信息" items:@[
        @{@"label": @"VIN码", @"value": self.result.vin ?: @""},
        @{@"label": @"校验结果", @"value": self.result.isValid ? @"通过" : @"未通过"},
        @{@"label": @"车辆描述", @"value": self.result.fullDescription ?: @""},
    ]]];
    
    [self.sectionsStack addArrangedSubview:[self createSection:@"制造商信息" items:@[
        @{@"label": @"国别代码", @"value": self.result.countryCode ?: @""},
        @{@"label": @"国家", @"value": self.result.countryName ?: @""},
        @{@"label": @"制造商", @"value": self.result.manufacturerName ?: @""},
    ]]];
    
    [self.sectionsStack addArrangedSubview:[self createSection:@"车型信息" items:@[
        @{@"label": @"车辆类别", @"value": [self formattedCategory:self.result.vehicleCategory]},
        @{@"label": @"车系", @"value": [self extractSeriesName:self.result.vehicleType manufacturer:self.result.manufacturerName]},
        @{@"label": @"完整型号", @"value": self.result.vehicleType ?: @""},
        @{@"label": @"年款", @"value": self.result.year ?: @""},
        @{@"label": @"发动机代码", @"value": self.result.engineCode ?: @""},
        @{@"label": @"车型代码", @"value": self.result.modelCode ?: @""},
    ]]];
    
    [self.sectionsStack addArrangedSubview:[self createSection:@"VIN结构" items:@[
        @{@"label": @"WMI（前3位）", @"value": self.result.wmiCode ?: @""},
        @{@"label": @"VDS（4-9位）", @"value": self.result.vdsCode ?: @""},
        @{@"label": @"VIS（10-17位）", @"value": [NSString stringWithFormat:@"%@%@%@",
                                               self.result.yearCode ?: @"",
                                               self.result.plantCode ?: @"",
                                               self.result.serialNumber ?: @""]},
        @{@"label": @"装配厂代码", @"value": self.result.plantCode ?: @""},
        @{@"label": @"序列号", @"value": self.result.serialNumber ?: @""},
    ]]];

    [NSLayoutConstraint activateConstraints:@[
        [self.sectionsStack.topAnchor constraintEqualToAnchor:self.headerCard.bottomAnchor constant:VDDesignTokens.paddingL],
        [self.sectionsStack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.sectionsStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-VDDesignTokens.paddingL],
        [self.sectionsStack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-VDDesignTokens.paddingXL],
    ]];
}

- (void)setupTopBar {
    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = VDDesignTokens.background;
    self.topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.topBar];

    self.backBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *arrowImg = [UIImage systemImageNamed:@"chevron.left"];
    [self.backBtn setImage:arrowImg forState:UIControlStateNormal];
    self.backBtn.tintColor = VDDesignTokens.accentCyan;
    self.backBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.backBtn];

    self.navTitleLabel = [[UILabel alloc] init];
    self.navTitleLabel.text = @"查询结果";
    self.navTitleLabel.font = VDDesignTokens.fontHeadline;
    self.navTitleLabel.textColor = VDDesignTokens.textPrimary;
    self.navTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.topBar addSubview:self.navTitleLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.topBar.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [self.topBar.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [self.topBar.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [self.topBar.heightAnchor constraintEqualToConstant:88],

        [self.backBtn.leadingAnchor constraintEqualToAnchor:self.topBar.leadingAnchor constant:VDDesignTokens.paddingM - 4],
        [self.backBtn.bottomAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:-VDDesignTokens.paddingS],
        [self.backBtn.widthAnchor constraintEqualToConstant:44],
        [self.backBtn.heightAnchor constraintEqualToConstant:44],

        [self.navTitleLabel.centerXAnchor constraintEqualToAnchor:self.topBar.centerXAnchor],
        [self.navTitleLabel.bottomAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:-VDDesignTokens.paddingS + 2],
    ]];
}

- (void)setupHeaderCard {
    self.headerCard = [[UIView alloc] init];
    self.headerCard.backgroundColor = VDDesignTokens.cardBackground;
    self.headerCard.layer.cornerRadius = VDDesignTokens.radiusM;
    self.headerCard.layer.borderWidth = 0;
    self.headerCard.layer.shadowColor = [UIColor blackColor].CGColor;
    self.headerCard.layer.shadowOpacity = 0.1;
    self.headerCard.layer.shadowOffset = CGSizeMake(0, 2);
    self.headerCard.layer.shadowRadius = 4;
    self.headerCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.headerCard];

    // 有效标签
    UIView *validBadge = [[UIView alloc] init];
    validBadge.backgroundColor = self.result.isValid ?
        [VDDesignTokens.accentOrange colorWithAlphaComponent:0.15] :
        [[UIColor systemRedColor] colorWithAlphaComponent:0.15];
    validBadge.layer.cornerRadius = 12;
    validBadge.translatesAutoresizingMaskIntoConstraints = NO;
    [self.headerCard addSubview:validBadge];

    UILabel *validLabel = [[UILabel alloc] init];
    validLabel.text = self.result.isValid ? @"VIN有效" : @"VIN无效";
    validLabel.font = VDDesignTokens.fontCaption;
    validLabel.textColor = self.result.isValid ? VDDesignTokens.accentOrange : [UIColor systemRedColor];
    validLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [validBadge addSubview:validLabel];

    // 车辆名（车系 + 系列）
    NSString *seriesName = self.result.vehicleType ?: @"";
    // 去掉制造商前缀，只保留纯车型名（如"一汽-大众速腾"→"速腾"）
    if ([seriesName containsString:self.result.manufacturerName]) {
        seriesName = [seriesName stringByReplacingOccurrencesOfString:self.result.manufacturerName withString:@""];
        seriesName = [seriesName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if (seriesName.length == 0) {
        seriesName = self.result.shortDescription ?: @"未知车型";
    }

    UILabel *nameLabel = [[UILabel alloc] init];
    nameLabel.text = seriesName;
    nameLabel.font = VDDesignTokens.fontTitle;
    nameLabel.textColor = VDDesignTokens.textPrimary;
    nameLabel.numberOfLines = 0;
    nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.headerCard addSubview:nameLabel];

    // 制造商 + 年款副标题
    UILabel *subTitleLabel = [[UILabel alloc] init];
    NSMutableString *subText = [NSMutableString string];
    if (self.result.manufacturerName.length > 0) {
        [subText appendString:self.result.manufacturerName];
    }
    if (self.result.year.length > 0 && ![self.result.year isEqualToString:@"未知年份"]) {
        if (subText.length > 0) [subText appendString:@" · "];
        [subText appendFormat:@"%@年款", self.result.year];
    }
    subTitleLabel.text = subText;
    subTitleLabel.font = VDDesignTokens.fontSubhead;
    subTitleLabel.textColor = VDDesignTokens.textDim;
    subTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.headerCard addSubview:subTitleLabel];

    // VIN码（格式化）
    UILabel *vinLabel = [[UILabel alloc] init];
    vinLabel.text = [self formatVINDisplay:self.result.vin];
    vinLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    vinLabel.textColor = VDDesignTokens.accentCyan;
    vinLabel.numberOfLines = 0;
    vinLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.headerCard addSubview:vinLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.headerCard.topAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.headerCard.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.headerCard.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-VDDesignTokens.paddingL],

        [validBadge.topAnchor constraintEqualToAnchor:self.headerCard.topAnchor constant:VDDesignTokens.paddingL],
        [validBadge.leadingAnchor constraintEqualToAnchor:self.headerCard.leadingAnchor constant:VDDesignTokens.paddingL],
        [validBadge.heightAnchor constraintEqualToConstant:24],

        [validLabel.topAnchor constraintEqualToAnchor:validBadge.topAnchor constant:4],
        [validLabel.bottomAnchor constraintEqualToAnchor:validBadge.bottomAnchor constant:-4],
        [validLabel.leadingAnchor constraintEqualToAnchor:validBadge.leadingAnchor constant:VDDesignTokens.paddingS],
        [validLabel.trailingAnchor constraintEqualToAnchor:validBadge.trailingAnchor constant:-VDDesignTokens.paddingS],

    [nameLabel.topAnchor constraintEqualToAnchor:validBadge.bottomAnchor constant:VDDesignTokens.paddingM],
    [nameLabel.leadingAnchor constraintEqualToAnchor:self.headerCard.leadingAnchor constant:VDDesignTokens.paddingL],
    [nameLabel.trailingAnchor constraintEqualToAnchor:self.headerCard.trailingAnchor constant:-VDDesignTokens.paddingL],

    [subTitleLabel.topAnchor constraintEqualToAnchor:nameLabel.bottomAnchor constant:VDDesignTokens.paddingXS],
    [subTitleLabel.leadingAnchor constraintEqualToAnchor:nameLabel.leadingAnchor],

    [vinLabel.topAnchor constraintEqualToAnchor:subTitleLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [vinLabel.leadingAnchor constraintEqualToAnchor:nameLabel.leadingAnchor],
        [vinLabel.trailingAnchor constraintEqualToAnchor:nameLabel.trailingAnchor],
        [vinLabel.bottomAnchor constraintEqualToAnchor:self.headerCard.bottomAnchor constant:-VDDesignTokens.paddingL],
    ]];
}

- (UIView *)createSection:(NSString *)title items:(NSArray<NSDictionary *> *)items {
    UIView *section = [[UIView alloc] init];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = VDDesignTokens.fontHeadline;
    titleLabel.textColor = VDDesignTokens.textPrimary;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [section addSubview:titleLabel];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = VDDesignTokens.cardBackground;
    card.layer.cornerRadius = VDDesignTokens.radiusM;
    card.layer.borderWidth = 0;
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOpacity = 0.05;
    card.layer.shadowOffset = CGSizeMake(0, 1);
    card.layer.shadowRadius = 2;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [section addSubview:card];

    UIStackView *rowStack = [[UIStackView alloc] init];
    rowStack.axis = UILayoutConstraintAxisVertical;
    rowStack.spacing = 0;
    rowStack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:rowStack];

    for (NSInteger i = 0; i < items.count; i++) {
        NSDictionary *item = items[i];
        UIView *row = [[UIView alloc] init];
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [rowStack addArrangedSubview:row];
        
        UILabel *keyLabel = [[UILabel alloc] init];
        keyLabel.text = item[@"label"];
        keyLabel.font = VDDesignTokens.fontSubhead;
        keyLabel.textColor = VDDesignTokens.textDim;
        keyLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:keyLabel];
        
        UILabel *valLabel = [[UILabel alloc] init];
        valLabel.text = item[@"value"];
        valLabel.font = VDDesignTokens.fontSubhead;
        valLabel.textColor = VDDesignTokens.textPrimary;
        valLabel.textAlignment = NSTextAlignmentRight;
        valLabel.numberOfLines = 0;
        valLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:valLabel];
        
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintGreaterThanOrEqualToConstant:44],
            [keyLabel.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:VDDesignTokens.paddingM],
            [keyLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [valLabel.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-VDDesignTokens.paddingM],
            [valLabel.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [valLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:keyLabel.trailingAnchor constant:VDDesignTokens.paddingM],
    ]];

        // 分隔线
        if (i < items.count - 1) {
            UIView *sep = [[UIView alloc] init];
            sep.backgroundColor = VDDesignTokens.border;
            sep.translatesAutoresizingMaskIntoConstraints = NO;
            [row addSubview:sep];
            [NSLayoutConstraint activateConstraints:@[
                [sep.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
                [sep.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:VDDesignTokens.paddingM],
                [sep.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-VDDesignTokens.paddingM],
                [sep.heightAnchor constraintEqualToConstant:0.5],
            ]];
        }
    }

    [NSLayoutConstraint activateConstraints:@[
        [section.heightAnchor constraintGreaterThanOrEqualToConstant:1],
        [titleLabel.topAnchor constraintEqualToAnchor:section.topAnchor],
        [titleLabel.leadingAnchor constraintEqualToAnchor:section.leadingAnchor],
        [titleLabel.trailingAnchor constraintEqualToAnchor:section.trailingAnchor],

        [card.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:VDDesignTokens.paddingS],
        [card.leadingAnchor constraintEqualToAnchor:section.leadingAnchor],
        [card.trailingAnchor constraintEqualToAnchor:section.trailingAnchor],
        [card.bottomAnchor constraintEqualToAnchor:section.bottomAnchor],

        [rowStack.topAnchor constraintEqualToAnchor:card.topAnchor constant:VDDesignTokens.paddingS],
        [rowStack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [rowStack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [rowStack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-VDDesignTokens.paddingS],
    ]];

    return section;
}

- (NSString *)extractSeriesName:(NSString *)vehicleType manufacturer:(NSString *)manufacturer {
    if (!vehicleType || vehicleType.length == 0) return @"—";
    // 去掉制造商前缀，提取纯车系名
    NSString *series = vehicleType;
    if (manufacturer && [series containsString:manufacturer]) {
        series = [series stringByReplacingOccurrencesOfString:manufacturer withString:@""];
        series = [series stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        // 去掉开头的连字符/空格
        if ([series hasPrefix:@"-"]) series = [series substringFromIndex:1];
        series = [series stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    return series.length > 0 ? series : vehicleType;
}

- (NSString *)formattedCategory:(NSString *)category {
    if (!category || category.length == 0) return @"—";
    
    NSDictionary *colorMap = @{
        @"SUV": @"🟦 SUV",
        @"轿车": @"🟩 轿车",
        @"MPV": @"🟨 MPV",
        @"皮卡": @"🟧 皮卡",
        @"微面": @"🟪 微面",
        @"跑车": @"❤️ 跑车",
        @"客车": @"🔵 客车",
        @"其他": @"⚪ 其他",
    };
    return colorMap[category] ?: [NSString stringWithFormat:@"%@", category];
}

- (NSString *)formatVINDisplay:(NSString *)vin {
    if (!vin || vin.length != 17) return vin ?: @"";
    NSMutableString *str = [NSMutableString string];
    for (NSInteger i = 0; i < 17; i++) {
        [str appendFormat:@"%C", [vin characterAtIndex:i]];
        if ((i + 1) % 4 == 0 && i < 16) {
            [str appendString:@"\n"];
        }
    }
    return [str copy];
}

- (void)backTapped {
    // 如果在导航栈中，用 pop 回上一页
    if (self.navigationController && self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    }
    // 否则如果是 modal present 的，用 dismiss
    else if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

@end
