#import <dispatch/dispatch.h>
#import <unistd.h>

// The adapter runs inside Perl. Avoid orphaning a listener on an abnormal app exit.
__attribute__((constructor)) static void watchParent(void) {
    static dispatch_source_t parent;
    pid_t pid = getppid();
    if (pid == 1) _exit(0);
    parent = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, pid, DISPATCH_PROC_EXIT,
                                    dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    if (!parent) return;
    dispatch_source_set_event_handler(parent, ^{ _exit(0); });
    dispatch_resume(parent);
    if (getppid() != pid) _exit(0);
}
