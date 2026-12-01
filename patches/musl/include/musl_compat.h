/* Force-included in musl builds only.
 * Do not #include anything here: it would fix the feature test macros before
 * a source file can set them. errno/EINTR are resolved where the macro is used. */
#pragma once

#include <sys/cdefs.h>

#ifndef TEMP_FAILURE_RETRY
#define TEMP_FAILURE_RETRY(exp)                \
  ({                                           \
    __typeof__(exp) _rc;                       \
    do {                                       \
      _rc = (exp);                             \
    } while (_rc == -1 && errno == EINTR);     \
    _rc;                                       \
  })
#endif
