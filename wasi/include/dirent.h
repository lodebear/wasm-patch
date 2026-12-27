/* dirent.h for WASI: wasi-libc declares an opendirat() with two arguments.
 * gnulib has a function of the same name with four arguments. Give the one of
 * gnulib another name, so that both can exist. */
#ifndef LODEBEAR_WASI_DIRENT_H
#define LODEBEAR_WASI_DIRENT_H

#include_next <dirent.h>

#define opendirat gl_opendirat

#endif
