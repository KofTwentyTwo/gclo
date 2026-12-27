//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

#pragma once

/*******************************************************************************
 ** Clone into a private staging directory. The caller owns the revision buffer.
 *******************************************************************************/
int stage_clone(const char *url, const char *path, const char *user, const char *token,
   const char *previous, char revision[1024], int (*cancelled)(void));
