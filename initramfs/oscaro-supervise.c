/* OSCARO M4.1 supervisor: run rootfs systemd as PID 1 of a child PID
 * namespace while initramfs init stays PID 1 of the initial namespace.
 * If systemd exits / is killed (M4: Attempted to kill init
 * exitcode=0x00000007 panic), supervisor reports and RETURNS to the
 * init script, which dumps logs and serves telnet+shell. Kernel can
 * no longer panic from rootfs init death.
 * Usage: oscaro-supervise ROOTDIR INITPATH
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

static void report(const char *msg)
{
    int fd;
    dprintf(STDOUT_FILENO, "%s\n", msg);
    fd = open("/dev/tty0", O_WRONLY);
    if (fd >= 0) { dprintf(fd, "%s\n", msg); close(fd); }
    fd = open("/dev/pmsg0", O_WRONLY);
    if (fd >= 0) { dprintf(fd, "%s\n", msg); close(fd); }
}

static int decode(const char *who, int status)
{
    char buf[256];
    if (WIFEXITED(status)) {
        snprintf(buf, sizeof(buf),
                 "OSCARO M4.1 %s exited code=%d", who, WEXITSTATUS(status));
        report(buf);
        return WEXITSTATUS(status) ? WEXITSTATUS(status) : 1;
    }
    if (WIFSIGNALED(status)) {
        snprintf(buf, sizeof(buf),
                 "OSCARO M4.1 %s killed signal=%d (%s)%s", who,
                 WTERMSIG(status), strsignal(WTERMSIG(status)),
                 WCOREDUMP(status) ? " core dumped" : "");
        report(buf);
        return 128 + WTERMSIG(status);
    }
    snprintf(buf, sizeof(buf), "OSCARO M4.1 %s status=0x%x", who, status);
    report(buf);
    return 1;
}

int main(int argc, char **argv)
{
    pid_t mid, pid;
    int status;
    char buf[512];

    if (argc != 3) {
        report("OSCARO M4.1 supervise usage: ROOTDIR INITPATH");
        return 2;
    }
    snprintf(buf, sizeof(buf),
             "OSCARO M4.1 supervisor: root=%s init=%s (pid ns, fallback armed)",
             argv[1], argv[2]);
    report(buf);

    mid = fork();
    if (mid < 0) { perror("fork"); return 1; }
    if (mid > 0) {
        /* Initramfs PID 1 side: wait, report, return to init script. */
        while (waitpid(mid, &status, 0) < 0 && errno == EINTR)
            ;
        return decode("rootfs-init-namespace", status);
    }

    /* Middle child: create PID+mount namespaces, fork real init. */
    if (unshare(CLONE_NEWPID | CLONE_NEWNS) < 0) {
        snprintf(buf, sizeof(buf), "OSCARO M4.1 unshare failed: %s",
                 strerror(errno));
        report(buf);
        _exit(126);
    }
    pid = fork();
    if (pid < 0) { perror("fork2"); _exit(126); }
    if (pid > 0) {
        while (waitpid(pid, &status, 0) < 0 && errno == EINTR)
            ;
        _exit(decode("systemd", status));
    }

    /* PID 1 inside the new namespace. */
    mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL);
    if (chdir(argv[1]) < 0 || chroot(argv[1]) < 0 || chdir("/") < 0) {
        snprintf(buf, sizeof(buf), "OSCARO M4.1 chroot %s failed: %s",
                 argv[1], strerror(errno));
        report(buf);
        _exit(127);
    }
    /* Fresh proc for this PID namespace (systemd also mounts its own). */
    mount("proc", "/proc", "proc", 0, NULL);
    /* Controlling console for systemd + getty. */
    {
        int fd = open("/dev/console", O_RDWR);
        if (fd >= 0) {
            dup2(fd, STDIN_FILENO);
            dup2(fd, STDOUT_FILENO);
            dup2(fd, STDERR_FILENO);
            if (fd > STDERR_FILENO) close(fd);
        }
    }
    setsid();
    setenv("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", 1);
    setenv("TERM", "linux", 1);
    execl(argv[2], argv[2], (char *)NULL);
    snprintf(buf, sizeof(buf), "OSCARO M4.1 exec %s failed: %s",
             argv[2], strerror(errno));
    report(buf);
    _exit(127);
}
