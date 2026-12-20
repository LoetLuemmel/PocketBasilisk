//
//  PocketBasiliskBoot.swift - PocketBasilisk
//
//  PocketShaver loads its settings when its preferences screen opens before the
//  emulator boots (PreferencesModel.init). PocketBasilisk boots straight from
//  basilisk_prefs.txt, so it does the same loading here, before Basilisk II starts:
//  the network settings create and keep this Mac's Ethernet address, and the
//  miscellaneous settings decide touch versus mouse-passthrough input.
//

import Foundation

@objcMembers
class PocketBasiliskBoot: NSObject {
	@MainActor
	static func prepareSettings() {
		_ = MonitorResolutionManager.shared
		NetworkSettings.initIfNeeded()
		objc_update_sdl_ipad_mouse_setting(MiscellaneousSettings.current.iPadMousePassthrough)
	}
}
