/* Extra POSIX time bits for Windows */
#ifndef MSVC_COMPAT_TIME_EXTRAS_H
#define MSVC_COMPAT_TIME_EXTRAS_H

#include <sys/time.h>

#ifndef CLOCK_REALTIME
#  define CLOCK_REALTIME 0
#endif
#ifndef CLOCK_MONOTONIC
#  define CLOCK_MONOTONIC 1
#endif
#ifndef CLOCK_MONOTONIC_RAW
#  define CLOCK_MONOTONIC_RAW CLOCK_MONOTONIC
#endif

#ifndef TIMER_ABSTIME
#  define TIMER_ABSTIME 1
#endif

typedef int clockid_t;

#ifdef __cplusplus
extern "C" {
#endif

static __inline int clock_gettime(clockid_t clk, struct timespec *ts)
{
  struct timeval tv;
  (void)clk;
  if (gettimeofday(&tv, NULL) != 0)
    return -1;
  ts->tv_sec = tv.tv_sec;
  ts->tv_nsec = tv.tv_usec * 1000L;
  return 0;
}

static __inline int clock_getres(clockid_t clk, struct timespec *ts)
{
  (void)clk;
  ts->tv_sec = 0;
  ts->tv_nsec = 1000L; /* 1 µs */
  return 0;
}

static __inline int nanosleep(const struct timespec *req, struct timespec *rem)
{
  DWORD ms;
  (void)rem;
  if (req == NULL)
    return -1;
  ms = (DWORD)(req->tv_sec * 1000u + (req->tv_nsec + 999999L) / 1000000L);
  if (ms == 0 && (req->tv_sec != 0 || req->tv_nsec != 0))
    ms = 1;
  Sleep(ms);
  return 0;
}

#ifdef __cplusplus
}
#endif

#endif
