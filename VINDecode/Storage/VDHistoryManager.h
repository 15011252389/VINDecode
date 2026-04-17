#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class VDVINResult;

@interface VDHistoryItem : NSObject

@property (nonatomic, copy) NSString *vin;
@property (nonatomic, copy, nullable) NSString *summary;
@property (nonatomic, strong) NSDate *queriedAt;
@property (nonatomic, copy, nullable) NSString *source; // scan/photo/manual

@end


@interface VDHistoryManager : NSObject

+ (instancetype)shared;

// 保存查询记录
- (void)saveHistory:(VDVINResult *)result source:(nullable NSString *)source;

// 获取所有历史记录（倒序，最新的在前）
- (NSArray<VDHistoryItem *> *)allHistory;

// 获取历史记录数量
- (NSInteger)historyCount;

// 删除单条记录
- (void)deleteHistoryAtIndex:(NSInteger)index;

// 清空所有历史
- (void)clearAllHistory;

// 检查某 VIN 是否已查询过
- (BOOL)hasHistoryForVIN:(NSString *)vin;

// 获取最近一条记录
- (nullable VDHistoryItem *)latestHistory;

@end

NS_ASSUME_NONNULL_END
