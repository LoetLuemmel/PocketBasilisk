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
bool    DSpHostBridge_GetActiveFullscreen(void) { return false; }
void    gfxaccel_handle_background_enter(void) {}
void    gfxaccel_handle_foreground_enter(void) {}
void    gfxaccel_handle_memory_warning(void) {}
void    MetalCompositorApplyFilterModeFromPrefs(void) {}

// Overlay / haptics (Swift)


} // extern "C"

/* ---------- C++ linkage ---------- */
bool nqd_metal_available = false;
void NQDMetalCleanup(void) {}
void NQDMetalFlush(void) {}
bool RaveIsRegistered(void) { return true; }

// Settings (MiscellaneousSettingsObjCCppHeader.h): plain absolute mouse, sound on



// Network (NetworkSettingsObjCCppHeader.h, BonjourManagerObjCCppHeader.h): always slirp




// PocketShaver's ROM validator decodes PowerPC ROMs with SheepShaver's patcher.
// A 68k ROM is a different thing; Basilisk II checks it itself when it boots.
bool test_patchability(int) { return true; }
bool validate_rom(const char *, int) { return true; }
extern "C" NSUInteger validateROMType(NSString *) { return 6; }   // RomTypeNewWorld: PocketShaver's "usable ROM" case
extern "C" BOOL validateROM(NSString *) { return YES; }
