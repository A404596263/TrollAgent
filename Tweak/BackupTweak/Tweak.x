// BackupTweak - 通用文件备份插件
// 在文件被写入/删除/移动前，自动备份原文件到沙盒 Documents/BackupTweak/<时间戳>/<原路径镜像>

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <mach-o/nlist.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

#define BT_MAX_FILE_SIZE   (64ULL * 1024 * 1024)   // 单文件 64MB 上限
#define BT_ROOT_NAME       @"BackupTweak"

static NSString *gBTSessionDir = nil;
static NSMutableSet *gBTDone = nil;
static dispatch_queue_t gBTQueue = nil;

#pragma mark - 路径工具

static NSString *BTSandboxRoot(void) {
    return NSHomeDirectory();
}

static NSString *BTSessionDir(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyyMMdd_HHmmss";
        NSString *ts = [df stringFromDate:[NSDate date]];
        gBTSessionDir = [BTSandboxRoot() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"Documents/%@/%@", BT_ROOT_NAME, ts]];
        [[NSFileManager defaultManager] createDirectoryAtPath:gBTSessionDir
                                  withIntermediateDirectories:YES attributes:nil error:nil];
        gBTDone = [NSMutableSet set];
        gBTQueue = dispatch_queue_create("com.mr.backuptweak", DISPATCH_QUEUE_SERIAL);
    });
    return gBTSessionDir;
}

// 是否应该跳过（自身备份目录 / 临时目录 / 系统目录）
static BOOL BTShouldSkip(NSString *path) {
    if (!path || path.length == 0) return YES;
    if (![path isAbsolutePath]) return YES;
    if ([path containsString:BT_ROOT_NAME]) return YES;
    if ([path hasPrefix:@"/dev/"]) return YES;
    if ([path hasPrefix:@"/tmp/"]) return YES;
    if ([path hasPrefix:@"/private/var/tmp/"]) return YES;
    if ([path hasPrefix:@"/System/"]) return YES;
    if ([path hasPrefix:@"/usr/"]) return YES;
    return NO;
}

// 把原路径镜像到备份目录
static NSString *BTBackupPathFor(NSString *src) {
    NSString *root = BTSessionDir();
    NSString *rel = [src stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    return [root stringByAppendingPathComponent:rel];
}

#pragma mark - 核心备份

static void BTBackupFile(NSString *path) {
    if (BTShouldSkip(path)) return;
    BTSessionDir(); // 确保初始化

    @synchronized (gBTDone) {
        if ([gBTDone containsObject:path]) return;
        [gBTDone addObject:path];
    }

    dispatch_async(gBTQueue, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        BOOL isDir = NO;
        if (![fm fileExistsAtPath:path isDirectory:&isDir]) return;
        if (isDir) return;

        NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
        unsigned long long size = [attrs fileSize];
        if (size == 0 || size > BT_MAX_FILE_SIZE) return;

        NSString *dst = BTBackupPathFor(path);
        NSString *dstDir = [dst stringByDeletingLastPathComponent];
        [fm createDirectoryAtPath:dstDir withIntermediateDirectories:YES attributes:nil error:nil];

        NSError *err = nil;
        if ([fm fileExistsAtPath:dst]) {
            [fm removeItemAtPath:dst error:nil];
        }
        if (![fm copyItemAtPath:path toPath:dst error:&err]) {
            NSLog(@"[BackupTweak] backup failed %@ -> %@ : %@", path, dst, err);
        } else {
            NSLog(@"[BackupTweak] backed up %@", path);
        }
    });
}

static void BTBackupFileC(const char *cpath) {
    if (!cpath) return;
    @autoreleasepool {
        NSString *p = [NSString stringWithUTF8String:cpath];
        if (p) BTBackupFile(p);
    }
}

#pragma mark - NSFileManager Hook

%hook NSFileManager

- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attr {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)removeItemAtURL:(NSURL *)URL error:(NSError **)error {
    if (URL.isFileURL) BTBackupFile(URL.path);
    return %orig;
}

- (BOOL)moveItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error {
    BTBackupFile(srcPath);
    BTBackupFile(dstPath);
    return %orig;
}

- (BOOL)copyItemAtPath:(NSString *)srcPath toPath:(NSString *)dstPath error:(NSError **)error {
    BTBackupFile(dstPath);
    return %orig;
}

- (BOOL)replaceItemAtURL:(NSURL *)originalItemURL
           withItemAtURL:(NSURL *)newItemURL
          backupItemName:(NSString *)backupItemName
                 options:(NSFileManagerItemReplacementOptions)options
        resultingItemURL:(NSURL **)resultingURL
                   error:(NSError **)error {
    if (originalItemURL.isFileURL) BTBackupFile(originalItemURL.path);
    return %orig;
}

%end

#pragma mark - NSData / NSString 写文件 Hook

%hook NSData

- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)writeToFile:(NSString *)path options:(NSDataWritingOptions)writeOptionsMask error:(NSError **)error {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomically {
    if (url.isFileURL) BTBackupFile(url.path);
    return %orig;
}

- (BOOL)writeToURL:(NSURL *)url options:(NSDataWritingOptions)writeOptionsMask error:(NSError **)error {
    if (url.isFileURL) BTBackupFile(url.path);
    return %orig;
}

%end

%hook NSString

- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile encoding:(NSStringEncoding)enc error:(NSError **)error {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)useAuxiliaryFile encoding:(NSStringEncoding)enc error:(NSError **)error2 {
    BTBackupFile(path);
    return %orig;
}

- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)useAuxiliaryFile encoding:(NSStringEncoding)enc error:(NSError **)error {
    if (url.isFileURL) BTBackupFile(url.path);
    return %orig;
}

%end

#pragma mark - 底层 open/openat Hook (fishhook 自实现)

struct bt_rebind {
    const char *name;
    void *replacement;
    void **replaced;
};

static int (*orig_open)(const char *, int, ...);
static int (*orig_openat)(int, const char *, int, ...);

static int bt_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap; va_start(ap, oflag); mode = va_arg(ap, int); va_end(ap);
    }
    // 写/创建/截断前备份
    if ((oflag & (O_WRONLY | O_RDWR | O_CREAT | O_TRUNC)) != 0) {
        BTBackupFileC(path);
    }
    return orig_open(path, oflag, mode);
}

static int bt_openat(int fd, const char *path, int oflag, ...) {
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list ap; va_start(ap, oflag); mode = va_arg(ap, int); va_end(ap);
    }
    if ((oflag & (O_WRONLY | O_RDWR | O_CREAT | O_TRUNC)) != 0) {
        BTBackupFileC(path);
    }
    return orig_openat(fd, path, oflag, mode);
}

static void BTPerformRebind(struct bt_rebind *rebinds, int count) {
    uint32_t c = _dyld_image_count();
    for (uint32_t i = 0; i < c; i++) {
        const struct mach_header *header = _dyld_get_image_header(i);
        if (!header || header->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct mach_header_64 *mh = (const struct mach_header_64 *)header;
        const struct load_command *cmd = (const struct load_command *)((uint8_t *)mh + sizeof(struct mach_header_64));
        for (uint32_t j = 0; j < mh->ncmds; j++) {
            if (cmd->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *seg = (const struct segment_command_64 *)cmd;
                if (strcmp(seg->segname, "__DATA") != 0 && strcmp(seg->segname, "__DATA_CONST") != 0) {
                    cmd = (const struct load_command *)((uint8_t *)cmd + cmd->cmdsize);
                    continue;
                }
                const struct section_64 *sect = (const struct section_64 *)((uint8_t *)seg + sizeof(struct segment_command_64));
                for (uint32_t k = 0; k < seg->nsects; k++, sect++) {
                    if ((sect->flags & SECTION_TYPE) != S_LAZY_SYMBOL_POINTERS &&
                        (sect->flags & SECTION_TYPE) != S_NON_LAZY_SYMBOL_POINTERS) continue;
                    void **indirect = (void **)((uint8_t *)mh + sect->offset + slide);
                    uint32_t nsyms = sect->size / sizeof(void *);
                    for (uint32_t s = 0; s < nsyms; s++) {
                        void *cur = indirect[s];
                        if (!cur) continue;
                        for (int r = 0; r < count; r++) {
                            if (cur == rebinds[r].replaced && rebinds[r].replaced) continue;
                            // 通过符号名匹配更可靠，这里用地址比对 dlsym 结果
                            void *target = dlsym(RTLD_DEFAULT, rebinds[r].name);
                            if (cur == target) {
                                indirect[s] = rebinds[r].replacement;
                            }
                        }
                    }
                }
            }
            cmd = (const struct load_command *)((uint8_t *)cmd + cmd->cmdsize);
        }
    }
}

static void BTInstallOpenHooks(void) {
    orig_open = dlsym(RTLD_DEFAULT, "open");
    orig_openat = dlsym(RTLD_DEFAULT, "openat");
    if (!orig_open || !orig_openat) return;

    struct bt_rebind rebinds[] = {
        {"open", (void *)bt_open, (void **)&orig_open},
        {"openat", (void *)bt_openat, (void **)&orig_openat},
    };
    BTPerformRebind(rebinds, sizeof(rebinds) / sizeof(rebinds[0]));
}

#pragma mark - 入口

%ctor {
    @autoreleasepool {
        BTSessionDir();
        BTInstallOpenHooks();
        NSLog(@"[BackupTweak] loaded, session dir = %@", gBTSessionDir);
    }
}
