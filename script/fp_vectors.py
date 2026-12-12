"""Exact binary32 addition oracle for the RV64F simulation. No host FP rounding."""
from itertools import product
from pathlib import Path
from random import Random


SIGN = 1 << 31
INF = 0x7F800000
QUIET = 1 << 22
NAN = INF | QUIET
RNE, RTZ, RDN, RUP, RMM = range(5)
NV, OF, NX = 16, 4, 1


def units(bits: int) -> int:
    """Represent a finite value as a signed count of minimum subnormals."""
    exponent, fraction = divmod(bits & (SIGN - 1), 1 << 23)
    magnitude = ((fraction | (1 << 23)) << (exponent - 1)) if exponent else fraction
    return -magnitude if bits & SIGN else magnitude


def add(a: int, b: int, rm: int) -> tuple[int, int]:
    operands = (a, b)
    nan = [v for v in operands if (v & (SIGN - 1)) > INF]
    if nan:
        return NAN, NV if any((v & QUIET) == 0 for v in nan) else 0
    if set(operands) == {INF, SIGN | INF}:
        return NAN, NV
    for v in operands:
        if (v & (SIGN - 1)) == INF:
            return v, 0

    total = units(a) + units(b)
    if total == 0:
        if a == b:  # Equal signed zeros retain their sign.
            return a, 0
        return (SIGN if rm == RDN else 0), 0
    sign = SIGN if total < 0 else 0
    shift = max(0, abs(total).bit_length() - 24)
    step = 1 << shift
    truncated, remainder = divmod(abs(total), step)
    if rm in (RNE, RMM):
        up = 2 * remainder > step or (2 * remainder == step and (rm == RMM or truncated % 2 == 1))
    else:
        up = remainder != 0 and rm == (RDN if sign else RUP)
    # Adding the implicit bit to the exponent also handles rounding carries.
    magnitude = (shift << 23) + truncated + int(up)
    if magnitude >= INF:
        saturate = rm in (RTZ, RUP if sign else RDN)
        return sign | (INF - int(saturate)), OF | NX
    return sign | magnitude, NX if remainder else 0


def write_vectors(path: Path, random_count: int = 4096) -> int:
    edges = [0, SIGN, 1, SIGN | 1, 0x007FFFFF, 0x00800000, 0x33800000,
             0x3F7FFFFF, 0x3F800000, 0x3F800001, 0x7F7FFFFF,
             INF, SIGN | INF, NAN | 123, 0xFF800123]
    rng = Random(0xFADD)
    with path.open("w") as stream:
        def emit(a: int, b: int, sub: int, rm: int) -> None:
            result, flags = add(a, b ^ (sub << 31), rm)
            print(f"{a:08x} {b:08x} {sub} {rm} {result:08x} {flags:02x}", file=stream)

        for case in product(edges, edges, range(2), range(5)):
            emit(*case)
        for _ in range(random_count):
            emit(rng.getrandbits(32), rng.getrandbits(32), rng.randrange(2), rng.randrange(5))
    return len(edges) ** 2 * 10 + random_count
