#!/usr/bin/env python3
"""Generate the input corpus for CBACT04C / 1300-COMPUTE-INTEREST.

The harness generator (migration/harness/enumerate.py) enumerates strings over
an alphabet, which is the right shape for the Roman-numeral target but not for
a two-operand fixed-point computation. The harness itself is not modified; this
script only produces the `--inputs` file that `compare.py` consumes.

Input domain
------------
    TRAN-CAT-BAL   PIC S9(09)V99   ->  -999999999.99 .. +999999999.99, scale 2
    DIS-INT-RATE   PIC S9(04)V99   ->      -9999.99 .. +9999.99,      scale 2

That is 2 * 10^11 * 2 * 10^6 = 4 * 10^17 pairs, so the domain cannot be
enumerated: this is a corpus, i.e. evidence, not proof.

Sampling strategy (deterministic, seeded)
-----------------------------------------
Every input is a distinct `<balance>|<rate>` pair. Strata, in the order they
are emitted:

1. `boundary`     full cross product of the PICTURE-boundary values of both
                  operands: zero, +/- 0.01, +/- the largest and
                  second-largest representable magnitude, +/- 1.00, and the
                  values around the divisor (1200.00, 12.00).
2. `zero-rate`    rate exactly 0.00 against a spread of balances, including
                  both extremes (the guard in CBACT04C skips these, but the
                  computation is still defined for them).
3. `exact`        pairs whose exact quotient terminates at scale 2, so no
                  truncation happens at all (remainder 0).
4. `tie-band`     pairs whose exact quotient has a fractional remainder of at
                  least half a cent: truncation keeps the lower value where
                  half-up rounding would carry. This is the stratum that
                  separates a correct port from the usual defect.
5. `near-zero`    pairs whose remainder is 1..200 scale-2 units: the quotient
                  is barely above the stored value, so any rounding of the
                  intermediate at all shows up.
6. `overflow`     products large enough that the quotient exceeds the 9
                  integer digits of WS-MONTHLY-INT and the store drops
                  high-order digits (no ON SIZE ERROR in the legacy code).
7. `sub-cent`     |quotient| < 0.01, where the whole month's interest
                  truncates away to zero, half of them negative.
8. `uniform`      uniform random over the full signed domain of both
                  operands, filling the corpus to the requested count.

Strata 3-5 are constructed by modular arithmetic rather than rejection
sampling: for a rate whose scale-2 integer is invertible modulo 120000, the
balance is chosen so that (balance * rate) mod 120000 lands in the wanted
band.

Usage:
    ./gen_interest_corpus.py --count 200000 > migration/inputs.txt
"""
import argparse
import random
import sys

BAL_MAX = 99_999_999_999          # 999999999.99 in scale-2 units
RATE_MAX = 999_999                # 9999.99 in scale-2 units
DIVISOR = 120_000                 # 1200 * 100: scale-2 units per quotient unit


def fmt(bal: int, rate: int) -> str:
    return "%s%011d|%s%06d" % (
        "-" if bal < 0 else "+", abs(bal),
        "-" if rate < 0 else "+", abs(rate),
    )


def fixed(text: str) -> str:
    """Insert the decimal point so a line reads <sign>9(9).99|<sign>9(4).99."""
    bal, rate = text.split("|")
    return "%s%s.%s|%s%s.%s" % (bal[0], bal[1:10], bal[10:12],
                                rate[0], rate[1:5], rate[5:7])


def line(bal: int, rate: int) -> str:
    return fixed(fmt(bal, rate))


BOUNDARY_BALANCES = [
    0, 1, -1, 99, -99, 100, -100,
    BAL_MAX, -BAL_MAX, BAL_MAX - 1, -(BAL_MAX - 1),
    120_000, -120_000, 119_999, -119_999, 120_001, -120_001,
    1_200, -1_200, 10_000_000_000, -10_000_000_000,
]
BOUNDARY_RATES = [
    0, 1, -1, 99, -99, 100, -100,
    RATE_MAX, -RATE_MAX, RATE_MAX - 1, -(RATE_MAX - 1),
    120_000, -120_000, 1_200, -1_200, 700, -700, 1_250, -1_250,
]


def invertible_rate(rng: random.Random) -> int:
    """A rate whose scale-2 integer is a unit modulo 120000 = 2^5*3*5^4."""
    while True:
        r = rng.randint(1, RATE_MAX)
        if r % 2 and r % 3 and r % 5:
            return r


def balance_with_remainder(rng: random.Random, rate: int, rem: int):
    """Balance b, in range, with (b * rate) % DIVISOR == rem (rate a unit)."""
    base = (rem * pow(rate, -1, DIVISOR)) % DIVISOR
    k_max = (BAL_MAX - base) // DIVISOR
    b = base + DIVISOR * rng.randint(0, k_max)
    return b if rng.random() < 0.5 else -b


def generate(count: int, seed: int):
    rng = random.Random(seed)
    seen = set()
    out = []

    def add(bal: int, rate: int) -> bool:
        if not (-BAL_MAX <= bal <= BAL_MAX and -RATE_MAX <= rate <= RATE_MAX):
            return False
        key = (bal, rate)
        if key in seen:
            return False
        seen.add(key)
        out.append(line(bal, rate))
        return True

    # 1. boundary cross product
    for b in BOUNDARY_BALANCES:
        for r in BOUNDARY_RATES:
            add(b, r)

    # 2. zero rate
    target = len(seen) + 2_000
    while len(seen) < target and len(seen) < count:
        add(rng.randint(-BAL_MAX, BAL_MAX), 0)

    # 3. exact quotients (remainder 0)
    target = len(seen) + 20_000
    while len(seen) < target and len(seen) < count:
        r = invertible_rate(rng)
        add(balance_with_remainder(rng, r, 0), r)

    # 4. tie band: remainder >= half of the divisor
    target = len(seen) + 40_000
    while len(seen) < target and len(seen) < count:
        r = invertible_rate(rng)
        rem = rng.randint(DIVISOR // 2, DIVISOR - 1)
        add(balance_with_remainder(rng, r, rem), r)

    # 5. remainder just above zero
    target = len(seen) + 20_000
    while len(seen) < target and len(seen) < count:
        r = invertible_rate(rng)
        rem = rng.randint(1, 200)
        add(balance_with_remainder(rng, r, rem), r)

    # 6. overflow of the 9 integer digits of WS-MONTHLY-INT
    target = len(seen) + 20_000
    while len(seen) < target and len(seen) < count:
        b = rng.randint(BAL_MAX // 100, BAL_MAX)
        r = rng.randint(RATE_MAX // 100, RATE_MAX)
        if abs(b * r) // DIVISOR >= 10 ** 11:
            add(b if rng.random() < 0.5 else -b,
                r if rng.random() < 0.5 else -r)

    # 7. sub-cent quotients
    target = len(seen) + 20_000
    while len(seen) < target and len(seen) < count:
        b = rng.randint(1, 200_000)
        r = rng.randint(1, 500)
        if b * r < DIVISOR:
            add(b if rng.random() < 0.5 else -b,
                r if rng.random() < 0.5 else -r)

    # 8. uniform over the whole domain
    while len(seen) < count:
        add(rng.randint(-BAL_MAX, BAL_MAX), rng.randint(-RATE_MAX, RATE_MAX))

    return out[:count]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--count", type=int, default=200_000)
    p.add_argument("--seed", type=int, default=20260821)
    a = p.parse_args()
    rows = generate(a.count, a.seed)
    print("# corpus: %d distinct <balance>|<rate> pairs, seed %d"
          % (len(rows), a.seed), file=sys.stderr)
    sys.stdout.write("\n".join(rows) + "\n")


if __name__ == "__main__":
    main()
