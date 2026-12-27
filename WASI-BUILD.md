# WASI build

This branch builds GNU patch 2.8.1 as a WebAssembly component for WASI
Preview 2 (`wasm32-wasip2`), for the Lodebear sandbox. It is upstream patch
plus a small support layer in `wasi/` and a few changes in `src/`, each inside
`#ifdef __wasi__`.

## Toolchain

Set `WASI_SDK_PATH` to wasi-sdk 35. Check out `lodebear/wasi-libc` alongside
this repository and build its Preview 2 sysroot:

```sh
../wasi-libc/build-wasi-libc.sh
```

The sysroot defaults to `../wasi-libc/sysroot-wasip2`. Export an absolute
`WASI_SYSROOT` to use a different one.

A git checkout has no `configure` script. The first build fetches the pinned
gnulib submodule and runs `./bootstrap`, which needs autoconf, automake, git and
tar. Delete `configure` to run this step again.

## Build

```sh
WASI_SDK_PATH=/path/to/wasi-sdk ./build-patch-wasi.sh
```

The result is `build-wasip2/src/patch`. Other settings:

| Variable | Default | Meaning |
| --- | --- | --- |
| `WASI_SYSROOT` | `../wasi-libc/sysroot-wasip2` | Preview 2 sysroot |
| `PATCH_BUILD_DIR` | `build-wasip2` | Out-of-tree build directory |
| `JOBS` | `8` | Parallel make jobs |
| `CFLAGS` | `-O2` | Compiler flags |

The configure step runs once per build directory. Delete the directory after
changing the toolchain, the compiler flags, the configure options or the list
of wrapped functions.

## What is changed

- `wasi/include/`: headers that include the wasi-libc header of the same name.
  `unistd.h` declares the POSIX functions that it leaves out. `dirent.h` gives
  the `opendirat()` of gnulib another name, because wasi-libc has a different
  function with this name.
- `wasi/compat.c`: those functions, plus wrappers for libc functions whose
  answer the program cannot use. The build script lists the wrapped functions
  in `WRAP` and gives them to the linker with `--wrap`. Without the wrappers
  patch reports an error for every file, because WASI cannot set permission
  bits, and calls each file in a subdirectory read-only.
- `wasi/config.site`: answers for configure tests that a cross build cannot
  run. To measure a value, configure once with a `CC` script that replaces each
  linked program by a script that starts wasmtime, and pass the same triplet
  to `--build` and `--host`.
- `src/util.c`, `src/patch.c`: patch remembers the files that it has written by
  their inode number. WASI gives a hash instead, which can change when a file
  gets another name, size or time, so patch takes the number again after a
  rename and after it adds to a reject file. Without this the second change of
  a file overwrites its `.orig` file.
- `src/util.c`, `src/patch.c`: the messages stay in the buffer of standard
  output until all files are written or an error message follows. The sandbox
  stops a program as soon as the reader of its output is gone, as in
  `patch ... | head -1`, and patch could stop between two files and leave a
  temporary file.
- `src/pch.c`, `src/util.c`: a clear error where patch would start another
  program.

## Runtime contract

The component imports only standard WASI 0.2 interfaces: `wasi:cli`,
`wasi:io`, `wasi:clocks` and `wasi:filesystem`. It needs:

- write access to the directory of each file, because patch creates the new
  file there and renames it;
- a temporary directory for a patch from standard input and for `--dry-run`:
  `TMPDIR`, or `/tmp` when it is not set;
- a host that supports `wasi:cli/exit.exit-with-code` for the status 2
  (serious trouble, for example a missing patch file).

There is no terminal. patch does not wait for an answer: it takes the default
of each question, as upstream does. It skips a file that it cannot find and a
patch that was applied before, and ends with status 1.

Not available in this build:

- ed scripts (the output of `diff -e`): a guest cannot start `ed`. patch stops
  with a message and status 2, also with `--dry-run`;
- files from RCS, SCCS, ClearCase and Perforce (`-g`), for the same reason;
- file permissions: patch replaces each file, and the new file gets the default
  permissions of the host. An executable script loses its executable bit on the
  host. A mode change in a git diff has no effect and gives no message;
- cleanup after a stop from outside: when the host ends the program, for example
  at a time limit, there are no messages, and a temporary file with a name like
  `file.oXXXXXX` can stay beside the file;
- extended attributes, and file names that are not valid UTF-8, because WASI
  passes paths as Unicode strings.

The sandbox adds limits of its own, which are the same for each program: it does
not open a file that has more than one hard link, it does not create a symbolic
link with an absolute target or a target outside the workspace, and it ignores
white space at the end of a file name.

## Test

`wasi/test-patch-wasi.sh` runs the component under the wasmtime CLI in a
temporary directory. It checks unified, context and git diffs, reverse and dry
runs, backups, output to standard output, offsets, fuzz, rejects, a patch with
50 hunks, left-over temporary files, messages and exit statuses.

```sh
WASMTIME=/path/to/wasmtime ./wasi/test-patch-wasi.sh
```

The wasmtime CLI has stable inode numbers and does not stop a program when the
reader of a pipe closes. Check a file that is patched twice with `-b`, several
rejects for one file and `patch ... | head -1` in the sandbox as well.

The upstream test suite can check the component too. Configure and build patch
natively in another directory, set `PATCH` to a script that starts the
component, `abs_top_builddir` to that directory and `srcdir` to `tests`, and run
`sh tests/NAME` for each test. The tests for ed scripts, file modes, FIFOs and
hard links cannot pass.
