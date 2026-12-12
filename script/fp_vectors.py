"""Exact binary32 arithmetic reference for the RV64F simulation."""
from itertools import product
from pathlib import Path
from random import Random


SIGN = 1 << 31
INF = 0x7F800000
QUIET = 1 << 22
NAN = INF | QUIET
RNE, RTZ, RDN, RUP, RMM = range(5)
NV, OF, UF, NX = 16, 4, 2, 1
ADD, SUB, MUL, MADD, MSUB, NMSUB, NMADD = range(7)


def units(bits: int) -> int:
    """Represent a finite value as a signed count of minimum subnormals."""
    exponent, fraction = divmod(bits & (SIGN - 1), 1 << 23)
    magnitude = ((fraction | (1 << 23)) << (exponent - 1)) if exponent else fraction
    return -magnitude if bits & SIGN else magnitude


def round_at(value: int, shift: int, sign: int, rm: int) -> tuple[int, bool]:
    step = 1 << shift
    truncated, remainder = divmod(value, step)
    if rm in (RNE, RMM):
        up = 2 * remainder > step or (2 * remainder == step and (rm == RMM or truncated % 2 == 1))
    else:
        up = remainder != 0 and rm == (RDN if sign else RUP)
    return truncated + int(up), remainder != 0


def pack(total: int, rm: int) -> tuple[int, int]:
    """Round an exact nonzero count of 2^-298 units to binary32 once."""
    sign = SIGN if total < 0 else 0
    value = abs(total)
    precision_shift = max(0, value.bit_length() - 24)
    shift = max(149, precision_shift)
    rounded, inexact = round_at(value, shift, sign, rm)
    magnitude = ((shift - 149) << 23) + rounded
    if magnitude >= INF:
        saturate = rm in (RTZ, RUP if sign else RDN)
        return sign | (INF - int(saturate)), OF | NX
    flags = NX if inexact else 0
    if inexact and precision_shift < 149:
        # Detect tininess at 24-bit precision with an unrestricted exponent.
        unbounded, _ = round_at(value, precision_shift, sign, rm)
        if (unbounded << precision_shift) < (1 << 172):
            flags |= UF
    return sign | magnitude, flags


def arithmetic(a: int, b: int, c: int, op: int, rm: int) -> tuple[int, int]:
    if op in (ADD, SUB):
        b, c = 0x3F800000, b
    if op in (NMADD, NMSUB):
        a ^= SIGN
    if op in (SUB, MSUB, NMADD):
        c ^= SIGN
    product_sign = (a ^ b) & SIGN
    if op == MUL:
        c = product_sign  # Signed zero prevents a sign change on a zero product.

    ma, mb, mc = (v & (SIGN - 1) for v in (a, b, c))
    if {ma, mb} == {0, INF}:
        return NAN, NV
    nan = [v for v in (ma, mb, mc) if v > INF]
    if nan:
        return NAN, NV if any((v & QUIET) == 0 for v in nan) else 0
    if INF in (ma, mb):
        if mc == INF and (c & SIGN) != product_sign:
            return NAN, NV
        return product_sign | INF, 0
    if mc == INF:
        return c, 0

    total = units(a) * units(b) + (units(c) << 149)
    if total == 0:
        if product_sign == (c & SIGN):
            return product_sign, 0
        return (SIGN if rm == RDN else 0), 0
    return pack(total, rm)


def write_vectors(path: Path, random_count: int = 8192) -> int:
    edges = [0, SIGN, 1, SIGN | 1, 0x007FFFFF, 0x00800000, 0x33800000,
             0x3F7FFFFF, 0x3F800000, 0x3F800001, 0x7F7FFFFF,
             INF, SIGN | INF, NAN | 123, 0xFF800123]
    triples = [
        (0x3F800001, 0x3F7FFFFE, 0xBF800000),  # exact product is 1 - 2^-46
        (0x7F7FFFFF, 0x40000000, 0xFF7FFFFF),  # cancellation rescues overflow
        (0x00800000, 0x3F7FFFFF, 0),           # halfway to minimum normal
        (0x00800000, 0x3F000000, 0x003FFFFF),
        (0x00000001, 0x3F000000, 0),
        (0x00000001, 0x7F7FFFFF, 0xB4FFFFFF),
        (0, INF, NAN), (INF, 0, NAN), (INF, INF, SIGN | INF),
    ]
    rng = Random(0xFADD)
    count = 0
    with path.open("w") as stream:
        def emit(a: int, b: int, c: int, op: int, rm: int) -> None:
            nonlocal count
            result, flags = arithmetic(a, b, c, op, rm)
            print(f"{a:08x} {b:08x} {c:08x} {op} {rm} {result:08x} {flags:02x}", file=stream)
            count += 1

        for a, b, op, rm in product(edges, edges, range(7), range(5)):
            emit(a, b, rng.choice(edges), op, rm)
        for (a, b, c), op, rm in product(triples, range(MUL, NMADD + 1), range(5)):
            emit(a, b, c, op, rm)
        for _ in range(random_count):
            emit(rng.getrandbits(32), rng.getrandbits(32), rng.getrandbits(32),
                 rng.randrange(7), rng.randrange(5))
    return count
