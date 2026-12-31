/*
 * Arkos4Clone build of DavCast: GCC 14's static libstdc++ calls these, and glibc 2.30 does not have them.
 */
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/random.h>

#define HIDDEN __attribute__((visibility("hidden")))

/* glibc 2.32: false = always use atomic reference counts */
HIDDEN char __libc_single_threaded = 0;

/* glibc 2.36 */
HIDDEN uint32_t arc4random(void)
{
	uint32_t value;
	if (getrandom(&value, sizeof(value), 0) != (ssize_t)sizeof(value))
		abort();
	return value;
}

/* glibc 2.38 */
HIDDEN long __isoc23_strtol(const char *s, char **end, int base) { return strtol(s, end, base); }
HIDDEN unsigned long __isoc23_strtoul(const char *s, char **end, int base) { return strtoul(s, end, base); }
HIDDEN long long __isoc23_strtoll(const char *s, char **end, int base) { return strtoll(s, end, base); }
HIDDEN unsigned long long __isoc23_strtoull(const char *s, char **end, int base) { return strtoull(s, end, base); }
