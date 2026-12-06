//
//  DOJBDebugLog.h
//  Dopamine — development diagnostics collector
//
//  Writes a structured, append-only log to <Documents>/dopamine_debug.log
//  on every jailbreak attempt. Intended for research/development on new
//  iOS versions (e.g. iOS 27.x / A18) where the shipped exploits and the
//  patchfinder do not yet support the kernel.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface DOJBDebugLog : NSObject

+ (void)startSession;
+ (void)log:(NSString *)fmt, ...;
+ (void)logLine:(NSString *)line;
+ (void)logError:(NSError *)error atStage:(NSString *)stage;
+ (void)logExploitSelection;
+ (void)logEnvironment;
+ (nullable NSString *)logFilePath;
+ (void)finalizeSession;

@end

NS_ASSUME_NONNULL_END
