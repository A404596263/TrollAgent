#import "UVSettings.h"

static NSString *const kSuite = @"com.mr.universalvcam";
static NSString *const kChanged = @"com.mr.universalvcam.changed";

@implementation UVSettings {
    NSUserDefaults *_defaults;
}

+ (instancetype)shared {
    static UVSettings *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [UVSettings new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite] ?: [NSUserDefaults standardUserDefaults];
        [_defaults registerDefaults:@{
            @"enabled": @YES,
            @"loop": @YES,
            @"mirrorFrontCamera": @NO,
            @"extraRotation": @0,
            @"verboseLog": @NO,
        }];
    }
    return self;
}

- (NSString *)videoPath { return [_defaults stringForKey:@"videoPath"]; }
- (void)setVideoPath:(NSString *)v { [_defaults setObject:v forKey:@"videoPath"]; }
- (BOOL)enabled { return [_defaults boolForKey:@"enabled"]; }
- (void)setEnabled:(BOOL)v { [_defaults setBool:v forKey:@"enabled"]; }
- (BOOL)loop { return [_defaults boolForKey:@"loop"]; }
- (void)setLoop:(BOOL)v { [_defaults setBool:v forKey:@"loop"]; }
- (BOOL)mirrorFrontCamera { return [_defaults boolForKey:@"mirrorFrontCamera"]; }
- (void)setMirrorFrontCamera:(BOOL)v { [_defaults setBool:v forKey:@"mirrorFrontCamera"]; }
- (NSInteger)extraRotation { return [_defaults integerForKey:@"extraRotation"]; }
- (void)setExtraRotation:(NSInteger)v { [_defaults setInteger:v forKey:@"extraRotation"]; }
- (BOOL)verboseLog { return [_defaults boolForKey:@"verboseLog"]; }
- (void)setVerboseLog:(BOOL)v { [_defaults setBool:v forKey:@"verboseLog"]; }

- (void)synchronize { [_defaults synchronize]; }
- (void)postChanged {
    [_defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:kChanged object:nil];
}
@end
