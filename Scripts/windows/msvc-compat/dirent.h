/* Minimal dirent.h for Windows (plugin directory scan) */
#ifndef MSVC_COMPAT_DIRENT_H
#define MSVC_COMPAT_DIRENT_H

#include <windows.h>
#include <io.h>
#include <stdlib.h>
#include <string.h>

#define DT_UNKNOWN 0
#define DT_DIR 4
#define DT_REG 8

struct dirent {
  ino_t d_ino;
  unsigned char d_type;
  char d_name[MAX_PATH];
};

typedef struct {
  HANDLE h;
  WIN32_FIND_DATAA data;
  struct dirent ent;
  int first;
  char pattern[MAX_PATH];
} DIR;

static __inline DIR *opendir(const char *name)
{
  DIR *d = (DIR *)calloc(1, sizeof(DIR));
  size_t n;
  if (!d)
    return NULL;
  n = strlen(name);
  if (n + 3 >= MAX_PATH) {
    free(d);
    return NULL;
  }
  memcpy(d->pattern, name, n);
  if (n > 0 && name[n - 1] != '\\' && name[n - 1] != '/')
    d->pattern[n++] = '\\';
  d->pattern[n++] = '*';
  d->pattern[n] = '\0';
  d->h = FindFirstFileA(d->pattern, &d->data);
  if (d->h == INVALID_HANDLE_VALUE) {
    free(d);
    return NULL;
  }
  d->first = 1;
  return d;
}

static __inline struct dirent *readdir(DIR *d)
{
  if (!d)
    return NULL;
  if (!d->first) {
    if (!FindNextFileA(d->h, &d->data))
      return NULL;
  }
  d->first = 0;
  memset(&d->ent, 0, sizeof(d->ent));
  strncpy(d->ent.d_name, d->data.cFileName, MAX_PATH - 1);
  d->ent.d_type = (d->data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ? DT_DIR : DT_REG;
  return &d->ent;
}

static __inline int closedir(DIR *d)
{
  if (!d)
    return -1;
  FindClose(d->h);
  free(d);
  return 0;
}

#endif
