#include <stdio.h>
#include <fcntl.h>
#include <errno.h>
#include <sys/stat.h>
#include <string.h>
#include <stdlib.h>
#include "syscall.h"

#define MAXTRIES 100

char *tmpnam(char *buf)
{
	/* larger than L_tmpnam: $TMPDIR of Termux alone exceeds it */
	static char internal[256];
	const char *tmpdir = getenv("TMPDIR");
	if (!tmpdir || !*tmpdir) tmpdir = "/tmp";
	char s[256];
	int try;
	int r;
	for (try = 0; try < MAXTRIES; try++) {
		if (snprintf(s, sizeof s, "%s/tmpnam_XXXXXX", tmpdir) >= (int)sizeof s) {
			errno = ENAMETOOLONG;
			break;
		}
		__randname(s + strlen(tmpdir) + 8);
#ifdef SYS_readlink
		r = __syscall(SYS_readlink, s, (char[1]){0}, 1);
#else
		r = __syscall(SYS_readlinkat, AT_FDCWD, s, (char[1]){0}, 1);
#endif
		if (r == -ENOENT) {
			/* the caller's buffer only holds L_tmpnam bytes: fail
			 * instead of returning a truncated path */
			if (buf && strlen(s) >= L_tmpnam) {
				errno = ENAMETOOLONG;
				return 0;
			}
			return strcpy(buf ? buf : internal, s);
		}
	}
	return 0;
}
