# CBACT04C / 1300-COMPUTE-INTEREST -> Java

Reproduce everything from a clean clone (needs GnuCOBOL `cobc`, a JDK, python3):

    ./migration/verify_interest.sh

Result of the run recorded in `migration/report.json`: 200,000 inputs,
0 divergences, mode `corpus`. **This is evidence, not proof** — the input
domain has 4 x 10^17 pairs and was sampled, not enumerated.

## What was migrated

    COMPUTE WS-MONTHLY-INT
     = ( TRAN-CAT-BAL * DIS-INT-RATE) / 1200

    TRAN-CAT-BAL    PIC S9(09)V99   app/cpy/CVTRA01Y.cpy
    DIS-INT-RATE    PIC S9(04)V99   app/cpy/CVTRA02Y.cpy
    WS-MONTHLY-INT  PIC S9(09)V99   CBACT04C WORKING-STORAGE

All three are USAGE DISPLAY signed fixed-point with scale 2. The Java port
works in scaled integers (`BigInteger`), never `double`.

The rest of paragraph `1300-COMPUTE-INTEREST` (`ADD WS-MONTHLY-INT TO
WS-TOTAL-INT`, `PERFORM 1300-B-WRITE-TX`) is accumulation and VSAM writes
around the target computation and is outside the migrated symbol.

## The seam

`CBACT04C` cannot run standalone: it opens five indexed/sequential files
before reaching the computation. `migration/cobol/INTORCL.cbl` is a driver that
declares the same operands via the unmodified copybooks and executes the
arithmetic statement **extracted verbatim from `app/cbl/CBACT04C.cbl` at build
time** (`migration/cobol/build.sh` writes it to
`migration/cobol/generated/CMPINT.cpy`, and fails the build if the extraction
does not match). No legacy file was modified.

## Contract

    in  : <balance>|<rate>            e.g.  -000000123.45|+0012.50
    out : <input><TAB><interest>      e.g.  -000000123.45|+0012.50\t-000000001.28

Both operands and the result are rendered at the scale their PICTURE clauses
store, with an explicit sign, zero-padded to the field width, so the text is
unambiguous on both sides.

## Sampling strategy

Eight strata, deterministic (seed 20260821), all pairs distinct; see
`migration/corpus/gen_interest_corpus.py`. Coverage of the 200,000 inputs:

| stratum | what it exercises | inputs |
| --- | --- | --- |
| boundary | full cross product of PICTURE boundaries of both operands (0, +/-0.01, +/- max and max-1, divisor-adjacent values) | 399 |
| zero-rate | `DIS-INT-RATE = 0` | 2,021 |
| exact | quotient terminates at scale 2, nothing truncated | 22,159 |
| tie-band | quotient's remainder >= half a cent: truncation keeps the low value where half-up would carry | 98,825 |
| near-zero | remainder 1..200 scale-2 units | 20,222 |
| overflow | quotient exceeds the 9 integer digits of `WS-MONTHLY-INT` | 118,409 |
| sub-cent | \|quotient\| < 0.01, truncates away entirely | 20,072 |
| uniform | uniform random over the whole signed domain | remainder |

(Strata overlap; counts are measured over the generated file, not disjoint
buckets.) 99,986 inputs have a negative balance and 58,544 a negative rate.

The tie-band stratum is the discriminating one: a variant of the Java
implementation that rounds half-up instead of truncating diverges from the
GnuCOBOL reference on 98,825 of these inputs (e.g. `+000000000.99|+9999.99`,
reference `+000000008.24`, half-up `+000000008.25`).

## Legacy behavior deliberately preserved

1. **Truncation, not rounding.** The `COMPUTE` has no `ROUNDED` phrase, so the
   quotient is truncated toward zero at scale 2. Interest is therefore always
   biased toward zero by up to one cent per category per month.
2. **Silent overflow.** No `ON SIZE ERROR` phrase, and the result can exceed 9
   integer digits: `999999999.99` at rate `9999.99` has exact quotient
   `8333324999.91666...` and is stored as `333324999.91`. The high-order digit
   is dropped without any diagnostic. Reproduced exactly.
3. **Negative balances produce negative interest**, truncated toward zero, so
   a small negative product stores as zero (rendered `+000000000.00`).
