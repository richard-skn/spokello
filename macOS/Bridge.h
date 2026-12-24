#pragma once
#include <stdint.h>
#include <stddef.h>

char * _Nullable sp_call(const char * _Nonnull operation, const char * _Nonnull json);
char * _Nullable sp_validate_key(const char * _Nonnull key, const char * _Nonnull model);
int32_t sp_append(const char * _Nonnull id, const uint8_t * _Nonnull pcm, size_t length);
size_t sp_meeting_tail_bytes(const uint8_t * _Nonnull before, size_t left, const uint8_t * _Nonnull after, size_t right);
int16_t * _Nullable sp_samples(const char * _Nonnull id, size_t * _Nonnull count);
void sp_free_samples(int16_t * _Nullable p, size_t count);
void sp_free(char * _Nullable p);
