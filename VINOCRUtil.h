//
//  VINOCRUtil.h
//  VINDecode
//
//  Created by 白翔龙 on 2026/4/13.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN

@interface VINOCRUtil : NSObject

/// 从图片中识别并提取合法 VIN（自动清洗、提取、校验）
+ (void)recognizeVINFromImage:(UIImage *)image
                   completion:(void(^)(NSString * _Nullable vin, BOOL isValid))completion;

// 从整段文本中提取合法 VIN
+ (NSString *)extractValidVINFromFullText:(NSString *)fullText;
@end

NS_ASSUME_NONNULL_END
