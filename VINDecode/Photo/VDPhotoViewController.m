#import "VDPhotoViewController.h"
#import "VDDesignTokens.h"
#import "VDVINDecoder.h"
#import "VDHistoryManager.h"
#import "VDVINResultViewController.h"
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <Vision/Vision.h>
#import "VINOCRUtil.h"

// 通知：图片识别成功，请求根层控制器展示结果页
static NSString * const kVDPhotoDidRecognizeNotification = @"kVDPhotoDidRecognizeNotification";
static NSString * const kVDPhotoVINKey = @"vin";

#pragma mark - 绿色裁剪框视图

@interface VDCropOverlayView : UIView
@property (nonatomic, assign) CGRect cropRect;
@property (nonatomic, strong) UIColor *cropBorderColor;
@property (nonatomic, assign) CGFloat cornerHandleSize;
@end

@implementation VDCropOverlayView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.backgroundColor = [UIColor clearColor];
        _cropBorderColor = [UIColor colorWithRed:0.15 green:0.82 blue:0.28 alpha:1];
        _cornerHandleSize = 22;
        _cropRect = CGRectMake(0.05, 0.50, 0.90, 0.42);
        self.userInteractionEnabled = YES;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(
        self.cropRect.origin.x * rect.size.width,
        self.cropRect.origin.y * rect.size.height,
        self.cropRect.size.width * rect.size.width,
        self.cropRect.size.height * rect.size.height
    );
    
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0 alpha:0.55].CGColor);
    CGContextFillRect(ctx, rect);
    CGContextSetBlendMode(ctx, kCGBlendModeClear);
    CGContextFillRect(ctx, CGRectInset(r, -0.5, -0.5));
    CGContextSetBlendMode(ctx, kCGBlendModeNormal);
    
    CGContextSetStrokeColorWithColor(ctx, self.cropBorderColor.CGColor);
    CGContextSetLineWidth(ctx, 2.5);
    CGContextStrokeRect(ctx, CGRectInset(r, -1, -1));
    [[UIColor colorWithWhite:1 alpha:0.5] setStroke];
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeRect(ctx, CGRectInset(r, 3, 3));
    
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithRed:0.15 green:0.82 blue:0.28 alpha:0.22].CGColor);
    CGContextSetLineWidth(ctx, 0.5);
    CGFloat tw = r.size.width / 3, th = r.size.height / 3;
    for (int i = 1; i <= 2; i++) {
        CGContextMoveToPoint(ctx, r.origin.x + tw*i, r.origin.y);
        CGContextAddLineToPoint(ctx, r.origin.x + tw*i, r.origin.y + r.size.height);
        CGContextMoveToPoint(ctx, r.origin.x, r.origin.y + th*i);
        CGContextAddLineToPoint(ctx, r.origin.x + r.size.width, r.origin.y + th*i);
    }
    CGContextStrokePath(ctx);
    
    CGPoint cs[4] = {
        {r.origin.x, r.origin.y}, {r.origin.x+r.size.width, r.origin.y},
        {r.origin.x, r.origin.y+r.size.height}, {r.origin.x+r.size.width, r.origin.y+r.size.height}
    };
    for (int i = 0; i < 4; i++) {
        CGRect hr = CGRectMake(cs[i].x - _cornerHandleSize/2, cs[i].y - _cornerHandleSize/2, _cornerHandleSize, _cornerHandleSize);
        CGContextAddEllipseInRect(ctx, hr);
        CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
        CGContextFillPath(ctx);
        CGContextAddEllipseInRect(ctx, CGRectInset(hr, 1.5, 1.5));
        CGContextSetStrokeColorWithColor(ctx, self.cropBorderColor.CGColor);
        CGContextSetLineWidth(ctx, 2);
        CGContextStrokePath(ctx);
    }
}

- (NSInteger)hitTestForPoint:(CGPoint)p {
    CGRect r = CGRectMake(
        self.cropRect.origin.x * self.bounds.size.width,
        self.cropRect.origin.y * self.bounds.size.height,
        self.cropRect.size.width * self.bounds.size.width,
        self.cropRect.size.height * self.bounds.size.height
    );
    CGFloat hit = MAX(self.cornerHandleSize, 30);
    CGPoint cs[4] = {
        {r.origin.x, r.origin.y}, {r.origin.x+r.size.width, r.origin.y},
        {r.origin.x, r.origin.y+r.size.height}, {r.origin.x+r.size.width, r.origin.y+r.size.height}
    };
    for (int i = 0; i < 4; i++) {
        if (fabs(p.x - cs[i].x) <= hit && fabs(p.y - cs[i].y) <= hit) return i+1;
    }
    if (CGRectContainsPoint(r, p)) return 5;
    return 0;
}

- (void)updateWithDeltaX:(CGFloat)dX deltaY:(CGFloat)dY handleType:(NSInteger)ht {
    CGFloat ndx = dX / self.bounds.size.width;
    CGFloat ndy = dY / self.bounds.size.height;
    CGFloat minW = 0.12, minH = 0.08;
    CGRect cr = self.cropRect;
    switch (ht) {
        case 1: cr.origin.x += ndx; cr.origin.y += ndy; cr.size.width -= ndx; cr.size.height -= ndy; break;
        case 2: cr.size.width += ndx; cr.origin.y += ndy; cr.size.height -= ndy; break;
        case 3: cr.origin.x += ndx; cr.size.width -= ndx; cr.size.height += ndy; break;
        case 4: cr.size.width += ndx; cr.size.height += ndy; break;
        case 5: cr.origin.x += ndx; cr.origin.y += ndy; break;
        default: break;
    }
    if (cr.origin.x < 0) { cr.size.width += cr.origin.x; cr.origin.x = 0; }
    if (cr.origin.y < 0) { cr.size.height += cr.origin.y; cr.origin.y = 0; }
    if (cr.origin.x + cr.size.width > 1) cr.size.width = 1 - cr.origin.x;
    if (cr.origin.y + cr.size.height > 1) cr.size.height = 1 - cr.origin.y;
    if (cr.size.width < minW) cr.size.width = minW;
    if (cr.size.height < minH) cr.size.height = minH;
    self.cropRect = cr;
    [self setNeedsDisplay];
}

@end

#pragma mark - 图片识别主控制器

/// 运行模式枚举
typedef NS_ENUM(NSInteger, VDPhotoMode) {
    VDPhotoModeIdle,           // 空闲（等待选图）
    VDPhotoModeRecognizing,    // 正在自动识别中
    VDPhotoModeEditing,        // 编辑模式（显示绿框让用户调整）
};

@interface VDPhotoViewController () <PHPickerViewControllerDelegate, UIScrollViewDelegate>

@property (nonatomic, assign) VDPhotoMode currentMode;

@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *imageContainer;
@property (nonatomic, strong) UIScrollView *imageScrollView;
@property (nonatomic, strong) UIImageView *previewImageView;
@property (nonatomic, strong) VDCropOverlayView *cropOverlay;
@property (nonatomic, strong) UIActivityIndicatorView *loadingIndicator;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *tipLabel;
@property (nonatomic, strong) UIButton *retryBtn;
@property (nonatomic, strong) UIButton *confirmBtn;
@property (nonatomic, copy) NSString *detectedVIN;
@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, assign) NSInteger activeHandleType;
@property (nonatomic, assign) CGPoint lastTouchPoint;

@end

@implementation VDPhotoViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = VDDesignTokens.background;
    self.currentMode = VDPhotoModeIdle;
    [self setupUI];
    // 延迟一点打开相册，避免在viewDidLoad期间present
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self openPhotoLibrary];
    });
}

- (void)openPhotoLibrary {
    // 先检查照片库授权状态
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelReadWrite];
    if (status == PHAuthorizationStatusNotDetermined) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus newStatus) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (newStatus == PHAuthorizationStatusAuthorized || newStatus == PHAuthorizationStatusLimited) {
                    [self presentPhotoPicker];
                } else {
                    [self showPermissionDeniedAlert];
                }
            });
        }];
    } else if (status == PHAuthorizationStatusAuthorized || status == PHAuthorizationStatusLimited) {
        [self presentPhotoPicker];
    } else {
        [self showPermissionDeniedAlert];
    }
}

- (void)presentPhotoPicker {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.selectionLimit = 1;
    config.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    picker.view.backgroundColor = VDDesignTokens.background;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)showPermissionDeniedAlert {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"照片访问被拒绝"
                                                                   message:@"请在「设置」中允许VINDecode访问照片，以便从相册选择包含VIN码的图片。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSURL *settingsURL = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
        if (settingsURL && [[UIApplication sharedApplication] canOpenURL:settingsURL]) {
            [[UIApplication sharedApplication] openURL:settingsURL options:@{} completionHandler:nil];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - PHPicker 回调

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:^{
        if (results.count == 0) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
        PHPickerResult *result = results.firstObject;
        if ([result.itemProvider canLoadObjectOfClass:[UIImage class]]) {
            [result.itemProvider loadObjectOfClass:[UIImage class] completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
                if ([object isKindOfClass:[UIImage class]]) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self.sourceImage = (UIImage *)object;
                        // ═══ 流程阶段1：选图后立即自动OCR ═══
                        [self startAutoRecognition:self.sourceImage];
                    });
                }
            }];
        }
    }];
}

#pragma mark - 阶段1：自动识别（首次选图后直接执行）

- (void)startAutoRecognition:(UIImage *)image {
    // 显示图片 + loading状态
    self.previewImageView.hidden = NO;
    self.previewImageView.image = image;
    self.cropOverlay.hidden = YES;
    self.currentMode = VDPhotoModeRecognizing;
    
    // 显示图片区域和按钮
    self.retryBtn.hidden = NO;
    self.confirmBtn.hidden = NO;
    self.confirmBtn.enabled = NO;
    self.confirmBtn.alpha = 0.6;
    
    self.loadingIndicator.hidden = NO;
    [self.loadingIndicator startAnimating];
    self.statusLabel.text = @"正在识别...";
    self.statusLabel.textColor = VDDesignTokens.textDim;
    self.tipLabel.hidden = YES;
    
    // 直接对整张图做OCR
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __weak typeof(self) weakSelf = self;
        [VINOCRUtil recognizeVINFromImage:image completion:^(NSString *vin, BOOL isValid) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                [s.loadingIndicator stopAnimating];
                
                if (isValid && vin.length >= 10) {
                    // ═══ 识别成功 → 直接跳结果页 ═══
                    s.detectedVIN = vin;
                    s.statusLabel.text = [NSString stringWithFormat:@"识别成功：%@", vin];
                    s.statusLabel.textColor = [UIColor colorWithRed:0 green:0.78 blue:0.20 alpha:1];
                    s.confirmBtn.enabled = YES;
                    s.confirmBtn.alpha = 1;
                    // 短暂展示成功信息后跳转
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [s goToResultPage];
                    });
                } else {
                    // ═══ 识别失败 → 进入编辑模式（显示绿框）═
                    [s enterEditModeWithPrompt:@"未识别到有效VIN码\n请拖动绿框选取包含VIN的区域"];
                }
            });
        }];
    });
}

#pragma mark - 阶段2：编辑模式（失败后显示绿框）

- (void)enterEditModeWithPrompt:(NSString *)prompt {
    self.currentMode = VDPhotoModeEditing;
    
    // 显示绿框
    self.cropOverlay.hidden = NO;
    self.cropOverlay.cropRect = CGRectMake(0.05, 0.50, 0.90, 0.42);
    [self.cropOverlay setNeedsDisplay];
    
    // 状态提示
    self.statusLabel.text = prompt;
    self.statusLabel.textColor = [UIColor colorWithRed:1 green:0.33 blue:0.33 alpha:1];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    
    // 操作提示
    self.tipLabel.hidden = NO;
    self.tipLabel.text = @"拖动绿框角落调整大小，或整体移动位置";
    
    // 按钮文字更新为"重新识别"
    [self.confirmBtn setTitle:@"重新识别" forState:UIControlStateNormal];
    self.confirmBtn.enabled = YES;
    self.confirmBtn.alpha = 1;
}

#pragma mark - 用户调整后重新识别（从编辑模式触发）

- (void)performCroppedRecognition {
    if (!self.sourceImage) return;
    
    // 进入识别中状态
    self.loadingIndicator.hidden = NO;
    [self.loadingIndicator startAnimating];
    self.statusLabel.text = @"正在重新识别...";
    self.statusLabel.textColor = VDDesignTokens.textDim;
    self.confirmBtn.enabled = NO;
    self.confirmBtn.alpha = 0.6;
    
    // 截取绿框区域的图片
    UIImage *croppedImage = [self croppedImageFromSource:self.sourceImage];
    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __weak typeof(self) weakSelf = self;
        [VINOCRUtil recognizeVINFromImage:croppedImage completion:^(NSString *vin, BOOL isValid) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(weakSelf) s = weakSelf;
                if (!s) return;
                [s.loadingIndicator stopAnimating];
                s.confirmBtn.enabled = YES;
                s.confirmBtn.alpha = 1;
                
                if (isValid && vin.length >= 10) {
                    // ═══ 重新识别成功 → 跳结果页 ═══
                    s.detectedVIN = vin;
                    s.statusLabel.text = [NSString stringWithFormat:@"识别成功：%@", vin];
                    s.statusLabel.textColor = [UIColor colorWithRed:0 green:0.78 blue:0.20 alpha:1];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [s goToResultPage];
                    });
                } else {
                    // ═══ 仍然失败 → 继续停留在编辑模式 ═══
                    [s enterEditModeWithPrompt:@"仍未识别到有效VIN码\n请重新调整绿框范围后重试"];
                }
            });
        }];
    });
}

#pragma mark - 图片裁剪

- (UIImage *)croppedImageFromSource:(UIImage *)image {
    CGRect crop = self.cropOverlay.cropRect;
    CGFloat w = CGImageGetWidth(image.CGImage);
    CGFloat h = CGImageGetHeight(image.CGImage);
    CGRect pixelRect = CGRectMake(crop.origin.x * w, crop.origin.y * h, crop.size.width * w, crop.size.height * h);
    CGImageRef cgImage = CGImageCreateWithImageInRect(image.CGImage, pixelRect);
    if (!cgImage) return image;
    UIImage *result = [UIImage imageWithCGImage:cgImage scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cgImage);
    return result;
}

#pragma mark - 跳转结果页

- (void)goToResultPage {
    if (!self.detectedVIN) return;
    // 保存历史记录
    __block VDVINResult *result = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        result = [VDVINDecoder decodeEnhanced:self.detectedVIN];
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    [[VDHistoryManager shared] saveHistory:result source:@"photo"];
    
    // 发通知：让根层控制器负责展示结果页（先关闭自己，再展示结果）
    [NSNotificationCenter.defaultCenter postNotificationName:kVDPhotoDidRecognizeNotification object:nil userInfo:@{kVDPhotoVINKey: self.detectedVIN}];
    
    // 关闭自己（PhotoVC），让HomeVC来展示结果页
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UI布局

- (void)setupUI {
    CGFloat p = VDDesignTokens.paddingL;

    // 顶部栏
    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = VDDesignTokens.cardBackground;
    self.topBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.topBar];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    closeBtn.tintColor = VDDesignTokens.accentCyan;
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:closeBtn];

    UILabel *titleLabel = [[UILabel alloc] init];
    titleLabel.text = @"图片识别";
    titleLabel.font = VDDesignTokens.fontHeadline;
    titleLabel.textColor = VDDesignTokens.textPrimary;
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.topBar addSubview:titleLabel];

    // 图片容器（深色圆角卡片）
    self.imageContainer = [[UIView alloc] init];
    self.imageContainer.backgroundColor = [UIColor colorWithWhite:0.06 alpha:1];
    self.imageContainer.layer.cornerRadius = 12;
    self.imageContainer.clipsToBounds = YES;
    self.imageContainer.layer.borderWidth = 0.5;
    self.imageContainer.layer.borderColor = VDDesignTokens.border.CGColor;
    self.imageContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.imageContainer];

    // ScrollView（支持双指缩放）
    self.imageScrollView = [[UIScrollView alloc] init];
    self.imageScrollView.showsHorizontalScrollIndicator = NO;
    self.imageScrollView.showsVerticalScrollIndicator = NO;
    self.imageScrollView.bouncesZoom = YES;
    self.imageScrollView.decelerationRate = UIScrollViewDecelerationRateFast;
    self.imageScrollView.delegate = self;
    self.imageScrollView.minimumZoomScale = 0.5;
    self.imageScrollView.maximumZoomScale = 4.0;
    self.imageScrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.imageContainer addSubview:self.imageScrollView];

    // 图片视图
    self.previewImageView = [[UIImageView alloc] init];
    self.previewImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.previewImageView.clipsToBounds = YES;
    self.previewImageView.hidden = YES;
    self.previewImageView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.imageScrollView addSubview:self.previewImageView];

    // 绿色裁剪框覆盖层（放在imageContainer上，与scrollView平级）
    self.cropOverlay = [[VDCropOverlayView alloc] init];
    self.cropOverlay.hidden = YES;
    self.cropOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    [self.imageContainer addSubview:self.cropOverlay];

    // Loading指示器
    self.loadingIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.loadingIndicator.color = VDDesignTokens.accentCyan;
    self.loadingIndicator.hidesWhenStopped = YES;
    self.loadingIndicator.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.loadingIndicator];

    // 状态标签
    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.text = @"请从相册选择包含VIN码的图片";
    self.statusLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.statusLabel.textColor = VDDesignTokens.textDim;
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.statusLabel];

    // 提示标签（仅在编辑模式显示）
    self.tipLabel = [[UILabel alloc] init];
    self.tipLabel.text = @"拖动绿框角落或整体移动，双指缩放查看细节";
    self.tipLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    self.tipLabel.textColor = [UIColor colorWithWhite:0.45 alpha:1];
    self.tipLabel.textAlignment = NSTextAlignmentCenter;
    self.tipLabel.hidden = YES;
    self.tipLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tipLabel];

    // 重新选择按钮（左侧）
    self.retryBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.retryBtn setTitle:@"重新选择" forState:UIControlStateNormal];
    [self.retryBtn setTitleColor:VDDesignTokens.accentCyan forState:UIControlStateNormal];
    self.retryBtn.backgroundColor = VDDesignTokens.cardBackground;
    self.retryBtn.layer.cornerRadius = 12;
    self.retryBtn.layer.borderWidth = 1;
    self.retryBtn.layer.borderColor = VDDesignTokens.border.CGColor;
    self.retryBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    self.retryBtn.hidden = YES;
    self.retryBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.retryBtn addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.retryBtn];

    // 确认/重新识别按钮（右侧）
    self.confirmBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.confirmBtn setTitle:@"开始识别" forState:UIControlStateNormal];
    [self.confirmBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.confirmBtn.backgroundColor = [UIColor colorWithRed:0.16 green:0.80 blue:0.28 alpha:1];
    self.confirmBtn.layer.cornerRadius = 12;
    self.confirmBtn.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.confirmBtn.hidden = YES;
    self.confirmBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [self.confirmBtn addTarget:self action:@selector(confirmTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.confirmBtn];

    [NSLayoutConstraint activateConstraints:@[
        // 顶部栏
        [self.topBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.topBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.topBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.topBar.heightAnchor constraintEqualToConstant:50],
        [closeBtn.leadingAnchor constraintEqualToAnchor:self.topBar.leadingAnchor constant:p],
        [closeBtn.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],
        [closeBtn.widthAnchor constraintEqualToConstant:44],
        [closeBtn.heightAnchor constraintEqualToConstant:44],
        [titleLabel.centerXAnchor constraintEqualToAnchor:self.topBar.centerXAnchor],
        [titleLabel.centerYAnchor constraintEqualToAnchor:self.topBar.centerYAnchor],

        // 图片容器（固定上边距20pt，最大高度不超过屏幕60%，给底部文字留空间）
        [self.imageContainer.topAnchor constraintEqualToAnchor:self.topBar.bottomAnchor constant:20],
        [self.imageContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:p],
        [self.imageContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],
        [self.imageContainer.heightAnchor constraintLessThanOrEqualToAnchor:self.view.heightAnchor multiplier:0.55],

        // ScrollView填满容器
        [self.imageScrollView.leadingAnchor constraintEqualToAnchor:self.imageContainer.leadingAnchor],
        [self.imageScrollView.trailingAnchor constraintEqualToAnchor:self.imageContainer.trailingAnchor],
        [self.imageScrollView.topAnchor constraintEqualToAnchor:self.imageContainer.topAnchor],
        [self.imageScrollView.bottomAnchor constraintEqualToAnchor:self.imageContainer.bottomAnchor],

        // 图片视图
        [self.previewImageView.leadingAnchor constraintEqualToAnchor:self.imageScrollView.leadingAnchor],
        [self.previewImageView.trailingAnchor constraintEqualToAnchor:self.imageScrollView.trailingAnchor],
        [self.previewImageView.topAnchor constraintEqualToAnchor:self.imageScrollView.topAnchor],
        [self.previewImageView.bottomAnchor constraintEqualToAnchor:self.imageScrollView.bottomAnchor],
        [self.previewImageView.widthAnchor constraintEqualToAnchor:self.imageScrollView.widthAnchor],
        [self.previewImageView.heightAnchor constraintEqualToAnchor:self.imageScrollView.heightAnchor],

        // 裁剪框覆盖层（与scrollView同级，盖在上面）
        [self.cropOverlay.leadingAnchor constraintEqualToAnchor:self.imageContainer.leadingAnchor],
        [self.cropOverlay.trailingAnchor constraintEqualToAnchor:self.imageContainer.trailingAnchor],
        [self.cropOverlay.topAnchor constraintEqualToAnchor:self.imageContainer.topAnchor],
        [self.cropOverlay.bottomAnchor constraintEqualToAnchor:self.imageContainer.bottomAnchor],

        // Loading
        [self.loadingIndicator.centerXAnchor constraintEqualToAnchor:self.imageContainer.centerXAnchor],
        [self.loadingIndicator.centerYAnchor constraintEqualToAnchor:self.imageContainer.centerYAnchor],

        // 状态标签（紧贴图片容器下方，不被按钮遮挡）
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.imageContainer.bottomAnchor constant:12],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:p],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],

        // 提示标签（在状态标签下方）
        [self.tipLabel.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:6],
        [self.tipLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:p],
        [self.tipLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],

        // 左侧：重新选择
        [self.retryBtn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-p],
        [self.retryBtn.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:p],
        [self.retryBtn.trailingAnchor constraintEqualToAnchor:self.view.centerXAnchor constant:-8],
        [self.retryBtn.heightAnchor constraintEqualToConstant:52],

        // 右侧：确认/重新识别
        [self.confirmBtn.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-p],
        [self.confirmBtn.leadingAnchor constraintEqualToAnchor:self.view.centerXAnchor constant:8],
        [self.confirmBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-p],
        [self.confirmBtn.heightAnchor constraintEqualToConstant:52],
    ]];
}

#pragma mark - UIScrollViewDelegate（缩放支持）

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return self.previewImageView;
}

#pragma mark - 触摸事件（绿框拖拽）

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // 只在编辑模式下响应拖拽
    if (self.currentMode != VDPhotoModeEditing) return;
    UITouch *touch = touches.anyObject;
    CGPoint p = [touch locationInView:self.cropOverlay];
    NSInteger ht = [self.cropOverlay hitTestForPoint:p];
    if (ht != 0) {
        self.activeHandleType = ht;
        self.lastTouchPoint = p;
    } else {
        self.activeHandleType = 0;
    }
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.activeHandleType == 0 || self.currentMode != VDPhotoModeEditing) return;
    UITouch *touch = touches.anyObject;
    CGPoint current = [touch locationInView:self.cropOverlay];
    CGFloat dX = current.x - self.lastTouchPoint.x;
    CGFloat dY = current.y - self.lastTouchPoint.y;
    [self.cropOverlay updateWithDeltaX:dX deltaY:dY handleType:self.activeHandleType];
    self.lastTouchPoint = current;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.activeHandleType = 0;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.activeHandleType = 0;
}

#pragma mark - 按钮事件

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)retryTapped {
    // 重置所有状态，回到初始
    self.detectedVIN = nil;
    self.currentMode = VDPhotoModeIdle;
    self.confirmBtn.hidden = YES;
    self.retryBtn.hidden = YES;
    self.cropOverlay.hidden = YES;
    self.previewImageView.image = nil;
    self.previewImageView.hidden = YES;
    self.sourceImage = nil;
    self.statusLabel.text = @"请从相册选择包含VIN码的图片";
    self.statusLabel.textColor = VDDesignTokens.textDim;
    self.statusLabel.numberOfLines = 1;
    self.tipLabel.hidden = YES;
    [self confirmBtnResetTitle];
    [self openPhotoLibrary];
}

- (void)confirmTapped {
    if (self.currentMode == VDPhotoModeEditing) {
        // 编辑模式 → 用裁剪区域重新识别
        [self performCroppedRecognition];
    } else if (!self.detectedVIN) {
        // 自动识别还没完成（正常情况下不会走到这里，防御性代码）
        [self performCroppedRecognition];
    } else {
        // 已有识别结果 → 跳结果页
        [self goToResultPage];
    }
}

- (void)confirmBtnResetTitle {
    [self.confirmBtn setTitle:@"开始识别" forState:UIControlStateNormal];
}

@end
