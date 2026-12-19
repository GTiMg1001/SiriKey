#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface SiriState : NSObject
+ (BOOL)canSetTyping;
+ (BOOL)typing;
+ (BOOL)useTyping:(BOOL)enabled;
+ (NSInteger)aiAvailable;
+ (NSInteger)assistantEnabled;
@end
NS_ASSUME_NONNULL_END
