#import <Foundation/Foundation.h>

// Query only identifiers already managed by Leaf. A saved IPA isn't proof of installation.
@interface NSObject (LeafApplicationProxy)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (id)appState;
- (BOOL)isInstalled;
- (BOOL)isPlaceholder;
- (NSString *)shortVersionString;
@end

NSString *LeafInstalledVersion(NSString *identifier) {
    Class proxyClass = NSClassFromString(@"LSApplicationProxy");
    if (![proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) return nil;
    @try {
        id proxy = [proxyClass applicationProxyForIdentifier:identifier];
        id state = [proxy respondsToSelector:@selector(appState)] ? [proxy appState] : nil;
        if (![state respondsToSelector:@selector(isInstalled)]) state = proxy;
        if (![state respondsToSelector:@selector(isInstalled)] || ![state isInstalled]) return nil;
        if ([proxy respondsToSelector:@selector(isPlaceholder)] && [proxy isPlaceholder]) return nil;
        if (![proxy respondsToSelector:@selector(shortVersionString)]) return nil;
        NSString *version = [proxy shortVersionString];
        return version.length ? version : nil;
    } @catch (NSException *exception) {
        return nil;
    }
}
