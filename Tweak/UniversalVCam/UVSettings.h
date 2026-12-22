#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface UVSettings : NSObject
+ (instancetype)shared;
@property (nonatomic, copy, nullable) NSString *videoPath;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL loop;
@property (nonatomic, assign) BOOL mirrorFrontCamera;
@property (nonatomic, assign) NSInteger extraRotation;
@property (nonatomic, assign) BOOL verboseLog;
- (void)synchronize;
- (void)postChanged;
@end

NS_ASSUME_NONNULL_END
