#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface VDKeychainHelper : NSObject

/// 保存字符串到 Keychain
+ (BOOL)saveString:(NSString *)value forKey:(NSString *)key;

/// 从 Keychain 读取字符串
+ (nullable NSString *)stringForKey:(NSString *)key;

/// 保存布尔值到 Keychain
+ (BOOL)saveBool:(BOOL)value forKey:(NSString *)key;

/// 从 Keychain 读取布尔值
+ (BOOL)boolForKey:(NSString *)key;

/// 删除 Keychain 中的项
+ (BOOL)removeItemForKey:(NSString *)key;

/// Keychain 中是否存在指定 key
+ (BOOL)hasItemForKey:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
