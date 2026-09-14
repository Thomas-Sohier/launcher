/* Moonlight Embedded v2.7.1 ABI subset. GPL-3.0-or-later. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
typedef struct app_list { char *name; int id; struct app_list *next; } APP_LIST, *PAPP_LIST;
/* SERVER_DATA is deliberately opaque storage here. Its ABI is owned by v2.7.1.
 * Reserve more than the structure requires and only pass its address. */
typedef union { max_align_t align; unsigned char bytes[2048]; } SERVER_STORAGE;
int gs_init(void *server, char *address, unsigned short port, const char *key_dir, int log_level, bool unsupported);
int gs_applist(void *server, PAPP_LIST *list);
int gs_pair(void *server, char *pin);
void gs_discover_server(char *dest, unsigned short *port);
typedef struct http_data { char *memory; size_t size; } HTTP_DATA, *PHTTP_DATA;
PHTTP_DATA http_create_data(void);
int http_request(char *url, PHTTP_DATA data);
void http_free_data(PHTTP_DATA data);
