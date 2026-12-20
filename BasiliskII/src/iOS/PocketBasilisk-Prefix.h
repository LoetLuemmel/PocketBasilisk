/*
 *  PocketBasilisk-Prefix.h - PocketBasilisk build
 *
 *  Modules are off in this target (slirp's own netinet structures clash with the
 *  SDK's). The generated PocketShaver-Swift-ObjCHeader.h then imports no frameworks
 *  itself, so every Objective-C file gets the ones it names here.
 */
#ifdef __OBJC__
#import <UIKit/UIKit.h>
#import <MultipeerConnectivity/MultipeerConnectivity.h>
#import <AVFoundation/AVFoundation.h>
#endif
