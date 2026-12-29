#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Thin Objective-C bridge between the SwiftUI app and the Terminus engine
/// (ANE kernel read/write + sandbox extension tokens, iOS 27.0 - 27.2.1).
///
/// Every call that can touch the kernel runs on a private serial queue; the
/// completion handler is always delivered on the main queue.
@interface TerminusController : NSObject

@property (class, nonatomic, readonly) TerminusController *sharedController;

/// YES when the running build is one the Terminus engine knows (24Axxx / 24Bxxx).
@property (class, nonatomic, readonly) BOOL osSupported;

/// e.g. "iPhone17,2 · iOS 27.0.1 (24A446)".
@property (class, nonatomic, readonly) NSString *deviceSummary;

/// Last outcome recorded by the engine in this process, or the last line of
/// Documents/terminus_status.txt from an earlier process, or "".
@property (class, nonatomic, readonly) NSString *recordedStatus;

/// Head + tail of what the engine logged in this process (newline separated).
@property (class, nonatomic, readonly) NSString *engineLog;

/// Most recent engine log line ("" before anything ran). Cheap; used for polling.
@property (class, nonatomic, readonly) NSString *lastLogLine;

/// YES once a sandbox token has been consumed by this process.
@property (nonatomic, readonly) BOOL isPrepared;

/// Try to reuse the tokens cached earlier in this boot. No kernel work at all,
/// so it is safe to call on every launch.
- (void)adoptCachedTokensWithCompletion:(void (^)(BOOL adopted))completion;

/// Reuse cached tokens if possible, otherwise run the full Terminus session
/// (kernel read/write, issue "/" + "/private/var" tokens, consume them).
/// Can take a minute or more on the first run (kernelcache download).
- (void)prepareWithCompletion:(void (^)(BOOL success, NSString *message))completion;

#pragma mark - App bundle writes

/// Opens (YES) or closes (NO) the app-bundle write window. While it is open
/// no app can be launched, so keep it open only around the actual write.
/// Completion on the main queue: YES when the window is in the requested state.
- (void)setBundleWindow:(BOOL)open completion:(void (^)(BOOL ok))completion;

/// Closes a window an earlier run of this boot left open. Completion: YES when
/// no window is open any more.
- (void)closeBundleWindowWithCompletion:(void (^)(BOOL ok))completion;

/// YES when the state file says a window from an earlier run may still be open.
@property (class, nonatomic, readonly) BOOL hasLeftoverBundleWindow;

/// Makes the current user the owner of each path. Completion: how many paths
/// changed, -1 when the kernel session failed.
- (void)takeOwnership:(NSArray<NSString *> *)paths completion:(void (^)(int changed))completion;

/// Sets owner / group back. `group` < 0 keeps the current group.
/// Completion: how many paths changed, -1 when the kernel session failed.
- (void)setOwner:(NSArray<NSString *> *)paths
           owner:(uid_t)owner
           group:(gid_t)group
      completion:(void (^)(int changed))completion;

/// Why the last ownership / window change failed ("" when none).
@property (class, nonatomic, readonly) NSString *ownershipError;

@end

NS_ASSUME_NONNULL_END
