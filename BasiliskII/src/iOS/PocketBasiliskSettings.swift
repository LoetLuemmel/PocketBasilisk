//
//  PocketBasiliskSettings.swift - PocketBasilisk
//
//  The emulator settings of PocketBasilisk's settings screen ("Emulated Mac" section of the
//  General tab, plus the disk list). They are Basilisk II's own preferences, read from and
//  written to Documents/basilisk_prefs.txt through PocketShaver's prefs bridge (PrefsObjC.mm:
//  Basilisk's live prefs, saved with SavePrefs() to the --config file). Basilisk reads them
//  only when it starts, so every change here takes effect at the next start.
//

import UIKit
import UniformTypeIdentifiers

enum PocketBasiliskPrefs {

	// MARK: Disks

	/// Mount switches of PocketShaver's disk list from the "disk" and "cdrom" entries.
	@MainActor
	static func syncDisksFromPrefs() {
		DiskManager.shared.loadDiskData()
		DiskManager.shared.setEnabled(
			diskFilenames: filenames(of: "disk"),
			cdFilenames: filenames(of: "cdrom")
		)
	}

	/// The mounted disks as "disk" / "cdrom" entries, relative to Documents (Basilisk runs
	/// there), so they survive the app's container moving on reinstall.
	@MainActor
	static func writeDisks() {
		while objc_findString("disk") != nil {
			objc_removeItem("disk")
		}
		while objc_findString("cdrom") != nil {
			objc_removeItem("cdrom")
		}
		for disk in DiskManager.shared.diskArray where disk.isEnabled {
			objc_addString(disk.type == .cd ? "cdrom" : "disk", disk.filename)
		}
		objc_savePrefs()
	}

	private static func filenames(of key: String) -> Set<String> {
		var names = Set<String>()
		var index: Int32 = 0
		while let value = objc_findStringWithIndex(key, index) {
			if !value.hasPrefix("/dev/") {
				names.insert((value as NSString).lastPathComponent)
			}
			index += 1
		}
		return names
	}

	// MARK: Emulated Mac

	struct Choice {
		let title: String
		let apply: () -> Void
		let isCurrent: Bool
	}

	/// Basilisk II's model IDs (Gestalt ID - 6) as its own GUI offers them.
	static let models: [(name: String, id: Int)] = [("Mac IIci", 5), ("Quadra 900", 14)]
	static let cpus: [(name: String, value: Int)] = [("68020", 2), ("68030", 3), ("68040", 4)]
	static let ramSizesMB = [8, 16, 32, 64, 128, 256, 512]

	static var screenSizes: [(width: Int, height: Int)] {
		var sizes = [(640, 480), (800, 600), (832, 624), (1024, 768), (1152, 870)]
		// The iPad's own size in points, landscape: the Mac fills the screen without scaling bars
		let bounds = UIScreen.main.bounds.size
		let native = (Int(max(bounds.width, bounds.height)), Int(min(bounds.width, bounds.height)))
		if !sizes.contains(where: { $0 == native }) {
			sizes.append(native)
		}
		return sizes.map { (width: $0.0, height: $0.1) }
	}

	static var currentScreen: (width: Int, height: Int)? {
		// "dga/W/H" or "win/W/H"
		guard let parts = objc_findString("screen")?.split(separator: "/"), parts.count == 3,
			  let w = Int(parts[1]), let h = Int(parts[2]) else { return nil }
		return (w, h)
	}

	static func save(_ change: () -> Void) {
		change()
		objc_savePrefs()
	}

	static func value(for row: BasiliskSettingRow) -> String {
		switch row {
		case .rom:
			return objc_findString("rom").map { ($0 as NSString).lastPathComponent } ?? "None"
		case .model:
			let id = objc_findInt32("modelid")
			return models.first { $0.id == id }?.name ?? "Model ID \(id)"
		case .cpu:
			let cpu = objc_findInt32("cpu")
			return cpus.first { $0.value == cpu }?.name ?? "CPU \(cpu)"
		case .ram:
			return "\(objc_findInt32("ramsize") / (1024 * 1024)) MB"
		case .screen:
			guard let s = currentScreen else { return objc_findString("screen") ?? "-" }
			return "\(s.width) × \(s.height)"
		}
	}

	static func choices(for row: BasiliskSettingRow) -> [Choice] {
		switch row {
		case .rom:
			let current = objc_findString("rom").map { ($0 as NSString).lastPathComponent }
			return romFilesInDocuments().map { name in
				Choice(title: name, apply: { save { objc_replaceString("rom", name) } }, isCurrent: name == current)
			}
		case .model:
			let id = objc_findInt32("modelid")
			return models.map { model in
				Choice(title: model.name, apply: { save { objc_replaceInt32("modelid", model.id) } }, isCurrent: model.id == id)
			}
		case .cpu:
			let cpu = objc_findInt32("cpu")
			return cpus.map { entry in
				Choice(title: entry.name, apply: { save { objc_replaceInt32("cpu", entry.value) } }, isCurrent: entry.value == cpu)
			}
		case .ram:
			let mb = objc_findInt32("ramsize") / (1024 * 1024)
			return ramSizesMB.map { size in
				Choice(title: "\(size) MB", apply: { save { objc_replaceInt32("ramsize", size * 1024 * 1024) } }, isCurrent: size == mb)
			}
		case .screen:
			let current = currentScreen
			return screenSizes.map { size in
				Choice(
					title: "\(size.width) × \(size.height)",
					apply: { save { objc_replaceString("screen", "dga/\(size.width)/\(size.height)") } },
					isCurrent: current.map { $0 == size } ?? false
				)
			}
		}
	}

	// MARK: 68k ROM files

	private static let romSizes = [64, 128, 256, 512, 1024].map { $0 * 1024 }

	/// A 68k Mac ROM: a power-of-two size of 64 KB to 1 MB, whose first long word is the sum
	/// of all following 16-bit words (the checksum the Mac's own ROM test uses).
	static func isMacRom(_ data: Data) -> Bool {
		guard romSizes.contains(data.count) else { return false }
		return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
			let bytes = raw.bindMemory(to: UInt8.self)
			let stored = UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3])
			var sum: UInt32 = 0
			var i = 4
			while i + 1 < bytes.count {
				sum &+= UInt32(bytes[i]) << 8 | UInt32(bytes[i + 1])
				i += 2
			}
			return sum == stored
		}
	}

	static func romFilesInDocuments() -> [String] {
		let documents = FileManager.documentUrl
		let names = (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
		return names.sorted().filter { name in
			let url = documents.appendingPathComponent(name)
			guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
				  romSizes.contains(size),
				  let data = try? Data(contentsOf: url) else { return false }
			return isMacRom(data)
		}
	}

	enum RomImportError: LocalizedError {
		case notARom
		var errorDescription: String? {
			"This file is not a 68k Mac ROM (64 KB to 1 MB with a valid checksum)."
		}
	}

	/// Copies a picked ROM into Documents (keeping its name unless taken by another file)
	/// and selects it.
	static func importRom(from url: URL) throws -> String {
		let data = try Data(contentsOf: url)
		guard isMacRom(data) else { throw RomImportError.notARom }

		let documents = FileManager.documentUrl
		var name = url.lastPathComponent
		var target = documents.appendingPathComponent(name)
		var counter = 2
		while let existing = try? Data(contentsOf: target), existing != data {
			name = "\(url.deletingPathExtension().lastPathComponent) \(counter)" +
				(url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)")
			target = documents.appendingPathComponent(name)
			counter += 1
		}
		if !FileManager.default.fileExists(atPath: target.path) {
			try data.write(to: target)
		}
		save { objc_replaceString("rom", name) }
		return name
	}
}

// MARK: - Cell

/// One setting: its name on the left, the current value as a pull-down menu on the right.
final class PocketBasiliskSettingCell: UITableViewCell, UIDocumentPickerDelegate {
	private let row: BasiliskSettingRow
	private weak var presenter: UIViewController?
	private let didChange: () -> Void

	private let titleLabel = UILabel()
	private let valueButton = UIButton(type: .system)

	init(row: BasiliskSettingRow, presenter: UIViewController, didChange: @escaping () -> Void) {
		self.row = row
		self.presenter = presenter
		self.didChange = didChange
		super.init(style: .default, reuseIdentifier: nil)

		backgroundColor = Colors.primaryBackground
		selectionStyle = .none

		titleLabel.translatesAutoresizingMaskIntoConstraints = false
		titleLabel.text = Self.title(for: row)
		titleLabel.font = .preferredFont(forTextStyle: .body)

		valueButton.translatesAutoresizingMaskIntoConstraints = false
		valueButton.showsMenuAsPrimaryAction = true
		valueButton.contentHorizontalAlignment = .trailing
		valueButton.titleLabel?.lineBreakMode = .byTruncatingMiddle

		contentView.addSubview(titleLabel)
		contentView.addSubview(valueButton)
		NSLayoutConstraint.activate([
			titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
			titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
			valueButton.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 16),
			valueButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
			valueButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
			valueButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
			valueButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 32)
		])
		titleLabel.setContentHuggingPriority(.required, for: .horizontal)
		titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

		refresh()
	}

	required init?(coder: NSCoder) { fatalError() }

	private static func title(for row: BasiliskSettingRow) -> String {
		switch row {
		case .rom: "ROM"
		case .model: "Model"
		case .cpu: "CPU"
		case .ram: "RAM"
		case .screen: "Screen"
		}
	}

	private func refresh() {
		valueButton.setTitle(PocketBasiliskPrefs.value(for: row) + " ▾", for: .normal)

		var actions: [UIMenuElement] = PocketBasiliskPrefs.choices(for: row).map { choice in
			UIAction(title: choice.title, state: choice.isCurrent ? .on : .off) { [weak self] _ in
				guard !choice.isCurrent else { return }
				choice.apply()
				self?.changed()
			}
		}
		if row == .rom {
			actions.append(UIMenu(options: .displayInline, children: [
				UIAction(title: "Import ROM file…", image: UIImage(systemName: "square.and.arrow.down")) { [weak self] _ in
					self?.pickRom()
				}
			]))
		}
		valueButton.menu = UIMenu(children: actions)
	}

	private func changed() {
		refresh()
		didChange()
	}

	// MARK: ROM import

	private func pickRom() {
		let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
		picker.delegate = self
		presenter?.present(picker, animated: true)
	}

	func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
		guard let url = urls.first else { return }
		do {
			_ = try PocketBasiliskPrefs.importRom(from: url)
			changed()
		} catch {
			presenter?.present(UIAlertController.withError(error), animated: true)
		}
	}
}
