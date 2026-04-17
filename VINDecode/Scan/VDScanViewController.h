#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>

NS_ASSUME_NONNULL_BEGIN

@interface VDScanViewController : UIViewController

@property (nonatomic, strong, nullable) AVCaptureDevice *captureDevice;  // 用于手电筒控制
@property (nonatomic, strong, nullable) VNDetectBarcodesRequest *barcodeRequest; // Vision条码检测

@end

NS_ASSUME_NONNULL_END
