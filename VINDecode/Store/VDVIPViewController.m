#import "VDVIPViewController.h"
#import "VDStoreManager.h"
#import "VDDesignTokens.h"
#import <StoreKit/StoreKit.h>

@interface VDVIPViewController () <UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UITableView *planTable;
@property (nonatomic, strong) UIButton *buyBtn;
@property (nonatomic, strong) UIButton *restoreBtn;
@property (nonatomic, strong) UIButton *closeBtn;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) NSArray<SKProduct *> *products;
@property (nonatomic, strong) SKProduct *selectedProduct;

@end

@implementation VDVIPViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.7];
    [self setupUI];
    [self loadProducts];
    [self updateStatus];
}

- (void)setupUI {
    CGFloat p = VDDesignTokens.paddingL;

    // 关闭按钮
    self.closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.closeBtn setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    self.closeBtn.tintColor = VDDesignTokens.textDim;
    self.closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.closeBtn];

    // 卡片
    self.cardView = [[UIView alloc] init];
    self.cardView.backgroundColor = VDDesignTokens.cardBackground;
    self.cardView.layer.cornerRadius = VDDesignTokens.radiusXL;
    self.cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.cardView];

    // 图标
    UIImageView *iconView = [[UIImageView alloc] init];
    iconView.image = [UIImage systemImageNamed:@"crown.fill"];
    iconView.tintColor = [UIColor colorWithRed:1.0 green:0.84 blue:0.0 alpha:1.0];
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:iconView];

    // 标题
    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = @"开通 VIN 解码会员";
    self.titleLabel.font = VDDesignTokens.fontTitle;
    self.titleLabel.textColor = VDDesignTokens.textPrimary;
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:self.titleLabel];

    // 副标题
    UILabel *subLabel = [[UILabel alloc] init];
    subLabel.text = @"无限次使用，随时取消";
    subLabel.font = VDDesignTokens.fontSubhead;
    subLabel.textColor = VDDesignTokens.textDim;
    subLabel.textAlignment = NSTextAlignmentCenter;
    subLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:subLabel];

    // 分割线
    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = VDDesignTokens.border;
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:divider];

    // 套餐表格
    self.planTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.planTable.delegate = self;
    self.planTable.dataSource = self;
    self.planTable.backgroundColor = [UIColor clearColor];
    self.planTable.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.planTable.scrollEnabled = NO;
    self.planTable.translatesAutoresizingMaskIntoConstraints = NO;
    [self.planTable registerClass:[UITableViewCell class] forCellReuseIdentifier:@"PlanCell"];
    [self.cardView addSubview:self.planTable];

    // 状态标签
    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = VDDesignTokens.fontCaption;
    self.statusLabel.textColor = VDDesignTokens.textDim;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardView addSubview:self.statusLabel];

    // 购买按钮
    self.buyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.buyBtn setTitle:@"立即订阅" forState:UIControlStateNormal];
    [self.buyBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.buyBtn.titleLabel.font = VDDesignTokens.fontHeadline;
    self.buyBtn.backgroundColor = VDDesignTokens.primaryBlue;
    self.buyBtn.layer.cornerRadius = VDDesignTokens.radiusM;
    self.buyBtn.translatesAutoresizingMaskIntoConstraints = NO;
    self.buyBtn.enabled = NO;
    [self.buyBtn addTarget:self action:@selector(buyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.cardView addSubview:self.buyBtn];

    // 恢复按钮
    self.restoreBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.restoreBtn setTitle:@"恢复购买" forState:UIControlStateNormal];
    [self.restoreBtn setTitleColor:VDDesignTokens.textDim forState:UIControlStateNormal];
    self.restoreBtn.titleLabel.font = VDDesignTokens.fontCaption;
    self.restoreBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.restoreBtn addTarget:self action:@selector(restoreTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.cardView addSubview:self.restoreBtn];

    // 套餐高度
    CGFloat planH = 110;

    // 布局
    [NSLayoutConstraint activateConstraints:@[
        // 关闭按钮
        [self.closeBtn.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:p],
        [self.closeBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],
        [self.closeBtn.widthAnchor constraintEqualToConstant:44],
        [self.closeBtn.heightAnchor constraintEqualToConstant:44],

        // 卡片
        [self.cardView.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-20],
        [self.cardView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:p],
        [self.cardView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],

        // 图标
        [iconView.topAnchor constraintEqualToAnchor:self.cardView.topAnchor constant:VDDesignTokens.paddingXL + 10],
        [iconView.centerXAnchor constraintEqualToAnchor:self.cardView.centerXAnchor],
        [iconView.widthAnchor constraintEqualToConstant:48],
        [iconView.heightAnchor constraintEqualToConstant:48],

        // 标题
        [self.titleLabel.topAnchor constraintEqualToAnchor:iconView.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.titleLabel.centerXAnchor constraintEqualToAnchor:self.cardView.centerXAnchor],

        // 副标题
        [subLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:VDDesignTokens.paddingXS],
        [subLabel.centerXAnchor constraintEqualToAnchor:self.cardView.centerXAnchor],

        // 分割线
        [divider.topAnchor constraintEqualToAnchor:subLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [divider.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:p],
        [divider.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-p],
        [divider.heightAnchor constraintEqualToConstant:1],

        // 套餐表格
        [self.planTable.topAnchor constraintEqualToAnchor:divider.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.planTable.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:p],
        [self.planTable.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-p],
        [self.planTable.heightAnchor constraintEqualToConstant:planH],

        // 状态
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.planTable.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:p],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-p],

        // 购买按钮
        [self.buyBtn.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.buyBtn.leadingAnchor constraintEqualToAnchor:self.cardView.leadingAnchor constant:p],
        [self.buyBtn.trailingAnchor constraintEqualToAnchor:self.cardView.trailingAnchor constant:-p],
        [self.buyBtn.heightAnchor constraintEqualToConstant:52],

        // 恢复
        [self.restoreBtn.topAnchor constraintEqualToAnchor:self.buyBtn.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.restoreBtn.centerXAnchor constraintEqualToAnchor:self.cardView.centerXAnchor],
        [self.restoreBtn.bottomAnchor constraintEqualToAnchor:self.cardView.bottomAnchor constant:-VDDesignTokens.paddingL],
    ]];
}

#pragma mark - 数据加载

- (void)loadProducts {
    self.statusLabel.text = @"加载中...";
    self.statusLabel.textColor = VDDesignTokens.textDim;

    __weak typeof(self) weakSelf = self;
    [[VDStoreManager shared] loadProductsWithCompletion:^(NSArray<SKProduct *> * _Nonnull products) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.products = products;
            [weakSelf.planTable reloadData];

            if (products.count > 0) {
                // 默认选中年卡（划算）
                weakSelf.selectedProduct = products.count >= 2 ? products[1] : products[0];
                [weakSelf.planTable selectRowAtIndexPath:[NSIndexPath indexPathForRow:(products.count >= 2 ? 1 : 0) inSection:0] animated:NO scrollPosition:UITableViewScrollPositionNone];
                [weakSelf updateBuyButton];
                weakSelf.statusLabel.text = @"请选择订阅套餐";
            } else {
                weakSelf.statusLabel.text = @"加载失败，请检查网络";
            }
        });
    }];
}

- (void)updateStatus {
    VDStoreManager *store = VDStoreManager.shared;

    if (store.isVIPUnlocked) {
        [self.buyBtn setTitle:@"已订阅 ✓" forState:UIControlStateNormal];
        self.buyBtn.backgroundColor = VDDesignTokens.accentCyan;
        self.buyBtn.enabled = NO;
        self.planTable.hidden = YES;
        self.statusLabel.text = [NSString stringWithFormat:@"%@", [store subscriptionDescription]];
        self.statusLabel.textColor = VDDesignTokens.accentCyan;
    } else {
        NSInteger remaining = store.freeLimitPerDay - store.todayFreeCount;
        if (remaining > 0) {
            self.statusLabel.text = [NSString stringWithFormat:@"今日剩余 %ld 次免费机会", (long)remaining];
        } else {
            self.statusLabel.text = @"今日免费次数已用完";
        }
        self.statusLabel.textColor = VDDesignTokens.textDim;
    }
}

- (void)updateBuyButton {
    if (!self.selectedProduct) {
        [self.buyBtn setTitle:@"请选择套餐" forState:UIControlStateNormal];
        self.buyBtn.enabled = NO;
        self.buyBtn.backgroundColor = VDDesignTokens.textDim;
        return;
    }

    NSString *price = [self priceStringForProduct:self.selectedProduct];
    [self.buyBtn setTitle:[NSString stringWithFormat:@"订阅 %@", price] forState:UIControlStateNormal];
    self.buyBtn.enabled = YES;
    self.buyBtn.backgroundColor = VDDesignTokens.primaryBlue;
}

- (NSString *)priceStringForProduct:(SKProduct *)product {
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    formatter.numberStyle = NSNumberFormatterCurrencyStyle;
    formatter.locale = product.priceLocale;
    return [formatter stringFromNumber:product.price];
}

- (NSString *)periodStringForProduct:(SKProduct *)product {
    if ([product.productIdentifier isEqualToString:kVDProductIDYearly]) {
        return @"年卡";
    } else if ([product.productIdentifier isEqualToString:kVDProductIDMonthly]) {
        return @"月卡";
    }
    return @"";
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.products.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"PlanCell" forIndexPath:indexPath];
    cell.backgroundColor = [UIColor clearColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    // 清除旧视图
    for (UIView *sub in cell.contentView.subviews) {
        [sub removeFromSuperview];
    }

    SKProduct *product = self.products[indexPath.row];
    BOOL isYearly = [product.productIdentifier isEqualToString:kVDProductIDYearly];
    BOOL isSelected = [product isEqual:self.selectedProduct];

    CGFloat p = VDDesignTokens.paddingS;

    // 容器
    UIView *container = [[UIView alloc] init];
    container.backgroundColor = isSelected ? [VDDesignTokens.primaryBlue colorWithAlphaComponent:0.15] : VDDesignTokens.background;
    container.layer.cornerRadius = VDDesignTokens.radiusM;
    container.layer.borderWidth = isSelected ? 2 : 1;
    container.layer.borderColor = isSelected ? VDDesignTokens.primaryBlue.CGColor : VDDesignTokens.border.CGColor;
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:container];

    // 推荐标签（年卡）
    UILabel *badge = [[UILabel alloc] init];
    if (isYearly) {
        badge.text = @" 推荐 ";
        badge.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
        badge.textColor = [UIColor whiteColor];
        badge.backgroundColor = VDDesignTokens.accentOrange;
        badge.layer.cornerRadius = 4;
        badge.clipsToBounds = YES;
        badge.textAlignment = NSTextAlignmentCenter;
    }
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:badge];

    // 套餐名
    UILabel *nameLabel = [[UILabel alloc] init];
    nameLabel.text = isYearly ? @"年卡会员" : @"月卡会员";
    nameLabel.font = VDDesignTokens.fontHeadline;
    nameLabel.textColor = VDDesignTokens.textPrimary;
    nameLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:nameLabel];

    // 价格
    UILabel *priceLabel = [[UILabel alloc] init];
    priceLabel.text = [self priceStringForProduct:product];
    priceLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    priceLabel.textColor = isSelected ? VDDesignTokens.primaryBlue : VDDesignTokens.textPrimary;
    priceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:priceLabel];

    // 月均价格（年卡显示）
    UILabel *subPriceLabel = [[UILabel alloc] init];
    if (isYearly) {
        subPriceLabel.text = @"月均约¥4.17";
        subPriceLabel.font = VDDesignTokens.fontCaption;
        subPriceLabel.textColor = VDDesignTokens.textDim;
    }
    subPriceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:subPriceLabel];

    // 选中图标
    UIImageView *checkView = [[UIImageView alloc] init];
    if (isSelected) {
        checkView.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
        checkView.tintColor = VDDesignTokens.primaryBlue;
    } else {
        checkView.image = [UIImage systemImageNamed:@"circle"];
        checkView.tintColor = VDDesignTokens.textDim;
    }
    checkView.contentMode = UIViewContentModeScaleAspectFit;
    checkView.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:checkView];

    // 布局
    [NSLayoutConstraint activateConstraints:@[
        [container.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:4],
        [container.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:p],
        [container.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-p],
        [container.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-4],

        [badge.topAnchor constraintEqualToAnchor:container.topAnchor constant:8],
        [badge.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:10],

        [checkView.centerYAnchor constraintEqualToAnchor:container.centerYAnchor],
        [checkView.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-10],
        [checkView.widthAnchor constraintEqualToConstant:24],
        [checkView.heightAnchor constraintEqualToConstant:24],

        [nameLabel.topAnchor constraintEqualToAnchor:container.topAnchor constant:12],
        [nameLabel.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:10],

        [priceLabel.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-12],
        [priceLabel.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:10],

        [subPriceLabel.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-14],
        [subPriceLabel.leadingAnchor constraintEqualToAnchor:priceLabel.trailingAnchor constant:8],
    ]];

    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 50;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    self.selectedProduct = self.products[indexPath.row];
    [tableView reloadData];
    [self updateBuyButton];
}

#pragma mark - Actions

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)buyTapped {
    if (!self.selectedProduct) return;
    if (VDStoreManager.shared.isVIPUnlocked) return;

    [self setPurchasing:YES];
    self.statusLabel.text = @"正在连接 App Store...";
    self.statusLabel.textColor = VDDesignTokens.accentCyan;

    __weak typeof(self) weakSelf = self;
    [[VDStoreManager shared] purchaseProduct:self.selectedProduct completion:^(BOOL success, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf setPurchasing:NO];

            if (success) {
                [weakSelf handlePurchaseSuccess];
            } else {
                [weakSelf handlePurchaseFailure:error];
            }
        });
    }];
}

- (void)restoreTapped {
    self.statusLabel.text = @"正在恢复购买...";
    self.statusLabel.textColor = VDDesignTokens.accentCyan;
    self.buyBtn.enabled = NO;

    __weak typeof(self) weakSelf = self;
    [[VDStoreManager shared] restorePurchases:^(BOOL success, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (success) {
                [weakSelf handlePurchaseSuccess];
            } else {
                weakSelf.statusLabel.text = error.localizedDescription ?: @"恢复失败，请稍后重试";
                weakSelf.statusLabel.textColor = VDDesignTokens.accentOrange;
                [weakSelf updateBuyButton];
            }
        });
    }];
}

- (void)setPurchasing:(BOOL)purchasing {
    self.buyBtn.enabled = !purchasing && self.selectedProduct != nil;
    self.restoreBtn.enabled = !purchasing;
    if (purchasing) {
        [self.buyBtn setTitle:@"订阅中..." forState:UIControlStateNormal];
    } else {
        [self updateBuyButton];
    }
}

- (void)handlePurchaseSuccess {
    [self updateStatus];
    self.statusLabel.text = @"订阅成功，感谢您的支持！";
    self.statusLabel.textColor = VDDesignTokens.accentCyan;

    // 延迟关闭
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self dismissViewControllerAnimated:YES completion:nil];
    });
}

- (void)handlePurchaseFailure:(NSError *)error {
    if (error.code == 2 && [error.domain isEqualToString:@"SKErrorDomain"]) {
        // 用户取消
        self.statusLabel.text = @"已取消订阅";
    } else {
        self.statusLabel.text = error.localizedDescription ?: @"订阅失败，请稍后重试";
    }
    self.statusLabel.textColor = VDDesignTokens.accentOrange;
    [self updateBuyButton];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *t = touches.anyObject;
    CGPoint pt = [t locationInView:self.view];
    if (!CGRectContainsPoint(self.cardView.frame, pt)) {
        [self closeTapped];
    }
}

@end
