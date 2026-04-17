#import "VDHomeViewController.h"
#import "VDDesignTokens.h"
#import "VDHistoryManager.h"
#import "VDVINDecoder.h"
#import "VDScanViewController.h"
#import "VDPhotoViewController.h"
#import "VDManualInputViewController.h"
#import "VDVINResultViewController.h"
#import "VDHistoryViewController.h"
#import "VDStoreManager.h"
#import "VDVIPViewController.h"

@interface VDHomeViewController () <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIStackView *entryStack;
@property (nonatomic, strong) UIView *historySection;
@property (nonatomic, strong) UILabel *historyTitleLabel;
@property (nonatomic, strong) UICollectionView *historyCollectionView;
@property (nonatomic, strong) UIView *emptyHistoryView;
@property (nonatomic, strong) NSArray<VDHistoryItem *> *historyItems;
@end

@implementation VDHomeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = VDDesignTokens.background;
    self.historyItems = [[VDHistoryManager shared] allHistory];
    [self setupUI];
    
    // 监听图片识别成功通知，负责展示结果页
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handlePhotoDidRecognize:) name:@"kVDPhotoDidRecognizeNotification" object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = YES;
    self.historyItems = [[VDHistoryManager shared] allHistory];
    [self updateHistorySection];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

/// 处理图片识别成功通知：关闭PhotoVC后展示结果页
- (void)handlePhotoDidRecognize:(NSNotification *)note {
    NSString *vin = note.userInfo[@"vin"];
    if (!vin || vin.length == 0) return;
    
    // 延迟一点等PhotoVC dismiss动画完成
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        VDVINResult *result = [VDVINDecoder decodeEnhanced:vin];
        VDVINResultViewController *resultVC = [[VDVINResultViewController alloc] initWithResult:result];
        resultVC.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:resultVC animated:YES completion:nil];
    });
}

#pragma mark - UI

- (void)setupUI {
    // 滚动视图
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scrollView];

    self.contentView = [[UIView alloc] init];
    self.contentView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentView];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.contentView.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor],
        [self.contentView.leadingAnchor constraintEqualToAnchor:self.scrollView.leadingAnchor],
        [self.contentView.trailingAnchor constraintEqualToAnchor:self.scrollView.trailingAnchor],
        [self.contentView.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor],
        [self.contentView.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor],
    ]];

    // 顶部标题
    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = @"VIN查询";
    self.titleLabel.font = VDDesignTokens.fontLargeTitle;
    self.titleLabel.textColor = VDDesignTokens.textPrimary;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.titleLabel];

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.text = @"快速识别车辆信息";
    self.subtitleLabel.font = VDDesignTokens.fontSubhead;
    self.subtitleLabel.textColor = VDDesignTokens.textDim;
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.subtitleLabel];

    // 三大入口
    self.entryStack = [[UIStackView alloc] init];
    self.entryStack.axis = UILayoutConstraintAxisVertical;
    self.entryStack.spacing = VDDesignTokens.paddingM;
    self.entryStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.entryStack];

    // 扫描相机
    [self.entryStack addArrangedSubview:[self createEntryCard:@"scan"
                                                        title:@"扫描识别"
                                                     subtitle:@"用相机扫描VIN码"
                                                     iconName:@"camera.fill"
                                                        color:VDDesignTokens.primaryBlue
                                                       action:@selector(openScan)]];

    // 拍照识别
    [self.entryStack addArrangedSubview:[self createEntryCard:@"photo"
                                                        title:@"图片识别"
                                                     subtitle:@"从相册选取车辆图片"
                                                     iconName:@"photo.fill"
                                                        color:VDDesignTokens.primaryPurple
                                                       action:@selector(openPhoto)]];

    // 手动输入
    [self.entryStack addArrangedSubview:[self createEntryCard:@"manual"
                                                        title:@"手动输入"
                                                     subtitle:@"直接输入17位VIN码"
                                                     iconName:@"keyboard.fill"
                                                        color:VDDesignTokens.accentCyan
                                                       action:@selector(openManual)]];

    // 历史记录区
    [self setupHistorySection];

    [NSLayoutConstraint activateConstraints:@[
        [self.titleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:VDDesignTokens.paddingL],
        [self.titleLabel.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],
        [self.subtitleLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:VDDesignTokens.paddingS],
        [self.subtitleLabel.centerXAnchor constraintEqualToAnchor:self.contentView.centerXAnchor],

        [self.entryStack.topAnchor constraintEqualToAnchor:self.subtitleLabel.bottomAnchor constant:VDDesignTokens.paddingXL],
        [self.entryStack.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.entryStack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-VDDesignTokens.paddingL],
    ]];
}

- (void)setupHistorySection {
    self.historySection = [[UIView alloc] init];
    self.historySection.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.historySection];

    self.historyTitleLabel = [[UILabel alloc] init];
    self.historyTitleLabel.text = @"查询历史";
    self.historyTitleLabel.font = VDDesignTokens.fontHeadline;
    self.historyTitleLabel.textColor = VDDesignTokens.textPrimary;
    self.historyTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.historySection addSubview:self.historyTitleLabel];

    UIButton *moreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [moreBtn setTitle:@"全部" forState:UIControlStateNormal];
    [moreBtn setTitleColor:VDDesignTokens.accentCyan forState:UIControlStateNormal];
    moreBtn.titleLabel.font = VDDesignTokens.fontSubhead;
    moreBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [moreBtn addTarget:self action:@selector(openHistory) forControlEvents:UIControlEventTouchUpInside];
    [self.historySection addSubview:moreBtn];

    // 历史列表 CollectionView（横向）
    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
    layout.itemSize = CGSizeMake(200, 90);
    layout.minimumInteritemSpacing = VDDesignTokens.paddingS;
    layout.sectionInset = UIEdgeInsetsMake(0, 0, 0, VDDesignTokens.paddingL);

    self.historyCollectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.historyCollectionView.backgroundColor = [UIColor clearColor];
    self.historyCollectionView.showsHorizontalScrollIndicator = NO;
    self.historyCollectionView.dataSource = self;
    self.historyCollectionView.delegate = self;
    self.historyCollectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.historyCollectionView registerClass:[UICollectionViewCell class] forCellWithReuseIdentifier:@"HistoryCell"];
    [self.historySection addSubview:self.historyCollectionView];

    // 空态视图
    self.emptyHistoryView = [[UIView alloc] init];
    self.emptyHistoryView.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyHistoryView.hidden = YES;
    [self.historySection addSubview:self.emptyHistoryView];

    UIImageView *emptyIcon = [[UIImageView alloc] init];
    emptyIcon.image = [UIImage systemImageNamed:@"clock.arrow.circlepath"];
    emptyIcon.tintColor = VDDesignTokens.textDim;
    emptyIcon.contentMode = UIViewContentModeScaleAspectFit;
    emptyIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyHistoryView addSubview:emptyIcon];

    UILabel *emptyLabel = [[UILabel alloc] init];
    emptyLabel.text = @"暂无查询记录";
    emptyLabel.font = VDDesignTokens.fontSubhead;
    emptyLabel.textColor = VDDesignTokens.textDim;
    emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyHistoryView addSubview:emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.historySection.topAnchor constraintEqualToAnchor:self.entryStack.bottomAnchor constant:VDDesignTokens.paddingXL],
        [self.historySection.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [self.historySection.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        [self.historySection.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-VDDesignTokens.paddingXL],

        [self.historyTitleLabel.topAnchor constraintEqualToAnchor:self.historySection.topAnchor],
        [self.historyTitleLabel.leadingAnchor constraintEqualToAnchor:self.historySection.leadingAnchor constant:VDDesignTokens.paddingL],

        [moreBtn.centerYAnchor constraintEqualToAnchor:self.historyTitleLabel.centerYAnchor],
        [moreBtn.trailingAnchor constraintEqualToAnchor:self.historySection.trailingAnchor constant:-VDDesignTokens.paddingL],

        [self.historyCollectionView.topAnchor constraintEqualToAnchor:self.historyTitleLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.historyCollectionView.leadingAnchor constraintEqualToAnchor:self.historySection.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.historyCollectionView.trailingAnchor constraintEqualToAnchor:self.historySection.trailingAnchor constant:-VDDesignTokens.paddingL],
        [self.historyCollectionView.heightAnchor constraintEqualToConstant:90],
        [self.historyCollectionView.bottomAnchor constraintEqualToAnchor:self.historySection.bottomAnchor],

        [self.emptyHistoryView.topAnchor constraintEqualToAnchor:self.historyTitleLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.emptyHistoryView.leadingAnchor constraintEqualToAnchor:self.historySection.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.emptyHistoryView.heightAnchor constraintEqualToConstant:60],

        [emptyIcon.leadingAnchor constraintEqualToAnchor:self.emptyHistoryView.leadingAnchor],
        [emptyIcon.centerYAnchor constraintEqualToAnchor:self.emptyHistoryView.centerYAnchor],
        [emptyIcon.widthAnchor constraintEqualToConstant:24],
        [emptyIcon.heightAnchor constraintEqualToConstant:24],

        [emptyLabel.leadingAnchor constraintEqualToAnchor:emptyIcon.trailingAnchor constant:VDDesignTokens.paddingS],
        [emptyLabel.centerYAnchor constraintEqualToAnchor:self.emptyHistoryView.centerYAnchor],
    ]];

    [self updateHistorySection];
}

- (void)updateHistorySection {
    BOOL hasHistory = self.historyItems.count > 0;
    self.historyCollectionView.hidden = !hasHistory;
    self.emptyHistoryView.hidden = hasHistory;
    [self.historyCollectionView reloadData];
}

#pragma mark - 入口卡片

- (UIView *)createEntryCard:(NSString *)tag
                      title:(NSString *)title
                   subtitle:(NSString *)subtitle
                   iconName:(NSString *)iconName
                      color:(UIColor *)color
                     action:(SEL)action {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = VDDesignTokens.cardBackground;
    card.layer.cornerRadius = VDDesignTokens.radiusM;
    card.layer.borderWidth = 0;
    card.layer.shadowColor = [UIColor blackColor].CGColor;
    card.layer.shadowOpacity = 0.1;
    card.layer.shadowOffset = CGSizeMake(0, 2);
    card.layer.shadowRadius = 4;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.tag = [tag hash];

    // 图标
    UIImageView *iconView = [[UIImageView alloc] init];
    iconView.image = [UIImage systemImageNamed:iconName];
    iconView.tintColor = color;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:iconView];

    // 标题
    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = title;
    titleLabel.font = VDDesignTokens.fontHeadline;
    titleLabel.textColor = VDDesignTokens.textPrimary;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:titleLabel];

    // 副标题
    UILabel *subLabel = [[UILabel alloc] init];
    subLabel.text = subtitle;
    subLabel.font = VDDesignTokens.fontCaption;
    subLabel.textColor = VDDesignTokens.textDim;
    subLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:subLabel];

    // 右箭头
    UIImageView *arrowView = [[UIImageView alloc] init];
    arrowView.image = [UIImage systemImageNamed:@"chevron.right"];
    arrowView.tintColor = VDDesignTokens.textDim;
    arrowView.contentMode = UIViewContentModeScaleAspectFit;
    arrowView.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:arrowView];

    [NSLayoutConstraint activateConstraints:@[
        [card.heightAnchor constraintEqualToConstant:80],

        [iconView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:VDDesignTokens.paddingM],
        [iconView.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [iconView.widthAnchor constraintEqualToConstant:32],
        [iconView.heightAnchor constraintEqualToConstant:32],

        [titleLabel.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:VDDesignTokens.paddingM],
        [titleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:VDDesignTokens.paddingM],
        [titleLabel.trailingAnchor constraintEqualToAnchor:arrowView.leadingAnchor constant:-VDDesignTokens.paddingS],

        [subLabel.leadingAnchor constraintEqualToAnchor:titleLabel.leadingAnchor],
        [subLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:4],
        [subLabel.trailingAnchor constraintEqualToAnchor:arrowView.leadingAnchor constant:-VDDesignTokens.paddingS],

        [arrowView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-VDDesignTokens.paddingM],
        [arrowView.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [arrowView.widthAnchor constraintEqualToConstant:16],
        [arrowView.heightAnchor constraintEqualToConstant:24],
    ]];

    // 点击手势
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:action];
    [card addGestureRecognizer:tap];
    card.userInteractionEnabled = YES;

    // 添加点击动画效果
    [self addTouchEffect:card];

    return card;
}

- (void)addTouchEffect:(UIView *)view {
    view.userInteractionEnabled = YES;
    
    // 已经有点击手势，只需要添加动画效果
    // 可以在点击时添加动画
}

#pragma mark - Actions

- (void)openScan {
    if (![self checkAndShowVIPIfNeeded]) return;

    VDScanViewController *vc = [[VDScanViewController alloc] init];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)openPhoto {
    if (![self checkAndShowVIPIfNeeded]) return;

    VDPhotoViewController *vc = [[VDPhotoViewController alloc] init];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:YES completion:nil];
}

/// 检查内购限制，未VIP且超限则弹出VIP购买页
/// @return YES=允许使用 NO=弹出VIP页
- (BOOL)checkAndShowVIPIfNeeded {
    VDStoreManager *store = VDStoreManager.shared;
    if (store.isVIPUnlocked) return YES;

    // 打开扫描页不扣次数，只在成功解析出结果时才扣（在 VDVINResultViewController 中处理）
    return YES;
}

- (void)openManual {
    VDManualInputViewController *vc = [[VDManualInputViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openHistory {
    VDHistoryViewController *vc = [[VDHistoryViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - UICollectionView DataSource / Delegate

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return MIN(self.historyItems.count, 10);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"HistoryCell" forIndexPath:indexPath];

    // 清理旧内容
    for (UIView *sub in cell.contentView.subviews) {
        [sub removeFromSuperview];
    }

    cell.contentView.backgroundColor = VDDesignTokens.cardBackground;
    cell.contentView.layer.cornerRadius = VDDesignTokens.radiusM;
    cell.contentView.layer.borderWidth = 1;
    cell.contentView.layer.borderColor = VDDesignTokens.border.CGColor;

    VDHistoryItem *item = self.historyItems[indexPath.item];

    UILabel *vinLabel = [[UILabel alloc] init];
    vinLabel.text = [self formatVIN:item.vin];
    vinLabel.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
    vinLabel.textColor = VDDesignTokens.textPrimary;
    vinLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:vinLabel];

    UILabel *summaryLabel = [[UILabel alloc] init];
    summaryLabel.text = item.summary ?: @"未知车辆";
    summaryLabel.font = VDDesignTokens.fontCaption;
    summaryLabel.textColor = VDDesignTokens.textDim;
    summaryLabel.numberOfLines = 2;
    summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:summaryLabel];

    UILabel *dateLabel = [[UILabel alloc] init];
    dateLabel.text = [self formatDate:item.queriedAt];
    dateLabel.font = VDDesignTokens.fontCaption;
    dateLabel.textColor = VDDesignTokens.textDim;
    dateLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:dateLabel];

    [NSLayoutConstraint activateConstraints:@[
        [vinLabel.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:VDDesignTokens.paddingS + 2],
        [vinLabel.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:VDDesignTokens.paddingS],
        [vinLabel.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-VDDesignTokens.paddingS],

        [summaryLabel.topAnchor constraintEqualToAnchor:vinLabel.bottomAnchor constant:4],
        [summaryLabel.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:VDDesignTokens.paddingS],
        [summaryLabel.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-VDDesignTokens.paddingS],

        [dateLabel.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-VDDesignTokens.paddingS - 2],
        [dateLabel.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:VDDesignTokens.paddingS],
    ]];

    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    VDHistoryItem *item = self.historyItems[indexPath.item];
    VDVINResult *result = [VDVINDecoder decodeEnhanced:item.vin];
    VDVINResultViewController *vc = [[VDVINResultViewController alloc] initWithResult:result];
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - 辅助方法

- (NSString *)formatVIN:(NSString *)vin {
    if (vin.length > 8) {
        return [NSString stringWithFormat:@"%@...%@",
                [vin substringToIndex:4],
                [vin substringFromIndex:vin.length - 4]];
    }
    return vin;
}

- (NSString *)formatDate:(NSDate *)date {
    if (!date) return @"";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"MM/dd HH:mm";
    return [fmt stringFromDate:date];
}

@end
