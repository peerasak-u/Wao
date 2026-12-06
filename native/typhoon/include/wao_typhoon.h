#ifndef WAO_TYPHOON_H
#define WAO_TYPHOON_H

#include <stdbool.h>
#include <stddef.h>

/* The Typhoon ASR engine (Rust) behind a C ABI. Every returned string belongs to the caller, who frees it with
   wao_typhoon_string_free. A failing call returns NULL or false and puts a message in *error. All calls but
   wao_typhoon_free may run on several threads at once. */

typedef struct WaoTyphoon WaoTyphoon;

/* Loads the model in `directory`; the transliterator is read from its sibling `translit`. Accepts a keyword whose
   verifier probability reaches `threshold`. Fails without the CTC head, tokenizer, verifiers or transliterator. */
WaoTyphoon *wao_typhoon_load(const char *directory, float threshold, char **error);
/* Loads a model that writes no keywords: `directory` needs only config.json, vocab.json and model.safetensors.
   wao_typhoon_set_keywords and `boost` then change nothing. */
WaoTyphoon *wao_typhoon_load_plain(const char *directory, char **error);
void wao_typhoon_free(WaoTyphoon *model);

/* `json`: [{"text": "Linux", "spoken": ["ลินุกซ์"]}, ...]. Takes effect from the next transcription. */
bool wao_typhoon_set_keywords(WaoTyphoon *model, const char *json, char **error);
/* Spells the Latin keywords in Thai ahead of the first transcription that needs them; that takes about a second for
   200 of them, once each. */
void wao_typhoon_warm(const WaoTyphoon *model);

/* `samples`: 16 kHz mono in [-1, 1). Returns JSON: {"base", "hits": [{"text", "spoken", "span": [start, end],
   "score"}], "tokens", "feature_seconds", "encoder_seconds", "decoder_seconds", "keyword_seconds"}. `base` is the
   plain transcript; spans count its Unicode scalars. Without `boost` there are no hits. */
char *wao_typhoon_transcribe(const WaoTyphoon *model, const float *samples, size_t count, bool boost, char **error);

void wao_typhoon_string_free(char *string);

#endif
