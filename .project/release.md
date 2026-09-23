# Release

## When Release Is Needed

No automated release or deployment workflow is present in this repository.

## Release Steps

Define signing, archive, distribution, and review steps before the first release. Do not treat a simulator build as a release artifact.

## Required Checks

Run `python3 scripts/verify.py` and perform manual checks for changed PencilKit, notification, persistence, or backup behavior on an appropriate device.

## Rollback Or Recovery Notes

Preserve backup compatibility and prepare a recovery path before changing the stored state schema. No existing release rollback process is documented.
