# Peacekeeper Android strength recovery — source audit

## Supplied source snapshots

- Original source archive: `peacekeeper-main(main).zip` (nested in the uploaded
  `Peacekeeper.zip`).
- Android source archive: `peacekeeper-main (android).zip`.
- The core source diff changes `Makefile`, `src/main.cpp`, and `src/simd.h`,
  and adds `src/stack_thread.h`. Search, move generation, pruning, reductions,
  history updates, time management, handcrafted evaluation, NNUE feature
  indexing, accumulator updates, and network-loading code are otherwise the
  same in the two snapshots.

## NNUE identity and placeholder detection

The Android source's build scripts pin the repository network to SHA-256:

`4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8`

A successful run of that strict build script must have used a file with this
exact hash. Keep the existing trained model in the repository.

The original-source ZIP does contain `src/default.nn` with size 18,883,588
bytes, but its SHA-256 is `29b747e32c3e760af9ada91e42abc51383d9c1d9409508894fcf302d0e75c25b` and every 16-bit value in the file is
zero. This is not a usable trained network; it is a placeholder in the upload.
It must not be copied over the active repository model. An older note in the
Android tree mentions `13cc...`, but the successful build script's actual pin
is `4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8`. The recovery scripts preserve that exact pin and do not replace or
download the network.

This means the source archives do not provide a reliable original trained
network for a direct original-vs-Android strength comparison. Preserve the
known working repository model and use its SHA from build metadata for all
future tests.

## Stack and threading changes

`sizeof(NNUE)` is about 786 KiB. The Android port moves the local NNUE object
from the search worker stack to heap storage and gives Android worker threads
a 32 MiB pthread stack. These are crash-prevention changes: the NNUE object's
contents and lifetime are preserved, and the stack size does not reduce search
depth or prune additional nodes. The custom pthread wrapper is gated to
`__ANDROID__`; Windows, Linux, and macOS retain `std::thread`. Keep the 32 MiB
setting for now because it resolved the reported stack crash. A later stress test
may identify a smaller safe value, but changing it is not a strength fix.

A large pthread stack reserves more address space per worker. It does not mean
32 MiB of RAM is immediately committed per thread, but very high thread counts
should still be checked for device memory/resource pressure.

## NEON NNUE path

The original Android NEON output loop emulated pairwise signed 16-bit multiply
with two widening multiplies, a pairwise add, and a separate accumulation add.
The recovery uses four independent 32-bit accumulators with `SMLAL`/`SMLAL2`
(`vmlal_s16`/`vmlal_high_s16`) to accumulate low and high half-products
directly. The clamp `[0, 181]`, exact signed-16 activation square, weights,
bias, scale, and integer divisions are unchanged. The x86 SIMD path and scalar
fallback are unchanged. The new NEON grouping is equivalent modulo the same
32-bit accumulation semantics; it is an optimization, not a new evaluation
formula. No DotProd or 8-bit approximation is introduced.

## Build configuration

- Android NDK r27c (`27.2.12479018`), API 24, AArch64 NEON.
- `-O3 -ffast-math -DNDEBUG -pthread`, preserving original optimization flags.
- Android-only `-march=armv8-a+simd` and `-fno-strict-aliasing`.
- Host Makefile retains desktop `-march=native` and static-link flags; Windows
  executable suffix and 32 MiB executable stack option are preserved.
- 32 MiB pthread stack is Android-only.

## Verification actually performed

- The placeholder network in the uploaded original ZIP was inspected: all 9,441,794
  16-bit values are zero. It is excluded from both recovery ZIPs.
- AArch64 Clang isolated-kernel compilation; generated assembly contains
  `SMLAL`/`SMLAL2` and horizontal reduction.
- 300 randomized NNUE dot-product comparisons matched the previous pairwise
  accumulation modulo 2^32.
- Android pthread wrapper smoke test on POSIX host passed.
- Host source builds/UCI smoke tests and perft 4 passed; however, the locally
  supplied original model is a zero placeholder, so these are not evidence of
  trained-network playing strength or Android NEON runtime parity.
- Shell script syntax, workflow YAML, and ZIP integrity checks passed.

The complete Android NDK build and runtime test on the phone were not run in
this environment. Do not call playing strength restored until the resulting
Android binary is tested on-device.

## How to verify strength fairly

1. Confirm the Android artifact reports the pinned SHA in `dist/default.nn.sha256`
   and `dist/build-metadata.txt`.
2. Compare old and recovered Android builds on the same device with the same
   network SHA, `Threads=1`, Hash size, options, and fixed node limit.
3. Compare scores, PV, and bestmove at fixed nodes; compare NPS separately.
4. Only after fixed-node parity should you run matched-color tournament games
   at the intended time control.

If fixed-node results match but fixed-time match results differ, investigate
throughput and time management rather than the stack-size value itself.
