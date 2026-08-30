/* Minimal POSIX unistd.h shim for MSVC / clang-cl (SigDigger / sigutils)
 *
 * Do NOT #define short POSIX names like read/write/tell/close to _read/_write/...
 * Those collide with sigutils method macros (e.g. su_stream_tell).
 *
 * In C++, also avoid #define access/getcwd — they break Qt headers (QMetaObject::access).
 */
#ifndef MSVC_COMPAT_UNISTD_H
#define MSVC_COMPAT_UNISTD_H

#include <io.h>
#include <process.h>
#include <direct.h>
#include <basetsd.h>
#include <stdlib.h>
#include <stdio.h>
#include <fcntl.h>
#include <sys/types.h>

#ifndef WIN32_LEAN_AND_MEAN
#  define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#  define NOMINMAX
#endif
#ifndef _WINSOCKAPI_
#  define _WINSOCKAPI_
#endif
#include <windows.h>

#ifndef STDIN_FILENO
#  define STDIN_FILENO 0
#endif
#ifndef STDOUT_FILENO
#  define STDOUT_FILENO 1
#endif
#ifndef STDERR_FILENO
#  define STDERR_FILENO 2
#endif

#ifndef F_OK
#  define F_OK 0
#endif
#ifndef R_OK
#  define R_OK 4
#endif
#ifndef W_OK
#  define W_OK 2
#endif
#ifndef X_OK
#  define X_OK 1
#endif

#ifndef _SC_NPROCESSORS_ONLN
#  define _SC_NPROCESSORS_ONLN 84
#endif

#ifndef SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#  define SSIZE_T_DEFINED
#endif

#ifdef __cplusplus
extern "C" {
#endif

static __inline int su_compat_access(const char *p, int m) { return _access(p, m); }
static __inline int su_compat_close(int fd) { return _close(fd); }
static __inline long su_compat_lseek(int fd, long off, int whence) { return _lseek(fd, off, whence); }
static __inline int su_compat_read(int fd, void *buf, unsigned int n) { return _read(fd, buf, n); }
static __inline int su_compat_write(int fd, const void *buf, unsigned int n) { return _write(fd, buf, n); }
static __inline int su_compat_unlink(const char *p) { return _unlink(p); }
static __inline char *su_compat_getcwd(char *b, int s) { return _getcwd(b, s); }
static __inline int su_compat_isatty(int fd) { return _isatty(fd); }
static __inline int su_compat_dup(int fd) { return _dup(fd); }
static __inline int su_compat_dup2(int a, int b) { return _dup2(a, b); }
static __inline int su_compat_rmdir(const char *p) { return _rmdir(p); }
static __inline int su_compat_getpid(void) { return _getpid(); }

#if !defined(__cplusplus)
#  ifndef access
#    define access(p, m) su_compat_access(p, m)
#  endif
#  ifndef getcwd
#    define getcwd(b, s) su_compat_getcwd(b, s)
#  endif
#  ifndef isatty
#    define isatty(fd) su_compat_isatty(fd)
#  endif
#  ifndef getpid
#    define getpid() su_compat_getpid()
#  endif
#  ifndef unlink
#    define unlink(p) su_compat_unlink(p)
#  endif
#  ifndef rmdir
#    define rmdir(p) su_compat_rmdir(p)
#  endif
#else
/* C++: provide inline names without macros (Qt-safe) */
static inline int access(const char *p, int m) { return su_compat_access(p, m); }
static inline char *getcwd(char *b, int s) { return su_compat_getcwd(b, s); }
static inline int isatty(int fd) { return su_compat_isatty(fd); }
static inline int getpid(void) { return su_compat_getpid(); }
static inline int unlink(const char *p) { return su_compat_unlink(p); }
static inline int rmdir(const char *p) { return su_compat_rmdir(p); }
#endif

long sysconf(int name);
int getpagesize(void);

#ifndef sleep
static __inline unsigned int sleep(unsigned int seconds)
{
  Sleep(seconds * 1000u);
  return 0;
}
#endif

#ifndef usleep
static __inline int usleep(unsigned int usec)
{
  Sleep((usec + 999u) / 1000u);
  return 0;
}
#endif

#ifdef __cplusplus
}
#endif

#endif /* MSVC_COMPAT_UNISTD_H */
