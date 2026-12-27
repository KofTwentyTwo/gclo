/*
 * Copyright (c) 2026 James Maes (KofTwentyTwo)
 * SPDX-License-Identifier: MIT
 */

#include "gclo.h"
#include <string.h>

static int replies;
static int errors;
static const char* expected;



/*******************************************************************************
 ** Inspect the reply while its storage still belongs to the managed caller.
 *******************************************************************************/
static void receive(const char* result)
{
   ++replies;
   if(strncmp(result, expected, strlen(expected)) != 0 || strstr(result, "fixture") != NULL)
   {
      ++errors;
   }
}



/*******************************************************************************
 ** Exercise the real callbacks without a network, user credentials or a display.
 *******************************************************************************/
int32_t gclo_window_v1(int32_t version, gclo_run run, gclo_cancel cancel)
{
   if(version != 1)
   {
      return (2);
   }
   cancel();
   expected = "";
   run(GCLO_RESET, "", "", "", receive);
   expected = "Check";
   run(GCLO_LIST, "org", "gitea:http://example.org", "fixture", receive);
   expected = "Load repositories";
   run(GCLO_SYNC, "/tmp", "[0]", "", receive);
   expected = "Operation failed";
   run(GCLO_SYNC, "/tmp", "oops", "", receive);
   run(7, "", "", "", receive);
   return (errors || replies != 5);
}
