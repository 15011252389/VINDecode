#import "VDScanViewController.h"
#import "VDDesignTokens.h"
#import "VDVINDecoder.h"
#import "VDHistoryManager.h"
#import "VDVINResultViewController.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>

// ─── 识别精度常量 ────────────────────────────────
static const NSInteger kDebounceCount = 3;           // 防抖连续识别次数（从2提高到3）
/*static const NSInteger kMaxOCRTexts = 100; */          // 最大收集OCR文本数

// VINQuery 风格配色 - 绿色主题
#define kVQGreenColor       [UIColor colorWithRed:0.13 green:0.83 blue:0.47 alpha:1.0]  // #22D478

@interface VDScanViewController () <AVCaptureVideoDataOutputSampleBufferDelegate>

// ─── Camera ───────────────────────────────────────────
@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;

// ─── UI 层次（参考 VINQuery 设计）──────────────────
@property (nonatomic, strong) UIView *cameraAreaView;
@property (nonatomic, strong) UIView *cameraOverlay;
@property (nonatomic, strong) UIView *navBar;
@property (nonatomic, strong) UIView *scanFrameView;
@property (nonatomic, strong) CAShapeLayer *laserLine;
@property (nonatomic, strong) UIView *laserBorderView;
@property (nonatomic, strong) NSArray<UIView *> *cornerViews;
@property (nonatomic, strong) UIView *focusIndicator;
@property (nonatomic, strong) UIView *vinHighlightBox;
@property (nonatomic, strong) UILabel *vinPreviewLabel;
@property (nonatomic, strong) UILabel *cameraHintLabel;
@property (nonatomic, strong) UIView *actionsCard;
@property (nonatomic, strong) UIButton *manualInputBtn;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *flashlightBtn;
@property (nonatomic, strong) UIButton *sensitivityBtn;

// ─── 识别状态 ────────────────────────────────────────
@property (nonatomic, assign) BOOL isIndoorMode;
@property (nonatomic, strong) VNRecognizeTextRequest *textRequest;
@property (nonatomic, strong) dispatch_queue_t processingQueue;

// 跳帧控制
@property (nonatomic, assign) NSInteger frameCounter;
@property (nonatomic, assign) BOOL frameProcessingThisCycle;

// 防抖
@property (nonatomic, assign) NSInteger consecutiveCount;  // 当前VIN连续出现次数
@property (nonatomic, copy) NSString *currentVIN;           // 当前帧识别到的VIN
@property (nonatomic, assign) BOOL foundVIN;               // 是否已跳转结果页

// 激光动画
@property (nonatomic, assign) CGRect cachedROI;
@property (nonatomic, assign) BOOL laserGoingDown;
@property (nonatomic, assign) CGFloat laserCurrentY;  // 激光线当前Y坐标
@property (nonatomic, strong) CADisplayLink *displayLink;

// OCR候选文本收集（跨多行VIN合并用）
@property (nonatomic, strong) NSMutableArray<NSString *> *pendingOCRTexts;
@end

@implementation VDScanViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    self.frameCounter = 0;
    self.frameProcessingThisCycle = NO;
    self.consecutiveCount = 0;
    self.currentVIN = nil;
    self.foundVIN = NO;
    self.cachedROI = CGRectMake(0, 0, 1, 1);
    self.laserGoingDown = YES;
    self.pendingOCRTexts = [NSMutableArray array];
    [self setupUI];
    [self setupCamera];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTapToFocus:)];
    [self.view addGestureRecognizer:tap];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.frameCounter = 0;
    self.frameProcessingThisCycle = NO;
    self.consecutiveCount = 0;
    self.currentVIN = nil;
    self.foundVIN = NO;
    [self.pendingOCRTexts removeAllObjects];
    if (self.statusLabel) self.statusLabel.text = @"将VIN码对准扫描框";
    if (self.cameraHintLabel) self.cameraHintLabel.text = @"请对准VIN码进行扫描";
    if (self.captureSession && !self.captureSession.isRunning && self.captureDevice) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            [self.captureSession startRunning];
        });
    }
    [self.displayLink setPaused:NO];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.captureSession) {
        [self.captureSession stopRunning];
    }
    [self.displayLink setPaused:YES];
    [self setFlashlightOn:NO];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.previewLayer) {
        self.previewLayer.frame = self.cameraAreaView.bounds;
    }
    [self updateCachedROI];
    // 布局变化时重绘边框
    if (self.laserBorderView) {
        self.laserBorderView.frame = self.scanFrameView.bounds;
        [self drawThickCornersBorder];
    }
}

- (void)updateCachedROI {
    if (!self.scanFrameView || CGRectIsEmpty(self.scanFrameView.frame)) {
        self.cachedROI = CGRectMake(0, 0, 1, 1);
        return;
    }
    CGFloat viewW = self.cameraAreaView.bounds.size.width;
    CGFloat viewH = self.cameraAreaView.bounds.size.height;
    if (viewW <= 0 || viewH <= 0) return;

    // scanFrameView 是 cameraAreaView 的子视图，直接用 frame 即可
    CGRect scanFrameInCamera = self.scanFrameView.frame;

    // 扩展 ROI 区域（上下各扩展15%，左右各扩展10%）
    CGFloat expandX = 0.15;
    CGFloat expandY = 0.20;
    CGFloat roiX = scanFrameInCamera.origin.x / viewW;
    CGFloat roiW = scanFrameInCamera.size.width / viewW;
    CGFloat roiH = scanFrameInCamera.size.height / viewH;
    CGFloat roiY = scanFrameInCamera.origin.y / viewH;

    // Vision 坐标系：原点在左下角，Y轴向上
    // iOS UIKit 坐标系：原点在左上角，Y轴向下
    CGFloat visionX = roiX - expandX * roiW;
    CGFloat visionW = roiW * (1 + 2 * expandX);
    CGFloat visionY = 1.0 - roiY - roiH - expandY * roiH;
    CGFloat visionH = roiH * (1 + 2 * expandY);

    // 边界钳制
    visionX = MAX(0, visionX);
    visionY = MAX(0, visionY);
    visionW = MIN(visionW, 1.0 - visionX);
    visionH = MIN(visionH, 1.0 - visionY);

    self.cachedROI = CGRectMake(visionX, visionY, visionW, visionH);
}

#pragma mark - Flashlight

- (void)toggleFlashlight:(UIButton *)sender {
    AVCaptureDevice *device = self.captureDevice;
    if (!device || !device.hasTorch) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"提示"
                                                                       message:@"当前设备不支持手电筒"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    BOOL isOn = sender.tag == 1;
    [self setFlashlightOn:!isOn];
}

- (void)setFlashlightOn:(BOOL)on {
    AVCaptureDevice *device = self.captureDevice;
    if (!device || !device.hasTorch) return;
    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        if (on) {
            [device setTorchModeOnWithLevel:1.0 error:&error];
        } else {
            [device setTorchMode:AVCaptureTorchModeOff];
        }
        [device unlockForConfiguration];
    }
    self.flashlightBtn.tag = on ? 1 : 0;
    NSString *imageName = on ? @"flashlight.on.fill" : @"flashlight.off.fill";
    [self.flashlightBtn setImage:[UIImage systemImageNamed:imageName] forState:UIControlStateNormal];
    self.flashlightBtn.tintColor = on ? [UIColor systemYellowColor] : [UIColor whiteColor];
}

#pragma mark - Camera

- (void)setupCamera {
    self.processingQueue = dispatch_queue_create("com.vindecode.scan.processing", DISPATCH_QUEUE_SERIAL);
    dispatch_set_target_queue(self.processingQueue, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));

    AVAuthorizationStatus status = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (status == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (granted) {
                    [self setupCameraAfterPermission];
                } else {
                    [self showNoCameraAlert];
                }
            });
        }];
    } else if (status == AVAuthorizationStatusAuthorized) {
        [self setupCameraAfterPermission];
    } else {
        [self showNoCameraAlert];
    }
}

- (void)setupCameraAfterPermission {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device) {
        [self showNoCameraAlert];
        return;
    }
    self.captureDevice = device;

    // 自动对焦 + 自动曝光
    if ([device lockForConfiguration:nil]) {
        if ([device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]) {
            device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        }
        if ([device isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure]) {
            device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        if ([device isWhiteBalanceModeSupported:AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance]) {
            device.whiteBalanceMode = AVCaptureWhiteBalanceModeContinuousAutoWhiteBalance;
        }
        // 尝试锁定曝光和焦距以获得更稳定画面
        if ([device isExposureModeSupported:AVCaptureExposureModeLocked]) {
            device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
        }
        [device unlockForConfiguration];
    }

    NSError *error = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (error || !input) return;

    self.captureSession = [[AVCaptureSession alloc] init];
    // 优先高分辨率
    if ([self.captureSession canSetSessionPreset:AVCaptureSessionPreset1920x1080]) {
        self.captureSession.sessionPreset = AVCaptureSessionPreset1920x1080;
    } else {
        self.captureSession.sessionPreset = AVCaptureSessionPreset1280x720;
    }
    if ([self.captureSession canAddInput:input]) {
        [self.captureSession addInput:input];
    }

    AVCaptureVideoDataOutput *output = [[AVCaptureVideoDataOutput alloc] init];
    output.videoSettings = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)};
    output.alwaysDiscardsLateVideoFrames = YES;
    [output setSampleBufferDelegate:self queue:self.processingQueue];
    if ([self.captureSession canAddOutput:output]) {
        [self.captureSession addOutput:output];
    }

    // 预览层
    self.previewLayer = [AVCaptureVideoPreviewLayer layerWithSession:self.captureSession];
    self.previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    [self.cameraAreaView.layer insertSublayer:self.previewLayer atIndex:0];

    // ── Vision OCR（高精度 + 多语言）──────────────────
    self.textRequest = [[VNRecognizeTextRequest alloc] init];
    self.textRequest.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    self.textRequest.usesLanguageCorrection = NO;  // VIN是纯字母数字，不需要语言纠正
    self.textRequest.minimumTextHeight = 0.01f;
    // 支持中文和英文，VIN中的中文字符（如VIN标注）也能识别
    self.textRequest.recognitionLanguages = @[@"en-US"];

    // ── Vision 条码 ───────────────────────────────────
    self.barcodeRequest = [[VNDetectBarcodesRequest alloc] init];
    self.barcodeRequest.symbologies = @[
        VNBarcodeSymbologyCode128, VNBarcodeSymbologyCode39,
        VNBarcodeSymbologyCode93,  VNBarcodeSymbologyDataMatrix,
        VNBarcodeSymbologyQR
    ];

    // 激光扫描动画
    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(updateLaserLine)];
    self.displayLink.preferredFramesPerSecond = 60;
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [self.captureSession startRunning];
    });
}

- (void)showNoCameraAlert {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法访问相机"
                                                                   message:@"请在「设置」中允许VINDecode访问相机，以便扫描VIN码。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"去设置" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSURL *settingsURL = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
        if (settingsURL && [[UIApplication sharedApplication] canOpenURL:settingsURL]) {
            [[UIApplication sharedApplication] openURL:settingsURL options:@{} completionHandler:nil];
        }
        [self dismissViewControllerAnimated:YES completion:nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - AVCaptureVideoDataOutputSampleBufferDelegate

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    // 每帧都处理（去掉跳帧），用 isProcessing 控制并发即可
    if (self.foundVIN) return;

    self.frameCounter++;

    CVImageBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuffer) return;

    CGRect roiRect = [self calculateROI];
    if (CGRectIsEmpty(roiRect)) return;

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:pixelBuffer options:@{}];
    NSError *error = nil;

    // ──第一轮：条码 + OCR 同时识别────────────────────
    [handler performRequests:@[self.textRequest, self.barcodeRequest] error:&error];

    // ──条码检测（高精度，优先处理）────────────────────
    for (VNBarcodeObservation *barcode in self.barcodeRequest.results) {
        NSString *barcodeValue = barcode.payloadStringValue;
        if (barcodeValue.length == 0) continue;
        NSString *vin = [VDVINDecoder extractVINFromText:barcodeValue];
        if (vin) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self handleVINDetection:vin fromBarcode:YES];
            });
            return;
        }
    }

    // ──OCR 识别：收集所有候选文本──────────────────────
    NSMutableArray<NSString *> *allOCRTexts = [NSMutableArray array];

    for (VNRecognizedTextObservation *obs in self.textRequest.results) {
        // ROI 过滤：文字区域必须在扫描框范围内
        if (!CGRectIntersectsRect(roiRect, obs.boundingBox)) continue;

        // 提取 top 20 候选（OCR 常见错误，同一区域可能有多种解读）
        NSArray *candidates = [obs topCandidates:20];
        for (id cand in candidates) {
            float conf = [cand confidence];
            // 只要有合理置信度就收集（阈值设低，多多益善）
            if (conf >= 0.05f) {
                NSString *text = [cand string];
                if (text.length >= 5) {  // 过滤掉太短的碎片文字
                    [allOCRTexts addObject:text];
                }
            }
        }
    }

    // ──VIN 提取（4层策略，从严到宽）──────────────────
    // 策略1：直接提取 + Luhn校验（最严格）
    NSString *extractedVIN = [VDVINDecoder extractVINFromOCRTexts:allOCRTexts];

    // 策略2：如果策略1失败，尝试所有 OCR 文本的模糊组合
    if (!extractedVIN) {
        extractedVIN = [VDVINDecoder extractVINWithFuzzyFromTexts:allOCRTexts];
    }

    // 策略3：尝试从所有候选文本中找任何接近17位的字符串
    if (!extractedVIN) {
        extractedVIN = [VDVINDecoder extractBestCandidateFromTexts:allOCRTexts];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        [self handleVINDetection:extractedVIN fromBarcode:NO];
    });
}

// 防抖处理：连续 kDebounceCount 次相同VIN才确认
- (void)handleVINDetection:(NSString *)vin fromBarcode:(BOOL)fromBarcode {
    if (!vin || vin.length != 17) {
        // 无 VIN：重置计数，但保留短暂显示（防止闪烁）
        self.consecutiveCount = 0;
        self.currentVIN = nil;
        if (!fromBarcode) {
            self.consecutiveCount = 0;
            self.vinPreviewLabel.text = @"";
            self.vinPreviewLabel.hidden = YES;
            self.vinHighlightBox.hidden = YES;
            self.statusLabel.text = @"将VIN码对准扫描框";
        }
        return;
    }

    // ──条码来源：直接确认（条码精度极高，无需防抖）──
    if (fromBarcode) {
        [self onVINConfirmed:vin];
        return;
    }

    // ──OCR来源：防抖确认─────────────────────────────
    if ([vin isEqualToString:self.currentVIN]) {
        // VIN没变，计数+1
        self.consecutiveCount++;
        self.vinPreviewLabel.text = vin;
        self.vinPreviewLabel.hidden = NO;
        self.vinHighlightBox.hidden = NO;
        self.statusLabel.text = [NSString stringWithFormat:@"识别中 %ld/%ld", (long)self.consecutiveCount, (long)kDebounceCount];
        [self animateVinHighlight];

        if (self.consecutiveCount >= kDebounceCount) {
            [self onVINConfirmed:vin];
        }
    } else {
        // VIN变了（可能是OCR跳动），重置计数
        self.currentVIN = vin;
        self.consecutiveCount = 1;
        self.vinPreviewLabel.text = vin;
        self.vinPreviewLabel.hidden = NO;
        self.vinHighlightBox.hidden = NO;
        self.statusLabel.text = [NSString stringWithFormat:@"识别中 %ld/%ld", (long)self.consecutiveCount, (long)kDebounceCount];
        [self animateVinHighlight];
    }
}

- (void)onVINConfirmed:(NSString *)vin {
    if (self.foundVIN) return;  // 防止重复触发
    self.foundVIN = YES;

    // 震动反馈
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [gen impactOccurred];

    // 关闭手电筒
    [self setFlashlightOn:NO];

    // 解码并保存历史
    VDVINResult *result = [VDVINDecoder decodeEnhanced:vin];
    [[VDHistoryManager shared] saveHistory:result source:@"scan"];

    // 延迟跳转，让用户看到"识别成功"
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.foundVIN) return;  // 可能页面已消失
        VDVINResultViewController *vc = [[VDVINResultViewController alloc] initWithResult:result];
        vc.modalPresentationStyle = UIModalPresentationFullScreen;
        [self presentViewController:vc animated:YES completion:nil];
    });
}

- (void)animateVinHighlight {
    [UIView animateWithDuration:0.12 animations:^{
        self.vinHighlightBox.transform = CGAffineTransformMakeScale(1.04, 1.04);
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.1 animations:^{
            self.vinHighlightBox.transform = CGAffineTransformIdentity;
        }];
    }];
}

- (CGRect)calculateROI {
    // 确保ROI在视图布局完成后更新
    if (CGRectEqualToRect(self.cachedROI, CGRectMake(0, 0, 1, 1)) && self.scanFrameView) {
        [self updateCachedROI];
    }
    return self.cachedROI;
}

#pragma mark - UI Setup

- (void)setupUI {
    CGFloat sw = self.view.bounds.size.width;
    CGFloat sh = self.view.bounds.size.height;
    UIEdgeInsets safe = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) { safe = self.view.safeAreaInsets; }
    CGFloat topInset = safe.top > 0 ? safe.top : 44.0;

    // ── 全屏相机预览 ───────────────────────────────
    self.cameraAreaView = [[UIView alloc] initWithFrame:self.view.bounds];
    self.cameraAreaView.backgroundColor = [UIColor blackColor];
    self.cameraAreaView.clipsToBounds = YES;
    [self.view addSubview:self.cameraAreaView];

    // ── 半透明遮罩 ───────────────────────────────
    self.cameraOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
    self.cameraOverlay.backgroundColor = [UIColor clearColor];
    self.cameraOverlay.userInteractionEnabled = NO;
    [self.view addSubview:self.cameraOverlay];

    // ── 顶部导航栏 ────────────────────────────────
    CGFloat navBarHeight = 44.0;
    self.navBar = [[UIView alloc] initWithFrame:CGRectMake(0, topInset, sw, navBarHeight)];
    self.navBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    [self.view addSubview:self.navBar];

    // 关闭按钮
    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(8, 0, 44, 44);
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    closeBtn.tintColor = [UIColor whiteColor];
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.navBar addSubview:closeBtn];

    // 标题
    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(60, 10, sw - 160, 24)];
    titleLabel.text = @"VIN扫描";
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.textColor = [UIColor whiteColor];
    titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [self.navBar addSubview:titleLabel];

    // 手电筒按钮
    self.flashlightBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.flashlightBtn.frame = CGRectMake(sw - 96, 0, 44, 44);
    [self.flashlightBtn setImage:[UIImage systemImageNamed:@"flashlight.off.fill"] forState:UIControlStateNormal];
    self.flashlightBtn.tintColor = [UIColor whiteColor];
    self.flashlightBtn.tag = 0;
    [self.flashlightBtn addTarget:self action:@selector(toggleFlashlight:) forControlEvents:UIControlEventTouchUpInside];
    [self.navBar addSubview:self.flashlightBtn];

    // 灵敏度切换按钮
    self.sensitivityBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.sensitivityBtn.frame = CGRectMake(sw - 48, 0, 44, 44);
    [self.sensitivityBtn setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    self.sensitivityBtn.tintColor = [UIColor whiteColor];
    [self.sensitivityBtn addTarget:self action:@selector(toggleSensitivity:) forControlEvents:UIControlEventTouchUpInside];
    [self.navBar addSubview:self.sensitivityBtn];

    // ── 扫描框（黄色主题）──────────────────────────
    CGFloat frameInset = 40.0;
    CGFloat frameW = sw - frameInset * 2;
    CGFloat frameH = 220;  // 固定高度，与 VIN 条码比例匹配

    // 上下居中：扫描框 = 屏幕中心 - 手电筒区域(顶部44) - 扫描框一半
    CGFloat availableH = sh - topInset - safe.bottom - 140;  // 去掉顶部导航+底部卡片
    CGFloat scanAreaY = topInset + (availableH - frameH) / 2;

    self.scanFrameView = [[UIView alloc] initWithFrame:CGRectMake(frameInset, scanAreaY, frameW, frameH)];
    self.scanFrameView.clipsToBounds = YES;  // 激光线不能跑出扫描框
    [self.cameraAreaView addSubview:self.scanFrameView];

    // 扫描框边框（四角加粗，中间细）
    self.laserBorderView = [[UIView alloc] initWithFrame:self.scanFrameView.bounds];
    self.laserBorderView.backgroundColor = [UIColor clearColor];
    [self.scanFrameView addSubview:self.laserBorderView];
    [self drawThickCornersBorder];

    // 激光扫描线（绿色，两头尖角长条形）
    self.laserLine = [CAShapeLayer layer];
    self.laserLine.frame = CGRectMake(0, 0, frameW, frameH);
    self.laserLine.strokeColor = kVQGreenColor.CGColor;
    self.laserLine.lineWidth = 1.0;
    self.laserLine.lineCap = kCALineCapRound;
    self.laserLine.fillColor = nil;
    self.laserLine.shadowColor = kVQGreenColor.CGColor;
    self.laserLine.shadowRadius = 6;
    self.laserLine.shadowOpacity = 0.9;
    self.laserLine.shadowOffset = CGSizeZero;
    // 初始Y从中间开始（updateLaserLine会自动从frameH/2起步）
    self.laserGoingDown = YES;
    [self.scanFrameView.layer addSublayer:self.laserLine];
    [self updateLaserLinePath];

    // ── 扫描框上方提示文字 ─────────────────────────
    // 紧贴扫描框上方，间距12pt
    CGFloat hintY = scanAreaY - 44;
    self.cameraHintLabel = [[UILabel alloc] initWithFrame:CGRectMake(frameInset, hintY, frameW, 30)];
    self.cameraHintLabel.textAlignment = NSTextAlignmentCenter;
    self.cameraHintLabel.numberOfLines = 1;
    self.cameraHintLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    self.cameraHintLabel.text = @"请对准VIN码进行扫描";
    self.cameraHintLabel.textColor = [UIColor whiteColor];
    self.cameraHintLabel.layer.shadowColor = [UIColor blackColor].CGColor;
    self.cameraHintLabel.layer.shadowRadius = 4;
    self.cameraHintLabel.layer.shadowOpacity = 0.8;
    self.cameraHintLabel.layer.shadowOffset = CGSizeMake(0, 1);
    [self.cameraAreaView addSubview:self.cameraHintLabel];

    // ── 扫描框下方识别结果 ─────────────────────────
    // 紧贴扫描框下方，间距12pt
    CGFloat resultY = scanAreaY + frameH + 12;
    CGFloat boxH = 44;
    CGFloat boxY = resultY - 2;
    self.vinHighlightBox = [[UIView alloc] initWithFrame:CGRectMake(frameInset + 20, boxY, frameW - 40, boxH)];
    self.vinHighlightBox.backgroundColor = [kVQGreenColor colorWithAlphaComponent:0.15];
    self.vinHighlightBox.layer.borderColor = [kVQGreenColor colorWithAlphaComponent:0.8].CGColor;
    self.vinHighlightBox.layer.borderWidth = 1.0;
    self.vinHighlightBox.layer.cornerRadius = 8;
    self.vinHighlightBox.hidden = YES;
    [self.cameraAreaView addSubview:self.vinHighlightBox];

    self.vinPreviewLabel = [[UILabel alloc] initWithFrame:CGRectMake(frameInset, resultY, frameW, 36)];
    self.vinPreviewLabel.textAlignment = NSTextAlignmentCenter;
    self.vinPreviewLabel.font = [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightSemibold];
    self.vinPreviewLabel.textColor = kVQGreenColor;
    self.vinPreviewLabel.adjustsFontSizeToFitWidth = YES;
    self.vinPreviewLabel.minimumScaleFactor = 0.7;
    self.vinPreviewLabel.hidden = YES;
    self.vinPreviewLabel.layer.shadowColor = [UIColor blackColor].CGColor;
    self.vinPreviewLabel.layer.shadowRadius = 4;
    self.vinPreviewLabel.layer.shadowOpacity = 0.8;
    self.vinPreviewLabel.layer.shadowOffset = CGSizeMake(0, 1);
    [self.cameraAreaView addSubview:self.vinPreviewLabel];
    [self.cameraAreaView bringSubviewToFront:self.vinPreviewLabel];

    // 对焦指示器
    self.focusIndicator = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 80, 80)];
    self.focusIndicator.layer.borderColor = kVQGreenColor.CGColor;
    self.focusIndicator.layer.borderWidth = 2.0;
    self.focusIndicator.layer.cornerRadius = 40;
    self.focusIndicator.alpha = 0;
    [self.view addSubview:self.focusIndicator];

    // ── 底部操作卡片 ───────────────────────────────
    CGFloat cardH = 140;
    CGFloat cardY = sh - cardH - safe.bottom;
    self.actionsCard = [[UIView alloc] initWithFrame:CGRectMake(0, cardY, sw, cardH)];
    self.actionsCard.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.10 alpha:1.0];
    self.actionsCard.layer.cornerRadius = 24;
    self.actionsCard.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    [self.view addSubview:self.actionsCard];

    // 状态文字
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 20, sw - 48, 24)];
    self.statusLabel.text = @"将VIN码对准扫描框";
    self.statusLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.statusLabel.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self.actionsCard addSubview:self.statusLabel];

    // 分隔线
    UIView *separator = [[UIView alloc] initWithFrame:CGRectMake(24, 52, sw - 48, 1)];
    separator.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    [self.actionsCard addSubview:separator];

    // 手动输入按钮
    CGFloat btnW = (sw - 48 - 12) / 2;
    CGFloat btnH = 48;
    self.manualInputBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    self.manualInputBtn.frame = CGRectMake(24, 68, btnW, btnH);
    self.manualInputBtn.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    self.manualInputBtn.layer.cornerRadius = 12;
    self.manualInputBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    [self.manualInputBtn setTitle:@"手动输入" forState:UIControlStateNormal];
    [self.manualInputBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.manualInputBtn addTarget:self action:@selector(manualTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.actionsCard addSubview:self.manualInputBtn];

    // 完成按钮（黄色）
    UIButton *doneBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    doneBtn.frame = CGRectMake(24 + btnW + 12, 68, btnW, btnH);
    doneBtn.backgroundColor = kVQGreenColor;
    doneBtn.layer.cornerRadius = 12;
    doneBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [doneBtn setTitle:@"完成" forState:UIControlStateNormal];
    [doneBtn setTitleColor:[UIColor blackColor] forState:UIControlStateNormal];
    [doneBtn addTarget:self action:@selector(doneTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.actionsCard addSubview:doneBtn];
}

- (void)addCornerDecorations:(UIView *)target color:(UIColor *)color len:(CGFloat)len thick:(CGFloat)thick {
    CGFloat w = target.bounds.size.width;
    CGFloat h = target.bounds.size.height;
    UIColor *c = [color colorWithAlphaComponent:1.0];

    [self makeCornerAt:CGRectMake(-1, -1, len, thick) in:target color:c];
    [self makeCornerAt:CGRectMake(-1, -1, thick, len) in:target color:c];
    [self makeCornerAt:CGRectMake(w - len + 1, -1, len, thick) in:target color:c];
    [self makeCornerAt:CGRectMake(w - thick + 1, -1, thick, len) in:target color:c];
    [self makeCornerAt:CGRectMake(-1, h - thick + 1, len, thick) in:target color:c];
    [self makeCornerAt:CGRectMake(-1, h - len + 1, thick, len) in:target color:c];
    [self makeCornerAt:CGRectMake(w - len + 1, h - thick + 1, len, thick) in:target color:c];
    [self makeCornerAt:CGRectMake(w - thick + 1, h - len + 1, thick, len) in:target color:c];
}

- (void)makeCornerAt:(CGRect)frame in:(UIView *)target color:(UIColor *)color {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    layer.backgroundColor = color.CGColor;
    layer.cornerRadius = frame.size.height / 2.0;
    [target.layer addSublayer:layer];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)manualTapped {
    [self dismissViewControllerAnimated:YES completion:^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"VDOpenManualInput" object:nil];
    }];
}

- (void)doneTapped {
    if (self.foundVIN) {
        // 已跳转过，无需重复操作
        return;
    } else if (self.currentVIN && self.consecutiveCount >= 1) {
        // 用户主动点完成，只要有识别到VIN就跳转
        [self onVINConfirmed:self.currentVIN];
    } else {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"提示"
                                                                       message:@"请先扫描到 VIN 码"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}

#pragma mark - 四角加粗边框绘制

- (void)drawThickCornersBorder {
    // 清除旧的边框
    for (CALayer *sub in [self.laserBorderView.layer.sublayers copy]) {
        [sub removeFromSuperlayer];
    }

    CGFloat w = self.scanFrameView.bounds.size.width;
    CGFloat h = self.scanFrameView.bounds.size.height;
    CGFloat cornerLen = 30.0;  // 四角加粗长度
    CGFloat thickLineW = 4.0;  // 四角线宽
    CGFloat thinLineW = 1.5;   // 中间线宽
    CGFloat radius = 16.0;     // 圆角半径

    UIBezierPath *path = [UIBezierPath bezierPath];

    // 左上角 - 横线
    [path moveToPoint:CGPointMake(radius, 0)];
    [path addLineToPoint:CGPointMake(0, 0)];
    [path addLineToPoint:CGPointMake(0, radius)];
    // 左上角 - 竖线
    [path moveToPoint:CGPointMake(0, radius)];
    [path addLineToPoint:CGPointMake(0, cornerLen)];

    // 右上角 - 横线
    [path moveToPoint:CGPointMake(w - radius, 0)];
    [path addLineToPoint:CGPointMake(w, 0)];
    [path addLineToPoint:CGPointMake(w, radius)];
    // 右上角 - 竖线
    [path moveToPoint:CGPointMake(w, radius)];
    [path addLineToPoint:CGPointMake(w, cornerLen)];

    // 左下角 - 竖线（从底部往左上角方向）
    [path moveToPoint:CGPointMake(0, h - radius - cornerLen)];
    [path addLineToPoint:CGPointMake(0, h - radius)];
    // 左下角圆弧
    [path addQuadCurveToPoint:CGPointMake(radius, h)
                  controlPoint:CGPointMake(0, h)];
    // 左下角 - 横线
    [path addLineToPoint:CGPointMake(radius + cornerLen, h)];

    // 右下角 - 横线
    [path addLineToPoint:CGPointMake(w - radius - cornerLen, h)];
    // 右下角圆弧
    [path addQuadCurveToPoint:CGPointMake(w, h - radius)
                  controlPoint:CGPointMake(w, h)];
    // 右下角 - 竖线
    [path moveToPoint:CGPointMake(w, h - radius - cornerLen)];
    [path addLineToPoint:CGPointMake(w, h - radius)];

    // 四个角加粗
    CAShapeLayer *thickLayer = [CAShapeLayer layer];
    thickLayer.path = path.CGPath;
    thickLayer.strokeColor = kVQGreenColor.CGColor;
    thickLayer.lineWidth = thickLineW;
    thickLayer.fillColor = nil;
    thickLayer.lineCap = kCALineCapRound;
    thickLayer.lineJoin = kCALineJoinRound;
    [self.laserBorderView.layer addSublayer:thickLayer];

    // 中间四条边细线
    UIBezierPath *thinPath = [UIBezierPath bezierPath];

    // 上边（中间部分）
    CGFloat topEnd = w - cornerLen;
    [thinPath moveToPoint:CGPointMake(radius + cornerLen, 0)];
    [thinPath addLineToPoint:CGPointMake(topEnd, 0)];

    // 下边（中间部分）
    [thinPath moveToPoint:CGPointMake(radius + cornerLen, h)];
    [thinPath addLineToPoint:CGPointMake(topEnd, h)];

    // 左边（中间部分）
    CGFloat leftEnd = h - cornerLen;
    [thinPath moveToPoint:CGPointMake(0, radius + cornerLen)];
    [thinPath addLineToPoint:CGPointMake(0, leftEnd)];

    // 右边（中间部分）
    [thinPath moveToPoint:CGPointMake(w, radius + cornerLen)];
    [thinPath addLineToPoint:CGPointMake(w, leftEnd)];

    CAShapeLayer *thinLayer = [CAShapeLayer layer];
    thinLayer.path = thinPath.CGPath;
    thinLayer.strokeColor = [kVQGreenColor colorWithAlphaComponent:0.7].CGColor;
    thinLayer.lineWidth = thinLineW;
    thinLayer.fillColor = nil;
    thinLayer.lineCap = kCALineCapSquare;
    [self.laserBorderView.layer addSublayer:thinLayer];
}

#pragma mark - 激光线动画

- (void)updateLaserLinePath {
    if (!self.scanFrameView.bounds.size.width) return;
    CGFloat laserW = self.scanFrameView.bounds.size.width - 40.0;
    CGFloat laserX = 20.0;
    CGFloat laserY = self.laserLine.frame.origin.y + 1.0; // 居中到线高的一半

    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(laserX, laserY)];
    [path addLineToPoint:CGPointMake(laserX + laserW, laserY)];
    self.laserLine.path = path.CGPath;
}

- (void)updateLaserLine {
    // 激光线在扫描框全区域内上下往返
    CGFloat frameH = self.scanFrameView.bounds.size.height;
    CGFloat frameW = self.scanFrameView.bounds.size.width;
    CGFloat maxY = frameH - 6;  // 底部留6pt边距
    CGFloat minY = 6;            // 顶部留6pt边距
    CGFloat speed = 1.5;

    // 初始化 Y 坐标（从中间开始）
    if (self.laserCurrentY == 0) {
        self.laserCurrentY = frameH / 2;
    }

    // 计算新位置
    CGFloat newY;
    if (self.laserGoingDown) {
        newY = self.laserCurrentY + speed;
        if (newY >= maxY) {
            newY = maxY;
            self.laserGoingDown = NO;
        }
    } else {
        newY = self.laserCurrentY - speed;
        if (newY <= minY) {
            newY = minY;
            self.laserGoingDown = YES;
        }
    }
    self.laserCurrentY = newY;

    // 保持 frame 满框，只更新路径
    self.laserLine.frame = CGRectMake(0, 0, frameW, frameH);
    // 路径 Y 坐标 = laserCurrentY
    CGFloat laserW = frameW - 40.0;
    CGFloat laserX = 20.0;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(laserX, newY)];
    [path addLineToPoint:CGPointMake(laserX + laserW, newY)];
    self.laserLine.path = path.CGPath;
}

#pragma mark - 点击对焦

- (void)handleTapToFocus:(UITapGestureRecognizer *)gesture {
    CGPoint tapPoint = [gesture locationInView:self.view];
    CGPoint focusPoint = CGPointMake(tapPoint.x / self.view.bounds.size.width,
                                     tapPoint.y / self.view.bounds.size.height);

    AVCaptureDevice *device = self.captureDevice;
    if (!device || ![device isFocusPointOfInterestSupported]) return;

    NSError *error = nil;
    if ([device lockForConfiguration:&error]) {
        device.focusPointOfInterest = focusPoint;
        device.focusMode = AVCaptureFocusModeAutoFocus;
        device.exposurePointOfInterest = focusPoint;
        device.exposureMode = AVCaptureExposureModeAutoExpose;
        [device unlockForConfiguration];
    }
    [self showFocusIndicatorAt:tapPoint];
}

- (void)showFocusIndicatorAt:(CGPoint)point {
    self.focusIndicator.center = point;
    self.focusIndicator.transform = CGAffineTransformMakeScale(1.5, 1.5);
    self.focusIndicator.alpha = 1.0;

    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.focusIndicator.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) {
        [UIView animateWithDuration:0.5 delay:0.5 options:0 animations:^{
            self.focusIndicator.alpha = 0.0;
        } completion:nil];
    }];
}

#pragma mark - 灵敏度切换

- (void)toggleSensitivity:(UIButton *)sender {
    self.isIndoorMode = !self.isIndoorMode;
    if (self.isIndoorMode) {
        self.textRequest.minimumTextHeight = 0.005f;  // 更低的文字高度阈值
        self.cameraHintLabel.text = @"室内模式：低光环境，灵敏度提升";
    } else {
        self.textRequest.minimumTextHeight = 0.01f;
        self.cameraHintLabel.text = @"请将VIN码对准扫描框";
    }

    // 切换时重置识别状态
    self.consecutiveCount = 0;
    self.currentVIN = nil;
}

@end
