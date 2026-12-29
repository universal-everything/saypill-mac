// TinyASR for SayPill, see src/interface.rs. Null means that it didn't work.
#ifndef TINYSPEECH_H
#define TINYSPEECH_H
#include <stddef.h>

typedef struct TinySpeech TinySpeech;
TinySpeech *_Nullable tinyspeech_load(const char *_Nonnull pack, const char *_Nonnull voice, size_t threads);
char *_Nullable tinyspeech_transcribe(const TinySpeech *_Nonnull speech, const float *_Nullable samples, size_t count, const char *_Nonnull language);
char *_Nullable tinyspeech_transcribe_timed(const TinySpeech *_Nonnull speech, const float *_Nullable samples, size_t count, const char *_Nonnull language);
void tinyspeech_free(TinySpeech *_Nullable speech);

typedef struct TinyEar TinyEar;
TinyEar *_Nullable tinyspeech_ear_load(const char *_Nonnull ear, const char *_Nonnull voice);
char *_Nullable tinyspeech_language(const TinyEar *_Nonnull ear, const float *_Nullable samples, size_t count, const char *_Nonnull languages, const char *_Nonnull others, float lead);
void tinyspeech_ear_free(TinyEar *_Nullable ear);

void tinyspeech_free_text(char *_Nullable text);
#endif
