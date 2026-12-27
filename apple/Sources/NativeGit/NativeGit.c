//////////////////////////////////////////////////
// Copyright (c) 2026 James Maes (KofTwentyTwo) //
// SPDX-License-Identifier: MIT                 //
//////////////////////////////////////////////////

#include "NativeGit.h"
#include <git2.h>
#include <stdio.h>
#include <string.h>

/*******************************************************************************
 ** Borrow credentials only for the lifetime of the synchronous clone.
 *******************************************************************************/
typedef struct
{
   const char *url, *user, *token;
   int (*cancelled)(void);
   int attempts;
} Transfer;


/*******************************************************************************
 ** Refuse rewritten URLs and limit retries on an authentication failure.
 *******************************************************************************/
static int credentials(git_credential **out, const char *url, const char *username,
   unsigned int allowed, void *payload)
{
   Transfer *transfer = payload;
   if(transfer->cancelled() || !url || strncmp(url, "https://", 8) || strcmp(url, transfer->url) ||
      !(allowed & GIT_CREDENTIAL_USERPASS_PLAINTEXT) || transfer->attempts++ >= 2)
   {
      return (GIT_EAUTH);
   }
   return (git_credential_userpass_plaintext_new(out, transfer->user, transfer->token));
}


/*******************************************************************************
 ** Stop pack processing when the foreground operation ends.
 *******************************************************************************/
static int progress(const git_indexer_progress *stats, void *payload)
{
   return (((Transfer *)payload)->cancelled() ? GIT_EUSER : 0);
}


/*******************************************************************************
 ** Reject links, submodules and ambiguous paths before writing any tracked file.
 *******************************************************************************/
static int validate_entry(const char *root, const git_tree_entry *entry, void *payload)
{
   const char *name = git_tree_entry_name(entry);
   git_filemode_t mode = git_tree_entry_filemode(entry);
   if(((Transfer *)payload)->cancelled() || !name || !*name || strpbrk(name, "/\\:") ||
      !strcmp(name, ".") || !strcmp(name, "..") || !strcasecmp(name, ".git") ||
      (mode != GIT_FILEMODE_TREE && mode != GIT_FILEMODE_BLOB && mode != GIT_FILEMODE_BLOB_EXECUTABLE))
   {
      return (GIT_EUSER);
   }
   return (0);
}


/*******************************************************************************
 ** Never read configuration, references or objects from a previous checkout.
 ** The fresh history must extend the same branch before it can replace it.
 *******************************************************************************/
int stage_clone(const char *url, const char *path, const char *user, const char *token,
   const char *previous, char revision[1024], int (*cancelled)(void))
{
   git_repository *repository = NULL;
   git_reference *head = NULL;
   git_tree *tree = NULL;
   git_clone_options options;
   Transfer transfer = {url, user, token, cancelled, 0};
   int result = -1;

   if(strncmp(url, "https://", 8))
   {
#if DEBUG
      if(strncmp(url, "file:///", 8) || *user || *token)
#endif
      {
         return (-1);
      }
   }
   if(cancelled() || git_libgit2_init() < 0)
   {
      return (-1);
   }
   if(git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_PROGRAMDATA, "") ||
      git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_SYSTEM, "") ||
      git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_XDG, "") ||
      git_libgit2_opts(GIT_OPT_SET_SEARCH_PATH, GIT_CONFIG_LEVEL_GLOBAL, "") ||
      git_libgit2_opts(GIT_OPT_SET_TEMPLATE_PATH, "") ||
      git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT, 10000) ||
      git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT, 20000) ||
      git_clone_options_init(&options, GIT_CLONE_OPTIONS_VERSION))
   {
      goto done;
   }
   options.local = GIT_CLONE_NO_LOCAL;
   options.fetch_opts.follow_redirects = GIT_REMOTE_REDIRECT_NONE;
   options.fetch_opts.callbacks.credentials = credentials;
   options.fetch_opts.callbacks.transfer_progress = progress;
   options.fetch_opts.callbacks.payload = &transfer;
   options.checkout_opts.checkout_strategy = GIT_CHECKOUT_NONE;
   if(git_clone(&repository, url, path, &options) || git_repository_head(&head, repository) ||
      !git_reference_is_branch(head) || !git_reference_target(head))
   {
      goto done;
   }

   const git_oid *tip = git_reference_target(head);
   const char *branch = git_reference_name(head);
   if(strlen(branch) >= 1024 - GIT_OID_SHA1_HEXSIZE)
   {
      goto done;
   }
   if(git_oid_fmt(revision, tip))
   {
      goto done;
   }
   strcpy(revision + GIT_OID_SHA1_HEXSIZE, branch);
   if(*previous)
   {
      git_oid ancestor;
      if(strlen(previous) <= GIT_OID_SHA1_HEXSIZE ||
         strcmp(previous + GIT_OID_SHA1_HEXSIZE, branch) || git_oid_fromstr(&ancestor, previous) ||
         (!git_oid_equal(tip, &ancestor) && git_graph_descendant_of(repository, tip, &ancestor) != 1))
      {
         result = -2;
         goto done;
      }
   }
   if(git_reference_peel((git_object **)&tree, head, GIT_OBJECT_TREE) ||
      git_tree_walk(tree, GIT_TREEWALK_PRE, validate_entry, &transfer) || cancelled() ||
      git_checkout_head(repository, NULL))
   {
      goto done;
   }
   result = 0;

done:
   git_tree_free(tree);
   git_reference_free(head);
   git_repository_free(repository);
   git_libgit2_shutdown();
   return (result);
}
