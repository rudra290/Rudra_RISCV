# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

"""Exact binary32 arithmetic reference for the RV64F simulation."""
from itertools import product
from math import isqrt
from pathlib import Path
from random import Random


SIGN = 1 << 31
INF = 0x7F800000
QUIET = 1 << 22
NAN = INF | QUIET
RNE, RTZ, RDN, RUP, RMM = range(5)
NV, DZ, OF, UF, NX = 16, 8, 4, 2, 1
ADD, SUB, MUL, MADD, MSUB, NMSUB, NMADD, TO_INT, FROM_INT = range(9)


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


def convert(bits: int, fmt: int, op: int, rm: int) -> tuple[int, int]:
    """Use exact integers to model FCVT for W, WU, L and LU in rs2 order."""
    width = 64 if fmt & 2 else 32
    unsigned = fmt & 1
    mask = (1 << width) - 1
    if op == FROM_INT:
        value = bits & mask
        if not unsigned and value >> (width - 1):
            value -= 1 << width
        return pack(value << 298, rm) if value else (0, 0)

    low = 0 if unsigned else -(1 << (width - 1))
    high = mask if unsigned else (1 << (width - 1)) - 1
    if (bits & (SIGN - 1)) >= INF:
        result, flags = (low if bits == SIGN | INF else high), NV
    else:
        magnitude, inexact = round_at(abs(units(bits)), 149, bits & SIGN, rm)
        rounded = -magnitude if bits & SIGN else magnitude
        result = min(high, max(low, rounded))
        flags = NV if result != rounded else NX if inexact else 0
    # RV64 sign-extends even an unsigned 32-bit result.
    if width == 32 and result >= SIGN:
        result -= 1 << 32
    return result & ((1 << 64) - 1), flags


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
            if op in (TO_INT, FROM_INT):
                result, flags = convert(a, b, op, rm)
            else:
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

        # Neighbors of half-integers and the four clipping thresholds.
        floats = edges + [sign | (base + delta)
                          for sign, base, delta in product((0, SIGN), (0x3F000000, 0x3FC00000,
                              0x4F000000, 0x4F800000, 0x5F000000, 0x5F800000), (-1, 0, 1))]
        integers = [((1 << bit) + delta) & ((1 << 64) - 1)
                    for bit, delta in product((0, 24, 31, 32, 51, 52, 63, 64), (-1, 0, 1, 3))]
        for fmt, rm in product(range(4), range(5)):
            for bits in floats:
                emit(bits, fmt, 0, TO_INT, rm)
            for value in integers:
                emit(value, fmt, 0, FROM_INT, rm)
        for _ in range(random_count):
            op = rng.choice((TO_INT, FROM_INT))
            emit(rng.getrandbits(32 if op == TO_INT else 64), rng.randrange(4), 0, op, rng.randrange(5))
    return count


def divide_sqrt(a: int, b: int, sqrt_op: bool, rm: int) -> tuple[int, int]:
    """Evaluate at 2^-298 resolution, jamming any finer residue into bit zero."""
    ma, mb = a & (SIGN - 1), b & (SIGN - 1)
    if ma > INF or (not sqrt_op and mb > INF):
        signaling = (ma > INF and not a & QUIET) or (not sqrt_op and mb > INF and not b & QUIET)
        return NAN, NV if signaling else 0
    if sqrt_op:
        if ma == 0 or a == INF:
            return a, 0
        if a & SIGN:
            return NAN, NV
        # units(a) counts 2^-149 units. Square the target scale before isqrt.
        radicand = units(a) << (2 * 298 - 149)
        root = isqrt(radicand)
        return pack(root | int(root * root != radicand), rm)

    sign = (a ^ b) & SIGN
    if ma == mb and ma in (0, INF):
        return NAN, NV
    if ma == INF:
        return sign | INF, 0
    if mb == 0:
        return sign | INF, DZ
    if ma == 0 or mb == INF:
        return sign, 0
    quotient, remainder = divmod(abs(units(a)) << 298, abs(units(b)))
    magnitude = quotient | int(remainder != 0)
    return pack(-magnitude if sign else magnitude, rm)


def write_divsqrt_vectors(path: Path, random_count: int = 4096) -> int:
    edges = [0, SIGN, 1, SIGN | 1, 2, 0x007FFFFF, 0x00800000, 0x00FFFFFF,
             0x3F000000, 0x3F7FFFFF, 0x3F800000, 0x3F800001, 0x40000000,
             0x40400000, 0x40800000, 0xBF800000, 0x7F7FFFFF, INF, SIGN | INF,
             NAN | 123, SIGN | NAN, 0x7F800001, 0xFF800123]
    rng = Random(0xD175)
    count = 0
    with path.open("w") as stream:
        def emit(a: int, b: int, sqrt_op: bool, rm: int) -> None:
            nonlocal count
            value, flags = divide_sqrt(a, b, sqrt_op, rm)
            print(f"{a:08x} {b:08x} {int(sqrt_op)} {rm} {value:08x} {flags:02x}", file=stream)
            count += 1

        for a, b, rm in product(edges, edges, range(5)):
            emit(a, b, False, rm)
        for a, rm in product(edges, range(5)):
            emit(a, 0x7F800001, True, rm)  # FSQRT ignores the second operand.
        for i in range(random_count):
            sqrt_op = bool(i % 2)
            emit(rng.getrandbits(31 if sqrt_op else 32), rng.getrandbits(32), sqrt_op, rng.randrange(5))
    return count
