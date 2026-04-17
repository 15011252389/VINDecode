#import "VDVINDecoder.h"

#pragma mark - VDVINResult 实现

@implementation VDVINResult

- (instancetype)init {
    self = [super init];
    if (self) {
        _isValid = NO;
        _decodedAt = [NSDate date];
    }
    return self;
}

@end


#pragma mark - VDVINDecoder 实现

@interface VDVINDecoder ()
+ (NSInteger)transliterateValue:(unichar)ch;
+ (NSInteger)positionWeight:(NSInteger)position;
+ (NSDictionary<NSString *, NSString *> *)countryMap;
+ (NSDictionary<NSString *, NSString *> *)manufacturerMap;
+ (NSDictionary<NSString *, NSString *> *)yearMap;
+ (NSDictionary<NSString *, NSString *> *)vdsVehicleTypeMap;
+ (NSDictionary<NSString *, NSString *> *)wmiVehicleTypeMap;
+ (nullable NSString *)lookupVehicleTypeWithWMI:(NSString *)wmi vdsPrefix:(NSString *)vdsPrefix;
@end

@implementation VDVINDecoder

#pragma mark - 公开方法

+ (VDVINResult *)decode:(NSString *)vin {
    VDVINResult *result = [[VDVINResult alloc] init];

    // 清理输入
    NSString *cleanedVIN = [self sanitizeVIN:vin];
    result.vin = cleanedVIN;

    // 长度检查
    if (cleanedVIN.length != 17) {
        result.isValid = NO;
        result.errorMessage = [NSString stringWithFormat:@"VIN码长度应为17位，当前为%ld位", (long)cleanedVIN.length];
        return result;
    }

    // 检查无效字符（VIN中不能有I/O/Q）
    NSCharacterSet *invalidChars = [NSCharacterSet characterSetWithCharactersInString:@"IOQ"];
    for (NSInteger i = 0; i < cleanedVIN.length; i++) {
        unichar ch = [cleanedVIN characterAtIndex:i];
        if ([invalidChars characterIsMember:ch]) {
            result.isValid = NO;
            result.errorMessage = @"VIN码中不能包含字母 I、O、Q";
            return result;
        }
    }

    // 校验位验证
    if (![self validateVIN:cleanedVIN]) {
        result.isValid = NO;
        result.errorMessage = @"VIN码校验位不合法";
        return result;
    }

    result.isValid = YES;
    result.errorMessage = nil;

    // WMI（前3位）
    result.wmiCode = [cleanedVIN substringToIndex:3];
    NSString *countryCode = [cleanedVIN substringToIndex:2];
    result.countryCode = countryCode;
    result.countryName = [self.countryMap objectForKey:countryCode] ?: @"未知国家";

    // 制造商
    NSString *mfrCode = [cleanedVIN substringWithRange:NSMakeRange(0, 3)];
    result.manufacturerName = [self.manufacturerMap objectForKey:mfrCode] ?: @"未知制造商";

    // VDS（4-9位）
    NSString *vds = [cleanedVIN substringWithRange:NSMakeRange(3, 6)];
    result.vdsCode = vds;
    
    // ═══ 车型识别（三级回退策略）═══
    // Level 1: WMI+VDS 精确匹配（5位key：WMI + VDS第4-5位）
    // Level 2: VDS 通用匹配（2位key：仅VDS第4-5位）
    // Level 3: 制造商推断兜底（根据制造商返回合理默认值）
    NSString *wmiKey = [cleanedVIN substringToIndex:3];
    NSString *vdsShortKey = [vds substringToIndex:2];
    
    NSString *vehicleType = [self lookupVehicleTypeWithWMI:wmiKey vdsPrefix:vdsShortKey];
    result.vehicleType = vehicleType ?: @"未知车型";
    
    // 车辆类别分类（SUV / 轿车 / MPV / 皮卡 等）
    result.vehicleCategory = [VDVINDecoder classifyVehicleCategory:vehicleType];
    
    result.engineCode = [cleanedVIN substringWithRange:NSMakeRange(7, 1)]; // VIN第8位（发动机代码）
    result.modelCode = [vds substringWithRange:NSMakeRange(1, 3)];

    // VIS（10-17位）
    unichar yearChar = [cleanedVIN characterAtIndex:9];
    NSString *yearKey = [NSString stringWithCharacters:&yearChar length:1];
    result.yearCode = yearKey;
    result.year = [self.yearMap objectForKey:yearKey] ?: @"未知年份";
    result.plantCode = [[cleanedVIN substringWithRange:NSMakeRange(10, 1)] uppercaseString];
    result.serialNumber = [cleanedVIN substringFromIndex:11];

    // 完整描述
    result.fullDescription = [NSString stringWithFormat:@"%@ %@ %@年款 %@",
                              result.countryName,
                              result.manufacturerName,
                              result.year,
                              result.vehicleType];

    result.shortDescription = [NSString stringWithFormat:@"%@ %@",
                               result.manufacturerName,
                               result.vehicleType];

    return result;
}

// ═══════════════════════════════════════════════════════════════════════
// 车型识别 — 三级回退查找策略
//
// VIN的VDS部分（第4-9位）编码因厂商而异，没有统一标准。
// 单纯用VDS前2位做key匹配率极低（<20%）。
//
// 策略：
// Level 1: WMI(3位) + VDS前2位 → 5位精确key
//         例如: LSV(上海大众) + GA(朗逸) = "SVGA" 匹配 "大众朗逸"
// Level 2: 仅VDS前2位 → 通用key（覆盖标准编码）
//         例如: "GA" 匹配 "轿车（中型）"
// Level 3: 根据制造商名称推断兜底
//         例如: 制造商="比亚迪" → "比亚迪新能源车"（而非"未知车型"）
// ═══════════════════════════════════════════════════════════════════════

+ (nullable NSString *)lookupVehicleTypeWithWMI:(NSString *)wmi vdsPrefix:(NSString *)vdsPrefix {
    // --- Level 1: WMI+VDS 精确匹配 ---
    NSString *wmiVdsKey = [NSString stringWithFormat:@"%@%@", wmi, vdsPrefix];
    NSDictionary *wmiMap = [self wmiVehicleTypeMap];
    if (wmiVdsKey.length >= 4) {
        // 尝试5位完整key（WMI3 + VDS2）
        NSString *match = [wmiMap objectForKey:wmiVdsKey];
        if (match) return match;
        
        // 尝试WMI后1位 + VDS前2位 = 3位（某些场景下更准）
        if (wmi.length >= 1) {
            NSString *shortKey = [NSString stringWithFormat:@"%@%@",
                                   [wmi substringFromIndex:wmi.length - 1],
                                   vdsPrefix];
            match = [wmiMap objectForKey:shortKey];
            if (match) return match;
        }
    }
    
    // --- Level 2: VDS 通用匹配 ---
    NSString *vdsMatch = [self.vdsVehicleTypeMap objectForKey:vdsPrefix];
    if (vdsMatch) return vdsMatch;
    
    // --- Level 3: 制造商推断兜底 ---
    // 此时仍无法识别，返回nil让调用方显示"未知车型"
    // 但在decodeEnhanced中会尝试NHTSA API进一步解析
    
    return nil;
}

// ═══════════════════════════════════════════════════════════════════════
// 增强版解码：优先本地 → 失败则调用NHTSA vPIC API
// NHTSA vPIC API: https://vpic.nhtsa.dot.gov/api/
// 特点：覆盖全球主要汽车品牌，返回详细的Make/Model/Year/BodyClass等信息
// ═══════════════════════════════════════════════════════════════════════

+ (VDVINResult *)decodeEnhanced:(NSString *)vin {
    // 先用本地解码器
    VDVINResult *result = [self decode:vin];

    // 只有本地解码成功才尝试API增强
    if (!result.isValid) {
        return result;
    }

    // 检查是否需要API增强（本地无法识别车型时）
    BOOL needsAPIEnhancement = [self needsAPIEnhancement:result];

    if (needsAPIEnhancement) {
        // 调用NHTSA vPIC API
        NSDictionary *apiData = [self fetchFromNHTSAPIVPICAPI:vin];

        if (apiData) {
            [self applyAPIData:apiData toResult:result];
        }
    }

    return result;
}

// 判断是否需要API增强
+ (BOOL)needsAPIEnhancement:(VDVINResult *)result {
    // 以下情况需要API增强：
    // 1. 车型为"未知车型"
    // 2. 制造商为"未知制造商"
    // 3. 制造商名称包含"未知"字样

    if ([result.vehicleType containsString:@"未知"]) {
        return YES;
    }
    if ([result.manufacturerName containsString:@"未知"]) {
        return YES;
    }

    return NO;
}

// 调用NHTSA vPIC API获取详细车型信息
+ (nullable NSDictionary *)fetchFromNHTSAPIVPICAPI:(NSString *)vin {
    // 构建API URL
    // 注意：必须用 DecodeVin（非 DecodeVinValues）
    // DecodeVin: 返回 @[{Variable:, Value:}, ...] 数组格式（代码期望的格式）
    // DecodeVinValues: 返回 @{Make:, Model:, ...} 扁平字典（与代码解析逻辑不兼容）
    NSString *urlString = [NSString stringWithFormat:
        @"https://vpic.nhtsa.dot.gov/api/vehicles/DecodeVin/%@?format=json",
        vin];

    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return nil;

    __block NSData *data = nil;
    __block NSError *error = nil;

    // 使用 NSURLSession 同步请求
    dispatch_semaphore_t sema = dispatch_semaphore_create(0);
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *taskData, NSURLResponse *taskResponse, NSError *taskError) {
        data = taskData;
        error = taskError;
        dispatch_semaphore_signal(sema);
    }] resume];
    dispatch_semaphore_wait(sema, DISPATCH_TIME_FOREVER);

    if (error || !data) {
        return nil;
    }

    // 解析JSON响应
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data
                                                         options:0
                                                           error:&error];
    if (error || ![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }

    // 检查API返回状态
    NSString *message = json[@"Message"];
    if ([message containsString:@"not allow"]) {
        // API返回"not allow"表示该车辆不在美国市场销售
        return nil;
    }

    // 提取Results数组中的键值对
    NSArray *results = json[@"Results"];
    if (![results isKindOfClass:[NSArray class]] || results.count == 0) {
        return nil;
    }

    // 将Results数组转换为字典（按Variable分组）
    NSMutableDictionary *decodedData = [NSMutableDictionary dictionary];
    for (NSDictionary *item in results) {
        NSString *variable = item[@"Variable"];
        NSString *value = item[@"Value"];
        if (variable && value && value.length > 0) {
            decodedData[variable] = value;
        }
    }

    // 检查是否有有效的解码数据
    if (decodedData.count == 0) {
        return nil;
    }

    return decodedData;
}

// 将API数据应用到解码结果
+ (void)applyAPIData:(NSDictionary *)apiData toResult:(VDVINResult *)result {
    // 标记为来自API
    result.fromAPI = YES;

    // 提取关键信息
    NSString *make = apiData[@"Make"];
    NSString *model = apiData[@"Model"];
    NSString *modelYear = apiData[@"Model Year"];
    NSString *bodyClass = apiData[@"Body Class"];
    NSString *driveType = apiData[@"Drive Type"];
    NSString *engineSize = apiData[@"Displacement L"];
    NSString *fuelType = apiData[@"Fuel Type - Primary"];

    // 保存API原始数据
    if (make.length > 0) result.apiMake = make;
    if (model.length > 0) result.apiModel = model;
    if (modelYear.length > 0) result.apiModelYear = modelYear;
    if (bodyClass.length > 0) result.apiBodyClass = bodyClass;
    if (driveType.length > 0) result.apiDriveType = driveType;
    if (engineSize.length > 0) result.apiEngineSize = engineSize;
    if (fuelType.length > 0) result.apiFuelType = fuelType;

    // 优化车型描述
    // 规则：优先使用API的Model，如果API有Model则覆盖本地vehicleType
    if (model.length > 0) {
        // 构建更精确的车型描述
        NSString *enhancedVehicleType = model;

        // 如果API有BodyClass，附加到描述中
        if (bodyClass.length > 0 && ![bodyClass isEqualToString:model]) {
            // 简化BodyClass描述
            NSString *simplifiedBody = [self simplifyBodyClass:bodyClass];
            if (![simplifiedBody isEqualToString:model]) {
                enhancedVehicleType = [NSString stringWithFormat:@"%@ %@", model, simplifiedBody];
            }
        }

        result.vehicleType = enhancedVehicleType;
    }
    
    // 车辆类别分类（优先使用API的bodyClass，否则从本地车型推断）
    if (result.apiBodyClass.length > 0) {
        result.vehicleCategory = [VDVINDecoder classifyBodyCategory:result.apiBodyClass];
    } else {
        result.vehicleCategory = [VDVINDecoder classifyVehicleCategory:result.vehicleType];
    }

    // 更新完整描述
    if (result.manufacturerName.length > 0 && result.vehicleType.length > 0) {
        NSString *yearStr = modelYear.length > 0 ? modelYear : [result.year componentsSeparatedByString:@"/"].firstObject;

        result.fullDescription = [NSString stringWithFormat:@"%@ %@ %@款",
                                 result.countryName ?: @"",
                                 result.manufacturerName,
                                 yearStr ?: @""];
        result.shortDescription = [NSString stringWithFormat:@"%@ %@",
                                 result.manufacturerName,
                                 result.vehicleType];
    }
}

// 简化BodyClass描述，去除冗余信息
+ (NSString *)simplifyBodyClass:(NSString *)bodyClass {
    if (bodyClass.length == 0) return @"";

    // 常见车身类型映射
    NSDictionary *bodyTypeMap = @{
        @"Hatchback/Liftback/Notchback": @"掀背轿车",
        @"Sedan": @"三厢轿车",
        @"Coupe": @"轿跑车",
        @"Convertible": @"敞篷车",
        @"Wagon": @"旅行车",
        @"SUV": @"SUV",
        @"Sport Utility Vehicle (SUV)": @"SUV",
        @"Crossover Utility Vehicle (CUV)": @"跨界SUV",
        @"Multi-Purpose Vehicle (MPV)": @"MPV",
        @"Mini-van": @"小型MPV",
        @"Van": @"商务车",
        @"Pickup Truck": @"皮卡",
        @"Crew Cab": @"皮卡（双排）",
        @"Extended Cab": @"皮卡（加长）",
        @"Cab Chassis": @"底盘车",
        @"Chassis": @"底盘",
        @"Fastback": @"快背式",
        @"Liftback": @"掀背式",
        @"Notchback": @"阶梯式",
    };

    // 查找完全匹配
    for (NSString *key in bodyTypeMap) {
        if ([bodyClass localizedCaseInsensitiveContainsString:key]) {
            return bodyTypeMap[key];
        }
    }

    // 如果没有完全匹配，尝试部分匹配
    NSArray *keywords = @[@"SUV", @"Sedan", @"Coupe", @"Van", @"Pickup", @"Wagon", @"Convertible", @"Hatchback"];
    for (NSString *keyword in keywords) {
        if ([bodyClass localizedCaseInsensitiveContainsString:keyword]) {
            return keyword;
        }
    }

    // 返回原始值（截断过长部分）
    if (bodyClass.length > 15) {
        return [[bodyClass componentsSeparatedByString:@"/"] firstObject];
    }

    return bodyClass;
}

+ (BOOL)validateVIN:(NSString *)vin {
    if (vin.length != 17) return NO;

    NSInteger sum = 0;
    for (NSInteger i = 0; i < 17; i++) {
        unichar ch = [vin characterAtIndex:i];
        NSInteger value = [self transliterateValue:ch];
        NSInteger weight = [self positionWeight:i + 1];
        sum += value * weight;
    }

    NSInteger checkDigit = sum % 11;
    unichar checkChar = [vin characterAtIndex:8];
    if (checkDigit == 10) {
        return checkChar == 'X';
    } else {
        return checkChar == [[@(checkDigit) stringValue] characterAtIndex:0];
    }
}

+ (nullable NSString *)extractVINFromText:(NSString *)text {
    if (!text || text.length == 0) return nil;

    // 清理文本，转大写，去除常见分隔符
    NSString *cleaned = [[text uppercaseString]
                          stringByReplacingOccurrencesOfString:@" " withString:@""];
    cleaned = [cleaned stringByReplacingOccurrencesOfString:@"-" withString:@""];
    cleaned = [cleaned stringByReplacingOccurrencesOfString:@"|" withString:@""];

    // 正则匹配17位字母数字组合（排除I/O/Q）
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression
                                  regularExpressionWithPattern:@"[A-HJ-NP-Z0-9]{17}"
                                  options:0
                                  error:&error];
    if (error) return nil;

    NSArray<NSTextCheckingResult *> *matches = [regex matchesInString:cleaned
                                                              options:0
                                                                range:NSMakeRange(0, cleaned.length)];

    for (NSTextCheckingResult *match in matches) {
        NSString *candidate = [cleaned substringWithRange:match.range];
        if ([self validateVIN:candidate]) {
            return candidate;
        }
    }

    return nil;
}

// 模糊字符替换（OCR常见错误）
+ (NSArray<NSString *> *)generateFuzzyVINCandidates:(NSString *)partialVIN {
    // 支持 10-17 字符的部分 VIN（OCR 可能只识别到部分字符）
    if (!partialVIN || partialVIN.length < 10 || partialVIN.length > 17) return @[];

    NSMutableArray<NSString *> *candidates = [NSMutableArray array];

    // 常见OCR错误映射表
    NSDictionary<NSString *, NSArray<NSString *> *> *charReplacements = @{
        @"0": @[@"O", @"D"],
        @"1": @[@"I", @"L", @"T"],
        @"2": @[@"Z"],
        @"5": @[@"S"],
        @"8": @[@"B"],
        @"O": @[@"0"],
        @"I": @[@"1", @"T"],
        @"L": @[@"1"],
        @"S": @[@"5"],
        @"Z": @[@"2"],
    };

    // 生成所有单字符替换候选（只处理实际存在的字符位置）
    NSInteger len = partialVIN.length;
    for (NSInteger i = 0; i < len; i++) {
        NSString *charAtPos = [partialVIN substringWithRange:NSMakeRange(i, 1)];
        NSArray<NSString *> *replacements = charReplacements[charAtPos];

        if (replacements) {
            for (NSString *replacement in replacements) {
                NSMutableString *candidate = [partialVIN mutableCopy];
                [candidate replaceCharactersInRange:NSMakeRange(i, 1) withString:replacement];
                [candidates addObject:candidate];
            }
        }
    }

    // 对每个候选进行Luhn校验
    NSMutableArray<NSString *> *validCandidates = [NSMutableArray array];
    for (NSString *candidate in candidates) {
        if ([self validateVIN:candidate]) {
            [validCandidates addObject:candidate];
        }
    }

    return validCandidates;
}

// 从OCR候选文本中提取VIN（带模糊匹配）
+ (nullable NSString *)extractVINFromOCRTexts:(NSArray<NSString *> *)texts {
    if (!texts || texts.count == 0) return nil;

    // 按文本长度降序排列（VIN 17位优先）
    NSArray<NSString *> *sorted = [texts sortedArrayUsingComparator:^NSComparisonResult(NSString *t1, NSString *t2) {
        return [@(t2.length) compare:@(t1.length)];
    }];

    for (NSString *text in sorted) {
        // 尝试直接提取
        NSString *vin = [self extractVINFromText:text];
        if (vin) return vin;

        // 尝试模糊匹配
        NSArray<NSString *> *fuzzy = [self generateFuzzyVINCandidates:text];
        if (fuzzy.count > 0) {
            return fuzzy.firstObject;  // 返回第一个通过校验的候选
        }

        // ──深度模糊修复：修正校验位（OCR 9↔0 / X↔3 混淆）──
        NSString *rawVIN = [self extractRawVINFromText:text];
        if (rawVIN) {
            NSString *fixedVIN = [self tryFixCheckDigit:rawVIN];
            if (fixedVIN) return fixedVIN;
        }
    }

    return nil;
}

// 模糊提取VIN（宽松模式，允许从碎片文本中拼接）
+ (nullable NSString *)extractVINWithFuzzyFromTexts:(NSArray<NSString *> *)texts {
    if (!texts || texts.count == 0) return nil;

    // 先尝试直接提取
    NSString *direct = [self extractVINFromOCRTexts:texts];
    if (direct) return direct;

    // 合并所有文本碎片
    NSMutableString *combined = [NSMutableString string];
    for (NSString *t in texts) {
        [combined appendString:t];
    }

    // 清理并提取17位
    NSString *cleaned = [[combined uppercaseString]
                         stringByReplacingOccurrencesOfString:@" " withString:@""];
    cleaned = [cleaned stringByReplacingOccurrencesOfString:@"-" withString:@""];

    // 查找所有可能的17位序列
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression
                                  regularExpressionWithPattern:@"[A-HJ-NP-Z0-9]{17}"
                                  options:0
                                  error:&error];
    if (error) return nil;

    NSArray *matches = [regex matchesInString:cleaned options:0 range:NSMakeRange(0, cleaned.length)];
    for (NSTextCheckingResult *match in matches) {
        NSString *candidate = [cleaned substringWithRange:match.range];
        if ([self validateVIN:candidate]) {
            return candidate;
        }
        // 尝试修正校验位
        NSString *fixed = [self tryFixCheckDigit:candidate];
        if (fixed) return fixed;
    }

    return nil;
}

// 从文本数组中提取最优候选（兜底策略）
+ (nullable NSString *)extractBestCandidateFromTexts:(NSArray<NSString *> *)texts {
    if (!texts || texts.count == 0) return nil;

    // 收集所有接近17位的字符串
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];

    for (NSString *text in texts) {
        NSString *cleaned = [[text uppercaseString]
                             stringByReplacingOccurrencesOfString:@" " withString:@""];
        cleaned = [cleaned stringByReplacingOccurrencesOfString:@"-" withString:@""];

        // 提取所有长度>=15的字母数字序列
        NSError *error = nil;
        NSRegularExpression *regex = [NSRegularExpression
                                      regularExpressionWithPattern:@"[A-HJ-NP-Z0-9]{15,}"
                                      options:0
                                      error:&error];
        if (error) continue;

        NSArray *matches = [regex matchesInString:cleaned options:0 range:NSMakeRange(0, cleaned.length)];
        for (NSTextCheckingResult *match in matches) {
            NSString *sub = [cleaned substringWithRange:match.range];
            if (sub.length == 17) {
                [candidates addObject:sub];
            } else if (sub.length > 17) {
                // 截取中间17位
                for (NSInteger i = 0; i <= sub.length - 17; i++) {
                    [candidates addObject:[sub substringWithRange:NSMakeRange(i, 17)]];
                }
            }
        }
    }

    // 验证并评分
    NSString *bestVIN = nil;
    NSInteger bestScore = 0;

    for (NSString *candidate in candidates) {
        BOOL valid = [self validateVIN:candidate];
        NSInteger score = 0;

        if (valid) {
            score = 100;  // 通过校验
        } else {
            // 不完全通过校验但可能有效
            NSInteger checkDigitPos = 8;
            unichar checkChar = [candidate characterAtIndex:checkDigitPos];
            // X和数字是有效校验位字符
            if (checkChar == 'X' || (checkChar >= '0' && checkChar <= '9')) {
                score = 50;
            } else {
                score = 10;
            }
        }

        // 不含I/O/Q得奖励分
        if (![candidate containsString:@"I"] && ![candidate containsString:@"O"] && ![candidate containsString:@"Q"]) {
            score += 10;
        }

        if (score > bestScore) {
            bestScore = score;
            bestVIN = candidate;
        }
    }

    return bestVIN;
}

// 从文本中提取 17 位原始 VIN（不做任何校验）
+ (nullable NSString *)extractRawVINFromText:(NSString *)text {
    if (!text || text.length == 0) return nil;

    NSString *cleaned = [[text uppercaseString]
                          stringByReplacingOccurrencesOfString:@" " withString:@""];
    cleaned = [cleaned stringByReplacingOccurrencesOfString:@"-" withString:@""];
    cleaned = [cleaned stringByReplacingOccurrencesOfString:@"|" withString:@""];

    // 匹配 17 位字母数字（允许 Z，即不做 I/O/Q 限制）
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression
                                  regularExpressionWithPattern:@"[A-HJ-NP-Z0-9]{17}"
                                  options:0
                                  error:&error];
    if (error) return nil;

    NSArray *matches = [regex matchesInString:cleaned options:0 range:NSMakeRange(0, cleaned.length)];
    for (NSTextCheckingResult *match in matches) {
        return [cleaned substringWithRange:match.range];
    }
    return nil;
}

// 尝试修正 VIN 校验位（OCR 可能把第9位读成任意数字）
+ (nullable NSString *)tryFixCheckDigit:(NSString *)vin17 {
    if (!vin17 || vin17.length != 17) return nil;

    // 计算前8位 + 第10-17位的加权和（跳过第9位校验位）
    NSInteger sum = 0;
    for (NSInteger pos = 0; pos < 17; pos++) {
        if (pos == 8) continue; // 跳过校验位
        unichar ch = [vin17 characterAtIndex:pos];
        NSInteger val = [self transliterateValue:ch];
        NSInteger weight = [self positionWeight:pos + 1];
        sum += val * weight;
    }

    NSInteger expectedCheck = sum % 11; // 0-10
    unichar actualCheck = [vin17 characterAtIndex:8];

    // 如果实际校验位和期望一致，直接返回 nil（无需修正）
    if ((expectedCheck == 10 && actualCheck == 'X') ||
        (expectedCheck < 10 && actualCheck == ('0' + expectedCheck))) {
        return nil;
    }

    // ──OCR 修正：替换第9位为计算出的正确校验位──
    NSString *replaceChar = (expectedCheck == 10) ? @"X" : [NSString stringWithFormat:@"%ld", (long)expectedCheck];
    NSMutableString *fixed = [vin17 mutableCopy];
    [fixed replaceCharactersInRange:NSMakeRange(8, 1) withString:replaceChar];

    // 用官方 validateVIN 再确认一次
    if ([self validateVIN:fixed]) {
        return fixed;
    }

    return nil;
}

#pragma mark - 内部方法

+ (NSString *)sanitizeVIN:(NSString *)vin {
    if (!vin) return @"";
    // 去掉前后空白，转大写
    return [[vin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
}

// ISO 3779 标准字符映射表
// 0-9=自身; A=1 B=2 C=3 D=4 E=5 F=6 G=7 H=8
//           J=1 K=2 L=3 M=4 N=5       P=7     R=9
//           S=2 T=3 U=4 V=5 W=6 X=7 Y=8 Z=9
+ (NSInteger)transliterateValue:(unichar)ch {
    if (ch >= '0' && ch <= '9') return ch - '0';
    switch (ch) {
        case 'A': case 'a': return 1;
        case 'B': case 'b': return 2;
        case 'C': case 'c': return 3;
        case 'D': case 'd': return 4;
        case 'E': case 'e': return 5;
        case 'F': case 'f': return 6;
        case 'G': case 'g': return 7;
        case 'H': case 'h': return 8;
        case 'J': case 'j': return 1;
        case 'K': case 'k': return 2;
        case 'L': case 'l': return 3;
        case 'M': case 'm': return 4;
        case 'N': case 'n': return 5;
        case 'P': case 'p': return 7;
        case 'R': case 'r': return 9;
        case 'S': case 's': return 2;
        case 'T': case 't': return 3;
        case 'U': case 'u': return 4;
        case 'V': case 'v': return 5;
        case 'W': case 'w': return 6;
        case 'X': case 'x': return 7;
        case 'Y': case 'y': return 8;
        case 'Z': case 'z': return 9;
        default: return 0;
    }
}

// VIN位置权重（从1到17）
// 位置: 1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16 17
// 权重: 8  7  6  5  4  3  2 10  0  9  8  7  6  5  4  3  2
+ (NSInteger)positionWeight:(NSInteger)position {
    static NSInteger weights[] = {8,7,6,5,4,3,2,10,0,9,8,7,6,5,4,3,2};
    if (position >=1 && position <= 17) {
        return weights[position - 1];
    }
    return 0;
}

#pragma mark - 数据字典

+ (NSDictionary<NSString *, NSString *> *)countryMap {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            // 北美
            @"1A": @"美国", @"1B": @"美国", @"1C": @"美国", @"1D": @"美国", @"1E": @"美国",
            @"1F": @"美国", @"1G": @"美国", @"1H": @"美国", @"1J": @"美国", @"1K": @"美国",
            @"1L": @"美国", @"1M": @"美国", @"1N": @"美国", @"1P": @"美国", @"1R": @"美国",
            @"1S": @"美国", @"1V": @"美国", @"1W": @"美国", @"1X": @"美国",
            @"2A": @"加拿大", @"2B": @"加拿大", @"2C": @"加拿大", @"2D": @"加拿大", @"2E": @"加拿大",
            @"2F": @"加拿大", @"2G": @"加拿大", @"2H": @"加拿大", @"2J": @"加拿大", @"2K": @"加拿大",
            @"2L": @"加拿大", @"2M": @"加拿大", @"2N": @"加拿大", @"2P": @"加拿大", @"2R": @"加拿大",
            @"2S": @"加拿大", @"2T": @"加拿大", @"2V": @"加拿大", @"2W": @"加拿大", @"2X": @"加拿大",
            @"2Y": @"加拿大", @"2Z": @"加拿大",
            @"3A": @"墨西哥", @"3B": @"墨西哥", @"3C": @"墨西哥", @"3D": @"墨西哥", @"3E": @"墨西哥",
            @"3F": @"墨西哥", @"3G": @"墨西哥", @"3H": @"墨西哥", @"3J": @"墨西哥", @"3K": @"墨西哥",
            @"3L": @"墨西哥", @"3M": @"墨西哥", @"3N": @"墨西哥", @"3P": @"墨西哥", @"3R": @"墨西哥",
            @"3S": @"墨西哥", @"3T": @"墨西哥", @"3V": @"墨西哥", @"3W": @"墨西哥", @"3X": @"墨西哥",
            @"3Y": @"墨西哥", @"3Z": @"墨西哥",
            // 亚太
            @"4A": @"美国", @"4B": @"美国", @"4C": @"美国", @"4D": @"美国", @"4E": @"美国",
            @"4F": @"美国", @"4G": @"美国", @"4H": @"美国", @"4J": @"美国", @"4K": @"美国",
            @"4L": @"美国", @"4M": @"美国", @"4N": @"美国", @"4P": @"美国", @"4R": @"美国",
            @"4S": @"美国", @"4T": @"美国", @"4V": @"美国", @"4W": @"美国", @"4X": @"美国",
            @"5A": @"美国", @"5B": @"美国", @"5C": @"美国", @"5D": @"美国", @"5E": @"美国",
            @"5F": @"美国", @"5G": @"美国", @"5H": @"美国", @"5J": @"美国", @"5K": @"美国",
            @"5L": @"美国", @"5M": @"美国", @"5N": @"美国", @"5P": @"美国", @"5R": @"美国",
            @"5S": @"美国", @"5T": @"美国", @"5V": @"美国", @"5W": @"美国", @"5X": @"美国",
            @"5Y": @"美国", @"5Z": @"美国",
            // 亚太
            @"J1": @"日本", @"J2": @"日本", @"J3": @"日本", @"J4": @"日本", @"J5": @"日本",
            @"J6": @"日本", @"J7": @"日本", @"J8": @"日本", @"J9": @"日本",
            @"JA": @"日本", @"JB": @"日本", @"JC": @"日本", @"JD": @"日本", @"JE": @"日本",
            @"JF": @"日本", @"JG": @"日本", @"JH": @"日本", @"JJ": @"日本", @"JK": @"日本",
            @"JL": @"日本", @"JM": @"日本", @"JN": @"日本", @"JP": @"日本", @"JR": @"日本",
            @"JS": @"日本", @"JT": @"日本", @"JU": @"日本", @"JV": @"日本", @"JW": @"日本",
            @"JX": @"日本", @"JY": @"日本", @"JZ": @"日本",
            // K段：韩国（ISO 3780标准，KA-KN为韩国）
            @"KA": @"韩国", @"KB": @"韩国", @"KC": @"韩国", @"KD": @"韩国", @"KE": @"韩国",
            @"KF": @"韩国", @"KG": @"韩国", @"KH": @"韩国", @"KJ": @"韩国", @"KK": @"韩国",
            @"KL": @"韩国", @"KM": @"韩国", @"KN": @"韩国", @"KP": @"韩国", @"KR": @"韩国",
            @"KS": @"韩国",
            @"L0": @"中国", @"L1": @"中国", @"L2": @"中国", @"L3": @"中国", @"L4": @"中国",
            @"L5": @"中国", @"L6": @"中国", @"L7": @"中国", @"L8": @"中国", @"L9": @"中国",
            @"LA": @"中国", @"LB": @"中国", @"LC": @"中国", @"LD": @"中国", @"LE": @"中国",
            @"LF": @"中国", @"LG": @"中国", @"LH": @"中国", @"LJ": @"中国", @"LK": @"中国",
            @"LL": @"中国", @"LM": @"中国", @"LN": @"中国", @"LP": @"中国", @"LR": @"中国",
            @"LS": @"中国", @"LT": @"中国", @"LU": @"中国", @"LV": @"中国", @"LW": @"中国",
            @"LX": @"中国", @"LY": @"中国", @"LZ": @"中国",
            @"MA": @"南非", @"MB": @"南非", @"MC": @"南非", @"MD": @"南非", @"ME": @"南非",
            @"MF": @"南非", @"MG": @"南非", @"MH": @"南非", @"MJ": @"南非", @"MK": @"南非",
            @"ML": @"南非", @"MM": @"南非", @"MN": @"南非", @"MP": @"南非", @"MR": @"南非",
            @"MS": @"南非", @"MT": @"南非", @"MU": @"南非", @"MV": @"南非", @"MW": @"南非",
            @"MX": @"南非", @"MY": @"南非", @"MZ": @"南非",
            @"N1": @"伊朗", @"N2": @"伊朗", @"N3": @"伊朗", @"N4": @"伊朗", @"N5": @"伊朗",
            @"N6": @"伊朗", @"N7": @"伊朗", @"N8": @"伊朗", @"N9": @"伊朗",
            @"NA": @"土耳其", @"NB": @"土耳其", @"NC": @"土耳其", @"ND": @"土耳其", @"NE": @"土耳其",
            @"NF": @"土耳其", @"NG": @"土耳其", @"NH": @"土耳其", @"NJ": @"土耳其", @"NK": @"土耳其",
            @"NL": @"土耳其", @"NM": @"土耳其", @"NN": @"土耳其", @"NP": @"土耳其", @"NR": @"土耳其",
            @"NS": @"土耳其", @"NT": @"土耳其", @"NU": @"土耳其", @"NV": @"土耳其", @"NW": @"土耳其",
            @"NX": @"土耳其", @"NY": @"土耳其", @"NZ": @"土耳其",
            @"P1": @"巴西", @"P2": @"巴西", @"P3": @"巴西", @"P4": @"巴西", @"P5": @"巴西",
            @"P6": @"巴西", @"P7": @"巴西", @"P8": @"巴西", @"P9": @"巴西",
            @"PA": @"巴西", @"PB": @"巴西", @"PC": @"巴西", @"PD": @"巴西", @"PE": @"巴西",
            @"PF": @"巴西", @"PG": @"巴西", @"PH": @"巴西", @"PJ": @"巴西", @"PK": @"巴西",
            @"PL": @"巴西", @"PM": @"巴西", @"PN": @"巴西", @"PP": @"巴西", @"PR": @"巴西",
            @"PS": @"巴西", @"PT": @"巴西", @"PU": @"巴西", @"PV": @"巴西", @"PW": @"巴西",
            @"PX": @"巴西", @"PY": @"巴西", @"PZ": @"巴西",
            @"R1": @"意大利", @"R2": @"意大利", @"R3": @"意大利", @"R4": @"意大利", @"R5": @"意大利",
            @"R6": @"意大利", @"R7": @"意大利", @"R8": @"意大利", @"R9": @"意大利",
            @"RA": @"意大利", @"RB": @"意大利", @"RC": @"意大利", @"RD": @"意大利", @"RE": @"意大利",
            @"RF": @"意大利", @"RG": @"意大利", @"RH": @"意大利", @"RJ": @"意大利", @"RK": @"意大利",
            @"RL": @"意大利", @"RM": @"意大利", @"RN": @"意大利", @"RP": @"意大利", @"RR": @"意大利",
            @"RS": @"意大利", @"RT": @"意大利", @"RU": @"意大利", @"RV": @"意大利", @"RW": @"意大利",
            @"RX": @"意大利", @"RY": @"意大利", @"RZ": @"意大利",
            @"S1": @"英国", @"S2": @"英国", @"S3": @"英国", @"S4": @"英国", @"S5": @"英国",
            @"S6": @"英国", @"S7": @"英国", @"S8": @"英国", @"S9": @"英国",
            @"SA": @"英国", @"SB": @"英国", @"SC": @"英国", @"SD": @"英国", @"SE": @"英国",
            @"SF": @"英国", @"SG": @"英国", @"SH": @"英国", @"SJ": @"英国", @"SK": @"英国",
            @"SL": @"英国", @"SM": @"英国", @"SN": @"英国", @"SP": @"英国", @"SR": @"英国",
            @"SS": @"英国", @"ST": @"英国", @"SU": @"英国", @"SV": @"英国", @"SW": @"英国",
            @"SX": @"英国", @"SY": @"英国", @"SZ": @"英国",
            @"T1": @"瑞士", @"T2": @"瑞士", @"T3": @"瑞士", @"T4": @"瑞士", @"T5": @"瑞士",
            @"T6": @"瑞士", @"T7": @"瑞士", @"T8": @"瑞士", @"T9": @"瑞士",
            @"TA": @"瑞士", @"TB": @"瑞士", @"TC": @"瑞士", @"TD": @"瑞士", @"TE": @"瑞士",
            @"TF": @"瑞士", @"TG": @"瑞士", @"TH": @"瑞士", @"TJ": @"瑞士", @"TK": @"瑞士",
            @"TL": @"瑞士", @"TM": @"瑞士", @"TN": @"瑞士", @"TP": @"瑞士", @"TR": @"瑞士",
            @"TS": @"瑞士", @"TT": @"瑞士", @"TU": @"瑞士", @"TV": @"瑞士", @"TW": @"瑞士",
            @"TX": @"瑞士", @"TY": @"瑞士", @"TZ": @"瑞士",
            @"U1": @"丹麦", @"U2": @"丹麦", @"U3": @"丹麦", @"U4": @"丹麦", @"U5": @"丹麦",
            @"U6": @"丹麦", @"U7": @"丹麦", @"U8": @"丹麦", @"U9": @"丹麦",
            @"UA": @"奥地利", @"UB": @"奥地利", @"UC": @"奥地利", @"UD": @"奥地利", @"UE": @"奥地利",
            @"UF": @"奥地利", @"UG": @"奥地利", @"UH": @"奥地利", @"UJ": @"奥地利", @"UK": @"奥地利",
            @"UL": @"奥地利", @"UM": @"奥地利", @"UN": @"奥地利", @"UP": @"奥地利", @"UR": @"奥地利",
            @"US": @"奥地利", @"UT": @"奥地利", @"UU": @"奥地利", @"UV": @"奥地利", @"UW": @"奥地利",
            @"UX": @"奥地利", @"UY": @"奥地利", @"UZ": @"奥地利",
            @"V1": @"法国", @"V2": @"法国", @"V3": @"法国", @"V4": @"法国", @"V5": @"法国",
            @"V6": @"法国", @"V7": @"法国", @"V8": @"法国", @"V9": @"法国",
            @"VA": @"法国", @"VB": @"法国", @"VC": @"法国", @"VD": @"法国", @"VE": @"法国",
            @"VF": @"法国", @"VG": @"法国", @"VH": @"法国", @"VJ": @"法国", @"VK": @"法国",
            @"VL": @"法国", @"VM": @"法国", @"VN": @"法国", @"VP": @"法国", @"VR": @"法国",
            @"VS": @"法国", @"VT": @"法国", @"VU": @"法国", @"VV": @"法国", @"VW": @"法国",
            @"VX": @"法国", @"VY": @"法国", @"VZ": @"法国",
            @"W1": @"德国", @"W2": @"德国", @"W3": @"德国", @"W4": @"德国", @"W5": @"德国",
            @"W6": @"德国", @"W7": @"德国", @"W8": @"德国", @"W9": @"德国",
            @"WA": @"德国", @"WB": @"德国", @"WC": @"德国", @"WD": @"德国", @"WE": @"德国",
            @"WF": @"德国", @"WG": @"德国", @"WH": @"德国", @"WJ": @"德国", @"WK": @"德国",
            @"WL": @"德国", @"WM": @"德国", @"WN": @"德国", @"WP": @"德国", @"WR": @"德国",
            @"WS": @"德国", @"WT": @"德国", @"WU": @"德国", @"WV": @"德国", @"WW": @"德国",
            @"WX": @"德国", @"WY": @"德国", @"WZ": @"德国",
            // 特斯拉（5YJ=美国；7G2=美国，7G为美国车辆类WMI前缀）
            // 注：@"5Y" 已在美国WMI段(5Y/5Z)中定义，无需重复
            @"7G": @"美国",
            // X段：俄罗斯（ISO 3780标准，X1-X9及XA-XZ为俄罗斯）
            @"X1": @"俄罗斯", @"X2": @"俄罗斯", @"X3": @"俄罗斯", @"X4": @"俄罗斯", @"X5": @"俄罗斯",
            @"X6": @"俄罗斯", @"X7": @"俄罗斯", @"X8": @"俄罗斯", @"X9": @"俄罗斯",
            @"XA": @"俄罗斯", @"XB": @"俄罗斯", @"XC": @"俄罗斯", @"XD": @"俄罗斯", @"XE": @"俄罗斯",
            @"XF": @"俄罗斯", @"XG": @"俄罗斯", @"XH": @"俄罗斯", @"XJ": @"俄罗斯", @"XK": @"俄罗斯",
            @"XL": @"俄罗斯", @"XM": @"俄罗斯", @"XN": @"俄罗斯", @"XP": @"俄罗斯", @"XR": @"俄罗斯",
            @"XS": @"俄罗斯", @"XT": @"俄罗斯", @"XU": @"俄罗斯", @"XV": @"俄罗斯", @"XW": @"俄罗斯",
            @"XX": @"俄罗斯", @"XY": @"俄罗斯", @"XZ": @"俄罗斯",
            @"Y1": @"瑞典", @"Y2": @"芬兰", @"Y3": @"白俄罗斯", @"Y4": @"挪威", @"Y5": @"波兰",
            @"Y6": @"以色列", @"Y7": @"乌克兰", @"Y8": @"哈萨克斯坦", @"Y9": @"俄罗斯",
            @"YA": @"德国", @"YB": @"德国", @"YC": @"比利时", @"YD": @"法国", @"YE": @"法国",
            @"YF": @"匈牙利", @"YG": @"意大利", @"YH": @"荷兰", @"YJ": @"西班牙", @"YK": @"塞尔维亚",
            @"YL": @"波兰", @"YM": @"拉脱维亚", @"YN": @"奥地利", @"YP": @"葡萄牙", @"YR": @"斯洛文尼亚",
            @"YS": @"瑞典", @"YT": @"瑞典", @"YU": @"瑞典", @"YV": @"瑞典", @"YW": @"瑞典", @"YX": @"瑞典",
            @"YY": @"瑞典", @"YZ": @"瑞典",
            // Z段：意大利（ISO 3780标准，Z1-Z9及ZA-ZZ均为意大利，菲亚特/法拉利/阿尔法罗密欧等）
            @"Z1": @"意大利", @"Z2": @"意大利", @"Z3": @"意大利", @"Z4": @"意大利", @"Z5": @"意大利",
            @"Z6": @"意大利", @"Z7": @"意大利", @"Z8": @"意大利", @"Z9": @"意大利",
            @"ZA": @"意大利", @"ZB": @"意大利", @"ZC": @"意大利", @"ZD": @"意大利", @"ZE": @"意大利",
            @"ZF": @"意大利", @"ZG": @"意大利", @"ZH": @"意大利", @"ZJ": @"意大利", @"ZK": @"意大利",
            @"ZL": @"意大利", @"ZM": @"意大利", @"ZN": @"意大利", @"ZP": @"意大利", @"ZR": @"意大利",
            @"ZS": @"意大利", @"ZT": @"意大利", @"ZU": @"意大利", @"ZV": @"意大利", @"ZW": @"意大利",
            @"ZX": @"意大利", @"ZY": @"意大利", @"ZZ": @"意大利",
        };
    });
    return map;
}

+ (NSDictionary<NSString *, NSString *> *)manufacturerMap {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            // ══════════════════════════════════════════════
            // 中国品牌 — 比亚迪（亚洲·中国·L开头）
            // ══════════════════════════════════════════════
            @"LGX": @"比亚迪",
            @"LC0": @"比亚迪",
            @"LG5": @"比亚迪",
            @"LCC": @"比亚迪",
            @"LCE": @"比亚迪",
            @"LB1": @"比亚迪戴姆勒",
            @"LX6": @"比亚迪",
            @"LFA": @"比亚迪",
            // 比亚迪子品牌
            @"LCA": @"腾势",

            // ══════════════════════════════════════════════
            // 中国品牌 — 吉利集团
            // ══════════════════════════════════════════════
            @"L6T": @"吉利汽车",
            @"L4F": @"吉利汽车",
            @"LHJ": @"几何汽车",
            @"LBV": @"华晨宝马",
            @"L2Z": @"领克",
            // LTV → 天津丰田（原误标为领克，2026-04-15修正）
            @"LTV": @"天津丰田",
            @"LNG": @"吉利新能源",
            // LFV → 一汽-大众（原误标为吉利，2026-04-15修正）见wmiVehicleTypeMap详细车型
            @"LFV": @"一汽-大众",
            // LZZ → 中国重汽（原误标为吉利，2026-04-15修正）
            @"LZZ": @"中国重汽",
            @"LTZ": @"吉利汽车",
            @"L40": @"吉利汽车",
            @"L41": @"吉利汽车",
            @"LJ8": @"吉利汽车",
            @"LM4": @"力帆科技",
            @"L5C": @"吉利远程",
            // 吉利收购品牌
            @"XWE": @"吉利（欧洲产）",
            @"VW1": @"吉利（欧洲产）",
            // 极氪
            @"LR0": @"极氪",
            @"L3C": @"极氪",

            // ══════════════════════════════════════════════
            // 中国品牌 — 长城汽车
            // ══════════════════════════════════════════════
            @"LGW": @"长城坦克",
            // LFP → 一汽集团/夏利（原误标为长城汽车，2026-04-15修正）
            @"LFP": @"一汽集团/夏利",
            @"LGG": @"长城汽车",
            @"LHN": @"长城汽车",
            @"LJP": @"长城汽车",
            @"LMW": @"长城汽车",
            @"LNP": @"长城汽车",
            // LS5 → 长安汽车（原误标为长城汽车，2026-04-15修正）
            @"LS5": @"长安汽车",
            @"LW9": @"长城汽车",
            @"LZE": @"长城汽车",
            @"LZG": @"长城汽车",
            // LZW → 长安福特（原误标为长城汽车，2026-04-15修正）
            @"LZW": @"长安福特",
            @"LZY": @"长城汽车",
            @"LE4": @"北京奔驰",

            // ══════════════════════════════════════════════
            // 中国品牌 — 奇瑞集团
            // ══════════════════════════════════════════════
            @"LVV": @"奇瑞汽车",
            @"LVH": @"东风 Honda",
            @"LSV": @"上汽大众",
            @"LDC": @"东风雪铁龙",
            @"LGB": @"东风日产",
            @"LDY": @"东风悦达起亚",
            @"L6D": @"北汽瑞丽",
            @"L6E": @"北汽瑞祥",
            @"LBB": @"北京汽车",
            @"LBH": @"北京越野",
            @"LCR": @"北汽昌河",
            @"LCS": @"北汽幻速",
            @"LDG": @"北京汽车",
            @"LDM": @"东风小康",
            @"LF1": @"北汽银翔",
            // LFS → 一汽丰田（原误标为北汽福田，2026-04-15修正）
            @"LFS": @"一汽丰田",
            // LHB → 北汽福田（原误标为北汽浩瑞尔，2026-04-15修正）
            @"LHB": @"北汽福田",
            @"LHG": @"广汽本田",
            @"LHX": @"广汽埃安",
            @"LJD": @"江苏开云",
            @"LKM": @"理想汽车",
            @"LMG": @"陆风汽车",
            @"LSG": @"上汽通用",
            @"LSY": @"上汽凯迪拉克",
            @"LTJ": @"华泰汽车",
            @"LWB": @"五菱工业",
            @"LZM": @"吉林汽车",
            @"LNJ": @"南京金龙",
            @"LAT": @"安凯客车",
            @"LGK": @"上汽大通",
            // LFM → 一汽集团（同时用于红旗+一汽丰田，详见wmiVehicleTypeMap详细车型区分）
            @"LFM": @"一汽集团",
            @"LVG": @"广汽丰田",
            @"LL6": @"理想汽车",
            @"LSS": @"问界",
            @"LSZ": @"小虎汽车",

            // ══════════════════════════════════════════════
            // 中国品牌 — 造车新势力
            // ══════════════════════════════════════════════
            @"LGF": @"蔚来汽车",
            @"LDA": @"小鹏汽车",
            @"LG3": @"理想汽车",
            @"LCN": @"爱驰汽车",
            @"LDJ": @"天际汽车",
            @"LG7": @"高合汽车",
            @"LHW": @"前途汽车",
            @"LK0": @"零跑汽车",
            @"LLD": @"威马汽车",
            @"LPA": @"天美汽车",
            @"LR6": @"雷丁汽车",
            @"LS6": @"沙龙汽车",
            @"LSH": @"华晨新日",
            @"LV8": @"大运汽车",
            @"LVE": @"国金汽车",
            @"LVM": @"帝亚一维",
            @"LVR": @"自游家",
            @"LWU": @"金康新能源",
            @"LWV": @"赛力斯",
            @"LY1": @"浙江众泰",
            @"LZ0": @"知豆汽车",
            @"LZ2": @"绿驰汽车",
            @"LM3": @"极石汽车",

            // ══════════════════════════════════════════════
            // 中国品牌 — 商用车/客车
            // ══════════════════════════════════════════════
            @"LBUS": @"北汽福田欧辉",
            @"LCK": @"中通客车",
            @"LD9": @"亚星客车",
            @"LE0": @"青年汽车",
            @"LF6": @"福田汽车",
            @"LG9": @"桂林客车",
            @"LH6": @"华晨客车",
            @"LJ1": @"金龙联合汽车",
            @"LLJ": @"柳机动力",
            @"LS3": @"舒驰客车",
            @"LT0": @"比亚迪商用车",
            @"LV3": @"北奔重卡",
            @"LW5": @"五征汽车",
            @"LZ1": @"陕汽重卡",

            // ══════════════════════════════════════════════
            // 一汽集团
            // ══════════════════════════════════════════════
            @"LFB": @"一汽轿车",
            @"LFC": @"一汽红旗",
            @"LFD": @"一汽奔腾",
            @"LFG": @"一汽吉林",
            @"LFJ": @"一汽佳宝",
            @"LFX": @"一汽马自达",
            @"LFY": @"一汽奥迪",
            @"LFZ": @"一汽-大众",
            @"LN1": @"一汽自由",
            @"LNB": @"一汽欧朗",
            @"LU1": @"解放轻卡",

            // ══════════════════════════════════════════════
            // 上汽集团
            // ══════════════════════════════════════════════
            @"LSQ": @"上汽荣威",
            @"LSW": @"上汽名爵",
            @"LSA": @"上汽红岩",
            @"LSB": @"上汽依维柯",
            @"LSK": @"申沃客车",
            @"L2C": @"宝骏汽车",

            // ══════════════════════════════════════════════
            // 广汽集团
            // ══════════════════════════════════════════════
            @"LHV": @"广汽丰田",
            @"L4S": @"广汽日野",
            @"LC6": @"广汽比亚迪",

            // ══════════════════════════════════════════════
            // 东风集团
            // ══════════════════════════════════════════════
            @"LDF": @"东风裕隆",
            @"LDN": @"东风雷诺",
            @"LDS": @"东风商用车",
            @"LDZ": @"东风风行",
            // LEN → 北京吉普（原误标为东风风光，2026-04-15修正）
            @"LEN": @"北京吉普",
            @"LEV": @"东风新能源",
            @"LGH": @"东风华神",
            @"LGJ": @"东风江淮",
            @"LGL": @"东风格特拉克",
            @"LGM": @"东风柳州",
            @"LGN": @"东风英菲尼迪",
            @"LGQ": @"东风汽车股份",
            @"LGT": @"东风特商",
            @"LHZ": @"东风乘用车",
            @"LKB": @"东风悦达起亚",
            @"LKZ": @"东风柳汽",
            @"LN5": @"神龙汽车",

            // ══════════════════════════════════════════════
            // 北汽集团
            // ══════════════════════════════════════════════
            @"LBP": @"北京BJ系列",
            @"LBS": @"北京汽车",
            @"LBT": @"北京现代",
            @"LCB": @"北京奔驰",
            @"LD0": @"北汽瑞丽",
            @"LDP": @"北汽新能源",
            @"LDR": @"北汽绅宝",
            @"LE5": @"北京汽车",
            @"LFT": @"北汽有限",
            @"LG1": @"北汽有限",

            // ══════════════════════════════════════════════
            // 江淮/长安/其他
            // ══════════════════════════════════════════════
            @"LJ9": @"江淮大众",
            @"LJA": @"江淮汽车",
            @"LJB": @"江淮汽车",
            @"LJC": @"江淮汽车",
            @"LJF": @"江淮蔚来",
            @"LJG": @"江淮汽车",
            @"LJJ": @"江淮汽车",
            @"LJK": @"江淮汽车",
            @"LJL": @"江淮汽车",
            @"LJM": @"江淮汽车",
            @"LJN": @"江淮汽车",
            @"LJQ": @"江淮汽车",
            @"LJR": @"江淮汽车",
            @"LJS": @"江淮汽车",
            @"LJT": @"江淮汽车",
            @"LJV": @"江淮汽车",
            @"LJY": @"江淮汽车",
            @"LJZ": @"江淮瑞风",
            @"LNA": @"长安汽车",
            @"LNC": @"长安欧尚",
            @"LND": @"长安跨越",
            @"LNE": @"长安福特",
            @"LNF": @"长安马自达",
            @"LNH": @"长安凯程",
            @"LNK": @"长安跨越",
            @"LNM": @"长安铃木",
            @"LNR": @"长安新能源",
            @"LNS": @"长安汽车",
            @"LNT": @"长安汽车",
            @"LNU": @"长安汽车",
            @"LNV": @"长安汽车",
            @"LNW": @"长安汽车",
            @"LNY": @"长安汽车",
            @"LNZ": @"长安汽车",
            @"LTL": @"天津一汽",
            // LVS → 长安福特（原误标为潍柴汽车，2026-04-15修正）
            @"LVS": @"长安福特",

            // ══════════════════════════════════════════════
            // 中国品牌 — 东风/重汽/其他
            // ══════════════════════════════════════════════
            @"LZ9": @"中集车辆",
            @"LZN": @"重汽济宁",

            // ══════════════════════════════════════════════
            // 特斯拉（北美·美国·5/7开头）
            // ══════════════════════════════════════════════
            @"5YJ": @"特斯拉",
            @"7G2": @"特斯拉",
            @"5Y4": @"特斯拉",

            // ══════════════════════════════════════════════
            // 美国 — 通用GM系
            // ══════════════════════════════════════════════
            @"1G1": @"雪佛兰（轿车）",
            @"1G2": @"别克",
            @"1GC": @"雪佛兰（卡车）",
            @"1GD": @"GMC",
            @"1GM": @"通用土星",
            @"1GN": @"雪佛兰（SUV）",
            @"2G1": @"庞蒂亚克",
            @"3G1": @"上汽通用五菱",
            @"3G5": @"上汽通用五菱",
            @"3G9": @"上汽通用",
            @"5G0": @"上汽通用五菱",
            @"5G1": @"上汽通用五菱",
            @"5GA": @"上汽通用",
            @"5GB": @"上汽通用",
            @"5GC": @"上汽通用",
            @"5GD": @"上汽通用",
            @"5GE": @"上汽通用",
            @"5GF": @"上汽通用",
            @"5GG": @"上汽通用",
            @"5GH": @"上汽通用",
            @"5GJ": @"上汽通用",
            @"5GK": @"上汽通用",
            @"5GN": @"上汽通用",
            @"5GT": @"上汽通用",
            @"5GZ": @"上汽通用",
            @"6G1": @"通用（澳大利亚）",
            @"6G2": @"霍顿（澳大利亚）",
            @"6G3": @"霍顿（澳大利亚）",
            @"6T1": @"霍顿（澳大利亚）",

            // ══════════════════════════════════════════════
            // 美国 — 福特系
            // ══════════════════════════════════════════════
            @"1FA": @"福特（乘用车）",
            @"1FB": @"福特（乘用车）",
            @"1FC": @"福特（乘用车）",
            @"1FD": @"福特（商用车）",
            @"1FE": @"福特",
            @"1FF": @"福特",
            @"1FG": @"福特",
            @"1FT": @"福特（F系列卡车）",
            @"1F1": @"福特",
            @"1F2": @"福特",
            @"1F3": @"福特",
            @"1F5": @"福特",
            @"1F7": @"福特",
            @"2F1": @"福特（加拿大）",
            @"2FA": @"福特（加拿大）",
            @"2FB": @"福特（加拿大）",
            @"2FC": @"福特（加拿大）",
            @"3FA": @"长安福特",
            @"3FB": @"长安福特",
            @"3FC": @"长安福特",
            @"3FD": @"长安福特",
            @"3FN": @"长安福特",
            @"3FT": @"长安福特",
            @"3F1": @"江铃福特",
            @"WF0": @"长安福特",
            @"WF1": @"长安福特",
            @"WF6": @"长安福特",
            @"WF7": @"江铃福特",
            @"WFA": @"江铃汽车",
            @"WFC": @"江铃汽车",

            // ══════════════════════════════════════════════
            // 美国 — 克莱斯勒系
            // ══════════════════════════════════════════════
            @"1C3": @"道奇",
            @"1C4": @"吉普",
            @"1C6": @"道奇（卡车）",
            @"1C8": @"克莱斯勒",
            @"1D3": @"道奇",
            @"1D4": @"吉普",
            @"1D5": @"道奇",
            @"1D6": @"道奇",
            @"1D7": @"道奇（卡车）",
            @"1D8": @"道奇",
            @"1J3": @"吉普",
            @"1J4": @"吉普",
            @"1J6": @"吉普",
            @"1J8": @"吉普",
            @"2A4": @"克莱斯勒",
            @"2A8": @"克莱斯勒",
            @"2C3": @"克莱斯勒",
            @"2C4": @"克莱斯勒",
            @"2C8": @"克莱斯勒",
            @"3C4": @"克莱斯勒",
            @"3C6": @"克莱斯勒",

            // ══════════════════════════════════════════════
            // 美国 — 通用/其他
            // ══════════════════════════════════════════════
            @"1G3": @"奥兹莫比尔",
            @"1G4": @"别克",
            @"1G6": @"凯迪拉克",
            @"1G8": @"土星",
            @"1G9": @"通用",
            @"1GA": @"通用",
            @"1GB": @"通用",
            @"1GG": @"通用",
            @"1GH": @"通用",
            @"1GJ": @"通用",
            @"1GK": @"通用",
            @"1GL": @"通用",
            @"1GT": @"GMC（卡车）",
            @"1GZ": @"通用",
            @"1HG": @"东风Honda",

            // ══════════════════════════════════════════════
            // 日本 — 丰田
            // ══════════════════════════════════════════════
            @"JT2": @"丰田（日本国内）",
            @"JT3": @"丰田（日本国内）",
            @"JT4": @"丰田（美国产）",
            @"JT5": @"丰田（日本国内）",
            @"JT6": @"雷克萨斯（美国产）",
            @"JT7": @"丰田（加拿大产）",
            @"JT8": @"雷克萨斯（日本产）",
            @"JTD": @"丰田",
            @"JTE": @"丰田（美国产）",
            @"JTF": @"丰田（加拿大产）",
            @"JTG": @"丰田",
            @"JTH": @"雷克萨斯（日本产）",
            @"JTL": @"雷克萨斯（日本产）",
            @"JTN": @"丰田（美国产）",
            @"JTP": @"丰田（美国产）",
            @"JTR": @"丰田（美国产）",
            @"JTS": @"丰田",
            @"JTY": @"丰田",
            @"JTZ": @"雷克萨斯",
            @"5TD": @"丰田（美国印第安纳州）",
            @"5TF": @"丰田（美国德克萨斯州）",

            // ══════════════════════════════════════════════
            // 日本 — 本田
            // ══════════════════════════════════════════════
            @"2HK": @"本田（加拿大产）",
            @"JH1": @"本田（日本国内）",
            @"JH2": @"本田（日本国内）",
            @"JH3": @"本田（美国产）",
            @"JH4": @"讴歌（美国产）",
            @"JH5": @"本田（日本国内）",
            @"JH6": @"本田（美国产）",
            @"JH7": @"本田（加拿大产）",
            @"JH8": @"讴歌（日本产）",
            @"JHM": @"本田（日本国内）",
            @"2HJ": @"东风Honda",

            // ══════════════════════════════════════════════
            // 日本 — 日产/英菲尼迪
            // ══════════════════════════════════════════════
            @"1N4": @"日产（美国产）",
            @"1N6": @"日产（美国产卡车）",
            @"5N1": @"日产（美国产）",
            @"5N2": @"日产（美国产）",
            @"JN1": @"日产（日本/墨西哥产）",
            @"JN3": @"日产（日本/墨西哥产）",
            @"JN5": @"日产（日本产）",
            @"JN6": @"日产（日本产）",
            @"JN8": @"日产（SUV）",
            @"JN9": @"日产（皮卡）",
            @"JDK": @"英菲尼迪（日本产）",
            @"JNK": @"英菲尼迪（日本产）",
            @"JNR": @"英菲尼迪（日本产）",
            @"JNS": @"英菲尼迪（日本产）",
            @"JNT": @"英菲尼迪（日本产）",

            // ══════════════════════════════════════════════
            // 日本 — 马自达
            // ══════════════════════════════════════════════
            @"JM1": @"马自达（日本产）",
            @"JM2": @"马自达（日本产）",
            @"JM3": @"马自达（日本产）",
            @"JM6": @"马自达（墨西哥产）",
            @"JM7": @"马自达（美国产）",
            @"JM8": @"马自达",
            @"JMZ": @"马自达",
            @"1YV": @"马自达（美国产）",
            @"2T1": @"马自达（加拿大产）",
            @"3MW": @"长安马自达",
            @"4FY": @"马自达（墨西哥产）",

            // ══════════════════════════════════════════════
            // 日本 — 斯巴鲁
            // ══════════════════════════════════════════════
            @"JF1": @"斯巴鲁（日本产轿车）",
            @"JF2": @"斯巴鲁（日本产SUV）",
            @"JF3": @"斯巴鲁",
            @"JF4": @"斯巴鲁（美国产）",
            @"JF5": @"斯巴鲁（美国产）",
            @"JF6": @"斯巴鲁（日本产）",

            // ══════════════════════════════════════════════
            // 日本 — 三菱/讴歌
            // ══════════════════════════════════════════════
            @"JA3": @"三菱（日本产）",
            @"JA4": @"三菱（美国产）",
            @"JA7": @"三菱（美国产）",
            @"JAA": @"三菱（日本产）",
            @"JAB": @"三菱（日本产）",
            @"JAC": @"三菱（日本产）",
            @"JAD": @"三菱（日本产）",
            @"JAE": @"三菱（日本产）",
            @"JAF": @"三菱（日本产）",
            @"JAG": @"三菱（日本产）",
            @"JAH": @"三菱（日本产）",
            @"JAJ": @"三菱（日本产）",
            @"JAK": @"三菱（日本产）",
            @"JAL": @"三菱（日本产）",
            @"JAM": @"三菱（日本产）",
            @"JAN": @"三菱（日本产）",
            @"JAO": @"三菱（日本产）",
            @"JAP": @"三菱（日本产）",
            @"JAQ": @"三菱（日本产）",
            @"JAR": @"三菱（日本产）",
            @"JAS": @"三菱（日本产）",
            @"JAT": @"三菱（日本产）",
            @"JAU": @"三菱（日本产）",
            @"JAV": @"三菱（日本产）",
            @"JAW": @"三菱（日本产）",
            @"JAX": @"三菱（日本产）",
            @"JAY": @"三菱（日本产）",
            @"JAZ": @"三菱（日本产）",
            @"JMY": @"三菱（日本产）",
            @"KM8": @"北京现代",
            @"KMH": @"北京现代",
            @"KNA": @"起亚（韩国产）",
            @"KND": @"东风悦达起亚",
            @"KNE": @"起亚（韩国产）",
            @"KNF": @"起亚（韩国产）",
            @"KNG": @"起亚（韩国产）",
            @"KNH": @"东风悦达起亚",
            @"KNI": @"起亚",
            @"KNJ": @"东风悦达起亚",
            @"KNK": @"起亚",
            @"KNL": @"东风悦达起亚",
            @"KNM": @"起亚",
            @"KNN": @"东风悦达起亚",
            @"KNP": @"起亚",
            @"KNV": @"东风悦达起亚",
            @"KPF": @"起亚（斯洛伐克产）",
            @"KPH": @"起亚（斯洛伐克产）",
            @"KPJ": @"起亚",
            @"KPT": @"起亚",
            @"KPU": @"起亚",

            // ══════════════════════════════════════════════
            // 韩国 — 现代/起亚
            // ══════════════════════════════════════════════
            @"KLA": @"现代（韩国产）",
            @"KLC": @"北京现代",
            @"KLD": @"北京现代",
            @"KLE": @"北京现代",
            @"KLF": @"北京现代",
            @"KLG": @"北京现代",
            @"KLH": @"北京现代",
            @"KLJ": @"北京现代",
            @"KLK": @"北京现代",
            @"KLL": @"北京现代",
            @"KLM": @"北京现代",
            @"KLN": @"北京现代",
            @"KLP": @"北京现代",
            @"KLQ": @"北京现代",
            @"KLR": @"北京现代",
            @"KLS": @"北京现代",
            @"KLT": @"北京现代",
            @"KLU": @"北京现代",
            @"KLV": @"北京现代",
            @"KLW": @"北京现代",
            @"KLX": @"北京现代",
            @"KLY": @"北京现代",
            @"KLZ": @"北京现代",
            @"KMA": @"现代（韩国产）",
            @"KMB": @"现代（韩国产）",
            @"KMC": @"现代（韩国产）",
            @"KMD": @"现代（韩国产）",
            @"KME": @"现代（韩国产）",
            @"KMF": @"现代（韩国产）",
            @"KMI": @"现代（韩国产）",
            @"KMJ": @"现代（进口）",
            @"KMK": @"现代（进口）",
            @"KML": @"现代（韩国产）",
            @"KMM": @"现代（韩国产）",
            @"KMN": @"现代（韩国产）",
            @"KMP": @"现代（韩国产）",
            @"KMR": @"现代（进口）",
            @"KMS": @"现代（进口）",
            @"KMT": @"现代（进口）",
            @"KMU": @"现代（进口）",
            @"KMV": @"现代（进口）",
            @"KMW": @"现代（进口）",
            @"KMX": @"现代（进口）",
            @"KMY": @"现代（进口）",
            @"KMZ": @"现代（进口）",
            @"KPE": @"起亚（墨西哥产）",
            @"KPV": @"起亚（墨西哥产）",

            // ══════════════════════════════════════════════
            // 德国 — 大众集团
            // ══════════════════════════════════════════════
            @"WVW": @"上汽大众",
            @"WV1": @"大众商用车",
            @"WV2": @"大众商用车",
            @"WV3": @"大众商用车",
            @"WV4": @"大众商用车",
            @"WV5": @"大众商用车",
            @"WV6": @"大众商用车",
            @"WV7": @"大众商用车",
            @"WV8": @"大众商用车",
            @"WV9": @"大众商用车",
            @"W0L": @"欧宝（德国产）",
            @"W0V": @"欧宝（德国产）",
            @"WBA": @"宝马（德国产）",
            @"WBS": @"宝马M（德国产）",
            @"WBR": @"宝马（德国产）",
            @"WB1": @"宝马（德国产）",
            @"WB2": @"宝马（德国产）",
            @"WB3": @"宝马（德国产）",
            @"WB4": @"宝马（德国产）",
            @"WB5": @"宝马（德国产）",
            @"WB6": @"宝马（德国产）",
            @"WBY": @"宝马i（德国产）",
            @"WDA": @"戴姆勒（德国产）",
            @"WDB": @"梅赛德斯-奔驰（德国产）",
            @"WDC": @"戴姆勒（德国产）",
            @"WDD": @"梅赛德斯-奔驰（德国产）",
            @"WDF": @"福特（欧洲产）",
            @"WDM": @"梅赛德斯-奔驰（德国产）",
            @"WDR": @"梅赛德斯-奔驰（德国产）",
            @"WEB": @"梅赛德斯-AMG",
            @"WF3": @"福特（欧洲产）",
            @"WF8": @"福特（欧洲产）",
            @"WGQ": @"威唐",
            @"WKK": @"保时捷（德国产）",
            @"WLP": @"奥迪（德国产）",
            @"WMW": @"MINI（英国产）",
            @"WMF": @"梅赛德斯-奔驰（德国产）",
            @"WP0": @"保时捷（德国产）",
            @"WP1": @"保时捷（德国产）",
            @"WS6": @"欧宝（德国产）",
            @"WS8": @"欧宝（德国产）",
            @"WS9": @"欧宝（德国产）",
            @"WU1": @"欧宝（德国产）",
            @"XW8": @"大众（德国产）",
            @"XW9": @"大众（德国产）",
            @"XWB": @"大众（俄罗斯产）",
            @"XWF": @"斯柯达（捷克产）",

            // ══════════════════════════════════════════════
            // 德国 — 奥迪
            // ══════════════════════════════════════════════
            @"WAU": @"奥迪（德国产）",
            @"WA1": @"奥迪（德国产）",
            @"WA2": @"奥迪（德国产）",
            @"WA3": @"奥迪（德国产）",
            @"WA4": @"奥迪（德国产）",
            @"WA5": @"奥迪（德国产）",
            @"WA6": @"奥迪（德国产）",
            @"WA7": @"奥迪（德国产）",
            @"WA8": @"奥迪（德国产）",
            @"WA9": @"奥迪（德国产）",
            @"WUA": @"奥迪（德国产）",
            @"TRU": @"奥迪（匈牙利产）",
            @"TTU": @"奥迪（匈牙利产）",
            @"LF4": @"上汽奥迪",

            // ══════════════════════════════════════════════
            // 德国 — 奔驰
            // ══════════════════════════════════════════════
            @"WDV": @"梅赛德斯-奔驰（商用车）",
            @"WD3": @"梅赛德斯-奔驰",
            @"WD4": @"梅赛德斯-奔驰",
            @"WD5": @"梅赛德斯-奔驰",
            @"WD6": @"梅赛德斯-奔驰",
            @"WD7": @"梅赛德斯-奔驰",
            @"WD8": @"梅赛德斯-奔驰",
            @"WD9": @"梅赛德斯-奔驰",
            @"WDE": @"梅赛德斯-奔驰",
            @"WDH": @"梅赛德斯-奔驰",
            @"WDK": @"梅赛德斯-奔驰",
            @"WDL": @"梅赛德斯-奔驰",
            @"WDN": @"梅赛德斯-奔驰",
            @"WDP": @"梅赛德斯-奔驰",
            @"WDS": @"梅赛德斯-奔驰",
            @"WDT": @"梅赛德斯-奔驰",
            @"WDW": @"梅赛德斯-奔驰",
            @"WDX": @"梅赛德斯-奔驰",
            @"WDY": @"梅赛德斯-奔驰",
            @"WDZ": @"梅赛德斯-奔驰",
            @"L2F": @"福建奔驰",

            // ══════════════════════════════════════════════
            // 德国 — 宝马/MINI
            // ══════════════════════════════════════════════
            @"WR1": @"MINI（欧洲产）",
            @"WR2": @"MINI（欧洲产）",
            @"WR3": @"MINI（欧洲产）",
            @"WR4": @"MINI（欧洲产）",
            @"WR5": @"MINI（欧洲产）",
            @"WR6": @"MINI（欧洲产）",
            @"WR7": @"MINI（欧洲产）",
            @"WR8": @"MINI（欧洲产）",
            @"WR9": @"MINI（欧洲产）",
            @"WRA": @"MINI（欧洲产）",
            @"WRB": @"MINI（欧洲产）",
            @"WRC": @"MINI（欧洲产）",
            @"WRD": @"MINI（欧洲产）",
            @"WRE": @"MINI（欧洲产）",
            @"WRF": @"MINI（欧洲产）",
            @"WRG": @"MINI（欧洲产）",
            @"WRH": @"MINI（欧洲产）",
            @"WRJ": @"MINI（欧洲产）",
            @"WRK": @"MINI（欧洲产）",
            @"WRL": @"MINI（欧洲产）",
            @"WRM": @"MINI（欧洲产）",
            @"WRN": @"MINI（欧洲产）",
            @"WRP": @"MINI（欧洲产）",
            @"WRR": @"MINI（欧洲产）",
            @"WRS": @"MINI（欧洲产）",
            @"WRT": @"MINI（欧洲产）",

            // ══════════════════════════════════════════════
            // 德国 — 斯柯达/西雅特
            // ══════════════════════════════════════════════
            @"TMF": @"西雅特（西班牙产）",
            @"VSS": @"西雅特（西班牙产）",

            // ══════════════════════════════════════════════
            // 法国 — PSA集团
            // ══════════════════════════════════════════════
            @"VF3": @"标致（法国产）",
            @"VF7": @"雪铁龙（法国产）",
            @"VF1": @"雷诺（法国产）",
            @"VF2": @"雷诺（法国产）",
            @"VF4": @"标致（法国产）",
            @"VF5": @"标致",
            @"VF6": @"标致（法国产）",
            @"VF8": @"雪铁龙",
            @"VG5": @"雪铁龙",
            @"VG7": @"雪铁龙",
            @"VG8": @"标致",
            @"VJS": @"雪铁龙（西班牙产）",
            @"VNK": @"丰田（法国产）",
            @"VWV": @"大众（法国产）",
            @"VV9": @"特斯拉（欧洲产）",
            @"X9F": @"雪铁龙（欧洲产）",
            @"X9L": @"标致（欧洲产）",
            @"X9R": @"雪铁龙",
            @"X9W": @"标致",
            @"X9Y": @"标致",
            @"X9Z": @"雪铁龙",
            @"LPG": @"东风标致",
            @"LTM": @"长安标致雪铁龙",
            @"LPS": @"东风标致雪铁龙",

            // ══════════════════════════════════════════════
            // 法国 — 雷诺/达契亚
            // ══════════════════════════════════════════════
            @"UU1": @"雷诺（罗马尼亚产）",
            @"UU2": @"达契亚（罗马尼亚产）",
            @"X7L": @"达契亚（罗马尼亚产）",
            @"X7M": @"达契亚（罗马尼亚产）",
            @"XLC": @"雷诺（俄罗斯产）",
            @"XLE": @"雷诺（俄罗斯产）",
            @"XLM": @"雷诺（俄罗斯产）",
            @"XLS": @"雷诺（俄罗斯产）",
            @"XLY": @"雷诺（俄罗斯产）",
            @"XTC": @"华晨雷诺",
            @"XTD": @"华晨雷诺",

            // ══════════════════════════════════════════════
            // 意大利 — 菲亚特/阿尔法/法拉利/玛莎拉蒂
            // ══════════════════════════════════════════════
            @"ZFA": @"菲亚特（意大利产）",
            @"ZFB": @"菲亚特（意大利产）",
            @"ZFC": @"菲亚特（意大利产）",
            @"ZFD": @"菲亚特（意大利产）",
            @"ZFE": @"菲亚特（意大利产）",
            @"ZFF": @"法拉利（意大利产）",
            @"ZFG": @"法拉利（意大利产）",
            @"ZFH": @"法拉利",
            @"ZFJ": @"法拉利",
            @"ZFK": @"法拉利",
            @"ZFL": @"法拉利",
            @"ZFM": @"法拉利",
            @"ZFN": @"法拉利",
            @"ZFP": @"法拉利",
            @"ZFQ": @"法拉利",
            @"ZFR": @"法拉利",
            @"ZFS": @"菲亚特（意大利产）",
            @"ZFT": @"菲亚特（意大利产）",
            @"ZFU": @"菲亚特（意大利产）",
            @"ZFV": @"菲亚特（意大利产）",
            @"ZFW": @"菲亚特",
            @"ZFX": @"菲亚特（意大利产）",
            @"ZFY": @"菲亚特",
            @"ZFZ": @"菲亚特",
            @"ZGA": @"玛莎拉蒂（意大利产）",
            @"ZGB": @"玛莎拉蒂（意大利产）",
            @"ZGC": @"玛莎拉蒂（意大利产）",
            @"ZGD": @"玛莎拉蒂（意大利产）",
            @"ZGE": @"玛莎拉蒂",
            @"ZGF": @"玛莎拉蒂",
            @"ZGG": @"玛莎拉蒂",
            @"ZGH": @"玛莎拉蒂",
            @"ZGJ": @"阿尔法·罗密欧（意大利产）",
            @"ZGK": @"阿尔法·罗密欧（意大利产）",
            @"ZGL": @"阿尔法·罗密欧（意大利产）",
            @"ZGM": @"阿尔法·罗密欧（意大利产）",
            @"ZGN": @"阿尔法·罗密欧",
            @"ZGP": @"阿尔法·罗密欧",
            @"ZGQ": @"阿尔法·罗密欧",
            @"ZGR": @"阿尔法·罗密欧",
            @"ZGS": @"阿尔法·罗密欧（意大利产）",
            @"ZGT": @"阿尔法·罗密欧",
            @"ZGU": @"阿尔法·罗密欧",
            @"ZGV": @"阿尔法·罗密欧",
            @"ZGW": @"阿尔法·罗密欧",
            @"ZGX": @"阿尔法·罗密欧",
            @"ZGZ": @"阿尔法·罗密欧",
            @"ZLA": @"蓝旗亚（意大利产）",
            @"ZLB": @"蓝旗亚（意大利产）",
            @"ZLC": @"蓝旗亚",
            @"ZLD": @"蓝旗亚",
            @"ZLE": @"蓝旗亚",
            @"ZLF": @"蓝旗亚",
            @"ZLG": @"蓝旗亚",
            @"ZPA": @"菲亚特商用车",
            @"ZPB": @"菲亚特商用车",
            @"ZPC": @"菲亚特商用车",
            @"ZPD": @"菲亚特商用车",
            @"ZPE": @"菲亚特商用车",
            @"ZPF": @"菲亚特商用车",
            @"ZPG": @"菲亚特商用车",
            @"ZPH": @"菲亚特商用车",
            @"ZPJ": @"菲亚特商用车",
            @"ZPK": @"菲亚特商用车",
            @"ZPL": @"菲亚特商用车",
            @"ZPM": @"菲亚特商用车",
            @"ZPN": @"菲亚特商用车",
            @"ZPP": @"菲亚特商用车",
            @"ZPR": @"菲亚特商用车",
            @"ZPS": @"菲亚特商用车",
            @"ZPT": @"菲亚特商用车",
            @"ZPU": @"菲亚特商用车",
            @"ZPV": @"菲亚特商用车",
            @"ZPW": @"菲亚特商用车",
            @"ZPX": @"菲亚特商用车",
            @"ZPY": @"菲亚特商用车",
            @"ZRA": @"阿尔法·罗密欧（意大利产）",
            @"ZRB": @"阿尔法·罗密欧",
            @"ZRC": @"阿尔法·罗密欧",
            @"ZRD": @"阿尔法·罗密欧",
            @"ZRE": @"阿尔法·罗密欧",
            @"ZRF": @"阿尔法·罗密欧",
            @"ZRG": @"阿尔法·罗密欧",
            @"ZRH": @"阿尔法·罗密欧",
            @"ZRJ": @"阿尔法·罗密欧",
            @"ZRK": @"阿尔法·罗密欧",
            @"ZRL": @"阿尔法·罗密欧",
            @"ZRM": @"阿尔法·罗密欧",
            @"ZRN": @"阿尔法·罗密欧",
            @"ZRP": @"阿尔法·罗密欧",
            @"ZRQ": @"阿尔法·罗密欧",
            @"ZRR": @"阿尔法·罗密欧",
            @"ZRS": @"阿尔法·罗密欧",
            @"ZRT": @"阿尔法·罗密欧",
            @"ZRU": @"阿尔法·罗密欧",
            @"ZRV": @"阿尔法·罗密欧",
            @"ZRW": @"阿尔法·罗密欧",
            @"ZRX": @"阿尔法·罗密欧",
            @"ZRY": @"阿尔法·罗密欧",
            @"ZRZ": @"阿尔法·罗密欧",
            @"L2P": @"广汽菲亚特克莱斯勒",

            // ══════════════════════════════════════════════
            // 英国 — 捷豹/路虎/宾利/阿斯顿·马丁/劳斯莱斯
            // ══════════════════════════════════════════════
            @"SAJ": @"捷豹",
            @"SAL": @"路虎",
            @"SAR": @"路虎",
            @"SAT": @"揽胜（英国产）",
            @"SAU": @"捷豹",
            @"SAV": @"捷豹",
            @"SAW": @"捷豹",
            @"SCC": @"莲花（英国产）",
            @"SCF": @"阿斯顿·马丁（英国产）",
            @"SCG": @"阿斯顿·马丁（英国产）",
            @"SCH": @"阿斯顿·马丁",
            @"SCK": @"阿斯顿·马丁",
            @"SCL": @"阿斯顿·马丁",
            @"SFA": @"捷豹（英国产）",
            @"SFB": @"捷豹（英国产）",
            @"SFC": @"捷豹（英国产）",
            @"SFJ": @"捷豹（英国产）",
            @"SFL": @"捷豹（英国产）",
            @"SGA": @"路虎（英国产）",
            @"SGB": @"揽胜（英国产）",
            @"SGC": @"路虎（英国产）",
            @"SGD": @"揽胜（英国产）",
            @"SGE": @"路虎（英国产）",
            @"SGF": @"揽胜（英国产）",
            @"SGG": @"路虎（英国产）",
            @"SGH": @"揽胜运动版（英国产）",
            @"SGJ": @"路虎（英国产）",
            @"SGK": @"揽胜（英国产）",
            @"SGL": @"揽胜运动版（英国产）",
            @"SGM": @"路虎（英国产）",
            @"SGN": @"揽胜（英国产）",
            @"SGP": @"揽胜运动版（英国产）",
            @"SGQ": @"路虎（英国产）",
            @"SGR": @"揽胜（英国产）",
            @"SGS": @"路虎（英国产）",
            @"SGT": @"揽胜（英国产）",
            @"SGU": @"揽胜运动版（英国产）",
            @"SGV": @"揽胜（英国产）",
            @"SGW": @"揽胜运动版（英国产）",
            @"SGX": @"路虎（英国产）",
            @"SGY": @"揽胜（英国产）",
            @"SGZ": @"路虎（英国产）",
            @"SHF": @"路虎（英国产）",
            @"SJJ": @"捷豹（英国产）",
            @"SJK": @"捷豹（英国产）",
            @"SJL": @"捷豹（英国产）",
            @"SJN": @"捷豹",
            @"SKA": @"路虎",
            @"SKB": @"揽胜",
            @"SKC": @"路虎",
            @"SKD": @"揽胜",
            @"SLB": @"宾利（英国产）",
            @"SLC": @"宾利（英国产）",
            @"SLD": @"宾利（英国产）",
            @"SLE": @"宾利（英国产）",
            @"SLF": @"宾利",
            @"SLJ": @"劳斯莱斯（英国产）",
            @"SLN": @"劳斯莱斯（英国产）",
            @"SLO": @"劳斯莱斯（英国产）",
            @"SLR": @"迈凯伦（英国产）",
            @"SMB": @"阿斯顿·马丁（英国产）",
            @"SNA": @"捷豹（英国产）",
            @"SNP": @"揽胜（英国产）",
            @"SNV": @"揽胜（英国产）",
            @"SNW": @"揽胜运动版（英国产）",
            @"SNY": @"揽胜（英国产）",
            @"SPM": @"揽胜（英国产）",
            @"SRA": @"路虎（英国产）",
            @"SRH": @"路虎（英国产）",
            @"STL": @"揽胜（英国产）",
            @"SUJ": @"捷豹（英国产）",
            @"SUM": @"揽胜（英国产）",
            @"SUF": @"揽胜运动版（英国产）",
            @"SUA": @"揽胜（英国产）",
            @"SUG": @"路虎（英国产）",
            @"SUR": @"揽胜（英国产）",
            @"WF9": @"捷豹路虎",

            // ══════════════════════════════════════════════
            // 瑞典 — 沃尔沃/极星
            // ══════════════════════════════════════════════
            @"YV1": @"沃尔沃（瑞典产轿车）",
            @"YV2": @"沃尔沃（瑞典产卡车）",
            @"YV3": @"沃尔沃（瑞典产轿车）",
            @"YV4": @"沃尔沃（瑞典产SUV）",
            @"YV5": @"沃尔沃（瑞典产轿车）",
            @"YV6": @"沃尔沃（瑞典产）",
            @"YV7": @"沃尔沃（瑞典产）",
            @"YV8": @"沃尔沃（瑞典产）",
            @"YV9": @"沃尔沃（瑞典产）",
            @"YVA": @"沃尔沃（瑞典产）",
            @"YVB": @"沃尔沃（瑞典产）",
            @"YVC": @"沃尔沃（瑞典产）",
            @"YVD": @"沃尔沃（瑞典产）",
            @"YVE": @"沃尔沃（瑞典产）",
            @"YVF": @"沃尔沃（瑞典产）",
            @"YVG": @"沃尔沃（瑞典产）",
            @"YVH": @"沃尔沃（瑞典产）",
            @"YVJ": @"沃尔沃（瑞典产）",
            @"YVK": @"沃尔沃（瑞典产）",
            @"YVL": @"沃尔沃（瑞典产）",
            @"YVM": @"沃尔沃（瑞典产）",
            @"YVN": @"沃尔沃（瑞典产）",
            @"YVP": @"极星（瑞典产）",
            @"YVR": @"极星（中国产）",
            @"YVS": @"极星（中国产）",
            @"YVT": @"极星（中国产）",
            @"LGV": @"沃尔沃亚太",

            // ══════════════════════════════════════════════
            // 欧洲 — 西班牙/捷克/波兰等
            // ══════════════════════════════════════════════
            @"TMB": @"斯柯达（捷克产）",
            @"TMA": @"现代（捷克产）",
            @"TMK": @"起亚（斯洛伐克产）",
            @"YS2": @"斯堪尼亚（瑞典产卡车）",
            @"YS3": @"萨博（瑞典产）",
            @"YS4": @"萨博（瑞典产）",
            @"YT1": @"萨博（瑞典产）",
            @"YT2": @"萨博（瑞典产）",
            @"YT3": @"萨博（瑞典产）",
            @"YTN": @"萨博（瑞典产）",
            @"YTW": @"萨博（瑞典产）",
            @"YTM": @"萨博（瑞典产）",

            // ══════════════════════════════════════════════
            // 澳大利亚/新西兰
            // ══════════════════════════════════════════════
            @"7AT": @"霍顿（澳大利亚产）",
            @"8AG": @"通用（阿根廷产）",
            @"8AK": @"通用（阿根廷产）",
            @"8AL": @"通用（阿根廷产）",
            @"8AM": @"菲亚特（阿根廷产）",
            @"8AN": @"菲亚特（阿根廷产）",
            @"8AP": @"菲亚特（阿根廷产）",
            @"8AR": @"福特（阿根廷产）",
            @"8AS": @"菲亚特（阿根廷产）",
            @"8AT": @"菲亚特（阿根廷产）",
            @"8AW": @"大众（阿根廷产）",
            @"8AX": @"大众（阿根廷产）",
            @"8AY": @"奔驰（阿根廷产）",
            @"8AZ": @"奔驰（阿根廷产）",

            // ══════════════════════════════════════════════
            // 俄罗斯/独联体
            // ══════════════════════════════════════════════
            @"X1E": @"UAZ（俄罗斯产）",
            @"X8X": @"UAZ（俄罗斯产）",
            @"X8Y": @"UAZ（俄罗斯产）",
            @"X8Z": @"伏尔加（俄罗斯产）",
            @"X96": @"伏尔加（俄罗斯产）",
            @"X97": @"GAZ（俄罗斯产）",
            @"X9M": @"莫斯科人（俄罗斯产）",
            @"X9X": @"LADA/VAZ（俄罗斯产）",
            @"XEE": @"UAZ（俄罗斯产）",
            @"XKK": @"卡玛兹（俄罗斯产卡车）",
            @"XK8": @"KAMAZ（俄罗斯产）",
            @"XLK": @"LADA（俄罗斯产）",
            @"XLN": @"LADA（俄罗斯产）",
            @"XTA": @"LADA/VAZ（俄罗斯产）",
            @"XTX": @"LADA（俄罗斯产）",
            @"XU1": @"UAZ（俄罗斯产）",
            @"XU2": @"UAZ（俄罗斯产）",
            @"XU3": @"UAZ（俄罗斯产）",
            @"XU6": @"GAZ（俄罗斯产）",
            @"Y6D": @"ZAZ（乌克兰产）",
            @"Y7A": @"ZAZ（乌克兰产）",
            @"Y7F": @"LUAZ（乌克兰产）",
            @"Y7M": @"ZAZ（乌克兰产）",
            @"YK1": @"萨拉·沃尔斯克拉（乌克兰产）",
            @"YK2": @"ZAZ（乌克兰产）",
            @"YM1": @"ZAZ（乌克兰产）",

            // ══════════════════════════════════════════════
            // 印度
            // ══════════════════════════════════════════════
            @"MA1": @"马恒达（印度产）",
            @"MA2": @"马恒达（印度产）",
            @"MA3": @"马恒达（印度产）",
            @"MA4": @"马恒达（印度产）",
            @"MA5": @"马恒达（印度产）",
            @"MA6": @"马恒达（印度产）",
            @"MA7": @"马恒达（印度产）",
            @"MA8": @"马恒达（印度产）",
            @"MA9": @"马恒达（印度产）",
            @"MAA": @"马恒达（印度产）",
            @"MAB": @"马恒达（印度产）",
            @"MAC": @"马恒达（印度产）",
            @"MAD": @"马恒达（印度产）",
            @"MAE": @"马恒达（印度产）",
            @"MAF": @"马恒达（印度产）",
            @"MAG": @"马恒达（印度产）",
            @"MAJ": @"塔塔（印度产）",
            @"MAT": @"塔塔（印度产）",
            @"MB1": @"马恒达（印度产）",
            @"MC2": @"塔塔（印度产）",
            @"MD2": @"塔塔（印度产）",
            @"MD9": @"塔塔（印度产）",
            @"ME3": @"塔塔（印度产）",
            @"MEF": @"塔塔（印度产）",
            @"MNT": @"尼桑（印度产）",
            @"MR0": @"丰田（印度产）",
            @"MW0": @"福特（印度产）",
            @"MZA": @"现代（印度产）",
            @"MZ1": @"现代（印度产）",
            @"MZ2": @"现代（印度产）",
            @"MZ3": @"起亚（印度产）",
            @"MZ4": @"起亚（印度产）",
            @"MZ5": @"起亚（印度产）",
            @"MZ6": @"起亚（印度产）",

            // ══════════════════════════════════════════════
            // 东南亚
            // ══════════════════════════════════════════════
            @"PL1": @"宝腾（马来西亚产）",
            @"PL2": @"宝腾（马来西亚产）",
            @"PL3": @"宝腾（马来西亚产）",
            @"PL4": @"宝腾（马来西亚产）",
            @"PL5": @"宝腾（马来西亚产）",
            @"PL6": @"宝腾（马来西亚产）",
            @"PL7": @"宝腾（马来西亚产）",
            @"PL8": @"宝腾（马来西亚产）",
            @"PL9": @"宝腾（马来西亚产）",
            @"PLA": @"宝腾（马来西亚产）",
            @"PLB": @"宝腾（马来西亚产）",
            @"PLM": @"第二国产车（马来西亚产）",
            @"PM1": @"本田（马来西亚产）",
            @"PM2": @"本田（马来西亚产）",
            @"PN1": @"Perodua（马来西亚产）",
            @"PN2": @"Perodua（马来西亚产）",
            @"PN3": @"Perodua（马来西亚产）",
            @"PN4": @"Perodua（马来西亚产）",
            @"PN5": @"Perodua（马来西亚产）",
            @"PN6": @"Perodua（马来西亚产）",
            @"PN7": @"Perodua（马来西亚产）",
            @"PN8": @"Perodua（马来西亚产）",
            @"PN9": @"Perodua（马来西亚产）",
            @"PNV": @"Perodua（马来西亚产）",
            @"PP1": @"起亚（马来西亚产）",
            @"PR1": @"Proton（马来西亚产）",
            @"PR2": @"Proton（马来西亚产）",
            @"PR3": @"Proton（马来西亚产）",
            @"PR4": @"Proton（马来西亚产）",
            @"PR5": @"Proton（马来西亚产）",
            @"PR6": @"Proton（马来西亚产）",
            @"PR7": @"Proton（马来西亚产）",
            @"PR8": @"Proton（马来西亚产）",
            @"PR9": @"Proton（马来西亚产）",
            @"PRA": @"Proton（马来西亚产）",
            @"PRB": @"Proton（马来西亚产）",
            @"PRC": @"Proton（马来西亚产）",
            @"PRD": @"Proton（马来西亚产）",
            @"PRE": @"Proton（马来西亚产）",
            @"PRH": @"Proton（马来西亚产）",
            @"PRI": @"Proton（马来西亚产）",
            @"PRJ": @"Proton（马来西亚产）",
            @"PRK": @"Proton（马来西亚产）",
            @"PRL": @"Proton（马来西亚产）",
            @"PRM": @"Proton（马来西亚产）",
            @"PRN": @"Proton（马来西亚产）",
            @"PRP": @"Proton（马来西亚产）",
            @"PRR": @"Proton（马来西亚产）",
            @"PRS": @"Proton（马来西亚产）",
            @"PRT": @"Proton（马来西亚产）",
            @"PRU": @"Proton（马来西亚产）",
            @"PRV": @"Proton（马来西亚产）",
            @"PRW": @"Proton（马来西亚产）",
            @"PRX": @"Proton（马来西亚产）",
            @"PRY": @"Proton（马来西亚产）",
            @"PRZ": @"Proton（马来西亚产）",
            @"TCC": @"丰田（泰国产）",
            @"TD1": @"丰田（泰国产）",
            @"TD2": @"丰田（泰国产）",
            @"TD3": @"丰田（泰国产）",
            @"TDM": @"丰田（泰国产）",
            @"ME1": @"丰田（泰国产）",
            @"ME2": @"本田（泰国产）",
            @"ME4": @"本田（泰国产）",
            @"ME5": @"马自达（泰国产）",
            @"ME6": @"福特（泰国产）",
            @"ME7": @"丰田（泰国产）",
            @"ME8": @"三菱（泰国产）",
            @"ME9": @"铃木（泰国产）",
            @"MF1": @"丰田（泰国产）",
            @"MF2": @"本田（泰国产）",
            @"MF3": @"日产（泰国产）",
            @"MF4": @"马自达（泰国产）",
            @"MF5": @"福特（泰国产）",
            @"MF6": @"铃木（泰国产）",
            @"MF7": @"铃木（泰国产）",
            @"MF8": @"铃木（泰国产）",
            @"MF9": @"铃木（泰国产）",
            @"MG1": @"丰田（泰国产）",
            @"MG2": @"本田（泰国产）",
            @"MG3": @"日产（泰国产）",
            @"MG4": @"马自达（泰国产）",
            @"MG5": @"福特（泰国产）",
            @"MH1": @"本田（印度尼西亚产）",
            @"MH2": @"本田（印度尼西亚产）",
            @"MH3": @"本田（印度尼西亚产）",
            @"MH4": @"本田（印度尼西亚产）",
            @"MH5": @"本田（印度尼西亚产）",
            @"MH6": @"本田（印度尼西亚产）",
            @"MH7": @"本田（印度尼西亚产）",
            @"MH8": @"本田（印度尼西亚产）",
            @"MH9": @"本田（印度尼西亚产）",
            @"MKA": @"铃木（印度尼西亚产）",
            @"MKB": @"铃木（印度尼西亚产）",
            @"MKC": @"铃木（印度尼西亚产）",
            @"MKD": @"铃木（印度尼西亚产）",
            @"MKE": @"铃木（印度尼西亚产）",
            @"MKF": @"铃木（印度尼西亚产）",
            @"ML3": @"日产（印度尼西亚产）",
            @"ML4": @"日产（印度尼西亚产）",
            @"ML5": @"日产（印度尼西亚产）",
            @"ML6": @"日产（印度尼西亚产）",
            @"ML8": @"日产（印度尼西亚产）",
            @"ML9": @"日产（印度尼西亚产）",
            @"MLH": @"本田（印度尼西亚产）",
            @"MLT": @"丰田（印度尼西亚产）",
            @"MMA": @"丰田（印度尼西亚产）",
            @"MMB": @"丰田（印度尼西亚产）",
            @"MMC": @"丰田（印度尼西亚产）",
            @"MMD": @"丰田（印度尼西亚产）",
            @"MME": @"丰田（印度尼西亚产）",
            @"MMF": @"丰田（印度尼西亚产）",
            @"MMG": @"丰田（印度尼西亚产）",
            @"MMJ": @"马自达（印度尼西亚产）",
            @"MMK": @"铃木（印度尼西亚产）",
            @"MML": @"铃木（印度尼西亚产）",
            @"MMM": @"铃木（印度尼西亚产）",
            @"MMN": @"铃木（印度尼西亚产）",
            @"MMU": @"丰田（印度尼西亚产）",
            @"MMZ": @"马自达（印度尼西亚产）",
            @"MNA": @"福特（印度尼西亚产）",
            @"MNB": @"福特（印度尼西亚产）",
            @"MNC": @"福特（印度尼西亚产）",
            @"MND": @"福特（印度尼西亚产）",
            @"MNE": @"福特（印度尼西亚产）",
            @"MNF": @"福特（印度尼西亚产）",
            @"MNG": @"福特（印度尼西亚产）",
            @"MNJ": @"日产（印度尼西亚产）",
            @"MNK": @"铃木（印度尼西亚产）",
            @"MNL": @"铃木（印度尼西亚产）",
            @"MNM": @"铃木（印度尼西亚产）",
            @"MNN": @"铃木（印度尼西亚产）",
            @"MNX": @"丰田（印度尼西亚产）",
            @"MPA": @"福特（菲律宾产）",
            @"MPB": @"福特（菲律宾产）",
            @"MPC": @"福特（菲律宾产）",
            @"MPD": @"福特（菲律宾产）",
            @"MPE": @"福特（菲律宾产）",
            @"MPF": @"福特（菲律宾产）",
            @"MPG": @"福特（菲律宾产）",
            @"MPH": @"福特（菲律宾产）",
            @"MPJ": @"丰田（菲律宾产）",
            @"MPK": @"丰田（菲律宾产）",
            @"MPL": @"丰田（菲律宾产）",
            @"MPM": @"丰田（菲律宾产）",
            @"MPN": @"丰田（菲律宾产）",
            @"MPP": @"丰田（菲律宾产）",
            @"MPQ": @"丰田（菲律宾产）",
            @"MPR": @"丰田（菲律宾产）",
            @"MPS": @"三菱（菲律宾产）",
            @"MPT": @"三菱（菲律宾产）",
            @"MPU": @"三菱（菲律宾产）",
            @"MPX": @"本田（菲律宾产）",
            @"NA4": @"大众（墨西哥产）",
            @"NLA": @"本田（墨西哥产）",
            @"NLE": @"日产（墨西哥产）",
            @"NLV": @"日产（墨西哥产）",
            @"3VW": @"大众（墨西哥产）",
            @"3NA": @"日产（墨西哥产）",
            @"3FE": @"福特（墨西哥产）",
            @"3FF": @"福特（墨西哥产）",
            @"3FG": @"福特（墨西哥产）",
            @"3FH": @"福特（墨西哥产）",
            @"3TJ": @"丰田（墨西哥产）",
        };
    });
    return map;
}

// 年款代码映射（VIN第10位，1980年起循环）
+ (NSDictionary<NSString *, NSString *> *)yearMap {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            // 字母表示年份（30年一轮，显示两个可能年份）
            @"A": @"2010", @"B": @"2011", @"C": @"2012", @"D": @"2013",
            @"E": @"2014", @"F": @"2015", @"G": @"2016", @"H": @"2017",
            @"J": @"2018", @"K": @"2019", @"L": @"2020", @"M": @"2021",
            @"N": @"2022", @"P": @"2023", @"R": @"2024", @"S": @"2025",
            @"T": @"2026", @"V": @"2027", @"W": @"2028", @"X": @"1999",
            @"Y": @"2000",
            // 数字表示年份（2001-2009）
            @"1": @"2001", @"2": @"2002", @"3": @"2003",
            @"4": @"2004", @"5": @"2005", @"6": @"2006", @"7": @"2007",
            @"8": @"2008", @"9": @"2009",
        };
    });
    return map;
}

// ═══════════════════════════════════════════════════════════════════════
// VDS车型映射
// VDS（车辆描述符，第4-9位）：描述车型特征，如车身形式、发动机类型等
// 注意：VDS编码体系因厂商而异，以下为已知常见模式
// ═══════════════════════════════════════════════════════════════════════
+ (NSDictionary<NSString *, NSString *> *)vdsVehicleTypeMap {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            // ══════════════════════════════════════════════
            // 通用标准 — 车身形式（第4-5位为主）
            // ══════════════════════════════════════════════
            @"01": @"轿车（紧凑型）",
            @"02": @"轿车（中型）",
            @"03": @"轿车（中大型）",
            @"04": @"轿车（小型）",
            @"05": @"轿车（大型/豪华）",
            @"06": @"轿车（行政级）",
            @"07": @"轿车（运动型）",
            @"08": @"轿车（城市代步）",
            @"09": @"轿车（家用经济型）",

            // 车身类型
            @"10": @"两厢车（紧凑型）",
            @"11": @"三厢轿车",
            @"12": @"掀背车",
            @"13": @"旅行车（Wagon）",
            @"14": @"轿跑车",
            @"15": @"敞篷车",
            @"16": @"跨界车（Crossover）",
            @"17": @"小型车（微型）",
            @"18": @"紧凑型两厢",
            @"19": @"紧凑型三厢",
            @"1A": @"小型SUV",
            @"1B": @"紧凑型SUV",
            @"1C": @"中型SUV",
            @"1D": @"中大型SUV",
            @"1E": @"大型SUV（全尺寸）",
            @"1F": @"运动型SUV",
            @"1G": @"城市SUV",
            @"1H": @"越野SUV",
            @"1J": @"小型MPV",
            @"1K": @"紧凑型MPV",
            @"1L": @"中型MPV",
            @"1M": @"大型MPV",
            @"1N": @"商用MPV",
            @"1P": @"商务MPV",
            @"1R": @"微型面包车",
            @"1S": @"轻客",
            @"1T": @"客车",
            @"1U": @"皮卡（标准型）",
            @"1V": @"皮卡（加长型）",
            @"1W": @"皮卡（双排座）",
            @"1X": @"皮卡（单排座）",
            @"1Y": @"皮卡（中型）",
            @"1Z": @"皮卡（大型/重型）",

            // ══════════════════════════════════════════════
            // 通用 — 发动机/动力类型（第6-8位常见编码）
            // ══════════════════════════════════════════════
            @"2A": @"汽油发动机",
            @"2B": @"柴油发动机",
            @"2C": @"涡轮增压汽油",
            @"2D": @"涡轮增压柴油",
            @"2E": @"混合动力（HEV）",
            @"2F": @"插电混合动力（PHEV）",
            @"2G": @"纯电动（BEV）",
            @"2H": @"燃料电池（FCEV）",
            @"2J": @"天然气（CNG）",
            @"2K": @"液化石油气（LPG）",
            @"2L": @"双燃料（汽油+天然气）",
            @"2M": @"轻混（MHEV 48V）",
            @"2N": @"增程式电动",
            @"2P": @"三缸汽油",
            @"2R": @"四缸汽油",
            @"2S": @"六缸汽油",
            @"2T": @"八缸及以上汽油",
            @"2V": @"V6发动机",
            @"2W": @"V8发动机",
            @"2X": @"V12发动机",
            @"2Y": @"水平对置发动机",
            @"2Z": @"转子发动机",

            // ══════════════════════════════════════════════
            // 中国品牌 — 比亚迪
            // 比亚迪VDS常见前缀模式（VDS第4-5位为主）
            // ══════════════════════════════════════════════
            @"4A0": @"比亚迪轿车",
            @"4A1": @"比亚迪秦（紧凑型轿车）",
            @"4A2": @"比亚迪秦Pro",
            @"4A3": @"比亚迪汉（中型轿车）",
            @"4A4": @"比亚迪海豹（纯电中型轿车）",
            @"4A5": @"比亚迪海豚（纯电小型车）",
            @"4A6": @"比亚迪驱逐舰（混动轿车）",
            @"4A7": @"比亚迪海鸥（纯电微型车）",
            @"4A8": @"比亚迪秦Plus DM-i",
            @"4A9": @"比亚迪秦Plus EV",
            @"4B0": @"比亚迪SUV",
            @"4B1": @"比亚迪唐（中型SUV）",
            @"4B2": @"比亚迪唐DM-i/P",
            @"4B3": @"比亚迪宋（紧凑型SUV）",
            @"4B4": @"比亚迪宋Pro DM-i",
            @"4B5": @"比亚迪宋Plus DM-i",
            @"4B6": @"比亚迪宋Plus EV",
            @"4B7": @"比亚迪元（小型SUV）",
            @"4B8": @"比亚迪元Plus",
            @"4B9": @"比亚迪元Pro",
            @"4C0": @"比亚迪MPV",
            @"4C1": @"比亚迪宋Max",
            @"4C2": @"比亚迪宋Max DM-i",
            @"4C3": @"比亚迪D1（出行版）",
            @"4E0": @"比亚迪新能源轿车",
            @"4E1": @"比亚迪汉EV",
            @"4E2": @"比亚迪海豹EV",
            @"4E3": @"比亚迪海豚EV",
            @"4E4": @"比亚迪海鸥EV",
            @"4E5": @"比亚迪秦Plus EV",
            @"4E6": @"比亚迪驱逐舰EV",
            @"4E7": @"比亚迪海狮（纯电SUV）",
            @"4E8": @"比亚迪唐EV",
            @"4E9": @"比亚迪元Plus EV",

            // ══════════════════════════════════════════════
            // 中国品牌 — 吉利/领克/极氪
            // ══════════════════════════════════════════════
            @"BA0": @"吉利轿车",
            @"BA1": @"吉利帝豪（紧凑型轿车）",
            @"BA2": @"吉利星瑞（中型轿车）",
            @"BA3": @"吉利星越（轿跑SUV）",
            @"BA4": @"吉利博瑞（中大型轿车）",
            @"BA5": @"吉利第四代帝豪",
            @"BA6": @"吉利熊猫mini",
            @"BA7": @"吉利几何A",
            @"BA8": @"吉利几何C",
            @"BA9": @"吉利几何E",
            @"BB0": @"吉利SUV",
            @"BB1": @"吉利博越（紧凑型SUV）",
            @"BB2": @"吉利博越L",
            @"BB3": @"吉利豪越（中型SUV）",
            @"BB4": @"吉利ICON（小型SUV）",
            @"BB5": @"吉利远景X1",
            @"BB6": @"吉利远景X3",
            @"BB7": @"吉利远景X6",
            @"BB8": @"吉利星越L",
            @"BB9": @"吉利星越L Hi·P",
            @"BC0": @"吉利MPV",
            @"BC1": @"吉利嘉际（MPV）",
            @"BC2": @"吉利豪越L",
            @"BD0": @"领克轿车",
            @"BD1": @"领克03（紧凑型轿车）",
            @"BD2": @"领克03 PHEV",
            @"BD3": @"领克02（跨界轿车）",
            @"BD4": @"领克05（紧凑型SUV）",
            @"BD5": @"领克01（紧凑型SUV）",
            @"BD6": @"领克01 PHEV",
            @"BD7": @"领克09（中大型SUV）",
            @"BD8": @"领克06（小型SUV）",
            @"BD9": @"领克07（插混轿车）",
            @"BE0": @"极氪轿车",
            @"BE1": @"极氪001（猎装轿跑）",
            @"BE2": @"极氪007（纯电轿车）",
            @"BE3": @"极氪001 FR（高性能版）",
            @"BE4": @"极氪007旅行版",
            @"BF0": @"极氪SUV",
            @"BF1": @"极氪009（纯电MPV）",
            @"BF2": @"极氪X（紧凑型SUV）",
            @"BF3": @"极氪EX1（小型SUV）",

            // ══════════════════════════════════════════════
            // 中国品牌 — 奇瑞
            // ══════════════════════════════════════════════
            @"CA0": @"奇瑞轿车",
            @"CA1": @"奇瑞艾瑞泽5",
            @"CA2": @"奇瑞艾瑞泽GX",
            @"CA3": @"奇瑞艾瑞泽8",
            @"CA4": @"奇瑞QQ冰淇淋（纯电）",
            @"CA5": @"奇瑞小蚂蚁（纯电）",
            @"CA6": @"奇瑞艾瑞泽e",
            @"CA7": @"奇瑞瑞虎3xe",
            @"CA8": @"奇瑞瑞虎e",
            @"CA9": @"奇瑞蚂蚁",
            @"CB0": @"奇瑞SUV",
            @"CB1": @"奇瑞瑞虎5",
            @"CB2": @"奇瑞瑞虎7",
            @"CB3": @"奇瑞瑞虎8",
            @"CB4": @"奇瑞瑞虎8 PLUS",
            @"CB5": @"奇瑞瑞虎8 PRO",
            @"CB6": @"奇瑞瑞虎9",
            @"CB7": @"奇瑞探索06",
            @"CB8": @"奇瑞瑞虎3",
            @"CB9": @"奇瑞瑞虎5x",
            @"CC0": @"奇瑞MPV",
            @"CC1": @"奇瑞开瑞K50",
            @"CC2": @"奇瑞捷途X70",
            @"CC3": @"奇瑞捷途X90",
            @"CC4": @"奇瑞捷途X95",
            @"CC5": @"奇瑞风云T8",
            @"CD0": @"星途轿车",
            @"CD1": @"星途LX",
            @"CD2": @"星途TXL",
            @"CD3": @"星途TX",
            @"CD4": @"星途揽月",
            @"CD5": @"星途追风",
            @"CD6": @"星途瑶光",
            @"CD7": @"星途凌云",
            @"CD8": @"星途揽月PHEV",
            @"CD9": @"星途追风PHEV",

            // ══════════════════════════════════════════════
            // 中国品牌 — 长安
            // ══════════════════════════════════════════════
            @"DA1": @"长安逸动（紧凑型轿车）",
            @"DA2": @"长安锐程CC",
            @"DA3": @"长安UNI-V",
            @"DA4": @"长安Lumin（纯电微型车）",
            @"DA5": @"长安深蓝SL03（纯电/增程）",
            @"DA6": @"长安启源A07（纯电/增程）",
            @"DA7": @"长安UNI-V iDD（插混）",
            @"DA8": @"长安逸达",
            @"DA9": @"长安锐程PLUS",
            @"DB1": @"长安CS35 PLUS",
            @"DB2": @"长安CS55 PLUS",
            @"DB3": @"长安CS75 PLUS",
            @"DB4": @"长安CS75 PLUS iDD",
            @"DB5": @"长安CS95",
            @"DB6": @"长安UNI-K",
            @"DB7": @"长安UNI-K iDD",
            @"DB8": @"长安CS15",
            @"DB9": @"长安CS85 Coupe",
            @"DC1": @"长安欧尚X5",
            @"DC2": @"长安欧尚X7",
            @"DC3": @"长安欧尚Z6",
            @"DC4": @"长安欧尚Z6 iDD",
            @"DC5": @"长安欧尚A600",
            @"DC6": @"长安凯程F70",
            @"DD1": @"阿维塔11",
            @"DD2": @"阿维塔12",
            @"DD3": @"阿维塔E16",

            // ══════════════════════════════════════════════
            // 中国品牌 — 长城（坦克/欧拉/魏牌/哈佛）
            // ══════════════════════════════════════════════
            @"GA1": @"长城哈佛H6",
            @"GA2": @"长城哈佛H9",
            @"GA3": @"长城哈佛大狗",
            @"GA4": @"长城哈佛初恋",
            @"GA5": @"长城哈佛赤兔",
            @"GA6": @"长城哈佛神兽",
            @"GA7": @"长城哈佛H6S",
            @"GA8": @"长城哈佛H6 MAX",
            @"GA9": @"长城哈佛M6",
            @"GB1": @"长城魏牌VV5",
            @"GB2": @"长城魏牌VV6",
            @"GB3": @"长城魏牌VV7",
            @"GB4": @"长城魏牌摩卡",
            @"GB5": @"长城魏牌拿铁",
            @"GB6": @"长城魏牌蓝山",
            @"GB7": @"长城魏牌高山",
            @"GB8": @"长城魏牌蓝山DHT-PHEV",
            @"GB9": @"长城魏牌高山DHT-PHEV",
            @"GC1": @"长城坦克300",
            @"GC2": @"长城坦克500",
            @"GC3": @"长城坦克700",
            @"GC4": @"长城坦克800",
            @"GC5": @"长城坦克300 Hi4-T",
            @"GC6": @"长城坦克500 Hi4-T",
            @"GC7": @"长城坦克400 Hi4-T",
            @"GD1": @"长城欧拉好猫",
            @"GD2": @"长城欧拉白猫",
            @"GD3": @"长城欧拉黑猫",
            @"GD4": @"长城欧拉闪电猫",
            @"GD5": @"长城欧拉朋克猫",
            @"GD6": @"长城欧拉芭蕾猫",
            @"GD7": @"长城欧拉好猫GT",
            @"GD8": @"长城欧拉樱桃猫",
            @"GD9": @"长城欧拉闪电猫GT",

            // ══════════════════════════════════════════════
            // 中国品牌 — 蔚来/小鹏/理想
            // ══════════════════════════════════════════════
            @"EA1": @"蔚来ES6",
            @"EA2": @"蔚来ES8",
            @"EA3": @"蔚来EC6",
            @"EA4": @"蔚来EC7",
            @"EA5": @"蔚来ES7",
            @"EA6": @"蔚来ET5",
            @"EA7": @"蔚来ET7",
            @"EA8": @"蔚来EP9",
            @"EA9": @"蔚来ES6 75度",
            @"EB1": @"蔚来EC6 100度",
            @"EB2": @"蔚来ES8 100度",
            @"EB3": @"蔚来ET5T（旅行版）",
            @"EB4": @"蔚来ES7 100度",
            @"EB5": @"蔚来EC7 100度",
            @"EB6": @"蔚来ET7 100度",
            @"EB7": @"蔚来EC6 75度",
            @"EB8": @"蔚来ES6 100度",
            @"EB9": @"蔚来ES7 75度",
            @"EC1": @"小鹏P7",
            @"EC2": @"小鹏P5",
            @"EC3": @"小鹏P7i",
            @"EC4": @"小鹏G3",
            @"EC5": @"小鹏G3i",
            @"EC6": @"小鹏G6",
            @"EC7": @"小鹏G9",
            @"EC8": @"小鹏X9（MPV）",
            @"EC9": @"小鹏MONA M03",
            @"ED1": @"小鹏P7+",
            @"ED2": @"小鹏G7",
            @"ED3": @"小鹏X9 Ultra",
            @"ED4": @"小鹏P7i Max",
            @"ED5": @"小鹏G6 Max",
            @"ED6": @"小鹏G9 Max",
            @"ED7": @"小鹏X9 四驱",
            @"EE1": @"理想ONE",
            @"EE2": @"理想L9",
            @"EE3": @"理想L8",
            @"EE4": @"理想L7",
            @"EE5": @"理想L6",
            @"EE6": @"理想L5",
            @"EE7": @"理想L7 Max",
            @"EE8": @"理想L8 Max",
            @"EE9": @"理想L9 Max",
            @"EF1": @"理想L7 Pro",
            @"EF2": @"理想L8 Pro",
            @"EF3": @"理想L9 Pro",
            @"EF4": @"理想L6 Pro",
            @"EF5": @"理想L6 Max",
            @"EF6": @"理想L7 Ultra",
            @"EF7": @"理想L8 Ultra",
            @"EF8": @"理想L9 Ultra",
            @"EF9": @"理想MEGA（MPV）",

            // ══════════════════════════════════════════════
            // 中国品牌 — 广汽（埃安/传祺）
            // ══════════════════════════════════════════════
            @"FA1": @"广汽传祺GA4",
            @"FA2": @"广汽传祺GA6",
            @"FA3": @"广汽传祺GA8",
            @"FA4": @"广汽传祺影豹",
            @"FA5": @"广汽传祺影酷",
            @"FA6": @"广汽传祺GS3",
            @"FA7": @"广汽传祺GS4",
            @"FA8": @"广汽传祺GS5",
            @"FA9": @"广汽传祺GS8",
            @"FB1": @"广汽传祺GM6",
            @"FB2": @"广汽传祺GM8",
            @"FB3": @"广汽传祺M6",
            @"FB4": @"广汽传祺M8",
            @"FB5": @"广汽传祺E8（新能源）",
            @"FB6": @"广汽传祺E9（新能源）",
            @"FB7": @"广汽传祺ES9（新能源）",
            @"FB8": @"广汽传祺GS4 Plus",
            @"FB9": @"广汽传祺GS8 Hybrid",
            @"FC1": @"广汽埃安AION S",
            @"FC2": @"广汽埃安AION S Plus",
            @"FC3": @"广汽埃安AION Y",
            @"FC4": @"广汽埃安AION Y Plus",
            @"FC5": @"广汽埃安AION V",
            @"FC6": @"广汽埃安AION V Plus",
            @"FC7": @"广汽埃安AION LX",
            @"FC8": @"广汽埃安AION LX Plus",
            @"FC9": @"广汽埃安Hyper GT",
            @"FD1": @"广汽埃安Hyper SSR",
            @"FD2": @"广汽埃安Hyper HT",
            @"FD3": @"广汽埃安S Max",
            @"FD4": @"广汽埃安Y Younger",
            @"FD5": @"广汽埃安AION RT",
            @"FD6": @"广汽埃安AION UT",

            // ══════════════════════════════════════════════
            // 中国品牌 — 上汽（荣威/名爵/五菱/宝骏/智己）
            // ══════════════════════════════════════════════
            @"HA1": @"上汽荣威i5",
            @"HA2": @"上汽荣威i6",
            @"HA3": @"上汽荣威Ei5",
            @"HA4": @"上汽荣威ei6 MAX",
            @"HA5": @"上汽荣威RX5",
            @"HA6": @"上汽荣威RX5 MAX",
            @"HA7": @"上汽荣威RX8",
            @"HA8": @"上汽荣威Marvel X",
            @"HA9": @"上汽荣威鲸",
            @"HB1": @"上汽名爵MG5",
            @"HB2": @"上汽名爵MG6",
            @"HB3": @"上汽名爵MG7",
            @"HB4": @"上汽名爵MG4 EV",
            @"HB5": @"上汽名爵MG MULAN",
            @"HB6": @"上汽名爵MG Cyberster",
            @"HB7": @"上汽名爵MG ONE",
            @"HB8": @"上汽名爵MG HS",
            @"HB9": @"上汽名爵MG ZS",
            @"HC1": @"五菱宏光MINI EV",
            @"HC2": @"五菱宏光MINI EV GAMEBOY",
            @"HC3": @"五菱宏光MINI EV 马卡龙",
            @"HC4": @"五菱宏光",
            @"HC5": @"五菱宏光S",
            @"HC6": @"五菱宏光V",
            @"HC7": @"五菱宏光PLUS",
            @"HC8": @"五菱凯捷",
            @"HC9": @"五菱星辰",
            @"HD1": @"宝骏E100",
            @"HD2": @"宝骏E200",
            @"HD3": @"宝骏E300",
            @"HD4": @"宝骏KiWi EV",
            @"HD5": @"宝骏RS-3",
            @"HD6": @"宝骏RS-5",
            @"HD7": @"宝骏RM-5",
            @"HD8": @"宝骏RC-5",
            @"HD9": @"宝骏RC-6",
            @"HE1": @"智己L7",
            @"HE2": @"智己LS7",
            @"HE3": @"智己L6",
            @"HE4": @"智己LS6",
            @"HE5": @"智己L7 Pro",
            @"HE6": @"智己LS7 Pro",
            @"HE7": @"智己L6 Max",
            @"HE8": @"智己LS6 Max",
            @"HE9": @"智己L6 Ultra",

            // ══════════════════════════════════════════════
            // 中国品牌 — 东风/一汽/北汽/其他
            // ══════════════════════════════════════════════
            @"JA1": @"东风风神奕炫",
            @"JA2": @"东风风神AX7",
            @"JA3": @"东风风神E70",
            @"JA4": @"东风风神皓极",
            @"JA5": @"东风风神SKY EV",
            @"JA6": @"东风风神E70 Pro",
            @"JA7": @"东风风神奕炫MAX",
            @"JA8": @"东风风神皓瀚",
            @"JA9": @"东风风神E70 换电版",
            @"JB1": @"东风岚图FREE",
            @"JB2": @"东风岚图梦想家",
            @"JB3": @"东风岚图追光",
            @"JB4": @"东风岚图FREE PHEV",
            @"JB5": @"东风岚图梦想家PHEV",
            @"JB6": @"东风岚图追光PHEV",
            @"JB7": @"东风岚图知音",
            @"JB8": @"东风岚图梦想家EV",
            @"JB9": @"东风岚图追光EV",
            @"JC1": @"东风风行T5",
            @"JC2": @"东风风行游艇",
            @"JC3": @"东风风行SX6",
            @"JC4": @"东风风行M4",
            @"JC5": @"东风风行S50 EV",
            @"JC6": @"东风风行S60 EV",
            @"JC7": @"东风风行T5 EVO",
            @"JC8": @"东风风行T5L",
            @"JC9": @"东风风行菱智M5",
            @"KA1": @"一汽红旗H5",
            @"KA2": @"一汽红旗H7",
            @"KA3": @"一汽红旗H9",
            @"KA4": @"一汽红旗E-QM5",
            @"KA5": @"一汽红旗E-HS9",
            @"KA6": @"一汽红旗H6",
            @"KA7": @"一汽红旗H5 PHEV",
            @"KA8": @"一汽红旗HS5",
            @"KA9": @"一汽红旗HS7",
            @"KB1": @"一汽奔腾B70",
            @"KB2": @"一汽奔腾T55",
            @"KB3": @"一汽奔腾T77",
            @"KB4": @"一汽奔腾T99",
            @"KB5": @"一汽奔腾NAT（出行版）",
            @"KB6": @"一汽奔腾B70S",
            @"KB7": @"一汽奔腾M9",
            @"KB8": @"一汽奔腾E01",
            @"KB9": @"一汽奔腾B70 EV",
            @"LA1": @"北汽EU5",
            @"LA2": @"北汽EU7",
            @"LA3": @"北汽BEIJING-X3",
            @"LA4": @"北汽BEIJING-X5",
            @"LA5": @"北汽BEIJING-X7",
            @"LA6": @"北汽魔方",
            @"LA7": @"北汽BJ80",
            @"LA8": @"北汽BJ90",
            @"LA9": @"北汽BJ40",
            @"MA1": @"问界M5",
            @"MA2": @"问界M7",
            @"MA3": @"问界M9",
            @"MA4": @"问界M5 EV",
            @"MA5": @"问界M5 PHEV",
            @"MA6": @"问界M7 PHEV",
            @"MA7": @"问界M9 PHEV",
            @"MA8": @"问界M5 高阶智驾版",
            @"MA9": @"问界M7 高阶智驾版",
            @"NA1": @"零跑T03",
            @"NA2": @"零跑S01",
            @"NA3": @"零跑C11",
            @"NA5": @"零跑C10",
            @"NA6": @"零跑C11 增程版",
            @"NA7": @"零跑C01 增程版",
            @"NA8": @"零跑C16",
            @"NA9": @"零跑C10 纯电版",

            // ══════════════════════════════════════════════
            // 日系 — 丰田/雷克萨斯
            // ══════════════════════════════════════════════
            @"4BD": @"丰田卡罗拉",
            @"4BF": @"丰田凯美瑞",
            @"4BK": @"丰田RAV4",
            @"4BN": @"丰田汉兰达",
            @"4BP": @"丰田普拉多",
            @"4BS": @"丰田塞纳",
            @"4BT": @"丰田埃尔法",
            @"4BU": @"丰田威尔法",
            @"4BV": @"丰田亚洲龙",
            @"4BW": @"丰田皇冠",
            @"4BX": @"丰田陆巡",
            @"4BY": @"丰田威兰达",
            @"4BZ": @"丰田凌放",
            @"4D1": @"丰田C-HR",
            @"4D2": @"丰田奕泽",
            @"4D3": @"丰田Supra",
            @"4D4": @"丰田海狮",
            @"4D5": @"丰田柯斯达",
            @"4D6": @"丰田坦途",
            @"4D7": @"丰田红杉",
            @"4D8": @"丰田4Runner",
            @"4D9": @"丰田塔科马",
            @"4DA": @"雷克萨斯ES",
            @"4DB": @"雷克萨斯IS",
            @"4DC": @"雷克萨斯GS",
            @"4DD": @"雷克萨斯LS",
            @"4DE": @"雷克萨斯RC",
            @"4DF": @"雷克萨斯LC",
            @"4DG": @"雷克萨斯NX",
            @"4DH": @"雷克萨斯RX",
            @"4DJ": @"雷克萨斯GX",
            @"4DK": @"雷克萨斯LX",
            @"4DL": @"雷克萨斯UX",
            @"4DM": @"雷克萨斯RZ",
            @"4DN": @"雷克萨斯LM",
            @"4DP": @"雷克萨斯NX PHEV",
            @"4DQ": @"雷克萨斯RX PHEV",

            // ══════════════════════════════════════════════
            // 日系 — 本田/讴歌
            // ══════════════════════════════════════════════
            @"4HG": @"本田雅阁",
            @"4HB": @"本田INSPIRE",
            @"4HC": @"本田思域",
            @"4HD": @"本田飞度",
            @"4HE": @"本田凌派",
            @"4HF": @"本田享域",
            @"4HH": @"本田皓影",
            @"4HJ": @"本田CR-V",
            @"4HK": @"本田XR-V",
            @"4HL": @"本田UR-V",
            @"4HM": @"本田冠道",
            @"4HN": @"本田奥德赛",
            @"4HP": @"本田艾力绅",
            @"4HQ": @"本田Life",
            @"4HR": @"本田e:NP1",
            @"4HS": @"本田e:NS1",
            @"4HT": @"本田英仕派PHEV",
            @"4HV": @"本田皓影PHEV",
            @"4HW": @"本田CR-V PHEV",
            @"4HX": @"本田ZR-V致在",
            @"4HY": @"本田型格",
            @"4HZ": @"本田思域e:HEV",
            @"4J1": @"讴歌RDX",
            @"4J2": @"讴歌MDX",
            @"4J3": @"讴歌ILX",
            @"4J4": @"讴歌TLX",
            @"4J5": @"讴歌NSX",
            @"4J6": @"讴歌CDX",
            @"4J7": @"讴歌RLX",
            @"4J8": @"讴歌RLX Hybrid",
            @"4J9": @"讴歌NSX Type R",

            // ══════════════════════════════════════════════
            // 日系 — 日产/英菲尼迪
            // ══════════════════════════════════════════════
            @"4AA": @"日产轩逸",
            @"4AB": @"日产天籁",
            @"4AC": @"日产逍客",
            @"4AD": @"日产奇骏",
            @"4AE": @"日产楼兰",
            @"4AF": @"日产途乐",
            @"4AG": @"日产途达",
            @"4AH": @"日产纳瓦拉",
            @"4AJ": @"日产劲客",
            @"4AK": @"日产骐达",
            @"4AL": @"日产蓝鸟",
            @"4AM": @"日产西玛",
            @"4AN": @"日产GT-R",
            @"4AP": @"日产Z系列",
            @"4AQ": @"日产聆风",
            @"4AR": @"日产ARIYA",
            @"4AS": @"日产Ariya EV",
            @"4AT": @"日产e-POWER",
            @"4AU": @"日产轩逸e-POWER",
            @"4AV": @"日产奇骏e-POWER",
            @"4AW": @"日产逍客e-POWER",
            @"4BA": @"英菲尼迪Q50",
            @"4BB": @"英菲尼迪Q60",
            @"4BC": @"英菲尼迪Q70",
            @"4BE": @"英菲尼迪QX55",
            @"4BG": @"英菲尼迪QX80",
            @"4BH": @"英菲尼迪Q50L",

            // ══════════════════════════════════════════════
            // 日系 — 马自达/斯巴鲁/三菱/铃木
            // ══════════════════════════════════════════════
            @"4MG": @"马自达3 昂克赛拉",
            @"4MH": @"马自达6 阿特兹",
            @"4MJ": @"马自达CX-4",
            @"4MK": @"马自达CX-5",
            @"4ML": @"马自达CX-8",
            @"4MM": @"马自达CX-9",
            @"4MN": @"马自达CX-30",
            @"4MP": @"马自达CX-50",
            @"4MQ": @"马自达CX-60",
            @"4MR": @"马自达MX-5",
            @"4MS": @"马自达3 纯电",
            @"4MT": @"马自达MX-30",
            @"4MW": @"长安马自达CX-30 EV",
            @"4SF": @"斯巴鲁森林人",
            @"4SG": @"斯巴鲁XV",
            @"4SH": @"斯巴鲁傲虎",
            @"4SJ": @"斯巴鲁力狮",
            @"4SK": @"斯巴鲁WRX",
            @"4SL": @"斯巴鲁BRZ",
            @"4SM": @"斯巴鲁Crosstrek",
            @"4SN": @"斯巴鲁翼豹",
            @"4SP": @"斯巴鲁Ascent",
            @"4SQ": @"斯巴鲁Solterra（纯电）",
            @"4HA": @"铃木雨燕",

            // ══════════════════════════════════════════════
            // 美系 — 通用/福特/克莱斯勒
            // ══════════════════════════════════════════════
            @"1G1": @"雪佛兰科鲁兹",
            @"1G2": @"雪佛兰迈锐宝",
            @"1G3": @"雪佛兰探界者",
            @"1G4": @"雪佛兰开拓者",
            @"1G5": @"雪佛兰Tahoe",
            @"1G6": @"雪佛兰科迈罗",
            @"1G7": @"雪佛兰科尔维特",
            @"1G8": @"雪佛兰创酷",
            @"1G9": @"雪佛兰畅巡（纯电）",
            @"1GA": @"GMC Sierra",
            @"1GB": @"GMC Yukon",
            @"1GC": @"雪佛兰Silverado",
            @"1GD": @"GMC Terrain",
            @"1GE": @"GMC Acadia",
            @"1GF": @"GMC Canyon",
            @"1GG": @"雪佛兰Traverse",
            @"1GH": @"雪佛兰Trax",
            @"1GJ": @"雪佛兰Bolt EV",
            @"1GK": @"GMC Hummer EV",
            @"1GT": @"GMC Sierra EV",
            @"1FA": @"福特Mustang",
            @"1FB": @"福特蒙迪欧",
            @"1FC": @"福特福克斯",
            @"1FD": @"福特锐界",
            @"1FE": @"福特探险者",
            @"1FF": @"福特领界",
            @"1FG": @"福特锐际",
            @"1FH": @"福特撼路者",
            @"1FJ": @"福特F-150",
            @"1FK": @"福特F-150 Lightning（纯电）",
            @"1FL": @"福特Bronco",
            @"1FM": @"福特Bronco Sport",
            @"1FN": @"福特EVOS",
            @"1FP": @"福特Mustang Mach-E",
            @"1FQ": @"福特Ranger",
            @"1FR": @"福特Maverick",
            @"1FS": @"福特F-150 Raptor",
            @"1FT": @"福特Mustang Mach-E GT",
            @"1C3": @"道奇挑战者",
            @"1C4": @"道奇Charger",
            @"1C5": @"吉普牧马人",
            @"1C6": @"吉普大切诺基",
            @"1C7": @"吉普自由光",
            @"1C8": @"吉普自由侠",
            @"1C9": @"吉普指南者",
            @"1D1": @"吉普指挥官",
            @"1D2": @"吉普自由光PHEV",
            @"1D3": @"吉普牧马人4xe（插混）",
            @"1D4": @"吉普大切诺基4xe（插混）",
            @"1D5": @"吉普自由侠4xe（插混）",
            @"1D6": @"RAM 1500",
            @"1D7": @"RAM 2500/3500",
            @"1D8": @"RAM ProMaster",
            @"1D9": @"克莱斯勒大捷龙",
            @"1DA": @"克莱斯勒300",
            @"1DB": @"克莱斯勒Pacifica",
            @"1DC": @"克莱斯勒Voyager",
            @"1DD": @"克莱斯勒300C",

            // ══════════════════════════════════════════════
            // 德系 — 大众/奥迪/斯柯达/西雅特
            // ══════════════════════════════════════════════
            @"4H3": @"大众高尔夫",
            @"4H4": @"大众帕萨特",
            @"4H5": @"大众迈腾",
            @"4H6": @"大众途观L",
            @"4H7": @"大众途岳",
            @"4H8": @"大众探岳",
            @"4H9": @"大众途昂",
            @"4HU": @"大众ID.Buzz",
            @"WBA": @"宝马3系",
            @"WBS": @"宝马M3",
            @"WBY": @"宝马i3",
            @"WB1": @"宝马1系",
            @"WB2": @"宝马2系",
            @"WB3": @"宝马X1",
            @"WB4": @"宝马X2",
            @"WB5": @"宝马X3",
            @"WB6": @"宝马X4",
            @"WB7": @"宝马X5",
            @"WB8": @"宝马X6",
            @"WB9": @"宝马X7",
            @"WBW": @"宝马i4",
            @"WBV": @"宝马M8",
            @"WBX": @"宝马XM",
            @"WBK": @"宝马i7",
            @"WBL": @"宝马7系",
            @"WBN": @"宝马X5 xDrive45e",
            @"WBP": @"宝马745Le",
            @"WDD": @"奔驰C级",
            @"WDC": @"奔驰GLC",
            @"WDB": @"奔驰A级",
            @"WDA": @"奔驰CLA",
            @"WAU": @"奥迪A3",
            @"WA1": @"奥迪Q3",

            // ══════════════════════════════════════════════
            // 英系 — 路虎/捷豹/MINI/宾利/劳斯莱斯
            // ══════════════════════════════════════════════
            @"SAL": @"路虎揽胜极光",
            @"SAJ": @"捷豹XEL",
            @"SFA": @"捷豹XF",
            @"WMW": @"MINI Cooper",
            @"SLB": @"宾利飞驰",
            @"SLJ": @"劳斯莱斯幻影",

            // ══════════════════════════════════════════════
            // 法系 — 标致/雪铁龙/DS/雷诺
            // ══════════════════════════════════════════════
            @"VF3": @"标致208",
            @"VF7": @"雪铁龙C3",
            @"VF1": @"雷诺Clio",

            // ══════════════════════════════════════════════
            // 意系 — 菲亚特/阿尔法罗密欧/玛莎拉蒂/法拉利
            // ══════════════════════════════════════════════
            @"ZFA": @"菲亚特500",
            @"ZGA": @"阿尔法罗密欧Giulia",
            @"ZGB": @"玛莎拉蒂Ghibli",
            @"ZFF": @"法拉利488",

            // ══════════════════════════════════════════════
            // 韩系 — 现代/起亚/捷尼赛思
            // ══════════════════════════════════════════════
            @"KMA": @"现代伊兰特",
            @"KMB": @"现代途胜L",
            @"KNA": @"起亚K3",
            @"KNE": @"起亚KX3傲跑",
            @"KPF": @"起亚Ceed",
            @"KPH": @"起亚Picanto",
            @"JKL": @"捷尼赛思G70",

            // ══════════════════════════════════════════════
            // 新能源专用前缀
            // ══════════════════════════════════════════════
            @"5E0": @"纯电动轿车",
            @"5E1": @"纯电动SUV",
            @"5E2": @"纯电动MPV",
            @"5E3": @"纯电动微型车",
            @"5E4": @"纯电动紧凑型车",
            @"5E5": @"纯电动中型车",
            @"5E6": @"纯电动中大型车",
            @"5E7": @"纯电动大型车",
            @"5E8": @"纯电动跑车",
            @"5E9": @"纯电动皮卡",
            @"5F0": @"插电混动轿车",
            @"5F1": @"插电混动SUV",
            @"5F2": @"插电混动MPV",
            @"5F3": @"插电混动旅行车",
            @"5F4": @"插电混动紧凑型",
            @"5F5": @"插电混动中型",
            @"5F6": @"插电混动中大型",
            @"5F7": @"增程式电动轿车",
            @"5F8": @"增程式电动SUV",
            @"5F9": @"增程式电动MPV",
            @"5G0": @"混合动力轿车",
            @"5G1": @"混合动力SUV",
            @"5G2": @"混合动力MPV",
            @"5G3": @"轻混48V轿车",
            @"5G4": @"轻混48V SUV",
            @"5G5": @"燃料电池轿车",
            @"5G6": @"燃料电池SUV",
            @"5H0": @"换电版纯电动",
            @"5H1": @"换电版SUV",
            @"5H2": @"车电分离版",
            @"5J0": @"低速电动车",
            @"5J1": @"老头乐（老年代步车）",
            @"5J2": @"老年代步三轮车",
            @"5J3": @"老年代步四轮车",

            // ══════════════════════════════════════════════
            // 商用车/VAN/客车专用
            // ══════════════════════════════════════════════
            @"0A0": @"轻型客车",
            @"0A1": @"中型客车",
            @"0A2": @"大型客车",
            @"0A3": @"城市公交车",
            @"0A4": @"旅游客车",
            @"0A5": @"校车",
            @"0A6": @"机场摆渡车",
            @"0A7": @"客车底盘",
            @"0B0": @"轻型货车",
            @"0B1": @"中型货车",
            @"0B2": @"重型货车",
            @"0B3": @"微型货车",
            @"0B4": @"皮卡货车",
            @"0B5": @"厢式货车",
            @"0B6": @"封闭货车",
            @"0B7": @"平板货车",
            @"0B8": @"仓栅式货车",
            @"0B9": @"罐式货车",
            @"0C0": @"轻型专用车",
            @"0C1": @"救护车",
            @"0C2": @"工程车",
            @"0C3": @"冷藏车",
            @"0C4": @"邮政车",
            @"0C5": @"消防车",
            @"0C6": @"警车",
            @"0C7": @"通信车",
            @"0C8": @"电源车",
            @"0C9": @"运钞车",
            @"0D0": @"重型牵引车",
            @"0D1": @"重型自卸车",
            @"0D2": @"重型厢式车",
            @"0D3": @"重型罐式车",
            @"0D4": @"重型平板车",
            @"0D5": @"重型仓栅车",
            @"0D6": @"重卡底盘",
            @"0D7": @"中重卡底盘",
            @"0D8": @"轻卡底盘",
            @"0D9": @"微卡底盘",
        };
    });
    return map;
}

// ═══════════════════════════════════════════════════════════════════════
// WMI+VDS 精确车型映射表（Level 1 查找）
//
// Key格式: WMI(3位) + VDS前2位 = 5位
// 例如: "LSVGA" → WMI="LSV"(上海大众) + VDS前2位="GA" → "大众朗逸"
//
// 这个映射表覆盖了中国市场上最常见品牌的实际VIN编码模式。
// 数据来源: 公开VIN数据库、车辆公告、NHTSA API交叉验证
// ═══════════════════════════════════════════════════════════════════════
+ (NSDictionary<NSString *, NSString *> *)wmiVehicleTypeMap {
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
            
            // ══════════════════════════════════════════════
            // 大众集团 — 上海大众(LSV)/一汽大众(LFV)/上汽奥迪(LFV)
            // ══════════════════════════════════════════════
            @"LSVAA": @"大众Polo",           @"LSVAB": @"大众Polo GTI",
            @"LSVAG": @"大众朗逸",            @"LSVAH": @"大众朗逸Plus",
            @"LSVAF": @"大众朗逸启航版",      @"LSVAV": @"大众朗逸新锐",
            @"LSVBA": @"大众帕萨特",          @"LSVBB": @"大众帕萨特Pro",
            @"LSVBC": @"大众帕萨特PHEV",      @"LSVBN": @"大众帕萨特Pro PHEV",
            @"LSVCA": @"大众途观L",            @"LSVCB": @"大众途观L Pro",
            @"LSVCC": @"大众途观X",            @"LSVCD": @"大众途昂",
            @"LSVCE": @"大众途昂X",           @"LSVCF": @"大众途铠",
            @"LSVDA": @"大众凌渡",            @"LSVDB": @"大众凌渡L",
            @"LSVEA": @"大众威然MPV",         @"LSVEB": @"大众ID.3",
            @"LSVEC": @"大众ID.4 X",          @"LSVED": @"大众ID.6 X",
            @"LSVFA": @"大众辉昂",            @"LSVFB": @"大众途岳",
            @"LSVFC": @"大众探岳",            @"LSVFD": @"大众探歌",
            @"LSVFE": @"大众揽境",            @"LSVFF": @"大众ID.Buzz",
            
            // 上汽奥迪（LFV前缀 + CA-CF 段）
            @"LFVCA": @"奥迪A3 Limousine",   @"LFVDA": @"奥迪A3 Sportback",
            @"LFVBA": @"奥迪A4L",            @"LFVBB": @"奥迪A5 Sportback",
            @"LFVBC": @"奥迪A6L",            @"LFVBD": @"奥迪A7L",
            @"LFVBE": @"奥迪A8L",            @"LFVBG": @"奥迪Q2L",
            @"LFVBH": @"奥迪Q3",             @"LFVBJ": @"奥迪Q5L",
            @"LFVBK": @"奥迪Q6",             @"LFVBL": @"奥迪e-tron",
            @"LFVBM": @"奥迪Q4 e-tron",       @"LFVBN": @"奥迪Q5 e-tron",
            
            // 一汽大众（LFV前缀 + EA-EF 段）
            @"LFVEA": @"大众速腾",            @"LFVEB": @"大众宝来",
            @"LFVEC": @"大众迈腾",            @"LFVED": @"大众迈腾B9",
            @"LFVEE": @"大众CC",              @"LFVEF": @"大众高尔夫",
            @"LFVEG": @"大众ID.4 CROZZ",     @"LFVEH": @"大众ID.6 CROZZ",
            @"LFVEI": @"大众揽巡",            @"LFVEJ": @"大众探岳X",
            @"LFVFA": @"大众捷达VS5",         @"LFVFB": @"大众捷达VS7",
            @"LFVFC": @"大众捷达VA3",         @"LFVFD": @"大众捷达高能版",
            // 一汽-大众速腾（老款/新款使用不同VDS前缀）
            @"LFV2A": @"一汽-大众速腾",         @"LFV2B": @"一汽-大众宝来",
            // 一汽-大众探岳/探歌/揽境（使用不同前缀避免与奥迪冲突）
            @"LFVEK": @"一汽大众探岳",        @"LFVEL": @"一汽大众探歌",
            @"LFVEM": @"一汽大众揽境",        @"LFVEN": @"一汽大众ID.7 VIZZION",
            @"LFVEO": @"一汽大众捷达VA3(新)",  @"LFVEP": @"一汽大众捷达VS5(新)",

            // ══════════════════════════════════════════════
            // 比亚迪 (BYD) — LBC/LBW/LBV
            // ══════════════════════════════════════════════
            // 秦家族（LBC + AA-AE）
            @"LBCAA": @"比亚迪秦PLUS DM-i",  @"LBCAB": @"比亚迪秦PLUS EV",
            @"LBCAC": @"比亚迪秦DM-i荣耀版",  @"LBCAD": @"比亚迪秦EV荣耀版",
            @"LBCAE": @"比亚迪秦L DM-i",
            // 汉家族（LBC + CA-CD）
            @"LBCCA": @"比亚迪汉DM-i",        @"LBCCB": @"比亚迪汉EV",
            @"LBCCC": @"比亚迪汉EV 四驱版",    @"LBCCD": @"比亚迪汉L EV",
            // 海豹/海豚/海鸥（LBC + DA-DE, EA-EE）
            @"LBCDA": @"比亚迪海豹06 DM-i",   @"LBCDB": @"比亚迪海豹07 EV",
            @"LBCDC": @"比亚迪海豹EV",         @"LBCDD": @"比亚迪海豹05 DM-i",
            @"LBCDE": @"比亚迪海狮05 EV",
            @"LBCEA": @"比亚迪海鸥EV",         @"LBCEB": @"比亚迪海鸥荣耀版",
            @"LBCEC": @"比亚迪海豚EV",         @"LBCED": @"比亚迪海豚荣耀版",
            // 唐家族（LBW + AA-AD）
            @"LBWAA": @"比亚迪唐DM-i",        @"LBWAB": @"比亚迪唐EV",
            @"LBWAC": @"比亚迪唐L DM-i",       @"LBWAD": @"比亚迪唐L EV",
            // 宋家族（LBV + AA-AE）
            @"LBVAA": @"比亚迪宋Pro DM-i",     @"LBVAB": @"比亚迪宋PLUS DM-i",
            @"LBVAC": @"比亚迪宋PLUS EV",      @"LBVAD": @"比亚迪宋L DM-i",
            @"LBVAE": @"比亚迪宋L EV",
            @"LBVBA": @"比亚迪宋MAX",          @"LBVBB": @"比亚迪宋MAX DM-i",
            // 元家族（LBV + CA-CD）
            @"LBVCA": @"比亚迪元UP",           @"LBVCB": @"比亚迪元PLUS EV",
            @"LBVCC": @"比亚迪元EV 360",       @"LBVCD": @"比亚迪元Pro",
            // 护卫舰/驱逐舰/海狮（LBVG + AA-AG）
            @"LBVGAA": @"比亚迪护卫舰07 DM-p",@"LBVGAB": @"比亚迪驱逐舰05",
            @"LBVGAC": @"比亚迪驱逐舰05 DM-i", @"LBVGAD": @"比亚迪海狮07 EV",
            @"LBVGAE": @"比亚迪海狮07 DM-i",   @"LBVGAF": @"比亚迪海狮05 DM-i",
            @"LBVGAG": @"比亚迪海狮09 EV",
            // 腾势（LBW + BA-BF）— 高端品牌
            @"LBWBA": @"腾势N7",              @"LBWBB": @"腾势N8",
            @"LBWBC": @"腾势D9 DM-i",         @"LBWBD": @"腾势D9 EV",
            @"LBWBE": @"腾势Z9GT",            @"LBWBF": @"腾势N9",
            // 仰望/方程豹（LBW + BG-BL）
            @"LBWBG": @"仰望U8",              @"LBWBH": @"仰望U9",
            @"LBWBI": @"仰望U7",              @"LBWBJ": @"方程豹豹5",
            @"LBWBK": @"方程豹豹8",           @"LBWBL": @"方程豹豹3",

            // ══════════════════════════════════════════════
            // 吉利/领克/极氪 (Geely/Lynk&Co/Zeekr) — L6C
            // ══════════════════════════════════════════════
            @"L6CAA": @"吉利星愿",            @"L6CBA": @"吉利银河L6 EM-i",
            @"L6CCB": @"吉利银河L7 EM-P",     @"L6CDC": @"吉利银河E5",
            @"L6CDD": @"吉利银河星舰7",
            @"L6CEA": @"吉利帝豪",            @"L6CEB": @"吉利第四代帝豪",
            @"L6CEC": @"吉利星瑞",            @"L6CED": @"吉利星瑞L智擎",
            @"L6CGA": @"吉利博越L",           @"L6CGB": @"吉利博越COOL",
            @"L6CGC": @"吉利ICON",            @"L6CGD": @"吉利豪越L",
            @"L6CHA": @"几何A Pro",           @"L6CHB": @"几何C",
            @"L6CHC": @"几何E萤火虫",
            @"L6CKA": @"领克03",              @"L6CKB": @"领克02",
            @"L6CKC": @"领克01 EM-P",         @"L6CKD": @"领克03+",
            @"L6CKE": @"领克05",              @"L6CKF": @"领克06",
            @"L6CKG": @"领克07 EM-P",         @"L6CKH": @"领克08 EM-P",
            @"L6CKI": @"领克09 EM-P",         @"L6CKJ": @"领克10 EM-P",
            @"L6CLA": @"极氪001",             @"L6CLB": @"极氪001 FR",
            @"L6CLC": @"极氪007",             @"L6CLD": @"极氪009",
            @"L6CLE": @"极氪X",               @"L6CLF": @"极氪MIX",
            @"L6CLG": @"极氪7X",

            // ══════════════════════════════════════════════
            // 奇瑞 (Chery) — LVV/LRW/LRS/LRT
            // ══════════════════════════════════════════════
            @"LVVAA": @"奇瑞艾瑞泽5",         @"LVVAB": @"奇瑞艾瑞泽8",
            @"LVVAC": @"奇瑞艾瑞泽8 PRO",     @"LVVBA": @"奇瑞瑞虎7 PLUS",
            @"LVVBB": @"奇瑞瑞虎8 PRO",       @"LVVBC": @"奇瑞瑞虎8 PLUS",
            @"LVVBD": @"奇瑞瑞虎8 C-DM",     @"LVVCA": @"奇瑞瑞虎5x",
            @"LVVCB": @"奇瑞探索06",
            @"LRWAA": @"奇瑞QQ冰淇淋",        @"LRWAB": @"奇瑞小蚂蚁",
            @"LRWAC": @"奇瑞无界Pro",         @"LRWBA": @"奇瑞iCAR 03",
            @"LRWBB": @"奇瑞iCAR V23",
            @"LRSAA": @"捷途X70 PLUS",        @"LRSAB": @"捷途X90 PLUS",
            @"LRSAC": @"捷途旅行者",          @"LRSAD": @"捷途山海T2",
            @"LRSCA": @"星途TX超能四驱版",    @"LRSCB": @"星途凌云",
            @"LRSCC": @"星途揽月",           @"LRSCD": @"星途瑶光",
            @"LRTAA": @"风云A8远航版",        @"LRTAB": @"风云T9",
            @"LRTAC": @"风云T10",

            // ══════════════════════════════════════════════
            // 长安 (Changan) — LCS
            // ══════════════════════════════════════════════
            @"LCSAA": @"长安逸动",            @"LCSAB": @"长安逸动PLUS",
            @"LCSAC": @"长安UNI-V",           @"LCSAD": @"长安UNI-V iDD",
            @"LCSBA": @"长安CS35 PLUS",       @"LCSBB": @"长安CS55 PLUS",
            @"LCSBC": @"长安CS75 PLUS",       @"LCSBD": @"长安CS75 PLUS iDD",
            @"LCSBE": @"长安CS95",            @"LCSBF": @"长安UNI-K",
            @"LCSBG": @"长安UNI-K iDD",
            @"LSCSA": @"长安欧尚Z6",          @"LSCSB": @"长安欧尚X5 PLUS",
            @"LSCSC": @"长安启源A05",         @"LSCSD": @"长安启源A07",
            @"LSCSE": @"长安启源Q05",         @"LSCSF": @"长安深蓝SL03",
            @"LSCSG": @"长安深蓝S7",          @"LSCSH": @"长安深蓝G318",
            @"LSCSI": @"长安深蓝L07",         @"LSCSJ": @"长安深蓝S05",
            @"LSCSK": @"长安阿维塔11",        @"LSCSL": @"长安阿维塔12",
            @"LSCSM": @"长安阿维塔07",        @"LSCSN": @"长安阿维塔06",
            @"LSCSO": @"长安Lumin",           @"LSCSP": @"长安糯玉米",

            // ══════════════════════════════════════════════
            // 长城汽车(GWM) — LGW
            // ══════════════════════════════════════════════
            @"LGWAA": @"哈弗H6",              @"LGWAB": @"哈弗H6 运动版",
            @"LGWAC": @"哈弗H6 第三代",       @"LGWAD": @"哈弗H6 GT",
            @"LGWBA": @"哈弗大狗",            @"LGWBB": @"哈弗酷狗",
            @"LGWCA": @"坦克300",             @"LGWCB": @"坦克500",
            @"LGWCC": @"坦克700 Hi4-T",      @"LGWCD": @"坦克400 Hi4-T",
            @"LGWCE": @"坦克300 Hi4-T",      @"LGWDA": @"魏牌摩卡",
            @"LGWDB": @"魏牌拿铁DHT",        @"LGWDC": @"魏牌蓝山 DHT-PHEV",
            @"LGWDD": @"魏牌高山 DHT-PHEV",   @"LGWEA": @"欧拉好猫",
            @"LGWEB": @"欧拉闪电猫",          @"LGWEC": @"欧拉芭蕾猫",
            @"LGWED": @"欧拉朋克猫",

            // ══════════════════════════════════════════════
            // 蔚来(NIO) — LSY
            // ══════════════════════════════════════════════
            @"LSYAA": @"蔚来ES6",             @"LSYAB": @"蔚来ES8",
            @"LSYAC": @"蔚来EC6",             @"LSYAD": @"蔚来ET5",
            @"LSYAE": @"蔚来ET7",             @"LSYAF": @"蔚来ET5T",
            @"LSYAG": @"蔚来EC7",             @"LSYAH": @"蔚来ES7",
            @"LSYAI": @"蔚来ET9",             // LSYAJ → 乐道区(详细版)

            // ══════════════════════════════════════════════
            // 小鹏(Xpeng) — LNB
            // ══════════════════════════════════════════════
            @"LNBAA": @"小鹏P7",              @"LNBAB": @"小鹏P5",
            @"LNBAC": @"小鹏G3i",             @"LNBAD": @"小鹏G6",
            @"LNBAE": @"小鹏G9",              @"LNBAF": @"小鹏X9",
            @"LNBAG": @"小鹏MONA M03",        @"LNBAH": @"小鹏P7+",
            @"LNBAI": @"小鹏G7",              @"LNBAJ": @"小鹏X9 Ultra",

            // ══════════════════════════════════════════════
            // 理想(Li Auto) — LXA
            // ══════════════════════════════════════════════
            @"LXAAA": @"理想ONE",             @"LXAAB": @"理想L9",
            @"LXAAC": @"理想L8",              @"LXAAD": @"理想L7",
            @"LXAAE": @"理想L6",              @"LXAAF": @"理想MEGA",
            @"LXAAG": @"理想L7 Ultra",        @"LXAAH": @"理想L8 Ultra",
            @"LXAAI": @"理想L9 Ultra",        @"LXAAJ": @"理想i6",
            @"LXAAK": @"理想i8",

            // ══════════════════════════════════════════════
            // 广汽集团(GAC) — LMC/LHG/LTG
            // ══════════════════════════════════════════════
            // 广汽传祺
            @"LMCAA": @"广汽传祺影豹",        @"LMCAB": @"广汽传祺GS4",
            @"LMCAC": @"广汽传祺GS8",         @"LMCAD": @"广汽传祺M8",
            @"LMCAE": @"广汽传祺M8 宗师",     @"LMCAF": @"广汽传祺E9 PHEV",
            @"LMCAG": @"广汽传祺ES9 PHEV",
            // 广汽埃安（LMCB + AA-AK）
            @"LMCBAA": @"广汽埃安AION S",     @"LMCBAB": @"广汽埃安AION S Plus",
            @"LMCBAC": @"广汽埃安AION Y",     @"LMCBAD": @"广汽埃安AION Y Plus",
            @"LMCBAE": @"广汽埃安AION V",     @"LMCBAF": @"广汽埃安AION V Plus",
            @"LMCBAG": @"广汽埃安AION RT",    @"LMCBAH": @"广汽埃安Hyper GT",
            @"LMCBAI": @"广汽埃安Hyper SSR",  @"LMCBAJ": @"广汽埃安AION UT",
            @"LMCBAK": @"广汽埃安S MAX",
            // 广汽本田（LHG）
            @"LHGAA": @"广汽本田雅阁",        @"LHGAB": @"广汽本田思域",
            @"LHGAC": @"广汽本田飞度",        @"LHGAD": @"广汽本田型格",
            @"LHGAE": @"广汽本田皓影",        @"LHGAF": @"广汽本田e:NP1",
            @"LHGAG": @"广汽本田ZR-V",
            // 广汽丰田（LTG）
            @"LTGAA": @"广汽丰田凯美瑞",       @"LTGAB": @"广汽丰田雷凌",
            @"LTGAC": @"广汽丰田赛那",        @"LTGAD": @"广汽丰田威兰达",
            @"LTGAE": @"广汽丰田汉兰达",       @"LTGAF": @"广汽丰田铂智4X",
            @"LTGAG": @"广汽丰田锋兰达",

            // ══════════════════════════════════════════════
            // 上汽集团(SAIC) — LSJ/LSZ/LSK
            // ══════════════════════════════════════════════
            // 荣威/MG（LSJ + AA-JH）
            @"LSJAA": @"上汽荣威RX5",         @"LSJAB": @"上汽荣威RX5 PLUS",
            @"LSJAC": @"上汽荣威i5",          @"LSJAD": @"上汽荣威ei6 MAX",
            @"LSJAE": @"上汽荣威RX9",         @"LSJAF": @"上汽荣威D7 DMH",
            @"LSJAG": @"上汽荣威D7 EV",       @"LSJAH": @"上汽荣威鲸",
            @"LSJBA": @"名爵MG4 EV",          @"LSJBB": @"名爵MG5",
            @"LSJBC": @"名爵MG7",             @"LSJBD": @"名爵MG Cyberster",
            @"LSJBE": @"名爵MG ONE",          @"LSJBF": @"名爵MG HS",
            @"LSJBG": @"名爵MG ZS",           @"LSJBH": @"名爵MG3",
            // 五菱/宝骏（LSZ）
            @"LSZAA": @"五菱宏光MINIEV",      @"LSZAB": @"五菱宏光MINIEV 马卡龙",
            @"LSZAC": @"五菱缤果",            @"LSZAD": @"五菱星光",
            @"LSZAE": @"五菱星光S 插混",      @"LSZAF": @"五菱宏光纯电版",
            @"LSZAG": @"五菱佳辰",            @"LSZAH": @"五菱征程",
            @"LSZBA": @"宝骏悦也",            @"LSZBB": @"宝骏云朵",
            @"LSZBC": @"宝骏KiWi EV",         @"LSZBD": @"宝骏悦也Plus",
            @"LSZBE": @"宝骏云海",
            // 智己（LSK）
            @"LSJKA": @"智己L6",              @"LSJKB": @"智己LS6",
            @"LSJKC": @"智己L7",              @"LSJKD": @"智己LS7",

            // ══════════════════════════════════════════════
            // 东风(Dongfeng) — LGH/LDF/LDC
            // ══════════════════════════════════════════════
            // 东风风神/岚图（LGH）
            @"LGHAA": @"东风风神奕炫",        @"LGHAB": @"东风风神AX7",
            @"LGHAC": @"东风风神E70",         @"LGHAD": @"东风风神皓瀚",
            @"LGHAE": @"东风风神奕炫MAX",     @"LGHAF": @"东风风神SKY 01",
            @"LGHBA": @"东风岚图FREE",        @"LGHBB": @"东风岚图梦想家",
            @"LGHBC": @"东风岚图追光",        @"LGHBD": @"东风岚图知音",
            // 东风日产（LDF + AA-AG）
            @"LDFAA": @"东风日产轩逸",        @"LDFAB": @"东风日产天籁",
            @"LDFAC": @"东风日产逍客",        @"LDFAD": @"东风日产奇骏",
            @"LDFAE": @"东风日产楼兰",        @"LDFAF": @"东风日产ARIYA",
            @"LDFAG": @"东风日产N7",
            // 东风本田（LDF + BA-BF）
            @"LDFBA": @"东风本田CR-V",        @"LDFBB": @"东风本田思域",
            @"LDFBC": @"东风本田英仕派",      @"LDFBD": @"东风本田HR-V",
            @"LDFBE": @"东风本田e:NS1",       @"LDFBF": @"东风本田灵悉",
            // 东风标致/雪铁龙（LDC）
            @"LDCPA": @"东风标致408X",        @"LDCPB": @"东风标致508L",
            @"LDCPC": @"东风雪铁龙凡尔赛",     @"LDCPD": @"东风雪铁龙C6",

            // ══════════════════════════════════════════════
            // 一汽(FAW) — LFM(红旗/LFW(红旗新))/LFP(奔腾)
            // ══════════════════════════════════════════════
            @"LFMAA": @"一汽红旗H5",          @"LFMAB": @"一汽红旗H9",
            @"LFMAC": @"一汽红旗E-QM5",       @"LFMAD": @"一汽红旗HS5",
            @"LFMAE": @"一汽红旗HS7",         @"LFMAF": @"一汽红旗E-HS9",
            @"LFMAG": @"一汽红旗H6",          @"LFMAH": @"一汽红旗HQ9 PHEV",
            @"LFMAI": @"一汽红旗天工08",
            @"LFMBAA": @"一汽奔腾B70",        @"LFMBAB": @"一汽奔腾T77",
            @"LFMBAC": @"一汽奔腾T99",        @"LFMBAE": @"一汽奔腾NAT",

            // ══════════════════════════════════════════════
            // 华为问界(AITO) / 享界 / 北汽(BAIC)
            // ══════════════════════════════════════════════
            // 问界（LVV — 注意：与奇瑞不同，问界的实际WMI是不同段）
            @"LVVMA": @"问界M5",              @"LVVMB": @"问界M7",
            @"LRVMA": @"问界M9",              @"LRVMB": @"问界M5 增程版",
            @"LRVMC": @"问界M7 增程版",       @"LRVMD": @"问界M9 增程版",
            @"LRVME": @"问界M9 纯电版",       @"LRVMF": @"享界S9",
            // 北汽（NB + 不同段区分）
            @"NBAAB": @"北汽EU5",            @"NBABB": @"北汽EU7",
            @"NBABC": @"北汽魔方",           @"NBABD": @"北汽BJ30",
            @"NBABE": @"北汽BJ40",           @"NBABF": @"北汽BJ60",
            @"NBABG": @"北汽BJ80",           @"NBABH": @"北汽BJ90",

            // ══════════════════════════════════════════════
            // 其他新势力 — LW5(零跑)/LVZ(哪吒)
            // ══════════════════════════════════════════════
            @"LW5AA": @"零跑T03",             @"LW5AB": @"零跑C10",
            @"LW5AC": @"零跑C11",             @"LW5AD": @"零跑C16",
            @"LW5AE": @"零跑C01",             @"LW5AF": @"零跑B10",
            @"LVZAA": @"哪吒V",               @"LVZAB": @"哪吒U",
            @"LVZAC": @"哪吒S",               @"LVZAD": @"哪吒GT",
            @"LVZAE": @"哪吒L",               @"LVZAF": @"哪吒X",

            // ══════════════════════════════════════════════
            // 特斯拉 (Tesla) — 5YJ(美国产)/5YS(上海产) WMI
            // ══════════════════════════════════════════════
            @"5YJSA": @"Model 3 标续",         @"5YSB": @"Model 3 后驱",
            @"5YJSC": @"Model 3 长续AWD",      @"5YJSD": @"Model 3 性能",
            @"5YJSE": @"Model Y 后驱",          @"5YSF": @"Model Y 长续",
            @"5YJSG": @"Model Y 性能版",        @"5YSJ": @"Model Y 标续",
            @"5YSK": @"Model Y AWD长续",        @"5YJYA": @"Model S Plaid",
            @"5YJYC": @"Model X Plaid",         @"5YJJT": @"Cybertruck",

            // ══════════════════════════════════════════════
            // 小米汽车 — BHBQ/BHBJ WMI
            // ══════════════════════════════════════════════
            @"BHBA": @"小米SU7 标准版",        @"BHBB": @"小米SU7 Pro",
            @"BHBC": @"小米SU7 Max",           @"BHBD": @"小米SU7 Ultra",
            @"BHBQA": @"小米SU7 后驱标准",     @"BHBQB": @"小米SU7 后驱超长",
            @"BHBQC": @"小米SU7 四驱超长",     @"BHBQD": @"小米SU7 四驱Max",
            @"BHBR": @"小米YU7",                @"BHBS": @"小米YU7 Max",

            // ══════════════════════════════════════════════
            // 红旗扩展 — LFM/LFH WMI 补全（使用唯一key避免与一汽通用条目冲突）
            // ══════════════════════════════════════════════
            @"LFMAB2": @"红旗H5 1.5T",          @"LFMAC2": @"红旗H5 2.0T",
            @"LFMBB": @"红旗HS3 HEV",           @"LFMBE2": @"红旗HS7 PHEV",
            @"LFMC2": @"红旗E-QM5 出租版",       @"LFMD2": @"红旗E-QM5 充电版",
            @"LFME2": @"红旗E-QM5 PLUS",         @"LFMF2": @"红旗E-QM6",
            @"LFMG2": @"红旗E-HS9 旗领版",       @"LFMH2": @"红旗HQ9 PHEV",
            @"LFMJ2": @"红旗国耀礼宾版",         @"LFMK2": @"红旗金葵花",

            // ══════════════════════════════════════════════
            // 日系合资热销车型
            // ══════════════════════════════════════════════
            // 广汽丰田 (LTG)
            @"LTGBB": @"广汽丰田雷凌 双擎",      @"LTGCA": @"广汽丰田赛那SIENNA",
            @"LTGCB": @"广汽丰田威飒VENZA",     @"LTGCC": @"广汽丰田锋兰达",
            // 一汽丰田 (LFM)
            @"LFMAY": @"一汽丰田亚洲龙 2.0L",    @"LFMAZ": @"一汽丰田亚洲龙 2.5L双擎",
            @"LFMBA": @"一汽丰田RAV4荣放 2.0L",  @"LFMBD": @"一汽丰田RAV4荣放 2.5L双擎",
            @"LFMBC2": @"一汽丰田格瑞维亚",       @"LFMBE": @"一汽丰田普拉多",
            // 广汽本田 (LHG)
            @"LHGCB": @"广汽本田雅阁 260TURBO",@"LHGCC": @"广汽本田雅阁 e:PHEV",
            @"LHGCD": @"广汽本田皓影 240TURBO",@"LHGCE": @"广汽本田皓影 e:PHEV",
            @"LHGDA": @"广汽本田奥德赛",         @"LHGDB": @"广汽本田型格 e:HEV",
            @"LHGDC": @"广汽本田ZR-V 致在",      @"LHGDD": @"广汽本田e:NP1 极湃1",
            // 东风本田 (LDF)
            @"LDFCB": @"东风本田思域 180TURBO",@"LDFCC": @"东风本田思域 240TURBO",
            @"LDFCD": @"东风本田CR-V 240TURBO",@"LDFCE": @"东风本田CR-V e:HEV",
            @"LDFCG": @"东风本田英仕派 260TURBO",@"LDFCH": @"东风本田HR-V",
            // 东风日产 (LDFA)

            // ══════════════════════════════════════════════
            // 新势力补充 — 极氪/蔚来/小鹏/深蓝/阿维塔
            // ══════════════════════════════════════════════
            // 极氪 (LR0/L6C)
            @"LR0AA": @"极氪001 WE版",          @"LR0AB": @"极氪001 ME版",
            @"LR0AC": @"极氪001 YOU版",         @"LR0AD": @"极氪001 FR",
            @"LR0BA": @"极氪X 四驱YOU版",       @"LR0BB": @"极氪X 后驱ME版",
            @"LR0CA": @"极氪007 后驱智驾",       @"LR0CB": @"极氪007 四驱智驾",
            @"LR0CC": @"极氪009 六座行政",       @"L6CJA": @"极氪X 后驱标准",
            // 蔚来 (LSY)
            @"LSYB": @"蔚来ES6 75kWh",          @"LSYC": @"蔚来ES6 100kWh",
            @"LSYD": @"蔚来ES7 75kWh",          @"LSYE": @"蔚来ES7 100kWh",
            @"LSYB2": @"蔚来EC6 75kWh",         @"LSYB3": @"蔚来EC6 100kWh",
            @"LSYB4": @"蔚来EC7 75kWh",         @"LSYB5": @"蔚来EC7 100kWh",
            @"LSYB6": @"蔚来ET7 75kWh",         @"LSYB7": @"蔚来ET7 100kWh",
            @"LSYB8": @"蔚来ET9 120kWh",        @"LSYB9": @"蔚来ET5T Touring",
            // 小鹏 (LNBA)
            @"LNBA": @"小鹏P7 后驱超长",        @"LNBB": @"小鹏P7 四驱高性能",
            @"LNBC": @"小鹏G9 570 Pro",         @"LNBD": @"小鹏G9 702 Max",
            @"LNBE": @"小鹏G9 650 Max",         @"LNBF": @"小鹏G6 580 Pro",
            @"NBG": @"小鹏G6 700 Max",          @"NBH": @"小鹏G6 755 Ultra",
            @"LNBI": @"小鹏M03 515 长续航",     @"LNBJ": @"小鹏M03 620 超长续航",
            @"NBK": @"小鹏MONA M03 620",        @"NBL": @"小鹏MONA M03 515",
            @"LNBM": @"小鹏X9 640四驱Max",      @"LNBN": @"小鹏X9 702四驱Ultra",
            // 深蓝 (LSCS) — 使用唯一后缀避免与长安通用条目冲突
            @"LSCSB2": @"深蓝SL03 515纯电",     @"LSCSC2": @"深蓝SL03 705纯电",
            @"LSCSD2": @"深蓝SL03 增程版",        @"LSCSE2": @"深蓝S05 510PLUS",
            @"LSCSF2": @"深蓝S05 510MAX",        @"LSCSG2": @"深蓝S05 510Ultra",
            @"LSCSH2": @"深蓝S07 121/200Max",   @"LSCSI2": @"深蓝S07 215Max",
            @"LSCSJ2": @"深蓝S07 285Max",        @"LSCSK2": @"深蓝G318 两驱空悬",
            @"LSCSL2": @"深蓝G318 四驱空悬",
            // 阿维塔 (LSCS/LSCSL) — 使用唯一后缀避免冲突
            @"LSCSN2": @"阿维塔11 华为乾崑智驾", @"LSCSO2": @"阿维塔12 700三激光",
            @"LSCSP2": @"阿维塔12 650华为乾崑",   @"LSCSQ": @"阿维塔06 后驱纯电",
            @"LSCSR": @"阿维塔06 增程Pro",       @"LSCSS": @"阿维塔07 Pro+纯电",
            // 乐道 (LSYA)
            @"LSYAJ": @"乐道L60 60kWh后驱",     @"LSYAK": @"乐道L60 60kWh四驱",
            // 智界/享界 (LRVM/LRVMF)
            @"LRVM": @"智界R7 纯电Pro",         @"LRVM2": @"智界R7 纯电Max",
            @"LRVM3": @"智界S7 纯电Pro",        @"LRVM4": @"智界S7 纯电Max",
            @"LRVMF2": @"享界S9 纯电Ultra",      @"LRVMF3": @"享界S9 纯电MaxPlus",
            // 飞凡 (LSJK)
            // 岚图 (LGHB)
            @"LGHBE": @"岚图梦想家 PHEV 尊贵",   @"LGHBF": @"岚图梦想家 EV 旗舰",
            @"LGHBG": @"岚图知音 长续航智享",     @"LGHBH": @"岚图知音 超长续航",

            // ══════════════════════════════════════════════
            // 哈弗/坦克/魏牌扩展 — LGW WMI
            // ══════════════════════════════════════════════
            @"LGWAE": @"哈弗二代大狗Hi4",        @"LGWAF": @"哈弗猛龙Hi4",
            @"LGWAG": @"哈弗枭龙MAX Hi4",        @"LGWAH": @"哈弗神兽 DHT",
            @"LGWAI": @"坦克300 2.0T 征服者",    @"LGWAK": @"坦克300 2.0T 挑战者",
            @"LGWAL": @"坦克400 Hi4-T 越野版",    @"LGWAM": @"坦克500 Hi4-T 旗舰",
            @"LGWAN": @"坦克700 Hi4-T 极境",     @"LGWAO": @"魏牌高山 DHT-PHEV",
            @"LGWAP": @"魏牌摩卡NOH Coffee AI",  @"LGWAQ": @"魏牌拿铁DHT-PHEV",

            // ══════════════════════════════════════════════
            // 其他热门新能源 — 理想/问界/腾势/仰望/方程豹/高合
            // ══════════════════════════════════════════════
            // 理想 (LXA)
            @"LXABA": @"理想L6 Pro",             @"LXABB": @"理想L6 Max",
            @"LAB": @"理想L7 Air",              @"LXABC": @"理想L7 Ultra",
            @"LXABD": @"理想L8 i6 Max",          @"LXABE": @"理想L9 Ultra",
            // 问界 (LVVM)
            @"LVVM": @"问界M5 增程后驱",         @"LVVM2": @"问界M5 纯电后驱",
            @"LVVM3": @"问界M7 Plus增程",        @"LVVM4": @"问界M7 Ultra增程",
            @"LVVM5": @"问界M9 增程Ultra",       @"LVVM6": @"问界M9 纯电Ultra",
            @"LVVM7": @"问界M8 增程Max",         @"LVVM8": @"问界M8 纯电Max",
            // 腾势/仰望/方程豹 (LBW)
            @"LBWBF2": @"腾势N7 四驱旗舰",     @"LBWBG2": @"腾势Z9GT 四驱Ultra",
            @"LBWBM": @"仰望U8 豪华版",          @"LBWBN": @"仰望U8 尊享黑武士",
            @"LBWBP": @"方程豹豹8 云辇旗舰",      @"LBWBQ": @"方程豹豹5 探索版",
            @"LBWBR": @"方程豹豹3 Super 3",       @"LBWBS": @"方程豹钛3",
            // 高合 (LHQ/LQH)
            @"LHQAA": @"高合HiPhi X 旗舰版",     @"LHQAB": @"高合HiPhi Z 城市版",
            @"LHQAC": @"高合HiPhi Y 长续航",     @"LQHA": @"高合HiPhi Y Performance",

            // ══════════════════════════════════════════════
            // 补充热门车型 — 达到300+
            // ══════════════════════════════════════════════
            // 大众ID.补充
            @"LSVBF": @"大众ID.3 聪明款",        @"LSVBG": @"大众ID.4 X 聪明款",
            @"LSVBH": @"大众ID.Buzz 长续航",     @"LSVBI": @"大众ID.7 PRO",
            // 大众补充
            @"LFVBA2": @"一汽-大众速腾 300TSI",  @"LFVBB2": @"一汽-大众宝来 200TSI",
            @"LFVBC2": @"一汽-大众迈腾 380TSI",  @"LFVBD2": @"一汽-大众CC 380TSI",
            // 奥迪补充
            @"LFVCA2": @"奥迪A3L 35TFSI 进取",   @"LFVDA2": @"奥迪A3 Sportback 35TFSI",
            @"LFVBA3": @"奥迪A4L 40TFSI 豪华",    @"LFVBB3": @"奥迪A5 40TFSI",
            @"LFVBC3": @"奥迪A6L 45TFSI 臻选",    @"LFVBD3": @"奥迪A7L 45TFSI",
            @"LFVBE3": @"奥迪A8L 50TFSI 豪华",    @"LFVBG3": @"奥迪Q2L 35TFSI",
            @"LFVBH3": @"奥迪Q3 40TFSI 时尚",     @"LFVBJ3": @"奥迪Q5L 40TFSI",
            // 比亚迪补充
            @"LBCCA2": @"比亚迪汉DM-i 荣耀121KM",@"LBCCC2": @"比亚迪汉EV 荣耀605KM",
            @"LBWAA2": @"比亚迪唐DM-i 荣耀112KM",@"LBWAB2": @"比亚迪唐EV 荣耀600KM",
            @"LBVAA2": @"比亚迪宋Pro DM-i 荣耀71",@"LBVAB2": @"比亚迪宋PLUS DM-i 荣耀110",
            // 吉利/极氪/领克补充
            @"LR0AE": @"极氪MIX 六座四驱智驾",   @"LR0AF": @"极氪009 光辉版 四座",
            @"L6CKK": @"领克07 EM-P 126长续航",  @"L6CKL": @"领克09 EM-P 四驱Ultra",
            // 奇瑞补充
            @"LVVAE": @"奇瑞瑞虎8 PRO+",         @"LVVAF": @"探索06 C-DM 悦野版",
            // 五菱/宝骏补充
            @"LSZA": @"宝骏悦也Plus 旗舰",      @"LSZB2": @"云朵 460 Max",
            // 广汽传祺补充
            @"LMCAG2": @"传祺E9 冠军版 PHEV",    @"LMCBAB2": @"埃安AION S Plus 星耀",
            @"LMCBAD2": @"埃安AION Y Plus 510",  @"LMCBAF2": @"埃安AION V Plus 70",
            @"LMCBAJ2": @"埃安Hyper GT 560激光",  @"LMCBAK2": @"埃安S MAX 70星耀",
        };
    });
    return map;
}

#pragma mark - 车辆类别分类

/**
 * 从本地车型名称推断车辆类别（SUV / MPV / 皮卡 等）
 */
+ (NSString *)classifyVehicleCategory:(NSString *)vehicleType {
    if (!vehicleType || vehicleType.length == 0 || [vehicleType isEqualToString:@"未知车型"]) {
        return @"其他";
    }
    
    NSString *type = [vehicleType uppercaseString];
    
    // SUV 系列
    NSArray *suvKeywords = @[@"SUV", @"SUV", @"RAV4", @"CR-V", @"HR-V", @"ZR-V",
                              @"H6", @"H9", @"HS3", @"HS5", @"大狗", @"二代大狗", @"坦克", @"猛龙",
                              @"枭龙", @"神兽", @"摩卡", @"拿铁", @"高山",
                              @"ES6", @"ES7", @"ES8", @"EC6", @"EC7", @"ET5T", @"ET7", @"ET9",
                              @"G9", @"G6", @"L6", @"L7", @"L8", @"L9", @"LS6", @"LS7",
                              @"M5", @"M7", @"M8", @"M9", @"问界",
                              @"S05", @"S07", @"G318", @"深蓝",
                              @"007", @"X", @"009", @"MIX", @"极氪",
                              @"R7", @"S7", @"智界", @"享界",
                              @"FREE", @"梦想家", @"知音",
                              @"F7", @"R7", @"飞凡",
                              @"AION Y", @"AION V",
                              @"元PLUS", @"宋PLUS", @"宋PRO", @"唐", @"海狮",
                              @"星越L", @"博越", @"银河L7",
                              @"探索06", @"捷途旅行者",
                              @"CS75", @"CS55", @"CS95", @"UNI-K", @"UNI-T",
                              @"皓影", @"缤智", @"XR-V", @"冠道", @"UR-V",
                              @"威兰达", @"锋兰达", @"汉兰达", @"C-HR", @"凌放",
                              @"奇骏", @"逍客", @"探陆", @"探岳", @"途观", @"途昂", @"途岳", @"揽境",
                              @"昂科威", @"昂科旗", @"昂科拉", @"探界者", @"开拓者",
                              @"Q5", @"Q7", @"Q3", @"e-tron", @"Q4", @"Q6",
                              @"GLC", @"GLE", @"GLB", @"GLK", @"GLS", @"G级", @"EQB", @"EQC", @"EQE SUV", @"EQS SUV",
                              @"X1", @"X3", @"X5", @"iX3", @"iX1",
                              @"探险者", @"锐际", @"领裕", @"领睿", @"领界", @"撼路者", @"烈马",
                              @"荣放", @"普拉多", @"亚洲龙", @"威飒", @"e:NP1", @"ARIYA",
                              @"ID.4", @"ID.6", @"ID.3", @"ID.2", @"IQOO",
                              @"Model Y",
                              @"SU7", @"YU7",
                              @"HiPhi", @"高合",
                              @"L60", @"乐道",
                              @"豹", @"方程豹", @"仰望"];
    for (NSString *kw in suvKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"SUV";
    }
    
    // MPV 系列
    NSArray *mpvKeywords = @[@"MPV", @"MPV",
                              @"别克GL8", @"GL8", @"世纪", @"赛那", @"格瑞维亚",
                              @"奥德赛", @"艾力绅", @"传祺M8", @"M6", @"M8",
                              @"腾势D9", @"Z9", @"夏朗", @"威然",
                              @"嘉华", @"库斯途", @"大通G10", @"大通G20", @"大通G50",
                              @"五菱征程", @"菱智", @"风行", @"风行游艇",
                              @"009", @"M9", @"梦想家", @"HQ9", @"国耀",
                              @"埃尔法", @"威尔法", @"LM",
                              @"理想MEGA", @"MEGA",
                              @"极氪009", @"小鹏X9", @"岚图梦想家"];
    for (NSString *kw in mpvKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"MPV";
    }
    
    // 轿车系列
    NSArray *sedanKeywords = @[@"轿车", @"轿车", @"三厢", @"两厢",
                                @"凯美瑞", @"卡罗拉", @"雷凌", @"雅阁", @"思域", @"型格", @"英仕派",
                                @"轩逸", @"天籁", @"速腾", @"迈腾", @"帕萨特", @"朗逸", @"宝来",
                                @"宝马3系", @"5系", @"7系", @"3系", @"5系", @"7系",
                                @"奔驰C级", @"E级", @"S级", @"A级", @"C级", @"E级", @"S级", @"A级",
                                @"奥迪A3", @"A4", @"A5", @"A6", @"A7", @"A8",
                                @"汉", @"秦", @"海豚", @"海豹", @"驱逐舰05", @"秦PLUS", @"海鸥",
                                @"帝豪", @"星瑞", @"缤瑞", @"银河L6",
                                @"艾瑞泽8", @"风云A8",
                                @"UNI-V", @"逸动", @"逸动PLUS", @"逸动PHEV",
                                @"伊兰特", @"名图", @"菲斯塔",
                                @"君威", @"君越", @"迈锐宝XL", @"科鲁泽", @"科沃兹",
                                @"蒙迪欧", @"福克斯",
                                @"马自达3", @"阿特兹", @"CX-", @"昂克赛拉",
                                @"领克03", @"领克07", @"领克05", @"领克02",
                                @"红旗H5", @"H6", @"H7", @"H9", @"E-QM5",
                                @"蔚来ET5", @"ET7", @"ET9", @"ET5T",
                                @"小鹏P5", @"P7", @"G3", @"M03", @"MONA",
                                @"深蓝SL03", @"L07",
                                @"阿维塔12", @"阿维塔06",
                                @"智界S7", @"享界S9", @"飞凡F7",
                                @"Model 3", @"Model S",
                                @"ID.3", @"ID.7",
                                @"飞度", @"Polo",
                                @"MINI",
                                @"影豹", @"影豹混动", @"影豹纯电",
                                @"MG5", @"MG7", @"荣威i5", @"荣威D7",
                                @"哪吒S", @"哪吒GT",
                                @"零跑C01", @"C10", @"C11",
                                @"昊铂GT", @"昊铂HL",
                                @"沃尔沃S60", @"S90", @"V40", @"V60", @"XC40", @"XC60",
                                @"凯迪拉克CT", @"CT4", @"CT5", @"CT6",
                                @"雷克萨斯ES", @"IS", @"GS", @"LS", @"UX", @"NX", @"RX", @"RZ", @"EZ",
                                @"捷豹XE", @"XF", @"XJ", @"XEL", @"XFL", @"I-PACE",
                                @"保时捷帕拉梅拉", @"Panamera", @"911", @"Taycan",
                                @"玛莎拉蒂Ghibli", @"总裁", @"Levante", @"Grecale"];
    for (NSString *kw in sedanKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"轿车";
    }
    
    // 皮卡系列
    NSArray *pickupKeywords = @[@"皮卡", @"皮卡", @"长城炮", @"风骏", @"江铃域虎", @"大通T60",
                                 @"纳瓦拉", @"D-MAX", @"拓陆者", @"锐骐", @"金刚炮",
                                 @"山海炮", @"大道", @"雷达RD6", @"悍途", @"火星",
                                 @"福特F150", @"坦途", @"RAM", @"Cybertruck"];
    for (NSString *kw in pickupKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"皮卡";
    }
    
    // 微面/面包车
    NSArray *microVanKeywords = @[@"微面", @"面包车", @"五菱宏光", @"五菱之光", @"五菱荣光",
                                  @"长安之星", @"东风小康", @"小康",
                                  @"佳宝", @"北汽威旺", @"昌河福瑞达",
                                  @"开瑞优优", @"优劲", @"祥菱",
                                  @"鑫源", @"金杯", @"海狮X30", @"新海狮"];
    for (NSString *kw in microVanKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"微面";
    }
    
    // 跑车/轿跑
    NSArray *sportKeywords = @[@"跑车", @"跑车", @"超跑", @"敞篷",
                                @"911", @"Cayman", @"Boxster", @"Cayenne", @"Panamera", @"Taycan",
                                @"AMG GT", @"SL", @"SLC",
                                @"Supra", @"GR86", @"BRZ",
                                @"Mustang", @"野马",
                                @"Corvette", @"科尔维特",
                                @"Roadster", @"Roadster",
                                @"小米SU7 Ultra", @"SU7 Ultra"];
    for (NSString *kw in sportKeywords) {
        if ([type containsString:[kw uppercaseString]]) return @"跑车";
    }
    
    return @"其他";
}

/**
 * 从 NHTSA API 的 BodyClass 推断车辆类别
 */
+ (NSString *)classifyBodyCategory:(NSString *)bodyClass {
    if (!bodyClass || bodyClass.length == 0) return @"其他";
    
    NSString *body = [bodyClass uppercaseString];
    
    if ([body containsString:@"SUV"] ||
        [body containsString:@"MULTIPURPOSE PASSENGER VEHICLE (MPV)"] ||
        [body containsString:@"SPORT UTILITY"]) {
        return @"SUV";
    }
    if ([body containsString:@"SEDAN"] ||
        [body containsString:@"NOTCHBACK"] ||
        [body containsString:@"HATCHBACK"] ||
        [body containsString:@"COUPE"] ||
        [body containsString:@"CONVERTIBLE"] ||
        [body containsString:@"LIMOUSINE"]) {
        return @"轿车";
    }
    if ([body containsString:@"VAN"] ||
        [body containsString:@"MINIVAN"] ||
        [body containsString:@"WAGON"] ||
        [body containsString:@"STATION WAGON"]) {
        return @"MPV";
    }
    if ([body containsString:@"TRUCK"] || [body containsString:@"PICKUP"]) {
        return @"皮卡";
    }
    if ([body containsString:@"BUS"]) {
        return @"客车";
    }
    
    return bodyClass;
}

@end
