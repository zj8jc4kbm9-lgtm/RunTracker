#ifndef VENTO_RUNTIME_H
#define VENTO_RUNTIME_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct vento_handle vento_handle;
vento_handle * vento_open(const char * path, int32_t context_tokens, char ** error);
char * vento_generate(vento_handle * handle, const char * prompt, int32_t json, int32_t max_tokens, char ** error);
void vento_close(vento_handle * handle);
void vento_free_string(char * value);
#ifdef __cplusplus
}
#endif
#endif
