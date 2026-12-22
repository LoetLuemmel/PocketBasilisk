/*
 *  pb_control.mm - host-side control port for PocketBasilisk
 *
 *  Injects ADB keys and mouse clicks from outside the emulated Mac, so a
 *  hung guest (a "Sorry, a system error occurred" bomb, where the in-guest
 *  AppleBridge daemon is stopped too) can still be answered from the Mac.
 *
 *  Off by default: Settings > Advanced > Automation > "Control port" turns it on
 *  (UserDefaults key PocketBasiliskControlPort). It has no password, and other apps
 *  on the device could reach it, so it only runs while that switch is on; flipping
 *  the switch starts or stops it at once.
 *
 *  Listens on 127.0.0.1:9120 only: reach it over USB with
 *    iproxy 9120 9120 -u <udid>
 *  One text command per line, one reply line each:
 *    PING                  -> PONG
 *    KEY <code>            press and release an ADB key code (decimal or 0x..)
 *    RETURN                KEY 0x24 (default button, e.g. "Restart" in a bomb)
 *    CLICK <x> <y>         move to guest pixel x,y and click
 *    MOVE <x> <y>          move only
 *    INTERRUPT [n]         Command-period, n times (1-5): stops an MPW tool, a dialog
 *    POWER                 ADB power key (shut-down dialog)
 *    REBOOT                Control-Command-Power (forced restart)
 *    NET                   LAN tunnel counters (tx/rx, echoes, errors, reopens)
 */

#include "sysdeps.h"
#include "adb.h"

#import <UIKit/UIKit.h>
#include <arpa/inet.h>
#include <atomic>
#include <errno.h>
#include <poll.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <unistd.h>

static const int kControlPort = 9120;
static NSString *const kEnabledKey = @"PocketBasiliskControlPort";

// Set by the switch; the listener thread checks it at least every 0.5 s and ends itself.
static std::atomic<bool> enabled(false);
static std::atomic<bool> running(false);
// Set when the app comes back to the front: iOS may have taken the socket away in the
// background without the socket showing an error, so the listener opens a fresh one.
static std::atomic<bool> reopen(false);

extern "C" int pb_tunnel_stats(char *buffer, size_t size);	// BonjourManagerObjC.mm

static void key_press(int code)
{
	ADBKeyDown(code);
	usleep(60000);
	ADBKeyUp(code);
}

static void handle(const char *line, char *reply, size_t n)
{
	char cmd[16] = {0};
	char a[32] = {0}, b[32] = {0};
	int argc = sscanf(line, "%15s %31s %31s", cmd, a, b);
	if (argc < 1) {
		snprintf(reply, n, "ERR empty");
		return;
	}
	if (!strcasecmp(cmd, "PING")) {
		snprintf(reply, n, "PONG");
	} else if (!strcasecmp(cmd, "KEY") && argc >= 2) {
		int code = (int)strtol(a, NULL, 0);
		if (code < 0 || code > 0x7f) {
			snprintf(reply, n, "ERR key code 0..0x7f");
			return;
		}
		key_press(code);
		snprintf(reply, n, "OK KEY 0x%02X", code);
	} else if (!strcasecmp(cmd, "RETURN")) {
		key_press(0x24);
		snprintf(reply, n, "OK RETURN");
	} else if ((!strcasecmp(cmd, "CLICK") || !strcasecmp(cmd, "MOVE")) && argc >= 3) {
		int x = atoi(a), y = atoi(b);
		ADBMouseMoved(x, y);
		if (!strcasecmp(cmd, "CLICK")) {
			usleep(50000);
			ADBMouseClick(0);
		}
		snprintf(reply, n, "OK %s %d %d", cmd, x, y);
	} else if (!strcasecmp(cmd, "INTERRUPT")) {
		// Command-period, the classic Mac "stop": cancels a running MPW
		// tool or ToolServer script, a dialog, a Finder copy. It goes
		// straight into the ADB queue, so it works while the guest's own
		// automation (AppleBridge) is busy or blocked. The frontmost app
		// receives it; an app in a hard loop without events does not.
		int times = (argc >= 2) ? atoi(a) : 1;
		if (times < 1) times = 1;
		if (times > 5) times = 5;
		for (int i = 0; i < times; i++) {
			if (i) usleep(400000);
			ADBKeyDown(0x37);	// Command
			usleep(30000);
			key_press(0x2f);	// period
			usleep(30000);
			ADBKeyUp(0x37);
		}
		snprintf(reply, n, "OK INTERRUPT %d", times);
	} else if (!strcasecmp(cmd, "POWER")) {
		key_press(0x7f);
		snprintf(reply, n, "OK POWER");
	} else if (!strcasecmp(cmd, "REBOOT")) {
		ADBKeyDown(0x36);	// Control
		ADBKeyDown(0x37);	// Command
		usleep(30000);
		key_press(0x7f);	// Power
		usleep(30000);
		ADBKeyUp(0x37);
		ADBKeyUp(0x36);
		snprintf(reply, n, "OK REBOOT");
	} else if (!strcasecmp(cmd, "NET")) {
		char stats[200];
		pb_tunnel_stats(stats, sizeof(stats));
		snprintf(reply, n, "OK NET %s", stats);
	} else {
		snprintf(reply, n, "ERR unknown command (PING KEY RETURN CLICK MOVE INTERRUPT POWER REBOOT NET)");
	}
}

static void serve_client(int fd)
{
	char buf[256];
	size_t len = 0;
	struct timeval tv = {0, 500000};
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
	while (enabled) {
		ssize_t r = recv(fd, buf + len, sizeof(buf) - 1 - len, 0);
		if (r < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR))
			continue;	// timeout: check the switch again
		if (r <= 0)
			break;
		len += (size_t)r;
		buf[len] = 0;
		char *nl;
		while ((nl = strpbrk(buf, "\r\n")) != NULL) {
			*nl = 0;
			if (buf[0]) {
				char reply[256];
				handle(buf, reply, sizeof(reply));
				strlcat(reply, "\n", sizeof(reply));
				send(fd, reply, strlen(reply), 0);
			}
			size_t used = (size_t)(nl + 1 - buf);
			memmove(buf, nl + 1, len - used + 1);
			len -= used;
		}
		if (len >= sizeof(buf) - 1)
			len = 0;	// overlong line: drop it
	}
	close(fd);
}

// A listening socket on 127.0.0.1:kControlPort, or -1.
static int open_listener(void)
{
	int s = socket(AF_INET, SOCK_STREAM, 0);
	if (s < 0)
		return -1;
	int one = 1;
	setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
	struct sockaddr_in addr;
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_port = htons(kControlPort);
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(s, 2) < 0) {
		close(s);
		return -1;
	}
	return s;
}

static void *control_thread(void *)
{
	pthread_setname_np("pb-control");
	int s = -1;
	bool reported = false;
	while (enabled) {
		if (reopen.exchange(false) && s >= 0) {
			close(s);
			s = -1;
		}
		if (s < 0) {
			// First start, or iOS took the socket away while the app was in the
			// background: open it (again), retrying every 0.5 s.
			s = open_listener();
			if (s < 0) {
				if (!reported)
					NSLog(@"PocketBasilisk: cannot listen on 127.0.0.1:%d, retrying", kControlPort);
				reported = true;
				usleep(500000);
				continue;
			}
			reported = false;
			NSLog(@"PocketBasilisk: control port on 127.0.0.1:%d", kControlPort);
		}
		struct pollfd p = {s, POLLIN, 0};
		int r = poll(&p, 1, 500);
		if (r == 0 || (r < 0 && errno == EINTR))
			continue;	// timeout: check the switch again
		int c = -1;
		if (r > 0 && !(p.revents & (POLLERR | POLLHUP | POLLNVAL)))
			c = accept(s, NULL, NULL);
		if (c >= 0) {
			serve_client(c);
		} else if (r < 0 || (p.revents & (POLLERR | POLLHUP | POLLNVAL))
				   || (errno != EINTR && errno != EAGAIN && errno != ECONNABORTED)) {
			NSLog(@"PocketBasilisk: control port socket lost (errno %d), reopening", errno);
			close(s);
			s = -1;
		}
	}
	if (s >= 0)
		close(s);
	NSLog(@"PocketBasilisk: control port closed");
	running = false;
	return NULL;
}

// Starts or stops the listener to match the switch.
static void apply_setting(void)
{
	bool want = [[NSUserDefaults standardUserDefaults] boolForKey:kEnabledKey];
	enabled = want;
	if (want && !running.exchange(true)) {
		pthread_t t;
		if (pthread_create(&t, NULL, control_thread, NULL) == 0)
			pthread_detach(t);
		else
			running = false;
	}
}

// Called once at launch: applies the switch now and whenever the settings change.
void pb_start_control_port(void)
{
	apply_setting();
	[[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification
		object:nil queue:nil usingBlock:^(NSNotification *) { apply_setting(); }];
	[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
		object:nil queue:nil usingBlock:^(NSNotification *) { reopen = true; }];
}
