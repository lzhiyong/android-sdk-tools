/* Default file_contexts paths for the musl build (android_device.c, which
 * needs bionic, is not compiled).
 *   Android (Termux): /system/etc/selinux/plat_file_contexts
 *   Linux:            /etc/selinux/<SELINUXTYPE>/contexts/files/file_contexts
 * A path that does not exist makes the caller's fopen() fail cleanly. */
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include <selinux/selinux.h>

#define ANDROID_CONTEXTS "/system/etc/selinux/plat_file_contexts"

static char path[PATH_MAX];
static char subs_path[PATH_MAX];
static char subs_dist_path[PATH_MAX];
static pthread_once_t once = PTHREAD_ONCE_INIT;

/* SELINUXTYPE of /etc/selinux/config, "targeted" when it is not set */
static void read_policy_type(char *type, size_t size) {
  char line[256];
  FILE *fp = fopen("/etc/selinux/config", "re");

  snprintf(type, size, "%s", "targeted");
  if (!fp) return;
  while (fgets(line, sizeof(line), fp)) {
    char *value = line + strspn(line, " \t");
    if (strncmp(value, "SELINUXTYPE=", 12) != 0) continue;
    value += 12;
    value[strcspn(value, " \t\r\n#")] = '\0';
    if (*value && !strchr(value, '/')) snprintf(type, size, "%s", value);
  }
  fclose(fp);
}

static void init_paths(void) {
  if (access(ANDROID_CONTEXTS, F_OK) == 0 || errno == EACCES) {
    snprintf(path, sizeof(path), "%s", ANDROID_CONTEXTS);
  } else {
    char type[64];
    read_policy_type(type, sizeof(type));
    snprintf(path, sizeof(path), "/etc/selinux/%s/contexts/files/file_contexts", type);
  }
  snprintf(subs_path, sizeof(subs_path), "%.*s.subs", PATH_MAX - 11, path);
  snprintf(subs_dist_path, sizeof(subs_dist_path), "%.*s.subs_dist", PATH_MAX - 11, path);
}

const char *selinux_file_context_path(void) {
  pthread_once(&once, init_paths);
  return path;
}

const char *selinux_file_context_subs_path(void) {
  pthread_once(&once, init_paths);
  return subs_path;
}

const char *selinux_file_context_subs_dist_path(void) {
  pthread_once(&once, init_paths);
  return subs_dist_path;
}
