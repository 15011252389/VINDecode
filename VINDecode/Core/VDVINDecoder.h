#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface VDVINResult : NSObject

@property (nonatomic, copy, nullable) NSString *vin;
@property (nonatomic, assign) BOOL isValid;
@property (nonatomic, copy, nullable) NSString *errorMessage;

// WMI 部分
@property (nonatomic, copy, nullable) NSString *wmiCode;       // 世界制造厂识别代码（前3位）
@property (nonatomic, copy, nullable) NSString *countryCode;    // 国别代码
@property (nonatomic, copy, nullable) NSString *countryName;     // 国别名称
@property (nonatomic, copy, nullable) NSString *manufacturerCode; // 制造商代码
@property (nonatomic, copy, nullable) NSString *manufacturerName; // 制造商名称

// VDS 部分
@property (nonatomic, copy, nullable) NSString *vdsCode;       // 车辆说明部分（4-9位）
@property (nonatomic, copy, nullable) NSString *vehicleType;    // 车辆类型
@property (nonatomic, copy, nullable) NSString *engineCode;     // 发动机代码
@property (nonatomic, copy, nullable) NSString *modelCode;     // 车型代码

// VIS 部分
@property (nonatomic, copy, nullable) NSString *yearCode;     // 年款代码
@property (nonatomic, copy, nullable) NSString *year;          // 生产年份
@property (nonatomic, copy, nullable) NSString *plantCode;     // 装配厂代码
@property (nonatomic, copy, nullable) NSString *serialNumber;   // 序列号

// 整车信息
@property (nonatomic, copy, nullable) NSString *fullDescription;
@property (nonatomic, copy, nullable) NSString *shortDescription;
@property (nonatomic, strong, nullable) NSDate *decodedAt;

// 车辆类别（SUV / 轿车 / MPV / 皮卡 / 微面 / 跑车 / 其他）
@property (nonatomic, copy, nullable) NSString *vehicleCategory;

// API增强解码信息（当使用NHTSA vPIC API解码时填充）
@property (nonatomic, copy, nullable) NSString *apiMake;        // API返回的品牌（如"TESLA"）
@property (nonatomic, copy, nullable) NSString *apiModel;       // API返回的车型（如"Model S"）
@property (nonatomic, copy, nullable) NSString *apiModelYear;   // API返回的年款（如"2021"）
@property (nonatomic, copy, nullable) NSString *apiBodyClass;   // API返回的车身类型（如"Hatchback/Liftback/Notchback"）
@property (nonatomic, copy, nullable) NSString *apiDriveType;   // API返回的驱动方式
@property (nonatomic, copy, nullable) NSString *apiEngineSize;  // API返回的发动机排量
@property (nonatomic, copy, nullable) NSString *apiFuelType;    // API返回的燃料类型
@property (nonatomic, assign) BOOL fromAPI;                     // 是否来自API解码

@end


@interface VDVINDecoder : NSObject

/**
 * 解析 VIN 码
 * @param vin 17位车辆识别码
 * @return 解析结果
 */
+ (VDVINResult *)decode:(NSString *)vin;

/**
 * 增强版解码：优先本地解析 → 车型未知时自动调用NHTSA vPIC API
 *
 * 工作原理：
 * 1. 先使用本地映射表进行快速解码（WMI/VDS本地解析）
 * 2. 如果车型为"未知车型"或"未知制造商"，自动调用NHTSA vPIC API
 * 3. API返回详细的Make/Model/Year/BodyClass等信息并合并到结果中
 *
 * 适用场景：
 * - 美国/欧洲品牌车辆（NHTSA数据覆盖最全）
 * - 本地映射表未收录的车型
 * - 需要精确车型信息（如"Model S Long Range"而非"轿车"）
 *
 * 注意：
 * - NHTSA API无需注册，完全免费
 * - API调用为同步请求，建议在子线程调用
 * - 中国市场车辆可能无法通过API解码（数据覆盖有限）
 *
 * @param vin 17位车辆识别码
 * @return 解析结果（包含本地+API增强信息）
 */
+ (VDVINResult *)decodeEnhanced:(NSString *)vin;

/**
 * 验证 VIN 码合法性（校验位算法）
 * @param vin 17位车辆识别码
 * @return YES=合法，NO=非法
 */
+ (BOOL)validateVIN:(NSString *)vin;

/**
 * 从文本中提取 VIN 码（自动识别17位码）
 * @param text OCR/扫描识别的文本
 * @return 提取到的 VIN 码，未找到返回 nil
 */
+ (nullable NSString *)extractVINFromText:(NSString *)text;

/**
 * 生成模糊VIN候选（OCR错误自动纠正）
 * @param partialVIN 疑似VIN的17位字符串
 * @return 通过Luhn校验的候选数组
 */
+ (NSArray<NSString *> *)generateFuzzyVINCandidates:(NSString *)partialVIN;

/**
 * 从多个OCR候选文本中提取VIN（带模糊匹配）
 * @param texts OCR识别到的多个文本候选
 * @return 提取到的 VIN 码，未找到返回 nil
 */
+ (nullable NSString *)extractVINFromOCRTexts:(NSArray<NSString *> *)texts;

/**
 * 模糊提取VIN（宽松模式，允许碎片合并）
 * @param texts OCR识别的多个文本片段
 * @return 提取到的 VIN 码，未找到返回 nil
 */
+ (nullable NSString *)extractVINWithFuzzyFromTexts:(NSArray<NSString *> *)texts;

/**
 * 从文本数组中提取最优候选（兜底策略）
 * @param texts OCR识别的文本数组
 * @return 最可能的17位VIN，未找到返回nil
 */
+ (nullable NSString *)extractBestCandidateFromTexts:(NSArray<NSString *> *)texts;

@end

NS_ASSUME_NONNULL_END
