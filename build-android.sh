#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

NDK_VERSION="27.2.12479018"
API="24"
ARCH="aarch64"
TARGET="${ARCH}-linux-android${API}"
EXPECTED_NET_BYTES="18883588"
EXPECTED_NET_SHA256="4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8"
UCI_DATE="${UCI_DATE:-}"
OUTPUT="$ROOT/build/peacekeeper-android-arm64-neon"
OBJ_DIR="$ROOT/build/obj"
DIST_DIR="$ROOT/dist"

if [[ ! "$UCI_DATE" =~ ^[0-9]{8}$ ]]; then
  echo "ERROR: UCI_DATE must be supplied as YYYYMMDD (for example 20261109)." >&2
  exit 2
fi

if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
  echo "ERROR: ANDROID_NDK_HOME is not set." >&2
  exit 2
fi
NDK="$(cd "$ANDROID_NDK_HOME" && pwd)"
if [[ ! -d "$NDK/toolchains/llvm/prebuilt/linux-x86_64" ]]; then
  echo "ERROR: Android NDK toolchain not found under: $NDK" >&2
  exit 2
fi

TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
CXX="${CXX:-$TOOLCHAIN/bin/${TARGET}-clang++}"
READELF="$TOOLCHAIN/bin/llvm-readelf"
OBJDUMP="$TOOLCHAIN/bin/llvm-objdump"
STRIP="$TOOLCHAIN/bin/llvm-strip"

for tool in "$CXX" "$READELF" "$OBJDUMP" "$STRIP"; do
  [[ -x "$tool" ]] || { echo "ERROR: required NDK tool not found: $tool" >&2; exit 2; }
done

BASELINE_MACROS="$(printf '' | "$CXX" -march=armv8-a+simd -dM -E -x c++ -)"
grep -q '^#define __aarch64__' <<< "$BASELINE_MACROS" || { echo "ERROR: compiler is not targeting AArch64." >&2; exit 2; }
grep -Eq '^#define __ARM_NEON(__)?([[:space:]]|$)' <<< "$BASELINE_MACROS" || { echo "ERROR: compiler does not enable NEON." >&2; exit 2; }
echo "PASS: compiler target macros confirm AArch64 + NEON."

NETWORK="$ROOT/src/default.nn"
if [[ ! -f "$NETWORK" ]]; then
  cat >&2 <<'EOF'
ERROR: src/default.nn is missing.
Restore the tracked Peacekeeper network at src/default.nn before building.
This script will not download, substitute, or generate weights.
EOF
  exit 3
fi
ACTUAL_NET_BYTES="$(stat -c '%s' "$NETWORK")"
if [[ "$ACTUAL_NET_BYTES" != "$EXPECTED_NET_BYTES" ]]; then
  echo "ERROR: src/default.nn is $ACTUAL_NET_BYTES bytes; expected $EXPECTED_NET_BYTES bytes for this NNUE layout." >&2
  exit 3
fi
ACTUAL_NET_SHA256="$(sha256sum "$NETWORK" | awk '{print $1}')"
if [[ "${ACTUAL_NET_SHA256,,}" != "${EXPECTED_NET_SHA256,,}" ]]; then
  echo "ERROR: src/default.nn does not match the expected active Peacekeeper repository network." >&2
  echo "Expected: $EXPECTED_NET_SHA256" >&2
  echo "Actual:   $ACTUAL_NET_SHA256" >&2
  exit 3
fi
echo "PASS: NNUE matches the expected active repository network SHA-256."

mkdir -p "$OBJ_DIR" "$DIST_DIR"
printf '%s  %s\n' "$ACTUAL_NET_SHA256" 'src/default.nn' > "$DIST_DIR/default.nn.sha256"
rm -f "$OBJ_DIR"/*.o "$OUTPUT" "$OUTPUT.sha256" "$DIST_DIR"/nnue-neon-disassembly.txt

CXXFLAGS=(
  -std=c++17
  -O3
  -ffast-math
  -DNDEBUG
  -pthread
  -march=armv8-a+simd
  -fno-strict-aliasing
  -fPIE
  -DVERSION=0
  "-DPEACEKEEPER_BUILD_DATE=\"${UCI_DATE}\""
  '-DNETWORK_FILE="src/default.nn"'
)

printf '\n=== Peacekeeper Android ARM64 NEON ===\n'
printf 'UCI date: %s\nNDK: %s\nAPI: %s\nNetwork: %s bytes\nNetwork SHA-256: %s\n' "$UCI_DATE" "$NDK_VERSION" "$API" "$ACTUAL_NET_BYTES" "$ACTUAL_NET_SHA256"
sha256sum "$NETWORK"
"$CXX" --version > "$DIST_DIR/compiler-version.txt"
sed -n '1p' "$DIST_DIR/compiler-version.txt"

shopt -s nullglob
SOURCES=(src/*.cpp)
if [[ ${#SOURCES[@]} -eq 0 ]]; then
  echo "ERROR: no C++ source files found under src/." >&2
  exit 4
fi
OBJECTS=()
for source in "${SOURCES[@]}"; do
  base="$(basename "${source%.cpp}")"
  object="$OBJ_DIR/$base.o"
  echo "=== Compile $source ==="
  "$CXX" "${CXXFLAGS[@]}" -c "$source" -o "$object"
  OBJECTS+=("$object")
done

NNUE_OBJECT="$OBJ_DIR/nnue.o"
if [[ ! -f "$NNUE_OBJECT" ]]; then
  echo "ERROR: nnue.cpp did not produce build/obj/nnue.o." >&2
  exit 4
fi

echo "=== Link Android executable ==="
"$CXX" \
  -pthread \
  -fPIE -pie \
  -static-libstdc++ \
  -Wl,--no-undefined \
  "${OBJECTS[@]}" \
  -lm \
  -o "$OUTPUT"

"$STRIP" --strip-unneeded "$OUTPUT"

printf '\n=== Verify Android AArch64 ELF ===\n'
"$READELF" -h "$OUTPUT" > "$DIST_DIR/elf-header.txt"
if ! grep -Eiq 'Machine:[[:space:]]+AArch64' "$DIST_DIR/elf-header.txt"; then
  cat "$DIST_DIR/elf-header.txt" >&2
  echo "ERROR: output is not AArch64." >&2
  exit 5
fi
if ! grep -Eq 'Type:[[:space:]]+DYN' "$DIST_DIR/elf-header.txt"; then
  echo "ERROR: output is not a position-independent Android executable (PIE)." >&2
  exit 5
fi

printf '\n=== Verify NEON arithmetic in nnue.o ===\n'
"$OBJDUMP" -d "$NNUE_OBJECT" > "$DIST_DIR/nnue-neon-disassembly.txt"
for pattern in \
  '[[:space:]]add[[:space:]]+v[0-9]+\.8h' \
  '[[:space:]]sub[[:space:]]+v[0-9]+\.8h' \
  '[[:space:]]smin[[:space:]]+v[0-9]+\.8h' \
  '[[:space:]]smax[[:space:]]+v[0-9]+\.8h' \
  '[[:space:]]mul[[:space:]]+v[0-9]+\.8h' \
  '[[:space:]]smlal[[:space:]]+v[0-9]+\.4s' \
  '[[:space:]]smlal2[[:space:]]+v[0-9]+\.4s' \
  '[[:space:]]addv[[:space:]]+s[0-9]+,[[:space:]]v[0-9]+\.4s'; do
  if ! grep -Eiq "$pattern" "$DIST_DIR/nnue-neon-disassembly.txt"; then
    echo "ERROR: expected NEON NNUE instruction pattern not found: $pattern" >&2
    echo "Disassembly saved to $DIST_DIR/nnue-neon-disassembly.txt" >&2
    exit 6
  fi
done
echo "PASS: NNUE object contains vector ADD/SUB, signed min/max, 16-bit multiply, fused widening MAC (SMLAL/SMLAL2), and horizontal ADD."

printf '\n=== Verify runtime dependencies ===\n'
"$READELF" -d "$OUTPUT" > "$DIST_DIR/dynamic-section.txt"
if grep -Fq 'libc++_shared.so' "$DIST_DIR/dynamic-section.txt"; then
  echo "ERROR: executable still depends on libc++_shared.so." >&2
  exit 7
fi
echo "PASS: no libc++_shared.so dependency."

sha256sum "$OUTPUT" > "$DIST_DIR/peacekeeper-android-arm64-neon.sha256"
SOURCE_REMOTE="$(git config --get remote.origin.url 2>/dev/null || echo unavailable)"
SOURCE_COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unavailable)"
cat > "$DIST_DIR/build-metadata.txt" <<EOF
Engine: Peacekeeper
Source remote: ${SOURCE_REMOTE}
Source commit: ${SOURCE_COMMIT}
Source baseline: Peacekeeper Android source fork
UCI build date: ${UCI_DATE}
Target: AArch64 Android API ${API}
NDK: ${NDK_VERSION}
Architecture flags: -march=armv8-a+simd
Optimization flags: -O3 -ffast-math -DNDEBUG -pthread -fno-strict-aliasing
Network: src/default.nn
Network bytes: ${ACTUAL_NET_BYTES}
Network SHA-256: ${ACTUAL_NET_SHA256}
Pinned repository network SHA-256: ${EXPECTED_NET_SHA256}
SIMD backend: AArch64 NEON with fused widening SMLAL/SMLAL2 NNUE accumulation (no scalar NNUE fallback on AArch64)
DotProd: not implemented; this source uses signed 16-bit NNUE arithmetic
EOF

# The UCI name is emitted from adjacent compile-time string literals; C++ concatenates them.
# Capture strings once so validation does not create a pipefail/SIGPIPE false-negative.
strings "$OUTPUT" > "$DIST_DIR/executable-strings.txt"
if ! grep -Fqx "id name Peacekeeper v${UCI_DATE}" "$DIST_DIR/executable-strings.txt"; then
  echo "ERROR: requested UCI name/date was not found in the executable." >&2
  echo "Expected: id name Peacekeeper v${UCI_DATE}" >&2
  exit 8
fi
echo "PASS: exact UCI engine name/date is embedded in the executable."

printf '\n=== Build complete ===\n'
file "$OUTPUT"
ls -lh "$OUTPUT"
cat "$DIST_DIR/peacekeeper-android-arm64-neon.sha256"
cat "$DIST_DIR/build-metadata.txt"
