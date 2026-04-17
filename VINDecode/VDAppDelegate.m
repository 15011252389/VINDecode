#import "VDAppDelegate.h"
#import "VDHomeViewController.h"
#import "VDStoreManager.h"

@implementation VDAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    // 启动StoreKit监听
    // VDStoreManager 会在 init 中自动添加 TransactionObserver

    // 创建窗口
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    // 根控制器：首页
    VDHomeViewController *homeVC = [[VDHomeViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:homeVC];
    nav.navigationBar.prefersLargeTitles = NO;
    nav.navigationBar.hidden = YES;

    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];

    // 状态栏样式
    if (@available(iOS 13.0, *)) {
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }

    return YES;
}

@end
