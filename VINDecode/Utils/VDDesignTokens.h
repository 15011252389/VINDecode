#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface VDDesignTokens : NSObject

#pragma mark - 颜色

// 背景色
@property (class, nonatomic, readonly) UIColor *background;
@property (class, nonatomic, readonly) UIColor *cardBackground;
@property (class, nonatomic, readonly) UIColor *cardBackgroundHighlight;

// 主题色
@property (class, nonatomic, readonly) UIColor *primaryBlue;
@property (class, nonatomic, readonly) UIColor *primaryPurple;
@property (class, nonatomic, readonly) UIColor *accentOrange;
@property (class, nonatomic, readonly) UIColor *accentCyan;

// 文字色
@property (class, nonatomic, readonly) UIColor *textPrimary;
@property (class, nonatomic, readonly) UIColor *textSecondary;
@property (class, nonatomic, readonly) UIColor *textDim;

// 边框/分割线
@property (class, nonatomic, readonly) UIColor *border;

#pragma mark - 字体

@property (class, nonatomic, readonly) UIFont *fontLargeTitle;
@property (class, nonatomic, readonly) UIFont *fontTitle;
@property (class, nonatomic, readonly) UIFont *fontHeadline;
@property (class, nonatomic, readonly) UIFont *fontBody;
@property (class, nonatomic, readonly) UIFont *fontSubhead;
@property (class, nonatomic, readonly) UIFont *fontCaption;
@property (class, nonatomic, readonly) UIFont *fontMono;

#pragma mark - 间距

@property (class, nonatomic, readonly) CGFloat paddingXS;
@property (class, nonatomic, readonly) CGFloat paddingS;
@property (class, nonatomic, readonly) CGFloat paddingM;
@property (class, nonatomic, readonly) CGFloat paddingL;
@property (class, nonatomic, readonly) CGFloat paddingXL;

#pragma mark - 圆角

@property (class, nonatomic, readonly) CGFloat radiusS;
@property (class, nonatomic, readonly) CGFloat radiusM;
@property (class, nonatomic, readonly) CGFloat radiusL;
@property (class, nonatomic, readonly) CGFloat radiusXL;

@end

NS_ASSUME_NONNULL_END
