/*
 * POSIX functions that GNU patch needs and wasi-libc does not provide.
 *
 * Files in a Lodebear WASI guest belong to the host. The guest sees no owner,
 * no group and no permission bits, and it cannot set them.
 */

#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* Identity. WASI has no users: report one fixed unprivileged identity. */

#define COMPAT_UID 1000
#define COMPAT_GID 1000

uid_t getuid(void) { return COMPAT_UID; }
uid_t geteuid(void) { return COMPAT_UID; }
gid_t getgid(void) { return COMPAT_GID; }
gid_t getegid(void) { return COMPAT_GID; }

/* Owner of a file. patch gives the new version of a file to the owner of the
 * old version, which is always 0 here. It ignores EPERM, the usual answer to a
 * process without privileges. */

int fchown(int fd, uid_t owner, gid_t group) {
	(void)fd;
	(void)owner;
	(void)group;
	errno = EPERM;
	return -1;
}

int fchownat(int dirfd, const char *path, uid_t owner, gid_t group, int flags) {
	(void)dirfd;
	(void)path;
	(void)owner;
	(void)group;
	(void)flags;
	errno = EPERM;
	return -1;
}

/* The current directory. patch does not call fchdir(), but gnulib replaces
 * open(), close() and dup() to emulate it on a system that does not have it. */
int fchdir(int fd) {
	(void)fd;
	errno = ENOSYS;
	return -1;
}

/* Corrections for libc functions. The build script passes --wrap=fchmod and so
 * on to the linker: calls to fchmod() go to __wrap_fchmod(), and
 * __real_fchmod() is the function in libc. */

/* chmod() on an open file and in a directory. libc fails with ENOSYS because
 * WASI cannot set permission bits. A program that copies the mode of a file to
 * its new version would report an error for every file, so treat that one case
 * as success. */
int __real_fchmod(int fd, mode_t mode);
int __real_fchmodat(int dirfd, const char *path, mode_t mode, int flags);

int __wrap_fchmod(int fd, mode_t mode) {
	int result = __real_fchmod(fd, mode);

	return result == -1 && errno == ENOSYS ? 0 : result;
}

int __wrap_fchmodat(int dirfd, const char *path, mode_t mode, int flags) {
	int result = __real_fchmodat(dirfd, path, mode, flags);

	return result == -1 && errno == ENOSYS ? 0 : result;
}

/* Access to a file in a directory. libc answers W_OK with the access mode of
 * the directory descriptor. patch opens a directory only to search it, so each
 * file in a subdirectory would look read-only. Ask the host: open the file for
 * writing. A directory cannot be opened that way. */
int __real_faccessat(int dirfd, const char *path, int mode, int flags);

int __wrap_faccessat(int dirfd, const char *path, int mode, int flags) {
	int fd;

	if (__real_faccessat(dirfd, path, mode & ~W_OK, flags) == -1)
		return -1;
	if ((mode & W_OK) == 0)
		return 0;
	fd = openat(dirfd, path, O_WRONLY);
	if (fd == -1)
		return errno == EISDIR ? 0 : -1;
	close(fd);
	return 0;
}
