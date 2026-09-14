// SPDX-License-Identifier: GPL-3.0-or-later
#include "gamestream_abi.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define MAX_ASSET_SIZE (16u * 1024u * 1024u)

static void string_json(const char *s) {
  putchar('"');
  for (; s && *s; ++s) {
    unsigned char c = (unsigned char)*s;
    if (c == '"' || c == '\\') { putchar('\\'); putchar(c); }
    else if (c == '\n') fputs("\\n", stdout);
    else if (c == '\r') fputs("\\r", stdout);
    else if (c == '\t') fputs("\\t", stdout);
    else if (c >= 0x20) putchar(c);
  }
  putchar('"');
}
static const char *option(int argc, char **argv, const char *name) {
  for (int i=2; i+1<argc; ++i) if (!strcmp(argv[i], name)) return argv[i+1];
  return NULL;
}
static void key_directory(char *path, size_t size) {
  const char *xdg = getenv("XDG_CACHE_HOME"), *home = getenv("HOME");
  if (xdg && *xdg) snprintf(path, size, "%s/moonlight", xdg);
  else snprintf(path, size, "%s/.cache/moonlight", home ? home : ".");
}
static int init_server(SERVER_STORAGE *server, const char *host) {
  char keys[4096]; key_directory(keys, sizeof keys);
  memset(server, 0, sizeof *server);
  return gs_init(server, (char *)host, 0, keys, 0, false);
}
static void load_unique_id(char id[17]) {
  char keys[4096], path[PATH_MAX]; key_directory(keys, sizeof keys);
  if (strlen(keys) + sizeof "/uniqueid.dat" > sizeof path) {
    memcpy(id, "0123456789ABCDEF", 16); id[16] = '\0'; return;
  }
  strcpy(path, keys); strcat(path, "/uniqueid.dat");
  FILE *file = fopen(path, "rb");
  if (!file || fread(id, 1, 16, file) != 16) memcpy(id, "0123456789ABCDEF", 16);
  if (file) fclose(file);
  id[16] = '\0';
}
static int make_parent_directories(const char *file_path) {
  char path[PATH_MAX];
  if (strlen(file_path) >= sizeof path) return -1;
  strcpy(path, file_path);
  for (char *p = path + 1; *p; ++p) if (*p == '/') {
    *p = '\0'; if (mkdir(path, 0755) != 0 && errno != EEXIST) return -1; *p = '/';
  }
  return 0;
}
static int valid_image(const unsigned char *data, size_t size) {
  static const unsigned char png[] = {0x89,'P','N','G',0x0d,0x0a,0x1a,0x0a};
  return (size >= sizeof png && memcmp(data, png, sizeof png) == 0) ||
         (size >= 3 && data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff);
}
static int download_artwork(const char *host, const char *app_id, const char *output) {
  char unique_id[17], url[4096], temporary[PATH_MAX]; load_unique_id(unique_id);
  snprintf(url, sizeof url, "https://%s:47984/appasset?uniqueid=%s&appid=%s&AssetType=2&AssetIdx=0",
           host, unique_id, app_id);
  PHTTP_DATA data = http_create_data();
  if (!data) return 1;
  int status = http_request(url, data);
  if (status != 0 || data->size == 0 || data->size > MAX_ASSET_SIZE ||
      !valid_image((const unsigned char *)data->memory, data->size)) {
    http_free_data(data); return 1;
  }
  if (make_parent_directories(output) != 0) { http_free_data(data); return 1; }
  snprintf(temporary, sizeof temporary, "%s.tmp.%ld", output, (long)getpid());
  int fd = open(temporary, O_WRONLY | O_CREAT | O_EXCL, 0644);
  if (fd < 0) { http_free_data(data); return 1; }
  size_t written = 0;
  while (written < data->size) { ssize_t count = write(fd, data->memory + written, data->size - written);
    if (count <= 0) { close(fd); unlink(temporary); http_free_data(data); return 1; } written += (size_t)count; }
  status = fsync(fd) == 0 && close(fd) == 0 && rename(temporary, output) == 0 ? 0 : 1;
  if (status != 0) unlink(temporary);
  http_free_data(data); return status;
}
int main(int argc, char **argv) {
  if (argc < 2) { fputs("usage: launcher-moonlight-helper COMMAND\n", stderr); return 2; }
  if (!strcmp(argv[1], "version")) { puts("{\"schema\":1,\"helper\":\"0.1.0\",\"moonlight\":\"2.7.1\"}"); return 0; }
  if (!strcmp(argv[1], "discover")) {
    char address[40] = {0}; unsigned short port = 0; gs_discover_server(address, &port);
    fputs("{\"schema\":1,\"hosts\":[", stdout);
    if (address[0]) { fputs("{\"address\":", stdout); string_json(address); fputs(",\"name\":", stdout); string_json(address); putchar('}'); }
    puts("]}"); return 0;
  }
  const char *host = option(argc, argv, "--host");
  if (!host) { fputs("--host is required\n", stderr); return 2; }
  SERVER_STORAGE server;
  int status = init_server(&server, host);
  if (status != 0) { fprintf(stderr, "could not connect to host (%d)\n", status); return 1; }
  if (!strcmp(argv[1], "apps")) {
    PAPP_LIST apps = NULL; status = gs_applist(&server, &apps);
    if (status != 0) { fprintf(stderr, "could not fetch applications (%d)\n", status); return 1; }
    fputs("{\"schema\":1,\"applications\":[", stdout); int first = 1;
    for (PAPP_LIST app=apps; app; app=app->next) { if (!first) putchar(','); first=0;
      printf("{\"id\":%d,\"title\":", app->id); string_json(app->name); fputs(",\"artwork\":null}", stdout); }
    puts("]}"); return 0;
  }
  if (!strcmp(argv[1], "pair")) {
    const char *pin = option(argc, argv, "--pin");
    if (!pin || strlen(pin)!=4) { fputs("valid --pin is required\n", stderr); return 2; }
    status=gs_pair(&server, (char *)pin); printf("{\"schema\":1,\"paired\":%s}\n", status==0?"true":"false"); return status==0?0:1;
  }
  if (!strcmp(argv[1], "artwork")) {
    const char *app_id = option(argc, argv, "--app-id"), *output = option(argc, argv, "--output");
    if (!app_id || !output) { fputs("--app-id and --output are required\n", stderr); return 2; }
    if (download_artwork(host, app_id, output) != 0) { fputs("artwork is unavailable or invalid\n", stderr); return 1; }
    fputs("{\"schema\":1,\"appId\":", stdout); fputs(app_id, stdout); fputs(",\"path\":", stdout);
    string_json(output); puts("}"); return 0;
  }
  fputs("unknown command\n", stderr); return 2;
}
