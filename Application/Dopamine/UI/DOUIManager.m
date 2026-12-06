//
//  DOUIManager.m
//  Dopamine
//
//  Created by tomt000 on 24/01/2024.
//

#import "DOUIManager.h"
#import "DOEnvironmentManager.h"
#import "DOJBDebugLog.h"
#import "DOThemeManager.h"
#import "DOTheme.h"
#import "NSString+Version.h"
#import <pthread.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <mach/machine.h>

@implementation DOUIManager

+ (instancetype)sharedInstance
{
    static DOUIManager *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[DOUIManager alloc] init];
    });
    return sharedInstance;
}

- (id)init
{
    if (self = [super init]){
        _bootlogoPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/bootlogo.png"];
        _preferenceManager = [DOPreferenceManager sharedManager];
        _logRecord = [NSMutableArray new];
        _logLock = [NSLock new];
    }
    return self;
}

- (BOOL)isUpdateAvailable
{
    NSString *latestVersion = [self getLatestReleaseTag];
    NSString *currentVersion = [self getLaunchedReleaseTag];
    return [latestVersion numericalVersionRepresentation] > [currentVersion numericalVersionRepresentation];
}

- (NSArray *)getUpdatesInRange:(NSString *)start end:(NSString *)end
{
    NSArray *releases = [self getLatestReleases];
    if (releases.count == 0)
        return @[];

    long long startVersion = [start numericalVersionRepresentation];
    long long endVersion = [end numericalVersionRepresentation];
    NSMutableArray *updates = [NSMutableArray new];
    for (NSDictionary *release in releases) {
        NSString *version = release[@"tag_name"];
        NSNumber *prerelease = release[@"prerelease"];
        if ([prerelease boolValue]) {
            // Skip prereleases
            continue;
        }
        long long numericalVersion = [version numericalVersionRepresentation];
        if (numericalVersion > startVersion && numericalVersion <= endVersion) {
            [updates addObject:release];
        }
    }
    return updates;
}

- (NSArray *)getLatestReleases
{
    static dispatch_once_t onceToken;
    static NSArray *releases;
    dispatch_once(&onceToken, ^{
        NSURL *url = [NSURL URLWithString:@"https://api.github.com/repos/opa334/Dopamine/releases"];
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (data) {
            NSError *error;
            releases = [NSJSONSerialization JSONObjectWithData:data options:kNilOptions error:&error];
            if (error)
            {
                onceToken = 0;
                releases = @[];
            }
        }
    });
    return releases;
}

- (BOOL)environmentUpdateAvailable
{
    if (![[DOEnvironmentManager sharedManager] jailbrokenVersion])
        return NO;

    NSString *jailbrokenVersion = [[DOEnvironmentManager sharedManager] jailbrokenVersion];
    NSString *launchedVersion = [self getLaunchedReleaseTag];
    
    return [launchedVersion numericalVersionRepresentation] > [jailbrokenVersion numericalVersionRepresentation];
}

- (bool)launchedReleaseNeedsManualUpdate
{
    NSString *launchedTag = [self getLaunchedReleaseTag];
    NSDictionary *launchedVersion;
    for (NSDictionary *release in [self getLatestReleases]) {
        if ([release[@"tag_name"] isEqualToString:launchedTag]) {
            launchedVersion = release;
            break;
        }
    }
    if (!launchedVersion)
        return false;
    return [launchedVersion[@"body"] containsString:@"*Manual Updates*"];
}

- (NSString*)getLatestReleaseTag
{
    NSArray *releases = [self getLatestReleases];
    for (NSDictionary *release in releases) {
        NSNumber *prerelease = release[@"prerelease"];
        if ([prerelease boolValue]) {
            continue;
        }
        return release[@"tag_name"];
    }
    return nil;
}

- (NSString*)getLaunchedReleaseTag
{
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
}

- (NSArray*)availablePackageManagers
{
    NSString *path = [[NSBundle mainBundle] pathForResource:@"PkgManagers" ofType:@"plist"];
    return [NSArray arrayWithContentsOfFile:path];
}

- (NSArray*)enabledPackageManagerKeys
{
    NSArray *enabledPkgManagers = [_preferenceManager preferenceValueForKey:@"enabledPkgManagers"] ?: @[];
    NSMutableArray *enabledKeys = [NSMutableArray new];
    NSArray *availablePkgManagers = [self availablePackageManagers];

    [availablePkgManagers enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        NSString *key = obj[@"Key"];
        if ([enabledPkgManagers containsObject:key]) {
            [enabledKeys addObject:key];
        }
    }];

    return enabledKeys;
}

- (NSArray*)enabledPackageManagers
{
    NSMutableArray *enabledPkgManagers = [NSMutableArray new];
    NSArray *enabledKeys = [self enabledPackageManagerKeys];

    [[self availablePackageManagers] enumerateObjectsUsingBlock:^(id  _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        NSString *key = obj[@"Key"];
        if ([enabledKeys containsObject:key]) {
            [enabledPkgManagers addObject:obj];
        }
    }];

    return enabledPkgManagers;
}

- (void)resetPackageManagers
{
    [_preferenceManager removePreferenceValueForKey:@"enabledPkgManagers"];
}

- (void)resetSettings
{
    [_preferenceManager removePreferenceValueForKey:@"verboseLogsEnabled"];
    [_preferenceManager removePreferenceValueForKey:@"tweakInjectionEnabled"];
    [self resetPackageManagers];
}

- (void)setPackageManager:(NSString*)key enabled:(BOOL)enabled
{
    NSMutableArray *pkgManagers = [self enabledPackageManagerKeys].mutableCopy;
    
    if (enabled && ![pkgManagers containsObject:key]) {
        [pkgManagers addObject:key];
    }
    else if (!enabled && [pkgManagers containsObject:key]) {
        [pkgManagers removeObject:key];
    }

    [_preferenceManager setPreferenceValue:pkgManagers forKey:@"enabledPkgManagers"];
}

- (BOOL)isDebug
{
    NSNumber *debug = [_preferenceManager preferenceValueForKey:@"verboseLogsEnabled"];
    return debug == nil ? NO : [debug boolValue];
}

- (BOOL)enableTweaks
{
    NSNumber *tweaks = [_preferenceManager preferenceValueForKey:@"tweakInjectionEnabled"];
    return tweaks == nil ? YES : [tweaks boolValue];
}

- (void)sendLog:(NSString*)log debug:(BOOL)debug update:(BOOL)update
{
    if (!self.logView || !log)
        return;

    [_logLock lock];

    [self.logRecord addObject:log];

    BOOL isDebug = self.logView.class == DODebugLogView.class;
    if (debug && !isDebug) {
        [_logLock unlock];
        return;
    }
        
    
    if (update) {
        if ([self.logView respondsToSelector:@selector(updateLog:)]) {
            [self.logView updateLog:log];
        }
    }
    else {
        [self.logView showLog:log];
    }
    [_logLock unlock];
}

- (void)sendLog:(NSString*)log debug:(BOOL)debug
{
    [self sendLog:log debug:debug update:NO];
}

- (void)shareLogRecordFromView:(UIView *)sourceView
{
    if (self.logRecord.count == 0)
        return;

    NSString *log = [self.logRecord componentsJoinedByString:@"\n"];
    UIActivityViewController *activityViewController = [[UIActivityViewController alloc] initWithActivityItems:@[log] applicationActivities:nil];
    activityViewController.popoverPresentationController.sourceView = sourceView;
    activityViewController.popoverPresentationController.sourceRect = sourceView.bounds;
    [[UIApplication sharedApplication].keyWindow.rootViewController presentViewController:activityViewController animated:YES completion:nil];
}

- (void)completeJailbreak
{
    if (!self.logView)
        return;

    [self.logView didComplete];
}

- (void)observeFileDescriptor:(int)fd withCallback:(void (^)(char *line))callbackBlock
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int stdout_pipe[2];
        int stdout_orig[2];
        if (pipe(stdout_pipe) != 0 || pipe(stdout_orig) != 0) {
            return;
        }

        dup2(fd, stdout_orig[1]);
        close(stdout_orig[0]);
        
        dup2(stdout_pipe[1], fd);
        close(stdout_pipe[1]);
        
        char cur = 0;
        char line[1024];
        int line_index = 0;
        ssize_t bytes_read;

        while ((bytes_read = read(stdout_pipe[0], &cur, sizeof(cur))) > 0) {
            @autoreleasepool {
                write(stdout_orig[1], &cur, bytes_read);

                if (cur == '\n') {
                    line[line_index] = '\0';
                    callbackBlock(line);
                    line_index = 0;
                } else {
                    if (line_index < sizeof(line) - 1) {
                        line[line_index++] = cur;
                    }
                }
            }
        }
        close(stdout_pipe[0]);
    });
}

- (void)startLogCapture
{
    [self observeFileDescriptor:STDOUT_FILENO withCallback:^(char *line) {
        NSString *str = [NSString stringWithUTF8String:line];
        [self sendLog:str debug:YES];
    }];
    
    [self observeFileDescriptor:STDERR_FILENO withCallback:^(char *line) {
        NSString *str = [NSString stringWithUTF8String:line];
        [self sendLog:str debug:YES];
    }];
}

- (NSString *)localizedStringForKey:(NSString*)key
{
    NSString *candidate = NSLocalizedString(key, nil);
    if ([candidate isEqualToString:key]) {
        if (!_fallbackLocalizations) {
            _fallbackLocalizations = [NSDictionary dictionaryWithContentsOfFile:[[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"en.lproj/Localizable.strings"]];
        }
        candidate = _fallbackLocalizations[key];
        if (!candidate) candidate = key;
    }
    return candidate;
}

- (UIImage *)renderBootLogo
{
    return [[[DOThemeManager sharedInstance] enabledTheme] generateBootLogo];
}

@end


NSString *DOLocalizedString(NSString *key)
{
    return [[DOUIManager sharedInstance] localizedStringForKey:key];
}


#pragma mark - DOJBDebugLog (development diagnostics)

static NSString *gDOPDebugLogPath;
static NSDate *gDOPDebugSessionStart;

@implementation DOJBDebugLog

+ (NSString *)documentsPath
{
    return [@(getenv("HOME")) stringByAppendingPathComponent:@"Documents"];
}

+ (nullable NSString *)logFilePath
{
    if (!gDOPDebugLogPath) {
        gDOPDebugLogPath = [[self documentsPath] stringByAppendingPathComponent:@"dopamine_debug.log"];
    }
    return gDOPDebugLogPath;
}

+ (void)logLine:(NSString *)line
{
    if (!line) return;
    NSString *path = [self logFilePath];
    if (!path) return;

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    NSString *stamp = [df stringFromDate:[NSDate date]];
    NSString *full = [NSString stringWithFormat:@"[%@] %@\n", stamp, line];

    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (fh) {
        [fh seekToEndOfFile];
        [fh writeData:[full dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    } else {
        [[full dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:NO];
    }
#ifdef DEBUG
    NSLog(@"[DOPDebug] %@", line);
#endif
}

+ (void)log:(NSString *)fmt, ...
{
    va_list args;
    va_start(args, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);
    [self logLine:line];
}

+ (void)startSession
{
    gDOPDebugSessionStart = [NSDate date];
    NSString *path = [self logFilePath];
    [@"" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil];
    [self logLine:@"========== DOPAMINE DEBUG SESSION START =========="];
    [self logEnvironment];
    [self logExploitSelection];
}

+ (void)finalizeSession
{
    NSTimeInterval elapsed = gDOPDebugSessionStart ? [[NSDate date] timeIntervalSinceDate:gDOPDebugSessionStart] : 0;
    [self log:[NSString stringWithFormat:@"Session finished, elapsed %.2fs", elapsed]];
    [self logLine:@"========== DOPAMINE DEBUG SESSION END =========="];
}

+ (void)logError:(NSError *)error atStage:(NSString *)stage
{
    [self log:@"ERROR at stage=%@ code=%ld domain=%@ description=%@",
        stage, (long)error.code, error.domain, error.localizedDescription];
}

+ (void)logEnvironment
{
    struct utsname u;
    uname(&u);

    NSString *kernelVersion = [NSString stringWithUTF8String:u.version];
    NSString *release = [NSString stringWithUTF8String:u.release];
    NSString *machine = [NSString stringWithUTF8String:u.machine];

    cpu_subtype_t fam = 0;
    size_t famSize = sizeof(fam);
    sysctlbyname("hw.cpufamily", &fam, &famSize, NULL, 0);

    NSString *osVer = NSProcessInfo.processInfo.operatingSystemVersionString;
    NSString *build = nil;
    char b[64] = {0}; size_t bl = sizeof(b) - 1;
    if (sysctlbyname("kern.osversion", b, &bl, NULL, 0) == 0) {
        build = [NSString stringWithUTF8String:b];
    }

    [self logLine:@"-- ENVIRONMENT --"];
    [self log:@"model=%@ cpuFamily=0x%x build=%@ os=%@", machine, (unsigned)fam, build ?: @"?", osVer];
    [self log:@"kernel.release=%@ kernel.version=%@", release, kernelVersion];

    NSString *xnu = @"?";
    NSRange r = [kernelVersion rangeOfString:@"xnu-"];
    if (r.location != NSNotFound) {
        NSString *tail = [kernelVersion substringFromIndex:r.location];
        NSArray *parts = [tail componentsSeparatedByString:@"~"];
        xnu = parts.firstObject ?: tail;
    }
    [self log:@"xnu=%@", xnu];

    // SPTM / TXM presence from environment manager (if available)
    DOEnvironmentManager *em = [DOEnvironmentManager sharedManager];
    [self log:@"isArm64e=%d hasSPTM=%d hasPAC=%d isJailbroken=%d",
        em.isArm64e, em.isSPTM, em.isPACBypassRequired, em.isJailbroken];
}

+ (void)logExploitSelection
{
    [self logLine:@"-- EXPLOIT SELECTION --"];
    DOExploitManager *mgr = [DOExploitManager sharedManager];

    NSArray *types = @[
        @{@"name": @"KERNEL", @"exploit": [mgr preferredKernelExploit] ?: [NSNull null]},
        @{@"name": @"PAC",    @"exploit": [mgr preferredPACBypass] ?: [NSNull null]},
        @{@"name": @"PPL",    @"exploit": [mgr preferredPPLBypass] ?: [NSNull null]},
    ];
    for (NSDictionary *entry in types) {
        id obj = entry[@"exploit"];
        if ([obj isKindOfClass:[DOExploit class]]) {
            DOExploit *e = (DOExploit *)obj;
            [self log:@"%@ selected: %@ (identifier=%@ priority=%lu type=%d)",
                entry[@"name"], e.displayName, e.identifier,
                (unsigned long)e.priority, (int)e.type];
        } else {
            [self log:@"%@ selected: <NONE>", entry[@"name"]];
        }
    }

    [self logLine:@"-- ALL AVAILABLE EXPLOITS --"];
    for (DOExploit *e in [mgr allExploits]) {
        [self log:@"name=%@ id=%@ type=%d priority=%lu supported=%d",
            e.displayName, e.identifier, (int)e.type, (unsigned long)e.priority, e.isSupported];
    }
}


