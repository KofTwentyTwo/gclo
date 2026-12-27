# Host native desktop windows in the existing engine process

2026-12-27. Proposed.

## Situation

The Windows app, desktop command and terminal picker share one published engine.
A Qt window also needs safe repository selection, origin checks and fast-forward updates.

## Choice

Keep the existing solution layout and public engine contract. The Linux desktop entry
point loads its Qt window beside the executable. The window calls the managed session
through [version one of the C interface](../../core/gclo.h). The host owns the runtime,
credentials, listing and Git operations. Qt owns the event loop, selection and worker.
Only one request runs at a time. Cancellation may arrive from the UI thread.

## Alternatives and cost

A process per command would require a second listing or a channel for passing credentials
and descriptors between processes. Reimplementing Git in Qt would duplicate the safety
checks. Hosting in process requires shipping the matching window and runtime together.
Restore the previous distribution to roll back. There is no settings migration.
