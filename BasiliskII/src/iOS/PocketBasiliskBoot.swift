//
//  PocketBasiliskBoot.swift - PocketBasilisk
//
//  PocketShaver loads its settings when its preferences screen opens before the
//  emulator boots (PreferencesModel.init). PocketBasilisk boots straight from
//  basilisk_prefs.txt, so it does the same loading here, before Basilisk II starts:
//  the network settings create and keep this Mac's Ethernet address, and the
//  miscellaneous settings decide touch versus mouse-passthrough input.
//
//  Network: slirp (IP only) unless Documents/tunnel.txt exists ("<bridge IPv4> <UDP port>").
//  Then the guest's Ethernet frames go through PocketShaver's LAN tunnel to a bridge on a
//  computer's wired LAN (AppleBridge host/tools/pocketshaver_tunnel.py): DHCP from the
//  real LAN, AppleTalk zones and AppleShare servers in the Chooser. PocketBasilisk has no
//  network preferences screen, so the file alone decides; nothing is saved.
//

import Foundation

@objcMembers
class PocketBasiliskBoot: NSObject {
	@MainActor
	static func prepareSettings() {
		_ = MonitorResolutionManager.shared
		NetworkSettings.initIfNeeded()
		objc_update_sdl_ipad_mouse_setting(MiscellaneousSettings.current.iPadMousePassthrough)

		// The on-screen keyboard leaves the screen where it is (PocketShaver's "Keyboard auto
		// offset: Top"); its default "Middle" scrolled the Mac's screen up, away from text at
		// the top. A three-finger drag still moves the screen by hand. No settings screen here.
		if MiscellaneousSettings.current.keyboardAutoOffsetSetting != .top {
			MiscellaneousSettings.current.set(keyboardAutoOffsetSetting: .top)
		}

		let tunnelConfig = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("tunnel.txt")
		let useTunnel = FileManager.default.fileExists(atPath: tunnelConfig.path)
		NetworkSettingsCachedSettings.serviceType = useTunnel ? .bonjour : .slirp
		NSLog("PocketBasilisk: network %@", useTunnel ? "LAN tunnel (tunnel.txt)" : "slirp")
	}
}
