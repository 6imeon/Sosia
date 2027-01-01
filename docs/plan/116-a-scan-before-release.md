# Plan 116: a scan before each release

**Date:** 2026-12-31
**Goal:** nothing goes out with a known weakness or a secret in it. The owner asked for Trivy, on this Mac.
**Status:** built.

## The program

| | |
|---|---|
| Version | Trivy 0.77.0, released 1 December 2026, so 30 days old |
| Its past | On 19 March 2026 it was broken into, and a bad 0.69.4 went out (GHSA-69fq-xp46-6x23) |
| Checked now | The checksum matches the release's list and GitHub's own; the release can't be changed; the signature is good, and its certificate names Trivy's own release workflow at v0.77.0. The certificate's chain up to Sigstore's root was not checked, as that needs another program |
| Its other advisories | Four; all are fixed before 0.77.0 |
| Where it is | `Vendor/trivy`, outside git and outside the app. About 2 GB, nearly all of it the list of weaknesses |

## Design

| Decision | Choice |
|---|---|
| When | `scripts/release.sh` runs it first. By hand: `scripts/scan.sh`, or with a folder, for the website before a push |
| What stops a release | A secret; a weakness marked high or critical; or a scan that couldn't run. Lesser ones are shown |
| What it reads | A copy of what git has or would take. A key kept out of git is never read |
| What it sends | Nothing of the project. It fetches its list, at most once a day. Usage data and news are off, and none of the owner's settings or keys are in its environment |

**Tests and documents are looked at too** (`scripts/trivy-secret.yaml`): Trivy leaves them out by itself, and a key in one goes public just the same.

**It doesn't see:** ONNX Runtime and what is inside Phonon's package, which are fetched as built libraries. An old ONNX Runtime
listed as a Python package brought up nothing either. Look at their release notes when they are updated.

## Checklist

- [x] The program fetched by a script, with its checksum pinned
- [x] The scan; Sosia and the website both came out clean on 31 December
- [x] Planted faults stop it: an old Swift package and a made-up GitHub key
- [x] A made-up key in a test and in two documents is found, and Sosia is still clean
- [x] Part of a release
- [x] Review, and its fixes: with plan 114, and listed there
- [x] Seen in a real release: 0.1.7 beta, 1 January 2027. It ran first and found nothing serious
