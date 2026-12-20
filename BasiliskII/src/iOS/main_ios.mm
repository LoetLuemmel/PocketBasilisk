/*
 *  main_ios.mm - PocketBasilisk proof of concept: iOS entry point for Basilisk II
 *
 *  SDL's UIKit delegate owns the run loop; it calls pb_sdl_main once the app has
 *  finished launching, which hands over to Basilisk II's Unix main() (compiled
 *  as basilisk_main).
 *
 *  Everything lives in the app's Documents folder, which the Files app shows:
 *    basilisk_prefs.txt   prefs (created on first launch, edit freely)
 *    *.ROM / *.rom        68k ROM image (first one found)
 *    *.dsk *.img *.hfv *.dmg *.iso   disk images (all found are mounted)
 *    Share/               shared folder (extfs)
 */

#import <UIKit/UIKit.h>
#include <SDL.h>
#include <SDL_main.h>
#include <string>
#include <vector>
#include <unistd.h>
#import <AVFoundation/AVFoundation.h>
#include <atomic>
#import "PocketShaver-Swift-ObjCHeader.h"

int basilisk_main(int argc, char **argv);   // Unix/main_unix.cpp
void pb_start_control_port(void);           // pb_control.mm
extern "C" void objc_initOverlayViewController(void);   // PocketShaver's OverlayViewControllerObjC.mm


/*
 *  Audio session, off the main thread
 *
 *  The first [AVAudioSession sharedInstance] is an XPC call to audiomxd. When that
 *  daemon hangs it never returns, and the 68k CPU runs on the main thread here: a
 *  boot that waits for it hangs, and iOS kills the app. So the session is set up on
 *  a background thread. Two things wait for it, not the boot:
 *   - the host sound device (SDL/audio_sdl.cpp asks pb_audio_session_ready()),
 *   - PocketShaver's touch overlay, which reads the session's output volume on the
 *     main thread as it is created.
 *  If audiomxd never answers, the Mac still runs, silent and without the overlay.
 */

static std::atomic<bool> audio_session_ready(false);
static std::atomic<bool> overlay_requested(false);
static std::atomic<bool> overlay_injected(false);

bool pb_audio_session_ready(void)
{
	return audio_session_ready.load();
}

static void inject_overlay_if_due(void)
{
	if (audio_session_ready.load() && overlay_requested.load() && !overlay_injected.exchange(true))
		dispatch_async(dispatch_get_main_queue(), ^{ objc_initOverlayViewController(); });
}

// Basilisk's main_unix.cpp, after InitAll()
void pb_init_overlay_when_audio_ready(void)
{
	overlay_requested = true;
	inject_overlay_if_due();
}

static void start_audio_session(void)
{
	CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		(void)[AVAudioSession sharedInstance];
		fprintf(stderr, "PocketBasilisk: audio session ready after %.0f ms\n", (CFAbsoluteTimeGetCurrent() - start) * 1000);
		audio_session_ready = true;
		inject_overlay_if_due();
	});
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		if (!audio_session_ready.load())
			fprintf(stderr, "PocketBasilisk: audio session (audiomxd) not answering after 5 s: no sound and no touch overlay until it does\n");
	});
}

// SDL/audio_sdl.cpp: the host sound device only while the app is active (see there)
extern void audio_set_app_active(bool active);

static void watch_app_activity(void)
{
	NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
	[nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:nil
				usingBlock:^(NSNotification *) { audio_set_app_active(false); }];
	[nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
				usingBlock:^(NSNotification *) { audio_set_app_active(true); }];
	[nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil
				usingBlock:^(NSNotification *) { audio_set_app_active(false); }];
}

static NSString *documents_dir(void)
{
	return NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
}

static void write_default_prefs(NSString *docs, NSString *prefsPath)
{
	NSFileManager *fm = NSFileManager.defaultManager;
	NSArray<NSString *> *files = [[fm contentsOfDirectoryAtPath:docs error:nil] sortedArrayUsingSelector:@selector(compare:)];
	NSMutableString *p = [NSMutableString string];
	[p appendString:@"# PocketBasilisk proof of concept - Basilisk II prefs\n"];
	NSString *rom = nil;
	for (NSString *f in files) {
		NSString *ext = f.pathExtension.lowercaseString;
		if (!rom && ([ext isEqualToString:@"rom"] || [f.lowercaseString containsString:@"rom"]) &&
		    ![ext isEqualToString:@"txt"])
			rom = f;
	}
	[p appendFormat:@"rom %@\n", (rom ?: @"Mac.ROM")];
	for (NSString *f in files) {
		NSString *ext = f.pathExtension.lowercaseString;
		if ([@[@"dsk", @"img", @"hfv", @"dmg", @"hda", @"image"] containsObject:ext])
			[p appendFormat:@"disk %@\n", f];
		else if ([ext isEqualToString:@"iso"] || [ext isEqualToString:@"toast"])
			[p appendFormat:@"cdrom %@\n", f];
	}
	NSString *share = [docs stringByAppendingPathComponent:@"Share"];
	[fm createDirectoryAtPath:share withIntermediateDirectories:YES attributes:nil error:nil];
	[p appendFormat:@"extfs %@\n", share];   // absolute; repaired after reinstalls
	[p appendString:
		@"screen dga/1024/768\n"   // fullscreen: SDL hides the iOS status bar only then

		 "ramsize 67108864\n"
		 "modelid 5\n"
		 "cpu 4\n"
		 "fpu true\n"
		 "jit false\n"
		 "frameskip 1\n"
		 "nosound false\n"

		 "nocdrom false\n"
		 "nogui true\n"
		 "keycodes false\n"
		 "bootdrive 0\n"
		 "bootdriver 0\n"
		 "idlewait true\n"
		 "ether slirp\n"];
	[p writeToFile:prefsPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Paths in the prefs are relative to Documents (the working directory). Older or
// hand-written prefs may hold absolute paths into the app container, whose UUID
// changes with every reinstall: point those at the current Documents folder.
static void repair_container_paths(NSString *docs, NSString *prefsPath)
{
	NSString *text = [NSString stringWithContentsOfFile:prefsPath encoding:NSUTF8StringEncoding error:nil];
	if (!text) return;
	NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
		@"/(private/)?var/mobile/Containers/Data/Application/[0-9A-F-]+/Documents" options:0 error:nil];
	NSString *fixed = [re stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length)
	                                          withTemplate:[NSRegularExpression escapedTemplateForString:docs]];
	if (![fixed isEqualToString:text])
		[fixed writeToFile:prefsPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static int pb_sdl_main(int argc, char *argv[])
{
	NSString *docs = documents_dir();
	NSString *prefsPath = [docs stringByAppendingPathComponent:@"basilisk_prefs.txt"];
	if (![NSFileManager.defaultManager fileExistsAtPath:prefsPath])
		write_default_prefs(docs, prefsPath);
	else
		repair_container_paths(docs, prefsPath);

	// Optional log file, so a launch without Xcode still leaves diagnostics
	NSString *logPath = [docs stringByAppendingPathComponent:@"basilisk_log.txt"];
	if (freopen(logPath.fileSystemRepresentation, "w", stderr)) setvbuf(stderr, NULL, _IONBF, 0);
	if (freopen(logPath.fileSystemRepresentation, "a", stdout)) setvbuf(stdout, NULL, _IOLBF, 0);

	setenv("HOME", docs.fileSystemRepresentation, 1);   // xpram and keycodes look here
	chdir(docs.fileSystemRepresentation);

	static std::string cfg;
	cfg = prefsPath.fileSystemRepresentation;
	std::vector<char *> args;
	args.push_back((char *)"BasiliskII");
	args.push_back((char *)"--config");
	args.push_back((char *)cfg.c_str());
	args.push_back(NULL);
	fprintf(stderr, "PocketBasilisk: prefs %s\n", cfg.c_str());
	[PocketBasiliskBoot prepareSettings];	// PocketShaver settings: Ethernet address, touch input
	start_audio_session();
	watch_app_activity();
	pb_start_control_port();
	return basilisk_main((int)args.size() - 1, args.data());
}

int main(int argc, char *argv[])
{
	return SDL_UIKitRunApp(argc, argv, pb_sdl_main);
}
