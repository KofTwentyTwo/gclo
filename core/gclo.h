/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C"
{
#endif

/*******************************************************************************
 ** One window owns one session. Run serially, list and sync off the UI thread. The three fields
 ** are borrowed NUL-terminated UTF-8 strings valid until run returns. Reset takes
 ** three empty strings, list takes organization, service ("github" or "gitea:" plus address), token,
 ** and sync takes absolute target, JSON row indexes and an empty string.
 ** Reply runs once on the caller thread. Copy its borrowed string before returning.
 ** A list succeeds with a JSON array of names. Other replies are plain status text.
 ** Cancel may be called from the UI thread while run is active.
 *******************************************************************************/
#define GCLO_RESET INT32_C(0)
#define GCLO_LIST INT32_C(1)
#define GCLO_SYNC INT32_C(2)
typedef void (*gclo_reply)(const char *);
typedef void (*gclo_run)(int32_t, const char *, const char *, const char *, gclo_reply);
typedef void (*gclo_cancel)(void);
int32_t gclo_window_v1(int32_t version, gclo_run run, gclo_cancel cancel);

#ifdef __cplusplus
}
#endif
