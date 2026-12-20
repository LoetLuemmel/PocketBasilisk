/*
 *  pb_sigsegv.cpp - PocketBasilisk proof of concept
 *
 *  Without JIT and without VOSF video, Basilisk II does not need fault handling.
 *  CrossPlatform/sigsegv.cpp has no iOS backend, so these stand in for it.
 */

#include "sysdeps.h"
#include "sigsegv.h"

bool sigsegv_install_handler(sigsegv_fault_handler_t) { return true; }
void sigsegv_set_dump_state(sigsegv_state_dumper_t) {}
sigsegv_address_t sigsegv_get_fault_address(sigsegv_info_t *) { return 0; }
sigsegv_address_t sigsegv_get_fault_instruction_address(sigsegv_info_t *) { return 0; }
