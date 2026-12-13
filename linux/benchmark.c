#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64
#include "benchmark.h"
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/statvfs.h>
#include <unistd.h>

#define BLOCK (4 * 1024 * 1024)

static gboolean io_error(GError **error, const char *operation) {
    int code = errno;
    g_set_error(error, G_IO_ERROR, g_io_error_from_errno(code),
                "%s — %s", operation, g_strerror(code));
    return FALSE;
}

static gboolean transfer(int fd, guint8 *buffer, Sample sample, GCancellable *cancel,
                         Report report, gpointer data, Result *result, GError **error) {
    gint64 start = g_get_monotonic_time(), last = start;
    report(&sample, data);
    while (sample.bytes < sample.total) {
        if (g_cancellable_set_error_if_cancelled(cancel, error)) return FALSE;
        size_t length = MIN(sample.total - sample.bytes, BLOCK);
        if (sample.phase != READ_TEST) {
            // Vary every page between blocks without timing random generation.
            for (size_t i = 0; i + sizeof(gint64) <= length; i += 4096) {
                gint64 offset = sample.bytes + i;
                memcpy(buffer + i, &offset, sizeof offset);
            }
        }
        ssize_t n = sample.phase == READ_TEST ? read(fd, buffer, length)
                                              : write(fd, buffer, length);
        if (n < 0 && errno == EINTR) continue;
#ifdef __linux__
        // Some filesystems reject direct I/O only on transfer, e.g. for a
        // decimal-sized final block. Retry from the same offset, without padding.
        if (n < 0 && !result->buffered && (errno == EINVAL || errno == EOPNOTSUPP)) {
            if (fcntl(fd, F_SETFL, 0) < 0) return io_error(error, "Switching to buffered I/O");
            result->buffered = TRUE;
            if (sample.phase == READ_TEST) posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
            continue;
        }
#else
        (void)result;
#endif
        if (n < 0) return io_error(error, sample.phase == READ_TEST ? "Reading" : "Writing");
        if (!n) {
            g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED, "Unexpected end of transfer");
            return FALSE;
        }
        sample.bytes += n;
        gboolean done = sample.bytes == sample.total;
        if (done && sample.phase != READ_TEST) {
            while (fsync(fd) < 0) {
                if (errno != EINTR) return io_error(error, "Flushing data");
            }
        }
        gint64 now = g_get_monotonic_time();
        if (done || now - last >= 60000) {
            sample.speed = (double)sample.bytes / MAX(now - start, 1); // bytes/µs = MB/s
            report(&sample, data);
            last = now;
        }
    }
    return !g_cancellable_set_error_if_cancelled(cancel, error);
}

gboolean benchmark(const char *folder, gint64 size, GCancellable *cancel,
                   Report report, gpointer data, Result *result, GError **error) {
    gint64 start = g_get_monotonic_time();
    if (g_cancellable_set_error_if_cancelled(cancel, error)) return FALSE;

    g_autofree char *path = g_build_filename(folder, ".drive-speed-XXXXXX", NULL);
    int fd = g_mkstemp_full(path, O_RDWR | O_CLOEXEC, 0600);
    if (fd < 0) return io_error(error, "Choose a writable folder");
    gboolean ok = FALSE;
    guint8 *buffer = NULL;
    if (unlink(path) < 0) {
        io_error(error, "Cannot remove temporary file");
        close(fd);
        if (unlink(path) < 0) g_prefix_error(error, "Check %s. ", path);
        return FALSE;
    }

    struct statvfs fs;
    if (fstatvfs(fd, &fs) < 0) {
        io_error(error, "Checking free space");
        goto cleanup;
    }
    if (fs.f_bavail * (guint64)fs.f_frsize < (guint64)MAX(size, READ_BYTES) + 32000000) {
        g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_NO_SPACE,
                            "Not enough free space. Choose a smaller write size or another folder.");
        goto cleanup;
    }
    if (posix_memalign((void **)&buffer, 65536, BLOCK) != 0) {
        g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED, "Cannot allocate test buffer");
        goto cleanup;
    }
    GRand *random = g_rand_new();
    for (size_t i = 0; i < BLOCK / sizeof(guint32); i++)
        ((guint32 *)buffer)[i] = g_rand_int(random);
    g_rand_free(random);

#ifdef __linux__
    result->buffered = fcntl(fd, F_SETFL, O_DIRECT) < 0;
#else
    result->buffered = TRUE;
#endif
    if (!transfer(fd, buffer, (Sample){.phase = PREPARE, .total = READ_BYTES},
                  cancel, report, data, result, error)) goto cleanup;
#ifdef __linux__
    if (result->buffered) posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
#endif
    if (lseek(fd, 0, SEEK_SET) < 0) {
        io_error(error, "Rewinding test file");
        goto cleanup;
    }
    if (!transfer(fd, buffer, (Sample){.phase = READ_TEST, .total = READ_BYTES},
                  cancel, report, data, result, error)) goto cleanup;
    if (ftruncate(fd, 0) < 0 || lseek(fd, 0, SEEK_SET) < 0) {
        io_error(error, "Resetting test file");
        goto cleanup;
    }
    ok = transfer(fd, buffer, (Sample){.phase = WRITE_TEST, .total = size},
                  cancel, report, data, result, error);
cleanup:
    free(buffer);
    if (close(fd) < 0 && ok) return io_error(error, "Closing test file");
    result->elapsed = (g_get_monotonic_time() - start) / 1e6;
    return ok;
}
