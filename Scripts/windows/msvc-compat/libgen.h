/* Minimal libgen.h shim for Windows */
#ifndef MSVC_COMPAT_LIBGEN_H
#define MSVC_COMPAT_LIBGEN_H

#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

static __inline char *basename(char *path)
{
  char *p;
  if (path == NULL || *path == '\0')
    return path;
  p = strrchr(path, '\\');
  if (p == NULL)
    p = strrchr(path, '/');
  return (p != NULL) ? (p + 1) : path;
}

static __inline char *dirname(char *path)
{
  char *p;
  if (path == NULL || *path == '\0')
    return path;
  p = strrchr(path, '\\');
  if (p == NULL)
    p = strrchr(path, '/');
  if (p == NULL) {
    path[0] = '.';
    path[1] = '\0';
    return path;
  }
  *p = '\0';
  return path;
}

#ifdef __cplusplus
}
#endif

#endif
