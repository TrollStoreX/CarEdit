#import "TerminusController.h"
#import "terminus_bridge.h"

#import <UIKit/UIKit.h>
#import <sys/sysctl.h>

static NSString *TerminusSysctlString(const char *name) {
    char value[128] = {0};
    size_t size = sizeof value - 1;
    if (sysctlbyname(name, value, &size, NULL, 0) != 0) return @"";
    return @(value);
}

@implementation TerminusController {
    dispatch_queue_t _queue;
    BOOL _prepared;   // read/written on the main queue only
}

+ (TerminusController *)sharedController {
    static TerminusController *controller;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controller = [TerminusController new]; });
    return controller;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.trollstorex.caredit.terminus", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

+ (BOOL)osSupported {
    return terminus_os_supported() ? YES : NO;
}

+ (NSString *)deviceSummary {
    NSString *machine = TerminusSysctlString("hw.machine");
    NSString *build = TerminusSysctlString("kern.osversion");
    NSString *version = UIDevice.currentDevice.systemVersion ?: @"?";
    return [NSString stringWithFormat:@"%@ · iOS %@ (%@)",
            machine.length ? machine : @"?", version, build.length ? build : @"?"];
}

+ (NSString *)recordedStatus {
    const char *status = terminus_last_status();
    if (status && status[0]) return @(status);

    // Nothing ran in this process yet: fall back to the status file an
    // earlier run (or an earlier boot) left behind.
    NSURL *documents = [NSFileManager.defaultManager
        URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *statusURL = [documents URLByAppendingPathComponent:@"terminus_status.txt"];
    NSString *saved = [NSString stringWithContentsOfURL:statusURL
                                               encoding:NSUTF8StringEncoding error:nil];
    saved = [saved stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return saved ?: @"";
}

+ (NSString *)engineLog {
    const char *log = terminus_log_tail();
    return log ? @(log) : @"";
}

+ (NSString *)lastLogLine {
    const char *line = terminus_last_log_line();
    return line ? @(line) : @"";
}

- (BOOL)isPrepared {
    return _prepared;
}

- (void)adoptCachedTokensWithCompletion:(void (^)(BOOL))completion {
    dispatch_async(_queue, ^{
        BOOL adopted = terminus_consume_cached_tokens();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (adopted) self->_prepared = YES;
            completion(adopted);
        });
    });
}

- (void)setBundleWindow:(BOOL)open completion:(void (^)(BOOL))completion {
    dispatch_async(_queue, ^{
        int result = terminus_bundle_window(open ? 1 : 0);
        BOOL ok = (result == 1) || (!open && !terminus_bundle_window_is_open());
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ok ? YES : NO); });
    });
}

- (void)closeBundleWindowWithCompletion:(void (^)(BOOL))completion {
    dispatch_async(_queue, ^{
        (void)terminus_bundle_window(0);
        BOOL closed = terminus_bundle_window_is_open() ? NO : YES;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(closed); });
    });
}

+ (BOOL)hasLeftoverBundleWindow {
    NSURL *documents = [NSFileManager.defaultManager
        URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [NSFileManager.defaultManager fileExistsAtPath:
        [documents URLByAppendingPathComponent:@".terminus_bundle_window"].path];
}

- (void)takeOwnership:(NSArray<NSString *> *)paths completion:(void (^)(int))completion {
    dispatch_async(_queue, ^{
        int changed = terminus_take_ownership(paths);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(changed); });
    });
}

- (void)setOwner:(NSArray<NSString *> *)paths owner:(uid_t)owner group:(gid_t)group
      completion:(void (^)(int))completion {
    dispatch_async(_queue, ^{
        int changed = terminus_set_owner(paths, owner, group);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(changed); });
    });
}

+ (NSString *)ownershipError {
    const char *error = terminus_ownership_error();
    return error ? @(error) : @"";
}

- (void)prepareWithCompletion:(void (^)(BOOL, NSString *))completion {
    dispatch_async(_queue, ^{
        BOOL ok = NO;
        NSString *message = @"";
        if (terminus_consume_cached_tokens()) {
            ok = YES;
            message = @"已复用本次开机签发的访问令牌";
        } else {
            int status = terminus_sandbox_escape();
            const char *recorded = terminus_last_status();
            ok = (status == 0);
            message = (recorded && recorded[0]) ? @(recorded)
                : [NSString stringWithFormat:@"引擎返回 %d", status];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) self->_prepared = YES;
            completion(ok, message ?: @"");
        });
    });
}

@end
