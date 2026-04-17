#import "VDDesignTokens.h"

@implementation VDDesignTokens

#pragma mark - 颜色

+ (UIColor *)background {
    return [UIColor colorWithRed:0.039 green:0.039 blue:0.078 alpha:1.0]; // #0A0A14
}

+ (UIColor *)cardBackground {
    return [UIColor colorWithRed:0.082 green:0.082 blue:0.125 alpha:1.0]; // #151520
}

+ (UIColor *)cardBackgroundHighlight {
    return [UIColor colorWithRed:0.110 green:0.110 blue:0.165 alpha:1.0]; // #1C1C2A
}

+ (UIColor *)primaryBlue {
    return [UIColor colorWithRed:0.220 green:0.361 blue:0.988 alpha:1.0]; // #385CFC
}

+ (UIColor *)primaryPurple {
    return [UIColor colorWithRed:0.420 green:0.267 blue:0.988 alpha:1.0]; // #6B44FC
}

+ (UIColor *)accentOrange {
    return [UIColor colorWithRed:1.000 green:0.596 blue:0.000 alpha:1.0]; // #FF9800
}

+ (UIColor *)accentCyan {
    return [UIColor colorWithRed:0.149 green:0.831 blue:1.000 alpha:1.0]; // #26D4FF
}

+ (UIColor *)textPrimary {
    return [UIColor whiteColor];
}

+ (UIColor *)textSecondary {
    return [UIColor colorWithRed:0.820 green:0.820 blue:0.878 alpha:1.0]; // #D1D1E0
}

+ (UIColor *)textDim {
    return [UIColor colorWithRed:0.451 green:0.451 blue:0.529 alpha:1.0]; // #737386
}

+ (UIColor *)border {
    return [UIColor colorWithRed:0.161 green:0.161 blue:0.235 alpha:1.0]; // #29293C
}

#pragma mark - 字体

+ (UIFont *)fontLargeTitle {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:34 weight:UIFontWeightBold];
    }
    return [UIFont boldSystemFontOfSize:34];
}

+ (UIFont *)fontTitle {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    }
    return [UIFont boldSystemFontOfSize:22];
}

+ (UIFont *)fontHeadline {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    }
    return [UIFont boldSystemFontOfSize:17];
}

+ (UIFont *)fontBody {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
    }
    return [UIFont systemFontOfSize:16];
}

+ (UIFont *)fontSubhead {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    }
    return [UIFont systemFontOfSize:14];
}

+ (UIFont *)fontCaption {
    if (@available(iOS 13.0, *)) {
        return [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    }
    return [UIFont systemFontOfSize:12];
}

+ (UIFont *)fontMono {
    if (@available(iOS 13.0, *)) {
        return [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightMedium];
    }
    return [UIFont fontWithName:@"Menlo" size:16] ?: [UIFont systemFontOfSize:16];
}

#pragma mark - 间距

+ (CGFloat)paddingXS { return 4; }
+ (CGFloat)paddingS  { return 8; }
+ (CGFloat)paddingM  { return 16; }
+ (CGFloat)paddingL  { return 24; }
+ (CGFloat)paddingXL { return 32; }

#pragma mark - 圆角

+ (CGFloat)radiusS { return 8; }
+ (CGFloat)radiusM { return 12; }
+ (CGFloat)radiusL { return 16; }
+ (CGFloat)radiusXL { return 24; }

@end
