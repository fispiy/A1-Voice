# Source and reproducible build

A1 Voice is free software licensed under GPL-3.0-or-later. The complete source,
tests, model manifests, benchmark tools, and packaging scripts are published at:

<https://github.com/fispiy/A1-Voice>

The exact source revision for a release is recorded in its engineering report and
Git tag. From a checkout, run `scripts/verify.sh` to build and test both debug and
release configurations, then run `scripts/package.sh` to recreate the application
bundle and disk image. Model weights are not redistributed inside the app; users
install the documented openly licensed model packs directly onto their Mac.
