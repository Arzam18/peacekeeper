# Peacekeeper Android strength recovery audit

## Audit result

The supplied original and Android source snapshots differ in the Makefile, `src/main.cpp`, and `src/simd.h`, with `src/stack_thread.h` added. Search, move generation, pruning, history updates, time management, handcrafted evaluation, NNUE feature indexing, accumulator updates, and network loading are otherwise unchanged in the source diff.

The Android stack correction is not itself a playing-strength reduction. `NNUE` is approximately 786 KiB and was previously a local object in the search worker. Moving it to heap storage preserves lifetime and values; the 32 MiB POSIX worker stack prevents deep-search stack exhaustion. The Android thread wrapper preserves the callable/arguments and detached/joined semantics of the original `std::thread` use. Keep the 32 MiB stack on Android unless a dedicated smaller-stack stress test demonstrates a safe lower setting. The recovery gates the custom pthread wrapper to `__ANDROID__`, so desktop POSIX builds use their normal `std::thread` behavior.

## Performance change made here

The original NEON NNUE output loop emulated `_mm*_madd_epi16` using two `SMULL` operations, one `ADDP`, then a separate vector `ADD`. The updated NEON-only path uses `SMLAL` and `SMLAL2` to accumulate low and high half products directly into four independent 32-bit accumulators. It interleaves four accumulators to reduce the latency of a single dependency chain.

The activation clamp remains `[0, 181]`, the square remains exact signed 16-bit multiplication (`181 * 181 = 32761`), hidden weights remain signed 16-bit, and the final integer bias/scaling/division sequence is unchanged. The x86 SIMD path and scalar fallback are unchanged. The non-Android Makefile path keeps the original desktop `-march=native` and static-link settings (including the 32 MiB Windows executable-stack option) and does not inherit Android-only `-fno-strict-aliasing` settings. The sum is equivalent modulo 2^32 to the previous pairwise-accumulation formulation.

## Why this can improve practical strength

At a fixed time control, a faster NNUE evaluation path can allow more nodes/depth and can therefore improve practical playing strength. The 32 MiB stack setting does not cause the engine to search less deeply; it only reserves a larger worker stack. The current generic Android target is deliberately `-march=armv8-a+simd`; no DotProd flag or 8-bit approximation is introduced.

## Verification and remaining device checks

The uploaded original-source archive includes an 18,883,588-byte `src/default.nn`, but inspection shows every 16-bit value is zero (SHA-256 `29b747e32c3e760af9ada91e42abc51383d9c1d9409508894fcf302d0e75c25b`). It is a placeholder and is not restored. The Android source's successful build script pins the active repository network to SHA-256 `4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8`. The recovery keeps that exact pin and preserves the repository model unchanged. The actual 4e656 network bytes were not included in the upload, so a real-network parity test could not be run locally.

The original and recovered source trees both compiled on a Linux host, and UCI handshakes plus start-position perft depth 4 (197,281 nodes) passed for both. However, that host smoke test used the all-zero placeholder from the original archive; it is not a meaningful NNUE or playing-strength comparison. It does not validate the Android NEON path.

After uploading this patch:

1. Confirm GitHub Actions builds successfully and that NNUE disassembly contains `SMLAL`, `SMLAL2`, and `ADDV`.
2. On the same Android device, compare the old and new Android binaries with the same network SHA, `Threads=1`, hash size, and fixed node limit. Compare score, PV, and bestmove; NPS should be measured separately.
3. Only then run matched-color tournament games at the intended time control. A short match cannot establish an Elo change reliably.

No playing-strength gain is claimed until those device tests are complete.
