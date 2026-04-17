//
//  VINValidator.m
//  VINDecode
//
//  Created by 白翔龙 on 2026/4/13.
//

#import "VINValidator.h"

@implementation VINValidator
// VIN 格式 + 校验位验证
+ (BOOL)isValidVIN:(NSString *)vin
{
    // 1. 不能为空
    if (!vin || vin.length != 17) {
        return NO;
    }

    // 2. 转大写
    NSString *upperVin = vin.uppercaseString;

    // 3. 正则：严格 VIN 规则
    // 17位，不含 I O Q，第9位只能是 0-9 或 X
    NSString *pattern = @"^[A-HJ-NPR-Z0-9]{8}[X0-9][A-HJ-NPR-Z0-9]{8}$";
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    NSUInteger matchCount = [regex numberOfMatchesInString:upperVin options:0 range:NSMakeRange(0, 17)];
    if (matchCount == 0) {
        return NO;
    }

    // 4. 字符映射表
    NSDictionary<NSString *, NSNumber *> *map = @{
        @"A":@1, @"B":@2, @"C":@3, @"D":@4, @"E":@5, @"F":@6, @"G":@7, @"H":@8,
        @"J":@1, @"K":@2, @"L":@3, @"M":@4, @"N":@5, @"P":@7, @"R":@9,
        @"S":@2, @"T":@3, @"U":@4, @"V":@5, @"W":@6, @"X":@7, @"Y":@8, @"Z":@9
    };

    // 5. 权重表
    NSArray *weights = @[@8,@7,@6,@5,@4,@3,@2,@10,@0,@9,@8,@7,@6,@5,@4,@3,@2];

    // 6. 计算总和
    NSInteger sum = 0;
    for (int i=0; i<17; i++) {
        NSString *c = [upperVin substringWithRange:NSMakeRange(i, 1)];
        NSInteger val;

        if ([map objectForKey:c]) {
            val = [map[c] integerValue];
        } else {
            val = [c integerValue];
        }

        NSInteger w = [weights[i] integerValue];
        sum += val * w;
    }

    // 7. 计算校验位
    NSInteger mod = sum % 11;
    NSString *checkDigit = mod == 10 ? @"X" : [NSString stringWithFormat:@"%@", @(mod)];
    NSString *realCheckDigit = [upperVin substringWithRange:NSMakeRange(8, 1)];

    // 8. 对比第9位是否正确
    return [checkDigit isEqualToString:realCheckDigit];
}


+ (NSString *)sanitizeVIN:(NSString *)vin {
    if (!vin) return @"";
    // 去掉前后空白，转大写
    return [[vin stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
}


@end
