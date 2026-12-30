/* Android's C library reports every connection to netd, which costs time and may set routing marks.
   ByeDPI's official file does not do that, so call the kernel directly. */
#include <sys/socket.h>
#include <sys/syscall.h>
#include <unistd.h>
#define socket(d, t, p) ((int)syscall(__NR_socket, d, t, p))
#define connect(s, a, l) ((int)syscall(__NR_connect, s, a, l))
#define accept4(s, a, l, f) ((int)syscall(__NR_accept4, s, a, l, f))
#define accept(s, a, l) ((int)syscall(__NR_accept4, s, a, l, 0))
