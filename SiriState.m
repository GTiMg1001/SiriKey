#import "SiriState.h"
#import <dlfcn.h>

// Compatibility adapter for this Mac's Siri preferences. Keep all private
// selectors guarded and fail closed if macOS changes the preference bridge.
@protocol SiriPreferences27
+ (id)sharedPreferences;
+ (id)siriAvailability;
- (BOOL)isLinwoodCapableIgnoringUserSetting;
- (BOOL)isTypeToSiriEnabled;
- (void)setTypeToSiriEnabled:(BOOL)x;
- (BOOL)assistantIsEnabled;
@end

@implementation SiriState
+ (void)initialize {
    if (self != [SiriState class]) return;
    dlopen("/System/Library/PrivateFrameworks/AssistantServices.framework/AssistantServices", RTLD_LAZY | RTLD_LOCAL);
    dlopen("/System/Library/PrivateFrameworks/SiriFoundation.framework/SiriFoundation", RTLD_LAZY | RTLD_LOCAL);
}
+ (id<SiriPreferences27, NSObject>)settings {
    Class<SiriPreferences27, NSObject> c = (Class)NSClassFromString(@"SRFPreferences");
    if ([c respondsToSelector:@selector(sharedPreferences)]) return [c sharedPreferences];
    return nil;
}
+ (BOOL)canSetTyping {
    @try {
        id<SiriPreferences27, NSObject> obj = [self settings];
        return [obj respondsToSelector:@selector(isTypeToSiriEnabled)] && [obj respondsToSelector:@selector(setTypeToSiriEnabled:)];
    } @catch (NSException *e) { return NO; }
}
+ (BOOL)typing {
    @try { return self.canSetTyping && [[self settings] isTypeToSiriEnabled]; }
    @catch (NSException *e) { return NO; }
}
+ (BOOL)useTyping:(BOOL)enabled {
    @try {
        if (!self.canSetTyping) return NO;
        [[self settings] setTypeToSiriEnabled:enabled];
        return [self typing] == enabled;
    } @catch (NSException *e) { return NO; }
}
+ (NSInteger)assistantEnabled {
    @try {
        id<SiriPreferences27, NSObject> obj = [self settings];
        if ([obj respondsToSelector:@selector(assistantIsEnabled)]) return [obj assistantIsEnabled];
    } @catch (NSException *e) {}
    return -1;
}
+ (NSInteger)aiAvailable {
    @try {
        Class<SiriPreferences27, NSObject> c = (Class)NSClassFromString(@"AFSystemAssistantExperienceStatusManager");
        if ([c respondsToSelector:@selector(siriAvailability)]) {
            id<SiriPreferences27, NSObject> current = [c siriAvailability];
            if ([current respondsToSelector:@selector(isLinwoodCapableIgnoringUserSetting)]) return [current isLinwoodCapableIgnoringUserSetting];
        }
    } @catch (NSException *e) {}
    return -1;
}
@end
