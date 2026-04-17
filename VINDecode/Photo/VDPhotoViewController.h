#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 裁剪框控制柄类型（用于触摸命中检测）

typedef NS_ENUM(NSInteger, VDCropHandleType) {
    VDCropHandleNone = -1,
    VDCropHandleTopLeft = 0,     // 左上角
    VDCropHandleTopRight = 1,    // 右上角
    VDCropHandleBottomLeft = 2,  // 左下角
    VDCropHandleBottomRight = 3, // 右下角
    VDCropHandleTop = 4,         // 上边
    VDCropHandleBottom = 5,      // 下边
    VDCropHandleLeft = 6,        // 左边
    VDCropHandleRight = 7,       // 右边
    VDCropHandleCenter = 8,      // 内部整体拖动
};

@interface VDPhotoViewController : UIViewController

@end

NS_ASSUME_NONNULL_END
