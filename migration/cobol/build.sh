#!/usr/bin/env bash
# Build the reference oracle from the *unmodified* legacy source.
#
# The arithmetic statement of CBACT04C / 1300-COMPUTE-INTEREST is extracted
# verbatim out of app/cbl/CBACT04C.cbl into a generated copybook, so the
# reference executes legacy source text rather than a transcription of it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
src="$repo/app/cbl/CBACT04C.cbl"
gen="$here/generated"
out="$here/bin"

mkdir -p "$gen" "$out"

# Lines from the COMPUTE that opens 1300-COMPUTE-INTEREST through the line
# holding the divisor, inclusive. Extraction, not editing: the bytes are
# copied as they appear in the legacy file.
awk '/COMPUTE WS-MONTHLY-INT/ {f=1}
     f {print}
     f && /1200/ {exit}' "$src" > "$gen/CMPINT.cpy"

if [ "$(grep -c 'TRAN-CAT-BAL \* DIS-INT-RATE' "$gen/CMPINT.cpy")" != "1" ]; then
    echo "FATAL: extraction of 1300-COMPUTE-INTEREST from $src failed" >&2
    exit 1
fi

cobc -x -O2 \
     -I "$repo/app/cpy" -I "$gen" \
     -o "$out/interest_oracle" \
     "$here/INTORCL.cbl"

echo "built $out/interest_oracle" >&2
