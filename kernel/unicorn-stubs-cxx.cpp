/*
 * unicorn bring-up: the one virtual IOUserServer, and only IOUserServer, still owes the link.
 *
 * The DriverKit stand-in (xnu-deps/gen-iig-stubs.py) defines IOUserServer's metaclass so that
 * IOUserClient and the exit path can refer to it, and that definition brings the class's vtable
 * with it. Every virtual the class declares must then have a body somewhere; all of them are
 * IOUserClient2022's except this one, which IOUserServer overrides.
 *
 * There is no IOUserServer to have a work loop here: this kernel does not run user-space drivers
 * (its DriverKit interface is not built -- see kernel/apply.sh). Returning null is the honest
 * answer, and nothing can reach it anyway.
 */

#include <IOKit/IOUserServer.h>
#include <IOKit/IOWorkLoop.h>
#include "IOKitKernelInternal.h"      /* this file is installed into iokit/Kernel/ (board-unicorn.sh) */

IOWorkLoop *
IOUserServer::getWorkLoop() const
{
	return nullptr;
}

/*
 * IOSystemStateNotification::initialize()
 *
 * Its real implementation is in IOUserServer.cpp, which this build does not compile (its DriverKit
 * interface needs Apple's iig). IOService::setPlatform() calls it, stores the result and then
 * dereferences it, so the iig stand-in -- which returns kIOReturnUnsupported from every method and
 * every function alike -- turned into a data abort at first boot: x0 held 0xe00002c7 (that error
 * code) at an ldr x16, [x0].
 *
 * What is needed, then, is a real object: the class, its metaclass (gen-iig-stubs.py defines it),
 * and init(). The state-change bookkeeping the real one sets up (a lock and a dictionary of
 * notification items) is left out: the methods that would use it are stubs that answer
 * kIOReturnUnsupported, and nothing dereferences that bookkeeping outside IOUserServer.cpp.
 *
 * The mangled name is listed in base/xnu-deps/iig-impl/own-symbols.txt so the stand-in leaves it to
 * this file.
 */
/* The metaclass: nothing else references it, so the stand-in does not generate one, and
 * OSTypeAlloc() below needs it. */
OSDefineMetaClassAndStructors(IOSystemStateNotification, IOService);

IOService *
IOSystemStateNotification::initialize(void)
{
	IOSystemStateNotification *me = OSTypeAlloc(IOSystemStateNotification);

	if (me == nullptr) {
		return nullptr;
	}
	if (!me->init()) {
		me->release();
		return nullptr;
	}
	return me;
}
