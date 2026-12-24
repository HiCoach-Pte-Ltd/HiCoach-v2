// Moves the date a program sees by SHIFT_SECONDS, and nothing else: timers,
// waits and database locks keep working as they do. Loaded with LD_PRELOAD by
// .github/workflows/clock_ahead.yml.
#include <stdlib.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define REALTIME 0
#define REALTIME_COARSE 5

long syscall(long number, ...);

static long shift;

__attribute__((constructor)) static void read_shift(void) {
  const char *digits = getenv("SHIFT_SECONDS");
  for (; digits && *digits >= '0' && *digits <= '9'; digits++) shift = shift * 10 + (*digits - '0');
}

int clock_gettime(clockid_t clock, struct timespec *now) {
  int failed = syscall(SYS_clock_gettime, clock, now);
  if (!failed && (clock == REALTIME || clock == REALTIME_COARSE)) now->tv_sec += shift;
  return failed;
}

int gettimeofday(struct timeval *restrict now, void *restrict zone) {
  (void)zone;
  struct timespec exact;
  int failed = clock_gettime(REALTIME, &exact);
  if (!failed) {
    now->tv_sec = exact.tv_sec;
    now->tv_usec = exact.tv_nsec / 1000;
  }
  return failed;
}

time_t time(time_t *now) {
  struct timespec exact;
  clock_gettime(REALTIME, &exact);
  if (now) *now = exact.tv_sec;
  return exact.tv_sec;
}
