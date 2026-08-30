/* strings.h shim — case-insensitive compares / strdup */
#ifndef MSVC_COMPAT_STRINGS_H
#define MSVC_COMPAT_STRINGS_H

#include <string.h>

#define strcasecmp _stricmp
#define strncasecmp _strnicmp
#define strdup _strdup

#endif
