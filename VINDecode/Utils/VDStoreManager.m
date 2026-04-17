#import "VDStoreManager.h"
#import "VDKeychainHelper.h"
#import <StoreKit/StoreKit.h>

NSString * const kVDProductIDMonthly = @"com.vindecode.app.vip.monthly";
NSString * const kVDProductIDYearly = @"com.vindecode.app.vip.yearly";

static NSString * const kVDUserDefaultsFreeCount = @"VDStoreManager_FreeCount";
static NSString * const kVDUserDefaultsFreeDate = @"VDStoreManager_FreeDate";
static NSString * const kVDUserDefaultsExpireDate = @"VDStoreManager_ExpireDate";
static NSString * const kVDUserDefaultsSubsType = @"VDStoreManager_SubsType";

static const NSInteger kVDFreeDailyLimit = 3; // 每天免费3次

@interface VDStoreManager () <SKProductsRequestDelegate, SKPaymentTransactionObserver>

@property (nonatomic, strong) SKProductsRequest *productsRequest;
@property (nonatomic, strong) NSArray<SKProduct *> *cachedProducts;
@property (nonatomic, copy) void (^purchaseCompletion)(BOOL, NSError * _Nullable);
@property (nonatomic, copy) void (^loadCompletion)(NSArray<SKProduct *> * _Nullable);
@property (nonatomic, assign) BOOL purchasing;

@end

@implementation VDStoreManager

+ (NSString *)productIDMonthly { return kVDProductIDMonthly; }
+ (NSString *)productIDYearly { return kVDProductIDYearly; }

+ (VDStoreManager *)shared {
    static VDStoreManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[VDStoreManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [[SKPaymentQueue defaultQueue] addTransactionObserver:self];
    }
    return self;
}

#pragma mark - VIP状态（基于订阅过期时间）

- (BOOL)isVIPUnlocked {
    return [self subscriptionStatus] == VDSubscriptionStatusActive;
}

- (VDSubscriptionStatus)subscriptionStatus {
    // 1. 检查 Keychain（最高优先级）
    NSString *expireStr = [VDKeychainHelper stringForKey:@"VDSubsExpire"];
    if (expireStr) {
        NSDate *expireDate = [self dateFromString:expireStr];
        if (expireDate) {
            if ([[NSDate date] compare:expireDate] == NSOrderedAscending) {
                return VDSubscriptionStatusActive;
            } else {
                return VDSubscriptionStatusExpired;
            }
        }
    }

    // 2. 检查 UserDefaults 缓存
    NSDate *cachedExpire = [[NSUserDefaults standardUserDefaults] objectForKey:kVDUserDefaultsExpireDate];
    if (cachedExpire) {
        if ([[NSDate date] compare:cachedExpire] == NSOrderedAscending) {
            return VDSubscriptionStatusActive;
        } else {
            return VDSubscriptionStatusExpired;
        }
    }

    return VDSubscriptionStatusNone;
}

- (NSDate *)subscriptionExpireDate {
    // 1. Keychain
    NSString *expireStr = [VDKeychainHelper stringForKey:@"VDSubsExpire"];
    if (expireStr) {
        return [self dateFromString:expireStr];
    }
    // 2. UserDefaults
    return [[NSUserDefaults standardUserDefaults] objectForKey:kVDUserDefaultsExpireDate];
}

- (NSString *)subscriptionDescription {
    VDSubscriptionStatus status = [self subscriptionStatus];
    if (status == VDSubscriptionStatusActive) {
        NSDate *expire = [self subscriptionExpireDate];
        if (expire) {
            NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
            fmt.dateFormat = @"yyyy-MM-dd";
            return [NSString stringWithFormat:@"订阅至 %@", [fmt stringFromDate:expire]];
        }
    } else if (status == VDSubscriptionStatusExpired) {
        return @"订阅已过期";
    }
    return @"未订阅";
}

#pragma mark - 订阅购买

- (void)loadProductsWithCompletion:(void (^)(NSArray<SKProduct *> * _Nonnull))completion {
    self.loadCompletion = completion;

    NSSet *productIDs = [NSSet setWithObjects:kVDProductIDMonthly, kVDProductIDYearly, nil];
    self.productsRequest = [[SKProductsRequest alloc] initWithProductIdentifiers:productIDs];
    self.productsRequest.delegate = self;
    [self.productsRequest start];
}

- (void)purchaseProduct:(SKProduct *)product completion:(void (^)(BOOL, NSError * _Nullable))completion {
    if (self.purchasing) {
        if (completion) completion(NO, [NSError errorWithDomain:@"VDStoreManager" code:1 userInfo:@{NSLocalizedDescriptionKey: @"正在处理中，请稍候"}]);
        return;
    }
    if (![SKPaymentQueue canMakePayments]) {
        if (completion) completion(NO, [NSError errorWithDomain:@"VDStoreManager" code:2 userInfo:@{NSLocalizedDescriptionKey: @"无法发起购买，请检查系统设置"}]);
        return;
    }

    self.purchasing = YES;
    self.purchaseCompletion = completion;

    SKPayment *payment = [SKPayment paymentWithProduct:product];
    [[SKPaymentQueue defaultQueue] addPayment:payment];
}

- (void)restorePurchases:(void (^)(BOOL, NSError * _Nullable))completion {
    [[SKPaymentQueue defaultQueue] restoreCompletedTransactions];
    // restoreCompletedTransactions 会触发 updatedTransaction
}

#pragma mark - SKProductsRequestDelegate

- (void)productsRequest:(SKProductsRequest *)request didReceiveResponse:(SKProductsResponse *)response {
    self.cachedProducts = response.products;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.loadCompletion) self.loadCompletion(response.products);
    });
}

- (void)request:(SKRequest *)request didFailWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.loadCompletion) self.loadCompletion(nil);
    });
}

#pragma mark - SKPaymentTransactionObserver

- (void)paymentQueue:(SKPaymentQueue *)queue updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions {
    for (SKPaymentTransaction *tx in transactions) {
        switch (tx.transactionState) {
            case SKPaymentTransactionStatePurchased:
                [self handlePurchased:tx];
                break;
            case SKPaymentTransactionStateRestored:
                [self handleRestored:tx];
                break;
            case SKPaymentTransactionStateFailed:
                [self handleFailed:tx];
                break;
            default:
                break;
        }
    }
}

- (void)paymentQueue:(SKPaymentQueue *)queue restoreCompletedTransactionsFailedWithError:(NSError *)error {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.purchasing = NO;
        if (self.purchaseCompletion) {
            self.purchaseCompletion(NO, error);
            self.purchaseCompletion = nil;
        }
    });
}

- (void)paymentQueueRestoreCompletedTransactionsFinished:(SKPaymentQueue *)queue {
    // 恢复完成，如果没有任何交易，说明没有订阅记录
    if (queue.transactions.count == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.purchasing = NO;
            // 恢复成功但没有记录 = 没有订阅
            if (self.purchaseCompletion) {
                self.purchaseCompletion(NO, [NSError errorWithDomain:@"VDStoreManager" code:3 userInfo:@{NSLocalizedDescriptionKey: @"没有找到订阅记录"}]);
                self.purchaseCompletion = nil;
            }
        });
    }
}

#pragma mark - 处理交易

- (void)handlePurchased:(SKPaymentTransaction *)tx {
    // 计算订阅过期时间
    NSDate *expireDate = [self calculateExpireDateForProduct:tx.payment.productIdentifier];

    // 持久化
    [self saveSubscriptionExpireDate:expireDate forProduct:tx.payment.productIdentifier];

    [[SKPaymentQueue defaultQueue] finishTransaction:tx];

    dispatch_async(dispatch_get_main_queue(), ^{
        self.purchasing = NO;
        if (self.purchaseCompletion) {
            self.purchaseCompletion(YES, nil);
            self.purchaseCompletion = nil;
        }
    });
}

- (void)handleRestored:(SKPaymentTransaction *)tx {
    // 恢复订阅
    NSDate *expireDate = [self calculateExpireDateForProduct:tx.payment.productIdentifier];
    [self saveSubscriptionExpireDate:expireDate forProduct:tx.payment.productIdentifier];

    [[SKPaymentQueue defaultQueue] finishTransaction:tx];

    dispatch_async(dispatch_get_main_queue(), ^{
        self.purchasing = NO;
        if (self.purchaseCompletion) {
            self.purchaseCompletion(YES, nil);
            self.purchaseCompletion = nil;
        }
    });
}

- (void)handleFailed:(SKPaymentTransaction *)tx {
    [[SKPaymentQueue defaultQueue] finishTransaction:tx];

    dispatch_async(dispatch_get_main_queue(), ^{
        self.purchasing = NO;
        if (self.purchaseCompletion) {
            self.purchaseCompletion(NO, tx.error);
            self.purchaseCompletion = nil;
        }
    });
}

#pragma mark - 过期时间计算

- (NSDate *)calculateExpireDateForProduct:(NSString *)productID {
    NSDate *now = [NSDate date];

    if ([productID isEqualToString:kVDProductIDMonthly]) {
        // 月卡：+1个月
        return [self dateByAddingMonths:1 toDate:now];
    } else if ([productID isEqualToString:kVDProductIDYearly]) {
        // 年卡：+1年
        return [self dateByAddingYears:1 toDate:now];
    }

    // 默认月卡
    return [self dateByAddingMonths:1 toDate:now];
}

- (NSDate *)dateByAddingMonths:(NSInteger)months toDate:(NSDate *)date {
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *comps = [[NSDateComponents alloc] init];
    comps.month = months;
    return [calendar dateByAddingComponents:comps toDate:date options:0];
}

- (NSDate *)dateByAddingYears:(NSInteger)years toDate:(NSDate *)date {
    NSCalendar *calendar = [NSCalendar currentCalendar];
    NSDateComponents *comps = [[NSDateComponents alloc] init];
    comps.year = years;
    return [calendar dateByAddingComponents:comps toDate:date options:0];
}

- (void)saveSubscriptionExpireDate:(NSDate *)expireDate forProduct:(NSString *)productID {
    NSString *expireStr = [self stringFromDate:expireDate];

    // Keychain（最高优先级）
    [VDKeychainHelper saveString:expireStr forKey:@"VDSubsExpire"];
    [VDKeychainHelper saveString:productID forKey:@"VDSubsProduct"];

    // UserDefaults 缓存
    [[NSUserDefaults standardUserDefaults] setObject:expireDate forKey:kVDUserDefaultsExpireDate];
    [[NSUserDefaults standardUserDefaults] setObject:productID forKey:kVDUserDefaultsSubsType];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - 日期格式化

- (NSString *)stringFromDate:(NSDate *)date {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    return [fmt stringFromDate:date];
}

- (NSDate *)dateFromString:(NSString *)str {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    return [fmt dateFromString:str];
}

#pragma mark - 免费次数

- (NSInteger)freeLimitPerDay {
    return kVDFreeDailyLimit;
}

- (NSInteger)todayFreeCount {
    NSString *today = [self todayString];
    NSString *savedDate = [[NSUserDefaults standardUserDefaults] stringForKey:kVDUserDefaultsFreeDate];

    if (![savedDate isEqualToString:today]) {
        // 新的一天，重置计数
        [[NSUserDefaults standardUserDefaults] setInteger:0 forKey:kVDUserDefaultsFreeCount];
        [[NSUserDefaults standardUserDefaults] setObject:today forKey:kVDUserDefaultsFreeDate];
        [[NSUserDefaults standardUserDefaults] synchronize];
        return 0;
    }

    return [[NSUserDefaults standardUserDefaults] integerForKey:kVDUserDefaultsFreeCount];
}

- (BOOL)canUseFree {
    // VIP 用户不扣次数
    if ([self isVIPUnlocked]) return YES;
    return [self todayFreeCount] < kVDFreeDailyLimit;
}

- (void)recordFreeUsage {
    if ([self isVIPUnlocked]) return;

    NSInteger count = [self todayFreeCount];
    [[NSUserDefaults standardUserDefaults] setInteger:count + 1 forKey:kVDUserDefaultsFreeCount];
    [[NSUserDefaults standardUserDefaults] setObject:[self todayString] forKey:kVDUserDefaultsFreeDate];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (NSString *)todayString {
    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd";
    return [fmt stringFromDate:[NSDate date]];
}

@end
