// Disposable Sparkle host for a manual test on a fresh GitHub-hosted Mac.
// Compiled only by Tests/Release/check.sh. Never linked into AirKnob.
#import <AppKit/AppKit.h>
#import <Sparkle/Sparkle.h>

static void stopTest(NSString *message) {
    NSLog(@"Release check failed: %@", message);
    exit(1);
}

@interface ReleaseProbe : NSObject <NSApplicationDelegate, SPUUserDriver>
@property(strong) SPUUpdater *updater;
@property BOOL accepted;
@end

@implementation ReleaseProbe
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    NSBundle *host = NSBundle.mainBundle;
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSString *expected = [env[@"AIRKNOB_TEST_HOST"] stringByResolvingSymlinksInPath];
    NSString *root = [[env[@"RUNNER_TEMP"] stringByResolvingSymlinksInPath] stringByAppendingString:@"/"];
    if (![env[@"RUNNER_ENVIRONMENT"] isEqual:@"github-hosted"] ||
        ![env[@"GITHUB_REPOSITORY"] isEqual:@"BrianCyan/AirKnob"] ||
        ![expected hasPrefix:root] || ![host.bundlePath.stringByResolvingSymlinksInPath isEqual:expected] ||
        ![host.bundleIdentifier isEqual:@"local.antimusic.MusicKnob"] ||
        ![host.infoDictionary[@"AirKnobTestHost"] boolValue]) {
        stopTest(@"This probe requires a disposable release-test host.");
    }
    [NSUserDefaults.standardUserDefaults setInteger:7 forKey:@"step"];
    self.updater = [[SPUUpdater alloc] initWithHostBundle:host applicationBundle:host
                                             userDriver:self delegate:nil];
    NSError *error = nil;
    if (![self.updater startUpdater:&error]) stopTest(error.localizedDescription);
    if (self.updater.allowsAutomaticUpdates || self.updater.automaticallyDownloadsUpdates ||
        ![self.updater.feedURL.absoluteString isEqual:host.infoDictionary[@"SUFeedURL"]]) {
        stopTest(@"Unexpected updater settings.");
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self.updater checkForUpdates]; });
}

- (void)showUpdateFoundWithAppcastItem:(SUAppcastItem *)item state:(SPUUserUpdateState *)state
                                 reply:(void (^)(SPUUserUpdateChoice))reply {
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    if (![item.versionString isEqual:env[@"AIRKNOB_TEST_BUILD"]] ||
        ![item.fileURL.absoluteString isEqual:env[@"AIRKNOB_TEST_ZIP"]]) {
        stopTest(@"The live feed does not match the release under test.");
    }
    self.accepted = YES;
    NSLog(@"Found expected build %@. Testing download and relaunch.", item.versionString);
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showReadyToInstallAndRelaunch:(void (^)(SPUUserUpdateChoice))reply {
    if (!self.accepted) stopTest(@"No verified candidate.");
    reply(SPUUserUpdateChoiceInstall);
}
- (void)showUpdatePermissionRequest:(SPUUpdatePermissionRequest *)request
                              reply:(void (^)(SUUpdatePermissionResponse *))reply {
    stopTest(@"Unexpected permission request.");
}
- (void)showUpdaterError:(NSError *)error acknowledgement:(void (^)(void))ack {
    stopTest(error.localizedDescription);
}
- (void)showUpdateNotFoundWithError:(NSError *)error acknowledgement:(void (^)(void))ack {
    stopTest(error.localizedDescription);
}
- (void)showUpdateReleaseNotesFailedToDownloadWithError:(NSError *)error {
    stopTest(error.localizedDescription);
}
- (void)showUpdateInstalledAndRelaunched:(BOOL)relaunched acknowledgement:(void (^)(void))ack {
    ack();
}
- (void)showInstallingUpdateWithApplicationTerminated:(BOOL)done
                         retryTerminatingApplication:(void (^)(void))retry {}
- (void)showUserInitiatedUpdateCheckWithCancellation:(void (^)(void))cancel {}
- (void)showUpdateReleaseNotesWithDownloadData:(SPUDownloadData *)data {}
- (void)showDownloadInitiatedWithCancellation:(void (^)(void))cancel {}
- (void)showDownloadDidReceiveExpectedContentLength:(uint64_t)length {}
- (void)showDownloadDidReceiveDataOfLength:(uint64_t)length {}
- (void)showDownloadDidStartExtractingUpdate {}
- (void)showExtractionReceivedProgress:(double)progress {}
- (void)dismissUpdateInstallation {}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) ReleaseProbe *probe = [ReleaseProbe new];
        app.delegate = probe;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
