/*
 *  pb_stubs.mm - PocketBasilisk proof of concept
 *
 *  The shared Basilisk II sources in this tree call into PocketShaver's Swift UI,
 *  Metal compositor and graphics acceleration (gfxaccel). A plain-SDL build has
 *  none of that, so these are no-op stand-ins with neutral defaults.
 *
 *  Linkage follows the undefined symbols of the link: the C ones in extern "C",
 *  the C++ ones mangled.
 */

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include <stdint.h>
#include <stdlib.h>
#include <vector>

typedef uint8_t uint8;

// adb.cpp (C++ linkage)
void ADBConfigure(int new_screen_width, int new_screen_height, int new_double_click_mouse_move_tolerance);
void ADBSetTouchInput(bool is_on);

/* ---------- C linkage ---------- */
extern "C" {

// Metal compositor (gfxaccel/include/metal_compositor.h): never initialised here
int  MetalCompositorInit(int, int, int, int, int, void *, uint32_t) { return -1; }
int  MetalCompositorResize(int, int, int, int, int, void *, uint32_t) { return -1; }
int  MetalCompositorIsInitialized(void) { return 0; }
void MetalCompositorPresent(void) {}
void MetalCompositorRefreshPresentRect(void) {}
void MetalCompositorShutdown(void) {}
void MetalCompositorUpdatePalette(const uint8_t *, int) {}

int32_t gfxaccel_resources_init(void) { return 0; }
void    gfxaccel_resources_shutdown(void) {}
int32_t dmc_record_palette_change(void) { return 0; }
bool    DSpInstallHooksSweepComplete(void) { return true; }

// Overlay / haptics (Swift)
void objc_initOverlayViewController(void) {}
void objc_mousedownHapticFeedback(void) {}
void objc_reportRelativeMouseModeDisabled(void) {}
void objc_reportRelativeMouseModeEnabled(void) {}
// PocketShaver's overlay normally configures touch input here (OverlayViewControllerObjC.mm):
// finger taps count as touch, and jitter of up to 10 iPad points after a tap is ignored,
// so a double tap stays on one spot and the Finder sees a double-click.
void objc_reportVideoSize(unsigned short width, unsigned short height, unsigned int)
{
	CGFloat points = UIScreen.mainScreen.bounds.size.width;
	int tolerance = points > 0 ? (int)lround(10.0 * width / points) : 10;
	ADBConfigure(width, height, tolerance < 4 ? 4 : tolerance);
	ADBSetTouchInput(true);
}


} // extern "C"

/* ---------- C++ linkage ---------- */
bool nqd_metal_available = false;
void NQDMetalCleanup(void) {}
void NQDMetalFlush(void) {}
bool RaveIsRegistered(void) { return true; }

// Settings (MiscellaneousSettingsObjCCppHeader.h): plain absolute mouse, sound on
int  objc_getFrameRateSetting(void) { return 60; }
bool objc_getIPadMousePassthroughOn(void) { return false; }
bool objc_getMuteInSilentMode(void) { return false; }
bool objc_getRelateiveMouseModeSettingIsAlwaysOn(void) { return false; }
bool objc_getRelateiveMouseModeSettingIsAutomatic(void) { return false; }
bool objc_getRelativeMouseTapToClick(void) { return false; }
bool objc_getShouldBootInRelativeMouseMode(void) { return false; }
bool objc_getSoundDisabled(void) { return false; }
void objc_reportRelativeMouseModeCapability(void) {}
void cpp_toggle_relative_mouse_on_main(void) {}
void objc_performRightClick(void) {}
void objc_reportFrameRender(void) {}
void objc_displayPreferencesDuringEmulationOnMain(void) {}
void objc_resize_catalyst_window_for_guest(int, int) {}

struct MonitorResolution { int width; int height; int index; MonitorResolution(int, int, int); };
MonitorResolution::MonitorResolution(int w, int h, int i) : width(w), height(h), index(i) {}
std::vector<MonitorResolution> objc_getAllMonitorResolutions(void) { return std::vector<MonitorResolution>(); }

void install_audio_session_no_duck_hook(void) {}

// Network (NetworkSettingsObjCCppHeader.h, BonjourManagerObjCCppHeader.h): always slirp
bool objc_getNetworkServiceTypeIsBonjour() { return false; }
void objc_bonjourSendData(uint8 *, int) {}
void objc_reportBytesTransferred(int) {}

// A fixed, locally administered MAC address ("PB" + 4 bytes), the same on every launch,
// so the guest's DHCP lease and AppleTalk node stay stable.
void objc_fetchHardwareAddressData(uint8 *p)
{
	static const uint8 mac[6] = {0x52, 0x42, 0x00, 0x68, 0x6b, 0x01};
	memcpy(p, mac, 6);
}

const char *document_directory()
{
	static char path[1024];
	if (!path[0]) {
		NSString *d = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
		strlcpy(path, d.fileSystemRepresentation, sizeof(path));
	}
	return path;
}

// macOS-only parts of sys_unix.cpp (sys_darwin.cpp needs IOKit)
void DarwinSysInit(void) {}
void DarwinSysExit(void) {}
void DarwinAddFloppyPrefs(void) {}
void DarwinAddSerialPrefs(void) {}
bool DarwinCDReadTOC(char *, uint8 *) { return false; }
