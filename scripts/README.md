# Peacekeeper build scripts

This directory contains build-time helper scripts. It is not part of the chess
engine runtime and its contents are not required on the phone.

## `build-android.sh`

Called by `.github/workflows/android.yml` after the workflow installs Android
NDK r27c. It:

1. Requires the existing repository network at `src/default.nn` and checks its
   exact 18,883,588-byte size.
2. Verifies the repository's expected active-network SHA-256:
   `4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8`.
3. Compiles all `src/*.cpp` files for Android AArch64 with baseline NEON, links
   the UCI executable, then checks the ELF/PIE type, NEON arithmetic
   instructions, and runtime library dependencies.
4. Records the network hash, toolchain, and build flags in `dist/`.

The original-source ZIP supplied for this audit contains a same-sized
`src/default.nn` file that is entirely zero-filled; it is not a trained model and
is deliberately not copied into this patch. Keep the repository's trained
network unchanged. The Android build fails if its hash differs, preventing an
unnoticed model substitution. Do not remove or bypass this check for strength
comparisons.

Run locally with `ANDROID_NDK_HOME` pointing to an installed NDK r27c:

```sh
bash scripts/build-android.sh
```

The build script does not download, replace, or generate weights.
