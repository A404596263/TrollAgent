#import "UVHookInstaller.h"
#import "UVSettings.h"
#import "UVFrameProvider.h"

#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

static void UVLog(NSString *fmt, ...) {
    if (![UVSettings shared].verboseLog) return;
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[UniversalVCam] %@", s);
}

// 保存原始 IMP：按 (class, sel) 记录，避免多个 delegate 类互相覆盖
static NSMutableDictionary<NSString *, NSValue *> *UVOriginalIMPs(void) {
    static NSMutableDictionary *d; static dispatch_once_t once;
    dispatch_once(&once, ^{ d = [NSMutableDictionary new]; });
    return d;
}

static NSString *UVKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%s|%s", class_getName(cls), sel_getName(sel)];
}

static IMP UVOriginalIMP(Class cls, SEL sel) {
    NSValue *v = UVOriginalIMPs()[UVKey(cls, sel)];
    return v ? (IMP)v.pointerValue : NULL;
}

// 替换后的 delegate 回调
static void UVCaptureOutput(id self, SEL _cmd, AVCaptureOutput *output,
                            CMSampleBufferRef sampleBuffer, AVCaptureConnection *connection) {
    IMP orig = UVOriginalIMP(object_getClass(self), _cmd);
    UVSettings *cfg = [UVSettings shared];

    if (!cfg.enabled || sampleBuffer == NULL) {
        if (orig) ((void (*)(id, SEL, AVCaptureOutput *, CMSampleBufferRef, AVCaptureConnection *))orig)(self, _cmd, output, sampleBuffer, connection);
        return;
    }

    CMSampleBufferRef fake = [[UVFrameProvider shared] copyNextFrameMatching:sampleBuffer];
    if (fake) {
        if (orig) ((void (*)(id, SEL, AVCaptureOutput *, CMSampleBufferRef, AVCaptureConnection *))orig)(self, _cmd, output, fake, connection);
        CFRelease(fake);
    } else {
        // 解码器还没准备好时透传真实帧，避免黑屏
        if (orig) ((void (*)(id, SEL, AVCaptureOutput *, CMSampleBufferRef, AVCaptureConnection *))orig)(self, _cmd, output, sampleBuffer, connection);
    }
}

// 给某个 delegate 类安装 hook
static void UVHookDelegateClass(Class cls) {
    if (!cls) return;
    SEL sel = @selector(captureOutput:didOutputSampleBuffer:fromConnection:);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    NSString *key = UVKey(cls, sel);
    if (UVOriginalIMPs()[key]) return; // 已 hook

    IMP orig = method_getImplementation(m);
    UVOriginalIMPs()[key] = [NSValue valueWithPointer:orig];

    const char *types = method_getTypeEncoding(m);
    class_replaceMethod(cls, sel, (IMP)UVCaptureOutput, types);
    UVLog(@"hooked %s", class_getName(cls));
}

// 当 App 设置 delegate 时，动态给该 delegate 的类装 hook
static void UVSetDelegate(id self, SEL _cmd, id delegate) {
    IMP orig = UVOriginalIMP(object_getClass(self), _cmd);
    if (orig) ((void (*)(id, SEL, id))orig)(self, _cmd, delegate);
    if (delegate) {
        UVHookDelegateClass(object_getClass(delegate));
    }
}

@implementation UVHookInstaller

+ (void)install {
    // 1) hook AVCaptureVideoDataOutput 的 setSampleBufferDelegate:queue:
    Class outCls = NSClassFromString(@"AVCaptureVideoDataOutput");
    if (outCls) {
        SEL sel = @selector(setSampleBufferDelegate:queue:);
        Method m = class_getInstanceMethod(outCls, sel);
        if (m) {
            NSString *key = UVKey(outCls, sel);
            if (!UVOriginalIMPs()[key]) {
                UVOriginalIMPs()[key] = [NSValue valueWithPointer:method_getImplementation(m)];
                class_replaceMethod(outCls, sel, (IMP)UVSetDelegate, method_getTypeEncoding(m));
                UVLog(@"hooked AVCaptureVideoDataOutput setSampleBufferDelegate:queue:");
            }
        }
    }

    // 2) 扫描已存在的 delegate 类（App 可能在 dylib 加载前就设好了 delegate）
    //    通过遍历已加载类，找实现了 captureOutput:didOutputSampleBuffer:fromConnection: 的类
    int count = objc_getClassList(NULL, 0);
    if (count > 0) {
        Class *classes = (Class *)malloc(sizeof(Class) * count);
        count = objc_getClassList(classes, count);
        SEL target = @selector(captureOutput:didOutputSampleBuffer:fromConnection:);
        for (int i = 0; i < count; i++) {
            Class c = classes[i];
            if (class_getInstanceMethod(c, target)) {
                UVHookDelegateClass(c);
            }
        }
        free(classes);
    }

    UVLog(@"installer done");
}

@end
