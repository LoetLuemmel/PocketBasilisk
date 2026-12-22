//
//  Untitled.swift
//  SheepShaver_Xcode8
//
//  Created by Carl Björkman on 2025-09-02.
//

import Combine
import NotificationCenter
import UIKit
import UserNotifications

enum PreferencesError: Error {
	case romFileMissing
	case noMountedDiskFiles
}

enum PreferencesChange {
	case changeRequiringRestartBeforeBootMade
	case changeRequiringRestartAfterBootMade
	case alwaysLandscapeModeOptionToggled
	case selectedResolutionsChanged
	case frameRateSettingChanged
	case iPadMouseEnabledChanged
	case gamepadLayoutsDidUpdate
}

/// PocketBasilisk (Basilisk II for the 68k Macs, BasiliskII/src/iOS) builds this UI too, with the
/// Swift condition POCKETBASILISK. Its emulator settings (ROM, disks, RAM, screen, CPU) live in
/// Documents/basilisk_prefs.txt, so its settings screen shows only the interface settings and never
/// writes SheepShaver's emulator preferences.
enum AppVariant {
#if POCKETBASILISK
	static let isPocketBasilisk = true
	static let appName = "PocketBasilisk"
#else
	static let isPocketBasilisk = false
	static let appName = "PocketShaver"
#endif

	/// PocketBasilisk's control port (BasiliskII/src/iOS/pb_control.mm) runs only while this
	/// UserDefaults switch is on; off by default.
	static let controlPortKey = "PocketBasiliskControlPort"
}

/// Touch and keyboard switches under Advanced > UI options, kept in UserDefaults and read
/// where they act, so a change takes effect at once. Both are on unless switched off.
enum InputOptions {
	static let pinchZoomKey = "InputPinchZoom"
	static let longKeyPressKey = "InputLongKeyPress"

	/// Two fingers pinch to zoom the Mac screen (GestureInputView, OverlayViewController).
	static var pinchZoom: Bool {
		get { UserDefaults.standard.object(forKey: pinchZoomKey) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: pinchZoomKey) }
	}

	/// On-screen keyboard keys are held 30 ms instead of 5 ms (InputInteractionModel).
	static var longKeyPress: Bool {
		get { UserDefaults.standard.object(forKey: longKeyPressKey) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: longKeyPressKey) }
	}
}

/// Rows of PocketBasilisk's "Emulated Mac" section in the General tab. The cells and the
/// basilisk_prefs.txt access live in BasiliskII/src/iOS/PocketBasiliskSettings.swift.
enum BasiliskSettingRow: Hashable {
	case rom
	case model
	case cpu
	case ram
	case screen
}

class PreferencesModel {

	let mode: PreferencesLaunchMode

	let changeSubject = PassthroughSubject<PreferencesChange, Never>()

	var needsRestart = false

	init(
		mode: PreferencesLaunchMode
	) {
		self.mode = mode

		Task { @MainActor in
			_ = MonitorResolutionManager.shared
			NetworkSettings.initIfNeeded()
			objc_update_sdl_ipad_mouse_setting(MiscellaneousSettings.current.iPadMousePassthrough)
			UNUserNotificationCenter.current().removeAllDeliveredNotifications()
			// No on-screen gamepad on Mac, so skip the costly thumbnail preload.
			if UIDevice.deviceType != .mac {
				GamepadThumbnailCache.shared.preloadImages()
			}
		}
	}

	@MainActor
	func validate() throws {
#if POCKETBASILISK
		// Basilisk II's "rom" entry (relative to Documents, or a full path) and its disk list
		let documents = FileManager.documentUrl.path
		guard let rom = objc_findString("rom"),
			  FileManager.default.fileExists(atPath: rom.hasPrefix("/") ? rom : (documents as NSString).appendingPathComponent(rom)) else {
			throw PreferencesError.romFileMissing
		}
		PocketBasiliskPrefs.syncDisksFromPrefs()
		guard DiskManager.shared.diskArray.contains(where: { $0.isEnabled }) else {
			throw PreferencesError.noMountedDiskFiles
		}
		return
#endif
		let romUrl = RomManager.shared.romUrl
		let hasRomFile = FileManager.default.fileExists(atPath: romUrl.path)
		guard hasRomFile else {
			throw PreferencesError.romFileMissing
		}

		let hasMountedDiskFiles = !DiskManager.shared.diskArray.filter({ $0.isEnabled }).isEmpty
		guard hasMountedDiskFiles else {
			throw PreferencesError.noMountedDiskFiles
		}
	}
}
