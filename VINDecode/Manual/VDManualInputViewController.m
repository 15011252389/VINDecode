#import "VDManualInputViewController.h"
#import "VDDesignTokens.h"
#import "VDVINDecoder.h"
#import "VDHistoryManager.h"
#import "VDVINResultViewController.h"
#import "VINValidator.h"

@interface VDManualInputViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UIButton *backBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UITextField *vinInput;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIView *checkView;
@property (nonatomic, strong) UILabel *checkIconLabel;
@property (nonatomic, strong) UILabel *checkTextLabel;
@property (nonatomic, strong) UIButton *queryBtn;
@property (nonatomic, strong) UIButton *scanBtn;
@property (nonatomic, strong) NSLayoutConstraint *queryBtnBottomConstraint;
@end

@implementation VDManualInputViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = VDDesignTokens.background;
    [self setupUI];
    [self setupKeyboardObservers];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.navigationController.navigationBar.hidden = YES;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI

- (void)setupUI {
    // 返回按钮
    self.backBtn = [UIButton buttonWithType:UIButtonTypeSystem];
   
    UIImage *arrowImg = [UIImage systemImageNamed:@"chevron.left"];
    [self.backBtn setImage:arrowImg forState:UIControlStateNormal];
    self.backBtn.tintColor = VDDesignTokens.accentCyan;
    self.backBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.backBtn];

    // 标题
    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = @"输入VIN码";
    self.titleLabel.font = VDDesignTokens.fontTitle;
    self.titleLabel.textColor = VDDesignTokens.textPrimary;
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.titleLabel];

    // 输入框
    self.vinInput = [[UITextField alloc] init];
    self.vinInput.placeholder = @"请输入17位VIN码";
    self.vinInput.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightMedium];
    self.vinInput.textColor = VDDesignTokens.textPrimary;
    self.vinInput.backgroundColor = VDDesignTokens.cardBackground;
    self.vinInput.layer.cornerRadius = VDDesignTokens.radiusM;
    self.vinInput.layer.borderWidth = 1;
    self.vinInput.layer.borderColor = VDDesignTokens.border.CGColor;
    self.vinInput.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.vinInput.autocorrectionType = UITextAutocorrectionTypeNo;
    self.vinInput.keyboardType = UIKeyboardTypeASCIICapable;
    self.vinInput.delegate = self;
    self.vinInput.translatesAutoresizingMaskIntoConstraints = NO;
    self.vinInput.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, VDDesignTokens.paddingM, 0)];
    self.vinInput.leftViewMode = UITextFieldViewModeAlways;
    self.vinInput.rightView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, VDDesignTokens.paddingM, 0)];
    self.vinInput.rightViewMode = UITextFieldViewModeAlways;
    [self.vinInput addTarget:self action:@selector(vinTextChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:self.vinInput];

    // 提示标签
    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.text = @"VIN码位于前挡风玻璃左下角或车门柱上";
    self.hintLabel.font = VDDesignTokens.fontCaption;
    self.hintLabel.textColor = VDDesignTokens.textDim;
    self.hintLabel.numberOfLines = 0;
    self.hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.hintLabel];

    // 校验视图
    self.checkView = [[UIView alloc] init];
    self.checkView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.checkView];

    self.checkIconLabel = [[UILabel alloc] init];
    self.checkIconLabel.text = @"";
    self.checkIconLabel.font = [UIFont systemFontOfSize:16];
    self.checkIconLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkView addSubview:self.checkIconLabel];

    self.checkTextLabel = [[UILabel alloc] init];
    self.checkTextLabel.text = @"";
    self.checkTextLabel.font = VDDesignTokens.fontSubhead;
    self.checkTextLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkView addSubview:self.checkTextLabel];

    // 查询按钮
    self.queryBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.queryBtn setTitle:@"立即查询" forState:UIControlStateNormal];
    [self.queryBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.queryBtn.titleLabel.font = VDDesignTokens.fontHeadline;
    self.queryBtn.backgroundColor = VDDesignTokens.primaryBlue;
    self.queryBtn.layer.cornerRadius = VDDesignTokens.radiusM;
    self.queryBtn.layer.shadowColor = [VDDesignTokens.primaryBlue colorWithAlphaComponent:0.3].CGColor;
    self.queryBtn.layer.shadowOpacity = 0.8;
    self.queryBtn.layer.shadowOffset = CGSizeMake(0, 4);
    self.queryBtn.layer.shadowRadius = 8;
    self.queryBtn.enabled = NO;
    self.queryBtn.alpha = 0.5;
    self.queryBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.queryBtn addTarget:self action:@selector(queryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.queryBtn];

    // 扫描按钮
    self.scanBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.scanBtn setTitle:@"扫描VIN码" forState:UIControlStateNormal];
    [self.scanBtn setTitleColor:VDDesignTokens.accentCyan forState:UIControlStateNormal];
    self.scanBtn.titleLabel.font = VDDesignTokens.fontBody;
    self.scanBtn.backgroundColor = VDDesignTokens.cardBackground;
    self.scanBtn.layer.cornerRadius = VDDesignTokens.radiusM;
    self.scanBtn.layer.borderWidth = 1;
    self.scanBtn.layer.borderColor = VDDesignTokens.border.CGColor;
    self.scanBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scanBtn addTarget:self action:@selector(scanTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.scanBtn];

    self.queryBtnBottomConstraint = [self.queryBtn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-VDDesignTokens.paddingL];
    self.queryBtnBottomConstraint.active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [self.backBtn.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:VDDesignTokens.paddingS],
        [self.backBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:VDDesignTokens.paddingM],
        [self.backBtn.widthAnchor constraintEqualToConstant:44],
        [self.backBtn.heightAnchor constraintEqualToConstant:44],

        [self.titleLabel.centerYAnchor constraintEqualToAnchor:self.backBtn.centerYAnchor],
        [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.backBtn.trailingAnchor constant:VDDesignTokens.paddingS],

        [self.vinInput.topAnchor constraintEqualToAnchor:self.backBtn.bottomAnchor constant:VDDesignTokens.paddingXL],
        [self.vinInput.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.vinInput.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-VDDesignTokens.paddingL],
        [self.vinInput.heightAnchor constraintEqualToConstant:56],

        [self.hintLabel.topAnchor constraintEqualToAnchor:self.vinInput.bottomAnchor constant:VDDesignTokens.paddingS],
        [self.hintLabel.leadingAnchor constraintEqualToAnchor:self.vinInput.leadingAnchor constant:VDDesignTokens.paddingXS],
        [self.hintLabel.trailingAnchor constraintEqualToAnchor:self.vinInput.trailingAnchor],

        [self.checkView.topAnchor constraintEqualToAnchor:self.hintLabel.bottomAnchor constant:VDDesignTokens.paddingM],
        [self.checkView.leadingAnchor constraintEqualToAnchor:self.vinInput.leadingAnchor],
        [self.checkView.heightAnchor constraintEqualToConstant:28],

        [self.checkIconLabel.leadingAnchor constraintEqualToAnchor:self.checkView.leadingAnchor],
        [self.checkIconLabel.centerYAnchor constraintEqualToAnchor:self.checkView.centerYAnchor],
        [self.checkIconLabel.widthAnchor constraintEqualToConstant:24],

        [self.checkTextLabel.leadingAnchor constraintEqualToAnchor:self.checkIconLabel.trailingAnchor constant:VDDesignTokens.paddingXS],
        [self.checkTextLabel.centerYAnchor constraintEqualToAnchor:self.checkView.centerYAnchor],

        [self.queryBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.queryBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-VDDesignTokens.paddingL],
        [self.queryBtn.heightAnchor constraintEqualToConstant:56],
        self.queryBtnBottomConstraint,

        [self.scanBtn.bottomAnchor constraintEqualToAnchor:self.queryBtn.topAnchor constant:-VDDesignTokens.paddingM],
        [self.scanBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:VDDesignTokens.paddingL],
        [self.scanBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-VDDesignTokens.paddingL],
        [self.scanBtn.heightAnchor constraintEqualToConstant:48],
    ]];
}

#pragma mark - Keyboard

- (void)setupKeyboardObservers {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];
}

- (void)keyboardWillShow:(NSNotification *)note {
    CGRect kbFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat kbH = kbFrame.size.height;
    self.queryBtnBottomConstraint.constant = -(kbH + VDDesignTokens.paddingS);
    [UIView animateWithDuration:0.25 animations:^{
        [self.view layoutIfNeeded];
    }];
}

- (void)keyboardWillHide:(NSNotification *)note {
    self.queryBtnBottomConstraint.constant = -VDDesignTokens.paddingL;
    [UIView animateWithDuration:0.25 animations:^{
        [self.view layoutIfNeeded];
    }];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textField:(UITextField *)textField shouldChangeCharactersInRange:(NSRange)range replacementString:(NSString *)string {
    // 只允许字母和数字
    NSCharacterSet *allowed = [NSCharacterSet alphanumericCharacterSet];
    if (string.length > 0 && ![allowed characterIsMember:[string characterAtIndex:0]]) {
        return NO;
    }

    // 自动转大写
    if (string.length > 0) {
        NSString *upper = [string uppercaseString];
        textField.text = [textField.text stringByReplacingCharactersInRange:range withString:upper];
        [self vinTextChanged:textField];
        return NO;
    }
    return YES;
}

- (void)vinTextChanged:(UITextField *)textField {
    NSString *text = textField.text;

    if (text.length == 0) {
        self.checkIconLabel.text = @"";
        self.checkTextLabel.text = @"";
        self.queryBtn.enabled = NO;
        self.queryBtn.alpha = 0.5;
        self.vinInput.layer.borderColor = VDDesignTokens.border.CGColor;
    } else if (text.length < 17) {
        self.checkIconLabel.text = @"⏳";
        self.checkIconLabel.textColor = VDDesignTokens.textDim;
        self.checkTextLabel.text = [NSString stringWithFormat:@"还差 %ld 位", (long)(17 - text.length)];
        self.checkTextLabel.textColor = VDDesignTokens.textDim;
        self.queryBtn.enabled = NO;
        self.queryBtn.alpha = 0.5;
        self.vinInput.layer.borderColor = VDDesignTokens.border.CGColor;
    } else if (text.length == 17) {
        BOOL valid = [VINValidator isValidVIN:text];
        if (valid) {
            self.checkIconLabel.text = @"✅";
            self.checkTextLabel.text = @"VIN码校验通过";
            self.checkTextLabel.textColor = VDDesignTokens.accentOrange;
            self.queryBtn.enabled = YES;
            self.queryBtn.alpha = 1.0;
            self.vinInput.layer.borderColor = VDDesignTokens.accentOrange.CGColor;
        } else {
            self.checkIconLabel.text = @"❌";
            self.checkTextLabel.text = @"VIN码校验位不正确";
            self.checkTextLabel.textColor = [UIColor systemRedColor];
            self.queryBtn.enabled = NO;
            self.queryBtn.alpha = 0.5;
            self.vinInput.layer.borderColor = [UIColor systemRedColor].CGColor;
        }
    } else {
        // 限制17位
        textField.text = [text substringToIndex:17];
    }
}

#pragma mark - Actions

- (void)backTapped {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)queryTapped {
    NSString *vin = self.vinInput.text;
    if (vin.length != 17) return;

    VDVINResult *result = [VDVINDecoder decodeEnhanced:vin];
    [[VDHistoryManager shared] saveHistory:result source:@"manual"];
    NSLog(@"vin 什么错了===%@",result.errorMessage);
    VDVINResultViewController *vc = [[VDVINResultViewController alloc] initWithResult:result];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)scanTapped {
    // 通知首页打开扫描
    [[NSNotificationCenter defaultCenter] postNotificationName:@"VDOpenScan" object:nil];
    [self.navigationController popViewControllerAnimated:YES];
}

@end
