#import <Foundation/Foundation.h>
#import <objc/message.h>
#include <stdio.h>

int main(int argc, const char **argv) {
    if (argc != 3) return 2;
    @autoreleasepool {
        NSString *developer = @(argv[1]);
        NSError *error = nil;
        for (NSString *path in @[
            [developer stringByAppendingPathComponent:@"Library/PrivateFrameworks/CoreSimulator.framework"],
            @"/Library/Developer/PrivateFrameworks/CoreSimulator.framework"
        ]) {
            if ([[NSBundle bundleWithPath:path] loadAndReturnError:&error]) break;
        }
        Class cls = NSClassFromString(@"SimServiceContext");
        SEL selector = NSSelectorFromString(@"sharedServiceContextForDeveloperDir:error:");
        id context = nil;
        if ([cls respondsToSelector:selector]) {
            context = ((id (*)(id, SEL, id, NSError **))objc_msgSend)(cls, selector, developer, &error);
        } else {
            selector = NSSelectorFromString(@"serviceContextForDeveloperDir:connectionType:error:");
            if ([cls respondsToSelector:selector]) {
                context = ((id (*)(id, SEL, id, long long, NSError **))objc_msgSend)(cls, selector, developer, 0, &error);
            }
        }
        SEL deviceSet = NSSelectorFromString(@"defaultDeviceSetWithError:");
        if (![context respondsToSelector:deviceSet]) {
            NSLog(@"CoreSimulator context unavailable: %@", error);
            return 1;
        }
        id devices = ((id (*)(id, SEL, NSError **))objc_msgSend)(context, deviceSet, &error);
        for (id device in [devices valueForKey:@"availableDevices"]) {
            NSUUID *uuid = [device valueForKey:@"UDID"];
            if ([uuid.UUIDString caseInsensitiveCompare:@(argv[2])] != NSOrderedSame) continue;
            SEL warn = NSSelectorFromString(@"simulateMemoryWarning");
            if (![device respondsToSelector:warn]) return 1;
            ((void (*)(id, SEL))objc_msgSend)(device, warn);
            puts("CoreSimulator SimDevice.simulateMemoryWarning called");
            return 0;
        }
        NSLog(@"Simulator %@ unavailable: %@", @(argv[2]), error);
        return 1;
    }
}
