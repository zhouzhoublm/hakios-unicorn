/*
 * unicorn bring-up placeholders: what the kernel references but this phone has no driver for yet.
 *
 * Two kinds of symbol land here.
 *
 * 1. The Wi-Fi and Bluetooth driver. The dada port's kernel expects the ath12k-based driver object
 *    (base/tools/mk-ath12k.sh) to supply nw_wifi_*, and its Bluetooth bootstrapping to supply
 *    hakios_btsk_*. The Xiaomi 12S Pro has a WCN685x radio, which is the ath11k/MHI/QMI path, not
 *    that one, so no object provides these yet. They are declared weak over in the kernel, and the
 *    driver code checks for NULL before calling them; the definitions here keep the link honest
 *    while saying, in one place, that this phone's radio is not driven.
 *
 * 2. Three DriverKit symbols that IOUserServer.cpp would define. That file is not built here
 *    (its DriverKit interface needs Apple's iig; see kernel/apply.sh), so the few C symbols other
 *    parts of the kernel take from it are provided no-op.
 *
 * Everything here goes away as the unicorn drivers arrive.
 */

#include <sys/types.h>
#include <stdint.h>
#include <stdbool.h>
#include <mach/kern_return.h>

/* ------------------------------------------------------------------ Wi-Fi (no ath11k driver yet) */

struct lx_platform;
struct nw_board;
struct nw_bss_info;
struct nw_wifi_events;
struct nw_wifi_status;

/* the shape hakios_dada_wifi.c and hakios_dada_wlan.c declare (bsd/dev) */
struct nw_wifi_stats {
	uint32_t stage, scans, frames, beacons, bss_seen;
	int last_err;
};

struct nw_wifi_stats nw_wifi_stats;
volatile uint64_t nw_wifi_where[4];

int nw_wifi_start(const struct lx_platform *p, const struct nw_board *b) { (void)p; (void)b; return -1; }
int nw_wifi_step(void) { return -1; }
void nw_wifi_stop(void) { }
int nw_wifi_scan(const uint8_t *ssid, size_t len) { (void)ssid; (void)len; return -1; }
int nw_wifi_bss_count(void) { return 0; }
int nw_wifi_bss_get(int i, struct nw_bss_info *out) { (void)i; (void)out; return -1; }
int nw_wifi_connect(const uint8_t *ssid, size_t len, const uint8_t *bssid, const char *pass, size_t plen)
{ (void)ssid; (void)len; (void)bssid; (void)pass; (void)plen; return -1; }
void nw_wifi_disconnect(void) { }
int nw_wifi_tx(const uint8_t *eth, size_t len) { (void)eth; (void)len; return -1; }
/*
 * The status structure is the driver's, and this stub has no definition of it, so it cannot be
 * cleared here. The caller in the driver is only reached once nw_wifi_start() has succeeded, which
 * it never does without a driver, so leaving the caller's buffer untouched is the honest no-op.
 */
void nw_wifi_status_get(struct nw_wifi_status *st) { (void)st; }
void nw_wifi_set_events(const struct nw_wifi_events *ev) { (void)ev; }

/* ---------------------------------------------------------------- Bluetooth (dada's bootstrapping) */

void hakios_btsk_start(void) { }
void hakios_btsk_kick(void) { }
bool hakios_btsk_uuid(uint8_t uuid[16]) { (void)uuid; return false; }

/* ------------------------------------------------------------------- DriverKit leftovers */

/* iokit/IOKit/IOKitDebug.h declares it as SInt64 (a signed 64-bit); same object here */
long long gIODKDebug = 0;

/* bsd/kern/kern_sysctl.c reads it; iokit/Kernel/IOUserServer.cpp defines it */
uint64_t driverkit_checkin_timed_out = 0;

struct task;
typedef struct task *task_t;
/* bsd/kern/kern_exit.c */
void IOUserServerRecordExitReason(task_t task, void *reason) { (void)task; (void)reason; }

/* iokit/Kernel/IOUserClient.cpp, for a DriverKit call this kernel cannot dispatch */
int IOUserServerUEXTTrap(void *object, void *p1, void *p2, void *p3, void *p4, void *p5, void *p6)
{ (void)object; (void)p1; (void)p2; (void)p3; (void)p4; (void)p5; (void)p6; return KERN_FAILURE; }

/*
 * osfmk/kern/ipc_kobject.h: uext_server(ipc_port_t, ipc_kmsg_t, ipc_kmsg_t *), the user-space
 * exception server, which DriverKit's IOUserServer would back. Declared with opaque pointers here
 * so the stub does not drag the IPC headers in; nothing calls it without a DriverKit user server,
 * which this kernel cannot start.
 */
kern_return_t
uext_server(void *receiver, void *request, void **reply)
{
	(void)receiver; (void)request; (void)reply;
	return KERN_FAILURE;
}
