#import "VDKeychainHelper.h"
#import <Security/Security.h>

static NSString * const kVDKeychainService = @"com.vindecode.app.keychain";

@implementation VDKeychainHelper

#pragma mark - 私有查询

+ (NSMutableDictionary *)queryForKey:(NSString *)key {
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    query[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
    query[(__bridge id)kSecAttrService] = kVDKeychainService;
    query[(__bridge id)kSecAttrAccount] = key;
    // 使用 kSecAttrAccessibleAfterFirstUnlock：设备解锁后即可访问（即使 app 被杀）
    // 此模式下，卸载重装时同一 Apple ID 同一 App 的 Keychain 条目会保留
    query[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    return query;
}

#pragma mark - 保存字符串

+ (BOOL)saveString:(NSString *)value forKey:(NSString *)key {
    if (!value || !key) return NO;

    [self removeItemForKey:key];

    NSMutableDictionary *query = [self queryForKey:key];
    query[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];

    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    return status == errSecSuccess;
}

#pragma mark - 读取字符串

+ (nullable NSString *)stringForKey:(NSString *)key {
    if (!key) return nil;

    NSMutableDictionary *query = [self queryForKey:key];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;

    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);

    if (status == errSecSuccess && result != NULL) {
        NSData *data = (__bridge_transfer NSData *)result;
        return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    }
    return nil;
}

#pragma mark - 保存布尔值

+ (BOOL)saveBool:(BOOL)value forKey:(NSString *)key {
    return [self saveString:value ? @"1" : @"0" forKey:key];
}

#pragma mark - 读取布尔值

+ (BOOL)boolForKey:(NSString *)key {
    NSString *str = [self stringForKey:key];
    return [str isEqualToString:@"1"];
}

#pragma mark - 删除

+ (BOOL)removeItemForKey:(NSString *)key {
    if (!key) return NO;

    NSMutableDictionary *query = [self queryForKey:key];
    OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
    return status == errSecSuccess || status == errSecItemNotFound;
}

#pragma mark - 检查存在性

+ (BOOL)hasItemForKey:(NSString *)key {
    if (!key) return NO;

    NSMutableDictionary *query = [self queryForKey:key];
    query[(__bridge id)kSecReturnData] = @NO;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, NULL);
    return status == errSecSuccess;
}

@end
