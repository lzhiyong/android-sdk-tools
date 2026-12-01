#pragma once
/* musl on 32-bit ARM does not declare cacheflush(), ART needs it */
#if !defined(__ASSEMBLER__) && defined(__arm__) && !defined(__BIONIC__)
#include <sys/syscall.h>
#include <unistd.h>
static inline int cacheflush(long start, long end, long flags) {
  return syscall(__ARM_NR_cacheflush, start, end, flags);
}
#endif
