#import "UVFrameProvider.h"
#import "UVSettings.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <pthread.h>

static void UVLog(NSString *fmt, ...) {
    if (![UVSettings shared].verboseLog) return;
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[UniversalVCam] %@", s);
}

@implementation UVFrameProvider {
    pthread_mutex_t _lock;
    AVAssetReader *_reader;
    AVAssetReaderTrackOutput *_output;
    CMVideoDimensions _dim;
    OSType _pixelFormat;
    CMTime _lastPTS;
    CMTime _firstPTS;
    BOOL _exhausted;
    NSString *_loadedPath;
}

+ (instancetype)shared {
    static UVFrameProvider *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [UVFrameProvider new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        _lastPTS = kCMTimeInvalid;
        _firstPTS = kCMTimeInvalid;
    }
    return self;
}

- (void)dealloc {
    [self invalidate];
    pthread_mutex_destroy(&_lock);
}

- (void)invalidate {
    pthread_mutex_lock(&_lock);
    [_output markAsFinished];
    [_reader cancelReading];
    _output = nil;
    _reader = nil;
    _exhausted = NO;
    _lastPTS = kCMTimeInvalid;
    _firstPTS = kCMTimeInvalid;
    _loadedPath = nil;
    pthread_mutex_unlock(&_lock);
}

- (void)prepareWithFormatDescription:(CMFormatDescriptionRef)fmt {
    if (!fmt) return;
    CMVideoDimensions dim = CMVideoFormatDescriptionGetDimensions(fmt);
    OSType pf = CMFormatDescriptionGetMediaSubType(fmt);
    pthread_mutex_lock(&_lock);
    BOOL need = (_reader == nil) || (dim.width != _dim.width) || (dim.height != _dim.height) || (pf != _pixelFormat);
    pthread_mutex_unlock(&_lock);
    if (!need) return;

    NSString *path = [UVSettings shared].videoPath;
    if (path.length == 0) { UVLog(@"no videoPath configured"); return; }
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) { UVLog(@"video missing: %@", path); return; }

    NSError *err = nil;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    AVAssetTrack *track = [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
    if (!track) { UVLog(@"no video track in %@", path); return; }

    NSDictionary *settings = @{
        (id)kCVPixelBufferPixelFormatTypeKey: @(pf),
        (id)kCVPixelBufferWidthKey: @(dim.width),
        (id)kCVPixelBufferHeightKey: @(dim.height),
        (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
    };
    AVAssetReaderTrackOutput *out = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:settings];
    out.alwaysCopiesSampleData = NO;

    AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:&err];
    if (!reader || err) { UVLog(@"reader init failed: %@", err); return; }
    if (![reader canAddOutput:out]) { UVLog(@"cannot add output"); return; }
    [reader addOutput:out];
    [reader startReading];

    pthread_mutex_lock(&_lock);
    [_output markAsFinished];
    [_reader cancelReading];
    _reader = reader;
    _output = out;
    _dim = dim;
    _pixelFormat = pf;
    _exhausted = NO;
    _lastPTS = kCMTimeInvalid;
    _firstPTS = kCMTimeInvalid;
    _loadedPath = path;
    pthread_mutex_unlock(&_lock);
    UVLog(@"prepared %dx%d pf=%u from %@", (int)dim.width, (int)dim.height, (unsigned)pf, path.lastPathComponent);
}

- (CMSampleBufferRef)copyNextFrameMatching:(CMSampleBufferRef)sourceBuffer CF_RETURNS_RETAINED {
    if (!sourceBuffer) return NULL;
    CMFormatDescriptionRef srcFmt = CMSampleBufferGetFormatDescription(sourceBuffer);
    [self prepareWithFormatDescription:srcFmt];

    pthread_mutex_lock(&_lock);
    if (!_output || !_reader) { pthread_mutex_unlock(&_lock); return NULL; }

    CMSampleBufferRef outBuf = NULL;
    for (int attempt = 0; attempt < 2 && !outBuf; attempt++) {
        CMSampleBufferRef raw = [_output copyNextSampleBuffer];
        if (!raw) {
            if ([UVSettings shared].loop) {
                // 循环：重建 reader 从头再来
                NSString *p = _loadedPath;
                pthread_mutex_unlock(&_lock);
                [self invalidate];
                if (p.length) {
                    [self prepareWithFormatDescription:srcFmt];
                }
                pthread_mutex_lock(&_lock);
                if (!_output) break;
                continue;
            }
            _exhausted = YES;
            break;
        }
        outBuf = raw;
    }
    pthread_mutex_unlock(&_lock);
    if (!outBuf) return NULL;

    // 用源帧的 PTS 重写时间戳，保证与真实采集时间轴一致
    CMTime srcPTS = CMSampleBufferGetPresentationTimeStamp(sourceBuffer);
    CMTime dur = CMSampleBufferGetDuration(sourceBuffer);
    if (CMTIME_IS_INVALID(dur) || CMTIME_IS_INDEFINITE(dur)) dur = CMTimeMake(1, 30);

    CMSampleBufferRef retimed = NULL;
    CMSampleTimingInfo timing = { dur, srcPTS, srcPTS };
    CMItemCount count = CMSampleBufferGetNumSamples(outBuf);
    if (CMSampleBufferCreateCopyWithNewTiming(kCFAllocatorDefault, outBuf, count, &timing, &retimed) == noErr && retimed) {
        CFRelease(outBuf);
        outBuf = retimed;
    }
    return outBuf;
}

@end
