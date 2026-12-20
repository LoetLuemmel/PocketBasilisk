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
//  real LAN, AppleTalk zones and AppleShare servers in the Chooser. Without the file the
//  settings screen's Network tab decides (slirp or Bonjour LAN); the file overrides it and
//  is not saved as a setting.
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
		// the top. A three-finger drag still moves the screen by hand. Set once, as the default:
		// the settings screen (General) can change it afterwards.
		let offsetDefaultKey = "PocketBasiliskKeyboardAutoOffsetDefaulted"
		if !UserDefaults.standard.bool(forKey: offsetDefaultKey) {
			MiscellaneousSettings.current.set(keyboardAutoOffsetSetting: .top)
			UserDefaults.standard.set(true, forKey: offsetDefaultKey)
		}

		let tunnelConfig = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
			.appendingPathComponent("tunnel.txt")
		let useTunnel = FileManager.default.fileExists(atPath: tunnelConfig.path)
		if useTunnel {
			NetworkSettingsCachedSettings.serviceType = .bonjour
		}
		NSLog("PocketBasilisk: network %@", useTunnel ? "LAN tunnel (tunnel.txt)" :
			NetworkSettingsCachedSettings.serviceType == .bonjour ? "Bonjour LAN" : "slirp")
	}
}
