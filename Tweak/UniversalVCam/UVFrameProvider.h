#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>

NS_ASSUME_NONNULL_BEGIN

/// 把本地视频解码成与真实摄像头 CMSampleBuffer 同尺寸/同像素格式/同时间轴的一帧
@interface UVFrameProvider : NSObject

+ (instancetype)shared;

/// 用源帧的格式描述初始化/重建解码器
- (void)prepareWithFormatDescription:(CMFormatDescriptionRef)fmt;

/// 取下一帧，尺寸/像素格式对齐 sourceBuffer；返回 NULL 表示暂无可用帧
- (nullable CMSampleBufferRef)copyNextFrameMatching:(CMSampleBufferRef)sourceBuffer
    CF_RETURNS_RETAINED;

/// 配置变化后重建
- (void)invalidate;

@end

NS_ASSUME_NONNULL_END
