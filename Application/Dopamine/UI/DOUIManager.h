//
//  DOUIManager.h
//  Dopamine
//
//  Created by tomt000 on 24/01/2024.
//

#import <Foundation/Foundation.h>
#import "DOLogViewProtocol.h"
#import "DODebugLogView.h"
#import "DOPreferenceManager.h"

NS_ASSUME_NONNULL_BEGIN

@class DOLogCapture;

@interface DOUIManager : NSObject
{
    DOPreferenceManager *_preferenceManager;
    NSDictionary *_fallbackLocalizations;
    NSLock *_logLock;
    NSMutableArray<NSString *> *_logRecord;
    DOLogCapture *_logCapture;
}

@property (nonatomic, readonly) NSString *bootlogoPath;
@property (atomic, retain) NSObject<DOLogViewProtocol> *logView;
@property (nonatomic, readonly) NSArray<NSString *> *logRecord;

+ (instancetype)sharedInstance;

- (BOOL)isDebug;
- (void)sendLog:(NSString*)log debug:(BOOL)debug update:(BOOL)update;
- (void)sendLog:(NSString*)log debug:(BOOL)debug;
- (void)completeJailbreak;
- (void)startLogCapture;
- (void)finishLogCapture:(dispatch_block_t)completion;
- (BOOL)isUpdateAvailable;
- (BOOL)environmentUpdateAvailable;
- (NSArray *)getLatestReleases;
- (NSString*)getLaunchedReleaseTag;
- (NSString*)getLatestReleaseTag;
- (NSArray *)getUpdatesInRange:(NSString *)start end:(NSString *)end;
- (bool)launchedReleaseNeedsManualUpdate;
- (NSArray*)availablePackageManagers;
- (NSArray*)enabledPackageManagerKeys;
- (NSArray*)enabledPackageManagers;
- (void)resetPackageManagers;
- (void)resetSettings;
- (void)setPackageManager:(NSString*)key enabled:(BOOL)enabled;
- (NSString *)localizedStringForKey:(NSString*)key;
- (UIImage *)renderBootLogo;

@end

NSString *DOLocalizedString(NSString *string);

NS_ASSUME_NONNULL_END
