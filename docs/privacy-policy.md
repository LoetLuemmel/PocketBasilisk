# PocketBasilisk Privacy Policy

*Draft dated December 21, 2026*

PocketBasilisk runs classic 68k Mac OS (System 7) on your iPhone or iPad. It is a fork of [PocketShaver](https://github.com/carbjo/PocketShaver) and uses PocketShaver's interface. The app uses your files, clipboard, and network connection to provide the features described below. PocketBasilisk has no user accounts, advertising, tracking, or developer-operated analytics. The developer does not sell personal information and does not receive any data from the app.

## Local files

PocketBasilisk reads the ROM images, disk images, and other files you place in its Documents folder or import in its settings. The app uses these files to start the emulator and to read or write guest storage. Its settings are saved on your device, in the app's Documents folder (`basilisk_prefs.txt`) and in the app's preferences. Software running inside the emulator can access files in PocketBasilisk's shared folder (`Share`) and on mounted disks. The app writes a log file (`basilisk_log.txt`) to its Documents folder; it stays on your device.

Imported files and settings stay in the app's local storage until you delete or replace them. You can manage them in the Files app or in Finder with the device connected. Use **Delete App** to remove the app and its local data. Copies in your device backups or chosen file providers are managed separately. [About iCloud Backup](https://support.apple.com/en-us/108770)

## Clipboard sharing

PocketBasilisk includes PocketShaver's clipboard sharing, which can transfer text, formatted text, and images between your device's clipboard and the emulated Mac's clipboard. With **Manual** (the default) you start each transfer with a clipboard control. **Automatic sharing** can read and copy clipboard contents while the emulator is running, including when you return to the app. Change this in **Advanced → Clipboard sharing**.

Clipboard contents are held in memory only to convert and transfer them. Content you paste into a guest document can become part of that document. If you use Apple's Universal Clipboard, items copied to the system clipboard may also be available on your nearby Apple devices. [About Universal Clipboard](https://support.apple.com/en-us/102430)

## Networking

**Slirp** (the default) lets guest software make network requests through your device's connection. Other devices and services that guest software contacts may receive the data it sends.

When you select **Bonjour** in **Network** and allow local network access, PocketBasilisk advertises its LAN device name, host or client role, and a randomly generated MAC address for the emulated network adapter to nearby PocketShaver and PocketBasilisk devices. The host assigns guest IP addresses and relays guest network traffic to the other connected devices. You can change the LAN device name in **Network**, and turn off **Autojoin** to forget a host. You can stop Bonjour discovery and connections by switching to **Slirp** or by revoking the app's **Local Network** permission in your device settings. [About Local Network permission](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

If you place a `tunnel.txt` file in the Documents folder, the emulated Mac's network traffic (including AppleTalk) is sent over UDP to the computer whose address you entered there, which bridges it into that computer's LAN.

Bonjour sessions and the LAN tunnel are unencrypted. Use them on networks and with devices you trust.

## Control port

The control port is off by default. Only if you turn on **Advanced → Automation → Control port**, PocketBasilisk listens on port 9120 of the device's own loopback address (`127.0.0.1`) until you turn it off again. It accepts commands that press keys, move the mouse, and click in the emulated Mac, and it reports network counters. It is not reachable from the network. It can be reached from a computer connected over USB (with a tool such as `iproxy`) and, in principle, by other apps on the same device. It has no password, so leave it off unless you need it.

## Logs

Diagnostics may include addresses, peer details, or file names in local logs and in the device's system log. Your device manages those logs. PocketBasilisk does not send logs, your files, clipboard contents, or guest network traffic to the developer.

## Contact

For privacy questions, use the [PocketBasilisk issue tracker](https://github.com/LoetLuemmel/PocketBasilisk/issues). GitHub issues are public, so please don't post personal information there.
