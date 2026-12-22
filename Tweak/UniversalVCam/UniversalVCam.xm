#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "UVSettings.h"
#import "UVHookInstaller.h"

static void UVBoot(void) {
    @autoreleasepool {
        UVSettings *cfg = [UVSettings shared];
        // 默认视频路径：沙盒 Documents/uvcam.mp4
        if (cfg.videoPath.length == 0) {
            NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
            cfg.videoPath = [docs stringByAppendingPathComponent:@"uvcam.mp4"];
            [cfg synchronize];
        }
        [UVHookInstaller install];
    }
}

%ctor {
    UVBoot();
    // App 启动后 UI 就绪时再扫一次，捕获延迟创建的 delegate
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification *n) {
        [UVHookInstaller install];
    }];
}
