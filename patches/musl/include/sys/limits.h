/* musl has no <sys/limits.h>, code written for bionic includes it. */
#pragma once
#include <limits.h>

#ifndef UID_MAX
#define UID_MAX UINT_MAX
#endif
#ifndef GID_MAX
#define GID_MAX UINT_MAX
#endif
