#import <Foundation/Foundation.h>
#import <StoreKit/StoreKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const kVDProductIDMonthly;
extern NSString * const kVDProductIDYearly;

// 订阅状态
typedef NS_ENUM(NSInteger, VDSubscriptionStatus) {
    VDSubscriptionStatusNone,       // 未订阅
    VDSubscriptionStatusActive,    // 订阅有效
    VDSubscriptionStatusExpired,   // 已过期
};

@interface VDStoreManager : NSObject

+ (VDStoreManager *)shared;

// 产品ID
+ (NSString *)productIDMonthly;
+ (NSString *)productIDYearly;

// 订阅状态
- (BOOL)isVIPUnlocked;  // 兼容旧接口：订阅有效期内返回YES
- (VDSubscriptionStatus)subscriptionStatus;
- (nullable NSDate *)subscriptionExpireDate;
- (NSString *)subscriptionDescription; // 如 "订阅至 2026-05-15"

// 购买流程
- (void)loadProductsWithCompletion:(void (^)(NSArray<SKProduct *> * _Nonnull products))completion;
- (void)purchaseProduct:(SKProduct *)product completion:(void (^)(BOOL success, NSError * _Nullable error))completion;
- (void)restorePurchases:(void (^)(BOOL success, NSError * _Nullable error))completion;

// 免费次数（未订阅用户使用）
- (NSInteger)todayFreeCount;
- (NSInteger)freeLimitPerDay;
- (BOOL)canUseFree;
- (void)recordFreeUsage;

@end

NS_ASSUME_NONNULL_END
