#!/usr/bin/env bash
# Reproduce the whole verification for CBACT04C / 1300-COMPUTE-INTEREST from a
# clean clone:
#
#     ./migration/verify_interest.sh
#
# Requires GnuCOBOL (apt: gnucobol), a JDK, and python3.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"

COUNT="${COUNT:-200000}"

echo "== building reference oracle (GnuCOBOL, from unmodified legacy source)"
./migration/cobol/build.sh

echo "== building migrated implementation (Java, stdlib only)"
mkdir -p migration/java/classes
javac -d migration/java/classes migration/java/MonthlyInterest.java

echo "== generating corpus ($COUNT inputs)"
python3 migration/corpus/gen_interest_corpus.py --count "$COUNT" \
    > migration/inputs.txt

echo "== differential comparison"
python3 migration/harness/compare.py \
    --reference ./migration/cobol/bin/interest_oracle \
    --candidate "java -cp migration/java/classes MonthlyInterest" \
    --inputs migration/inputs.txt \
    --mode corpus \
    --report migration/report.json
