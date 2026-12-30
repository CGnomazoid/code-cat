#pragma once
#include "tinyasr.h"
#ifdef __APPLE__
#include <CTranscribe/parakeet.h>
#else
#include <parakeet.h>
#endif

// Parakeet Unified's 70/2/4 preset uses 160 ms chunks, 320 ms of right context.
static inline transcribe_status cat_begin(struct transcribe_session *session) {
    struct transcribe_parakeet_buffered_stream_ext window;
    transcribe_parakeet_buffered_stream_ext_init(&window);
    window.left_ms = 5600;
    window.chunk_ms = 160;
    window.right_ms = 320;
    struct transcribe_stream_params params;
    transcribe_stream_params_init(&params);
    params.family = &window.ext;
    return transcribe_stream_begin(session, NULL, &params);
}

// Pass NULL at microphone stop to flush the last words. A snapshot replaces
// the previous one and must be copied before the next call.
static inline transcribe_status cat_step(struct transcribe_session *session,
                                        const float *samples, int count, const char **snapshot) {
    *snapshot = NULL;
    struct transcribe_stream_update update;
    transcribe_stream_update_init(&update);
    transcribe_status status = samples ? transcribe_stream_feed(session, samples, count, &update)
                                       : transcribe_stream_finalize(session, &update);
    if (status != TRANSCRIBE_OK || (samples && !update.result_changed)) return status;
    struct transcribe_stream_text text;
    transcribe_stream_text_init(&text);
    status = transcribe_stream_get_text(session, &text);
    if (status == TRANSCRIBE_OK) *snapshot = text.full_text;
    return status;
}

// Nemotron carries its attention cache forward. One frame of lookahead is 80 ms.
static inline transcribe_status cat_nemotron_begin(struct transcribe_session *session) {
    struct transcribe_parakeet_stream_ext window;
    transcribe_parakeet_stream_ext_init(&window);
    window.att_context_right = 1;
    struct transcribe_stream_params params;
    transcribe_stream_params_init(&params);
    params.family = &window.ext;
    return transcribe_stream_begin(session, NULL, &params);
}
