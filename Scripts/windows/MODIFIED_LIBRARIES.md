# Modified libraries (MSVC / clang-cl Windows build)

Upload these to GitHub, then paste the clone URLs into `build-windows-msvc.ps1`
(`$SigutilsUrl`, `$SuscanUrl`, `$MsvcCompatUrl`). Upstream BatchDrake repos alone
are not enough for an MSVC-ABI build that links PothosSDR SoapySDR.

Base commits used when patches were applied:

| Repo | Upstream | Base commit |
|------|----------|-------------|
| sigutils | https://github.com/BatchDrake/sigutils | `ca7e195` |
| suscan | https://github.com/BatchDrake/suscan | `8312b5c` |
| msvc-compat | *(new)* | n/a — ship `Scripts/windows/msvc-compat` |

---

## 1. sigutils (fork)

**Why:** C99 `_Complex` on Windows via clang-cl, MSVC-friendly macros, DLL export/install, Pothos pthread, optional `fftw3f_threads`.

| Path | Change |
|------|--------|
| `src/CMakeLists.txt` | `WINDOWS_EXPORT_ALL_SYMBOLS`; optional pure-MSVC-as-C++; skip `libm` on MSVC; optional `fftw3f_threads`; Pothos `pthreadVC2` via `POTHOS_ROOT`; Windows RUNTIME/ARCHIVE install |
| `src/include/sigutils/defs.h` | `SU_PASTE_*` for method names; `__VA_ARGS__` instead of GNU `arg...`; `SUCAST` on calloc results |
| `src/include/sigutils/log.h` | GNU `arg...` → `__VA_ARGS__` |
| `src/include/sigutils/types.h` | clang-cl path: skip UCRT `<complex.h>`, use Clang complex builtins; enable `SU_ENABLE_C99` for clang |
| `src/include/sigutils/util/win32-termios.h` | `ssize_t`; do not `#define read` (breaks `su_stream_read`) |
| `src/sigutils/matfile.c` | MSVC/clang-cl compatibility tweaks |
| `src/util/win32-msvc-runtime.c` | **new** — `gettimeofday`, `__mulsc3` / `__muldc3` / `__divsc3` / `__divdc3` |

---

## 2. suscan (fork)

**Why:** Same ABI/toolchain as sigutils; Soapy via Pothos; no GNU-only flags under clang-cl.

| Path | Change |
|------|--------|
| `CMakeLists.txt` | `WINDOWS_EXPORT_ALL_SYMBOLS`; MSVC `PKGDATADIR` via `add_compile_definitions`; gate `-ffast-math`/`-s` to GNU; skip `libm`; Pothos + `MSVC_COMPAT_DIR`; `YAML_DECLARE_STATIC`; Windows install destinations |
| `analyzer/device/impl/soapysdr.c` | `#include <stdbool.h>` before Soapy headers |
| `analyzer/source/impl/soapysdr.h` | same |
| `analyzer/source/impl/tonegen.h` | same |
| `util/win32-dlfcn.imp.h` | `nullptr` → `NULL` (C) |

Do **not** force-include `<stdbool.h>` globally: `bool` → `_Bool` breaks CBOR token-paste (`cbor_pack_bool` → `cbor_pack__Bool`).

---

## 3. msvc-compat (new small repo or folder)

POSIX/CRT shims force-included / `-I` during clang-cl builds. Bundled here as
`Scripts/windows/msvc-compat/`.

| Header | Role |
|--------|------|
| `unistd.h` | Minimal POSIX; **no** `#define read/write/tell/close` → `_read/...` (breaks `SU_METHOD_NAME`) |
| `strings.h` | `strcasecmp` / `strncasecmp` |
| `libgen.h` | `basename` / `dirname` |
| `dirent.h` | directory iteration |
| `time_extras.h` | extras beyond `sys/time.h` |
| `sys/time.h` | `gettimeofday` decl / `timeval` |
| `sys/socket.h`, `sys/select.h`, `sys/mman.h`, `sys/statvfs.h` | thin Winsock / stubs |

Also ship `Scripts/windows/pc/SoapySDR.pc` (or regenerate) so pkg-config finds Pothos Soapy without spaces-breaking paths when needed.

---

## Unchanged (use upstream / packages)

- **SuWidgets**, **SigDigger** — upstream; build with MSVC Qt (`qmake`).
- **vcpkg** (`x64-windows`): `fftw3[threads]`, `libsndfile`, `libxml2`, `zlib`, `portaudio`, `pkgconf`.
- **PothosSDR** (system install): `SoapySDR.dll`, `pthreadVC2.dll`, modules under `lib/SoapySDR`.
- **VOLK** — intentionally omitted (Pothos volk + clang-cl/UCRT complex clash).

---

## After you create the GitHub repos

Edit the top of `build-windows-msvc.ps1`:

```powershell
$SigutilsUrl   = "https://github.com/YOUR_USER/sigutils.git"
$SuscanUrl     = "https://github.com/YOUR_USER/suscan.git"
$MsvcCompatUrl = "https://github.com/YOUR_USER/msvc-compat.git"  # or leave empty to use Scripts/windows/msvc-compat
```
