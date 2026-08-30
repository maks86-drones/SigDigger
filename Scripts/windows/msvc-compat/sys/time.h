/* Minimal sys/time.h for MSVC.
 * timeval must come from <winsock2.h> (SDK does not honor _TIMEVAL_DEFINED).
 * Include winsock2 before windows.h (use /FIwinsock2.h if needed).
 */
#ifndef MSVC_COMPAT_SYS_TIME_H
#define MSVC_COMPAT_SYS_TIME_H

#include <time.h>

#ifndef WIN32_LEAN_AND_MEAN
#  define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#  define NOMINMAX
#endif
#include <winsock2.h>

#ifndef _TIMEZONE_DEFINED
#  define _TIMEZONE_DEFINED
struct timezone {
  int tz_minuteswest;
  int tz_dsttime;
};
#endif

#ifdef __cplusplus
extern "C" {
#endif

int gettimeofday(struct timeval *tv, struct timezone *tz);

#ifdef __cplusplus
}
#endif

#endif /* MSVC_COMPAT_SYS_TIME_H */
