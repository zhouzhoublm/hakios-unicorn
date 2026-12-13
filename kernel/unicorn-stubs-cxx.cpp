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

IOWorkLoop *
IOUserServer::getWorkLoop() const
{
	return nullptr;
}
