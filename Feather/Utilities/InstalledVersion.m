#import <Foundation/Foundation.h>

// Query only identifiers already managed by Leaf. A saved IPA isn't proof of installation.
@interface NSObject (LeafApplicationProxy)
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
+ (id)defaultWorkspace;
- (BOOL)applicationIsInstalled:(NSString *)identifier;
- (id)appState;
- (BOOL)isInstalled;
- (BOOL)isPlaceholder;
- (NSString *)shortVersionString;
@end

BOOL LeafIsInstalled(NSString *identifier, NSString **version) {
    @try {
        Class proxyClass = NSClassFromString(@"LSApplicationProxy");
        id proxy = [proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]
            ? [proxyClass applicationProxyForIdentifier:identifier] : nil;
        if ([proxy respondsToSelector:@selector(isPlaceholder)] && [proxy isPlaceholder]) return NO;
        id state = [proxy respondsToSelector:@selector(appState)] ? [proxy appState] : nil;
        BOOL installed = ([state respondsToSelector:@selector(isInstalled)] && [state isInstalled]) ||
                         ([proxy respondsToSelector:@selector(isInstalled)] && [proxy isInstalled]);
        if (!installed) {
            Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
            id workspace = [workspaceClass respondsToSelector:@selector(defaultWorkspace)]
                ? [workspaceClass defaultWorkspace] : nil;
            installed = [workspace respondsToSelector:@selector(applicationIsInstalled:)] &&
                        [workspace applicationIsInstalled:identifier];
        }
        if (installed && version && [proxy respondsToSelector:@selector(shortVersionString)]) {
            NSString *value = [proxy shortVersionString];
            if (value.length) *version = value;
        }
        return installed;
    } @catch (NSException *exception) {
        return NO;
    }
}
