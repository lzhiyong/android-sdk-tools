#include "lookup.h"
#include "stdio_impl.h"
#include <ctype.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <netinet/in.h>

int __get_resolv_conf(struct resolvconf *conf, char *search, size_t search_sz)
{
	char line[256];
	unsigned char _buf[256];
	FILE *f, _f;
	int nns = 0;
	int android = !!getenv("ANDROID_DATA");
	const char *path = "/etc/resolv.conf";
	char prefix_path[256];

	conf->ndots = 1;
	conf->timeout = 5;
	conf->attempts = 2;
	if (search) *search = 0;

	/* Android has no /etc/resolv.conf, Termux has $PREFIX/etc/resolv.conf */
	if (android) {
		const char *prefix = getenv("PREFIX");
		if (prefix && *prefix && snprintf(prefix_path, sizeof prefix_path,
		    "%s/etc/resolv.conf", prefix) < (int)sizeof prefix_path)
			path = prefix_path;
	}

	f = __fopen_rb_ca(path, &_f, _buf, sizeof _buf);
	if (!f) switch (errno) {
	case ENOENT:
	case ENOTDIR:
	case EACCES:
		goto no_resolv_conf;
	default:
		return -1;
	}

	while (fgets(line, sizeof line, f)) {
		char *p, *z;
		if (!strchr(line, '\n') && !feof(f)) {
			/* Ignore lines that get truncated rather than
			 * potentially misinterpreting them. */
			int c;
			do c = getc(f);
			while (c != '\n' && c != EOF);
			continue;
		}
		if (!strncmp(line, "options", 7) && isspace((unsigned char)line[7])) {
			p = strstr(line, "ndots:");
			if (p && isdigit((unsigned char)p[6])) {
				p += 6;
				unsigned long x = strtoul(p, &z, 10);
				if (z != p) conf->ndots = x > 15 ? 15 : x;
			}
			p = strstr(line, "attempts:");
			if (p && isdigit((unsigned char)p[9])) {
				p += 9;
				unsigned long x = strtoul(p, &z, 10);
				if (z != p) conf->attempts = x > 10 ? 10 : x;
			}
			p = strstr(line, "timeout:");
			if (p && (isdigit((unsigned char)p[8]) || p[8]=='.')) {
				p += 8;
				unsigned long x = strtoul(p, &z, 10);
				if (z != p) conf->timeout = x > 60 ? 60 : x;
			}
			continue;
		}
		if (!strncmp(line, "nameserver", 10) && isspace((unsigned char)line[10])) {
			if (nns >= MAXNS) continue;
			for (p=line+11; isspace((unsigned char)*p); p++);
			for (z=p; *z && !isspace((unsigned char)*z); z++);
			*z=0;
			if (__lookup_ipliteral(conf->ns+nns, p, AF_UNSPEC) > 0)
				nns++;
			continue;
		}

		if (!search) continue;
		if ((strncmp(line, "domain", 6) && strncmp(line, "search", 6))
		    || !isspace((unsigned char)line[6]))
			continue;
		for (p=line+7; isspace((unsigned char)*p); p++);
		size_t l = strlen(p);
		/* This can never happen anyway with chosen buffer sizes. */
		if (l >= search_sz) continue;
		memcpy(search, p, l+1);
	}

	__fclose_ca(f);

no_resolv_conf:
	/* no usable config on Android: public DNS servers */
	if (!nns && android) {
		static const char fallback[][16] = { "8.8.8.8", "1.1.1.1", "223.5.5.5" };
		for (; nns < 3 && nns < MAXNS; nns++)
			__lookup_ipliteral(conf->ns+nns, fallback[nns], AF_UNSPEC);
	}

	if (!nns) {
		__lookup_ipliteral(conf->ns, "127.0.0.1", AF_UNSPEC);
		nns = 1;
	}

	conf->nns = nns;

	return 0;
}
