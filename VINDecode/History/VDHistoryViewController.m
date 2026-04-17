#import "VDHistoryViewController.h"
#import "VDDesignTokens.h"
#import "VDHistoryManager.h"
#import "VDVINDecoder.h"
#import "VDVINResultViewController.h"

@interface VDHistoryViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIButton *backBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) NSArray<VDHistoryItem *> *historyItems;
@end

@implementation VDHistoryViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = VDDesignTokens.background;
    self.historyItems = [[VDHistoryManager shared] allHistory];
    [self setupUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = YES;
    self.historyItems = [[VDHistoryManager shared] allHistory];
    [self.tableView reloadData];
    [self updateEmptyState];
}

#pragma mark - UI

- (void)setupUI {
    // 顶部栏
    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = VDDesignTokens.background;
    self.topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.topBar];

    
    
    
    self.backBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImage *arrowImg = [UIImage systemImageNamed:@"chevron.left"];
    [self.backBtn setImage:arrowImg forState:UIControlStateNormal];
    self.backBtn.tintColor = VDDesignTokens.accentCyan;
    self.backBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.backBtn];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = @"查询历史";
    self.titleLabel.font = VDDesignTokens.fontTitle;
    self.titleLabel.textColor = VDDesignTokens.textPrimary;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.topBar addSubview:self.titleLabel];

    UIButton *clearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [clearBtn setTitle:@"清空" forState:UIControlStateNormal];
    [clearBtn setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    clearBtn.titleLabel.font = VDDesignTokens.fontSubhead;
    clearBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [clearBtn addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:clearBtn];

    // 表格
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"Cell"];
    [self.view addSubview:self.tableView];

    // 空态
    self.emptyView = [[UIView alloc] init];
    self.emptyView.hidden = YES;
    self.emptyView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.emptyView];

    UIImageView *emptyIcon = [[UIImageView alloc] init];
    emptyIcon.image = [UIImage systemImageNamed:@"clock.arrow.circlepath"];
    emptyIcon.tintColor = VDDesignTokens.textDim;
    emptyIcon.contentMode = UIViewContentModeScaleAspectFit;
    emptyIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyView addSubview:emptyIcon];

    UILabel *emptyLabel = [[UILabel alloc] init];
    emptyLabel.text = @"暂无查询记录";
    emptyLabel.font = VDDesignTokens.fontBody;
    emptyLabel.textColor = VDDesignTokens.textDim;
    emptyLabel.textAlignment = NSTextAlignmentCenter;
    emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyView addSubview:emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.topBar.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.topBar.heightAnchor constraintEqualToConstant:88],

        [self.backBtn.leadingAnchor constraintEqualToAnchor:self.topBar.leadingAnchor constant:VDDesignTokens.paddingM - 4],
        [self.backBtn.bottomAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:-VDDesignTokens.paddingS],
        [self.backBtn.widthAnchor constraintEqualToConstant:44],
        [self.backBtn.heightAnchor constraintEqualToConstant:44],

        
        [self.titleLabel.centerXAnchor constraintEqualToAnchor:self.topBar.centerXAnchor],
        [self.titleLabel.bottomAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:-VDDesignTokens.paddingS + 2],

        [clearBtn.trailingAnchor constraintEqualToAnchor:self.topBar.trailingAnchor constant:-VDDesignTokens.paddingL],
        [clearBtn.centerYAnchor constraintEqualToAnchor:self.titleLabel.centerYAnchor],

        [self.tableView.topAnchor constraintEqualToAnchor:self.topBar.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.emptyView.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.emptyView.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],

        [emptyIcon.centerXAnchor constraintEqualToAnchor:self.emptyView.centerXAnchor],
        [emptyIcon.topAnchor constraintEqualToAnchor:self.emptyView.topAnchor],
        [emptyIcon.widthAnchor constraintEqualToConstant:48],
        [emptyIcon.heightAnchor constraintEqualToConstant:48],

        [emptyLabel.topAnchor constraintEqualToAnchor:emptyIcon.bottomAnchor constant:VDDesignTokens.paddingM],
        [emptyLabel.centerXAnchor constraintEqualToAnchor:self.emptyView.centerXAnchor],
        [emptyLabel.bottomAnchor constraintEqualToAnchor:self.emptyView.bottomAnchor],
    ]];

    [self updateEmptyState];
}

- (void)updateEmptyState {
    BOOL isEmpty = self.historyItems.count == 0;
    self.emptyView.hidden = !isEmpty;
    self.tableView.hidden = isEmpty;
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.historyItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"Cell" forIndexPath:indexPath];
    cell.backgroundColor = [UIColor clearColor];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    
    for (UIView *sub in cell.contentView.subviews) {
        [sub removeFromSuperview];
    }
    
    VDHistoryItem *item = self.historyItems[indexPath.row];
    
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = VDDesignTokens.cardBackground;
    card.layer.cornerRadius = VDDesignTokens.radiusM;
    card.layer.borderWidth = 1;
    card.layer.borderColor = VDDesignTokens.border.CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:card];
    
    // VIN
    UILabel *vinLabel = [[UILabel alloc] init];
    vinLabel.text = item.vin;
    vinLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    vinLabel.textColor = VDDesignTokens.textPrimary;
    vinLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:vinLabel];
    
    // 摘要
    UILabel *summaryLabel = [[UILabel alloc] init];
    summaryLabel.text = item.summary ?: @"未知车辆";
    summaryLabel.font = VDDesignTokens.fontSubhead;
    summaryLabel.textColor = VDDesignTokens.textDim;
    summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:summaryLabel];
    
    // 时间
    UILabel *dateLabel = [[UILabel alloc] init];
    dateLabel.text = [self formatDate:item.queriedAt];
    dateLabel.font = VDDesignTokens.fontCaption;
    dateLabel.textColor = VDDesignTokens.textDim;
    dateLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:dateLabel];
    
    // 来源
    UILabel *sourceLabel = [[UILabel alloc] init];
    sourceLabel.text = [self sourceText:item.source];
    sourceLabel.font = VDDesignTokens.fontCaption;
    sourceLabel.textColor = VDDesignTokens.accentCyan;
    sourceLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:sourceLabel];
    
    // 箭头
    UIImageView *arrow = [[UIImageView alloc] init];
    arrow.image = [UIImage systemImageNamed:@"chevron.right"];
    arrow.tintColor = VDDesignTokens.textDim;
    arrow.contentMode = UIViewContentModeScaleAspectFit;
    arrow.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:arrow];
    
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:VDDesignTokens.paddingXS],
        [card.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:VDDesignTokens.paddingL],
        [card.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-VDDesignTokens.paddingL],
        [card.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-VDDesignTokens.paddingXS],
        
        [vinLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:VDDesignTokens.paddingM],
        [vinLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:VDDesignTokens.paddingM],
        [vinLabel.trailingAnchor constraintLessThanOrEqualToAnchor:arrow.leadingAnchor constant:-VDDesignTokens.paddingS],
        
        [summaryLabel.topAnchor constraintEqualToAnchor:vinLabel.bottomAnchor constant:VDDesignTokens.paddingXS],
        [summaryLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:VDDesignTokens.paddingM],
        [summaryLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-VDDesignTokens.paddingM],
        
        [dateLabel.topAnchor constraintEqualToAnchor:summaryLabel.bottomAnchor constant:VDDesignTokens.paddingS],
        [dateLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:VDDesignTokens.paddingM],
        [dateLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-VDDesignTokens.paddingM],
        
        [sourceLabel.centerYAnchor constraintEqualToAnchor:dateLabel.centerYAnchor],
        [sourceLabel.leadingAnchor constraintEqualToAnchor:dateLabel.trailingAnchor constant:VDDesignTokens.paddingM],
        
        [arrow.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [arrow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-VDDesignTokens.paddingM],
        [arrow.widthAnchor constraintEqualToConstant:12],
        [arrow.heightAnchor constraintEqualToConstant:20],
    ]];

    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 96;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    VDHistoryItem *item = self.historyItems[indexPath.row];
    VDVINResult *result = [VDVINDecoder decodeEnhanced:item.vin];
    VDVINResultViewController *vc = [[VDVINResultViewController alloc] initWithResult:result];
    [self.navigationController pushViewController:vc animated:YES];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[VDHistoryManager shared] deleteHistoryAtIndex:indexPath.row];
        self.historyItems = [[VDHistoryManager shared] allHistory];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
        [self updateEmptyState];
        completionHandler(YES);
    }];
    deleteAction.backgroundColor = [UIColor systemRedColor];
    return [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
}

#pragma mark - Actions

- (void)backTapped {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)clearTapped {
    if (self.historyItems.count == 0) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空历史"
                                                                   message:@"确定要清空所有查询记录吗？"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[VDHistoryManager shared] clearAllHistory];
        self.historyItems = @[];
        [self.tableView reloadData];
        [self updateEmptyState];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 辅助

- (NSString *)formatDate:(NSDate *)date {
    if (!date) return @"";
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy/MM/dd HH:mm";
    return [fmt stringFromDate:date];
}

- (NSString *)sourceText:(NSString *)source {
    if ([source isEqualToString:@"scan"]) return @"扫描";
    if ([source isEqualToString:@"photo"]) return @"拍照";
    if ([source isEqualToString:@"manual"]) return @"手动";
    return @"";
}

@end
