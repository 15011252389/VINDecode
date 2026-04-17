//  VINOCRUtil.m
//  VINDecode
//
//  Created by 白翔龙 on 2026/4/13.
//  2026-04-15 重构：条码检测优先 + OCR低阈值 + 多候选提取

#import "VINOCRUtil.h"
#import <Vision/Vision.h>
#import "VINValidator.h"
#import "VDVinDecoder.h"

@implementation VINOCRUtil


+ (void)recognizeVINFromImage:(UIImage *)image
                   completion:(void(^)(NSString * _Nullable, BOOL))completion
{
    if (!image) {
        completion(nil, NO);
        return;
    }

    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        
        // ═════════ 第一优先：条码检测（与扫描页同级别） ═════════
        NSString *barcodeResult = [self detectBarcodeFromImage:image];
        if (barcodeResult) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(barcodeResult, YES);
            });
            return;
        }
        
        // ═════════ 第二优先：OCR 文字识别（低阈值） ═════════
        [self performOCRFromImage:image completion:^(NSString *vin, BOOL isValid) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(vin, isValid);
            });
        }];
    });
}

/// 条码检测 — 与扫描页VDScanViewController同级别的高精度识别
+ (NSString *)detectBarcodeFromImage:(UIImage *)image
{
    VNDetectBarcodesRequest *barcodeReq = [[VNDetectBarcodesRequest alloc] init];
    barcodeReq.symbologies = @[
        VNBarcodeSymbologyCode128, VNBarcodeSymbologyCode39,
        VNBarcodeSymbologyCode93,  VNBarcodeSymbologyDataMatrix,
        VNBarcodeSymbologyQR,     VNBarcodeSymbologyEAN13,
        VNBarcodeSymbologyUPCE
    ];
    
    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image.CGImage options:@{}];
    NSError *err;
    [handler performRequests:@[barcodeReq] error:&err];
    if (err) return nil;
    
    for (VNBarcodeObservation *obs in barcodeReq.results) {
        NSString *payload = obs.payloadStringValue;
        if (!payload || payload.length == 0) continue;
        // 使用扫描页同款提取方法（支持模糊匹配，不强制Luhn）
        NSString *vin = [VDVINDecoder extractVINFromText:payload];
        if (vin && vin.length >= 10) return vin; // 有足够长的候选就返回
    }
    return nil;
}

/// OCR文字识别 — minimumTextHeight降到0.01与扫描一致 + 多候选提取
+ (void)performOCRFromImage:(UIImage *)image completion:(void(^)(NSString *, BOOL))completion
{
    VNRecognizeTextRequest *request = [[VNRecognizeTextRequest alloc] initWithCompletionHandler:^(VNRequest *req, NSError *err) {
        if (err) {
            completion(nil, NO);
            return;
        }
        
        NSMutableString *fullText = [NSMutableString string];
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        
        for (VNRecognizedTextObservation *obs in req.results) {
            NSArray<VNRecognizedText *> *topN = [obs topCandidates:5]; // 多候选
            if (topN.count > 0) {
                [candidates addObject:topN[0].string];
                [fullText appendString:topN[0].string];
                // 用空格分隔多个候选结果，增加正则匹配机会
                for (NSInteger i = 1; i < MIN(topN.count, 3); i++) {
                    [fullText appendFormat:@" %@", topN[i].string];
                }
            }
        }
        
        // 方案A: 直接从完整文本正则提取
        NSString *vin = [self extractValidVINFromFullText:fullText];
        
        // 方案B: 如果方案A失败，逐个候选尝试模糊匹配
        if (!vin) {
            vin = [self extractVINFromCandidates:candidates];
        }
        
        BOOL isValid = (vin != nil);
        completion(vin, isValid);
    }];

    // ========== 与扫描页一致的敏感配置 ==========
    request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    request.recognitionLanguages = @[@"en-US"];
    request.usesLanguageCorrection = NO;
    request.minimumTextHeight = 0.01f;  // ★ 关键修复：从0.05降到0.01，和扫描页一致
    
    if (@available(iOS 16.0, *)) {
        request.automaticallyDetectsLanguage = NO;
        request.revision = VNRecognizeTextRequestRevision3;
    } else if (@available(iOS 14.0, *)) {
        request.revision = VNRecognizeTextRequestRevision2;
    } else {
        request.revision = VNRecognizeTextRequestRevision1;
    }

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image.CGImage options:@{}];
    NSError *err;
    [handler performRequests:@[request] error:&err];
    if (err) completion(nil, NO);
}

/// 从候选字符串中逐一尝试用扫描页的extractVINFromText方法提取
+ (NSString *)extractVINFromCandidates:(NSArray<NSString *>*)candidates
{
    for (NSString *candidate in candidates) {
        NSString *vin = [VDVINDecoder extractVINFromText:candidate];
        if (vin) return vin;
    }
    return nil;
}

// 从整段文本中提取合法 VIN（兜底方案）
+ (NSString *)extractValidVINFromFullText:(NSString *)fullText
{
    if (!fullText || fullText.length == 0) return nil;

    NSString *upper = fullText.uppercaseString;
    
    // 匹配所有 17 位字母数字组合
    NSString *pattern = @"[A-HJ-NPR-Z0-9]{17}";
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    NSArray *matches = [regex matchesInString:upper options:0 range:NSMakeRange(0, upper.length)];

    for (NSTextCheckingResult *match in matches) {
        NSString *candidate = [upper substringWithRange:match.range];

        // 排除 I O Q
        if ([candidate containsString:@"I"] || [candidate containsString:@"O"] || [candidate containsString:@"Q"]) {
            continue;
        }

        // Luhn校验位验证
        if ([VINValidator isValidVIN:candidate]) {
            return candidate;
        }
    }

    return nil;
}


@end
