# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

"""Exact integer reference shared by the RV64F and RV64D simulations."""
from itertools import product
from math import isqrt
from pathlib import Path
from random import Random


class Format:
    def __init__(self, width: int, fraction: int):
        self.width = width
        self.fraction = fraction
        self.sign = 1 << (width - 1)
        self.normal = 1 << fraction
        self.quiet = self.normal >> 1
        self.inf = self.sign - self.normal
        self.nan = self.inf | self.quiet
        self.bias = (1 << (width - fraction - 2)) - 1
        self.one = self.bias << fraction
        self.scale = self.bias + fraction - 1  # minimum subnormal = 2^-scale


S = Format(32, 23)
D = Format(64, 52)
RNE, RTZ, RDN, RUP, RMM = range(5)
NV, DZ, OF, UF, NX = 16, 8, 4, 2, 1
ADD, SUB, MUL, MADD, MSUB, NMSUB, NMADD, TO_INT, FROM_INT, CHANGE_PRECISION = range(10)


def units(bits: int, fp: Format) -> int:
    """Represent a finite value as a signed count of minimum subnormals."""
    exponent, fraction = divmod(bits & (fp.sign - 1), fp.normal)
    magnitude = ((fraction | fp.normal) << (exponent - 1)) if exponent else fraction
    return -magnitude if bits & fp.sign else magnitude


def round_at(value: int, shift: int, sign: int, rm: int) -> tuple[int, bool]:
    step = 1 << shift
    truncated, remainder = divmod(value, step)
    if rm in (RNE, RMM):
        up = 2 * remainder > step or (2 * remainder == step and (rm == RMM or truncated % 2 == 1))
    else:
        up = remainder != 0 and rm == (RDN if sign else RUP)
    return truncated + int(up), remainder != 0


def pack(total: int, rm: int, fp: Format, scale: int) -> tuple[int, int]:
    """Round an exact count of 2^-scale units to the destination format once."""
    sign = fp.sign if total < 0 else 0
    value = abs(total)
    min_shift = scale - fp.scale
    precision_shift = max(0, value.bit_length() - fp.fraction - 1)
    shift = max(min_shift, precision_shift)
    rounded, inexact = round_at(value, shift, sign, rm)
    magnitude = ((shift - min_shift) << fp.fraction) + rounded
    if magnitude >= fp.inf:
        saturate = rm in (RTZ, RUP if sign else RDN)
        return sign | (fp.inf - int(saturate)), OF | NX
    flags = NX if inexact else 0
    if inexact and precision_shift < min_shift:
        # Detect tininess at destination precision with an unrestricted exponent.
        unbounded, _ = round_at(value, precision_shift, sign, rm)
        if (unbounded << precision_shift) < (fp.normal << min_shift):
            flags |= UF
    return sign | magnitude, flags


def arithmetic(a: int, b: int, c: int, op: int, rm: int, fp: Format) -> tuple[int, int]:
    if op in (ADD, SUB):
        b, c = fp.one, b
    if op in (NMADD, NMSUB):
        a ^= fp.sign
    if op in (SUB, MSUB, NMADD):
        c ^= fp.sign
    product_sign = (a ^ b) & fp.sign
    if op == MUL:
        c = product_sign  # Signed zero prevents a sign change on a zero product.

    ma, mb, mc = (v & (fp.sign - 1) for v in (a, b, c))
    if {ma, mb} == {0, fp.inf}:
        return fp.nan, NV
    nan = [v for v in (ma, mb, mc) if v > fp.inf]
    if nan:
        return fp.nan, NV if any((v & fp.quiet) == 0 for v in nan) else 0
    if fp.inf in (ma, mb):
        if mc == fp.inf and (c & fp.sign) != product_sign:
            return fp.nan, NV
        return product_sign | fp.inf, 0
    if mc == fp.inf:
        return c, 0

    total = units(a, fp) * units(b, fp) + (units(c, fp) << fp.scale)
    if total == 0:
        if product_sign == (c & fp.sign):
            return product_sign, 0
        return (fp.sign if rm == RDN else 0), 0
    return pack(total, rm, fp, 2 * fp.scale)


def convert(bits: int, fmt: int, op: int, rm: int, fp: Format) -> tuple[int, int]:
    """Use exact integers to model FCVT for W, WU, L and LU in rs2 order."""
    width = 64 if fmt & 2 else 32
    unsigned = fmt & 1
    mask = (1 << width) - 1
    if op == FROM_INT:
        value = bits & mask
        if not unsigned and value >> (width - 1):
            value -= 1 << width
        return pack(value << fp.scale, rm, fp, fp.scale) if value else (0, 0)

    low = 0 if unsigned else -(1 << (width - 1))
    high = mask if unsigned else (1 << (width - 1)) - 1
    if (bits & (fp.sign - 1)) >= fp.inf:
        result, flags = (low if bits == fp.sign | fp.inf else high), NV
    else:
        magnitude, inexact = round_at(abs(units(bits, fp)), fp.scale, bits & fp.sign, rm)
        rounded = -magnitude if bits & fp.sign else magnitude
        result = min(high, max(low, rounded))
        flags = NV if result != rounded else NX if inexact else 0
    # RV64 sign-extends even an unsigned 32-bit result.
    if width == 32 and result >= 1 << 31:
        result -= 1 << 32
    return result & ((1 << 64) - 1), flags


def change_precision(bits: int, src: Format, dst: Format, rm: int) -> tuple[int, int]:
    magnitude = bits & (src.sign - 1)
    sign = dst.sign if bits & src.sign else 0
    if magnitude > src.inf:
        return dst.nan, 0 if magnitude & src.quiet else NV
    if magnitude in (0, src.inf):
        return sign | (dst.inf if magnitude else 0), 0
    scale = max(src.scale, dst.scale)
    return pack(units(bits, src) << (scale - src.scale), rm, dst, scale)


def write_vectors(path: Path, random_count: int = 8192, fp: Format = S) -> int:
    one, normal = fp.one, fp.normal
    half, two = one - normal, one + normal
    edges = [0, fp.sign, 1, fp.sign | 1, normal - 1, normal, one - (fp.fraction + 1) * normal,
             one - 1, one, one + 1, fp.inf - 1, fp.inf, fp.sign | fp.inf, fp.nan | 123, fp.sign | fp.inf | 0x123]
    triples = [
        (one + 1, one - 2, fp.sign | one),  # exact cancellation exposes low product bits
        (fp.inf - 1, two, fp.sign | (fp.inf - 1)),  # cancellation rescues overflow
        (normal, one - 1, 0),  # halfway to minimum normal
        (normal, half, normal // 2 - 1),
        (1, half, 0),
        (1, fp.inf - 1, fp.sign | (one - (fp.fraction - 2) * normal - 1)),
        (0, fp.inf, fp.nan), (fp.inf, 0, fp.nan), (fp.inf, fp.inf, fp.sign | fp.inf),
    ]
    rng = Random(0xFADD)
    count = 0
    with path.open("w") as stream:
        def emit(a: int, b: int, c: int, op: int, rm: int) -> None:
            nonlocal count
            if op in (TO_INT, FROM_INT):
                result, flags = convert(a, b, op, rm, fp)
            elif op == CHANGE_PRECISION:
                result, flags = change_precision(a, S if b else D, D if b else S, rm)
            else:
                result, flags = arithmetic(a, b, c, op, rm, fp)
            print(f"{a:08x} {b:08x} {c:08x} {op} {rm} {result:08x} {flags:02x}", file=stream)
            count += 1

        for a, b, op, rm in product(edges, edges, range(7), range(5)):
            emit(a, b, rng.choice(edges), op, rm)
        for (a, b, c), op, rm in product(triples, range(MUL, NMADD + 1), range(5)):
            emit(a, b, c, op, rm)
        for _ in range(random_count):
            emit(rng.getrandbits(fp.width), rng.getrandbits(fp.width), rng.getrandbits(fp.width),
                 rng.randrange(7), rng.randrange(5))

        # Neighbors of half-integers and the four clipping thresholds.
        floats = edges + [sign | (base + delta)
                          for sign, base, delta in product((0, fp.sign), (half, one + fp.quiet,
                              *(one + n * normal for n in (31, 32, 63, 64))), (-1, 0, 1))]
        integers = [((1 << bit) + delta) & ((1 << 64) - 1)
                    for bit, delta in product((0, fp.fraction + 1, 31, 32, 51, 52, 63, 64), (-1, 0, 1, 3))]
        for fmt, rm in product(range(4), range(5)):
            for bits in floats:
                emit(bits, fmt, 0, TO_INT, rm)
            for value in integers:
                emit(value, fmt, 0, FROM_INT, rm)
        for _ in range(random_count):
            op = rng.choice((TO_INT, FROM_INT))
            emit(rng.getrandbits(fp.width if op == TO_INT else 64), rng.randrange(4), 0, op, rng.randrange(5))
        if fp is D:
            # b selects destination precision for FCVT.D.S and FCVT.S.D.
            for rm in range(5):
                for bits in edges + [0x380FFFFFE1000000, 0x380FFFFFF0000000, 0x47EFFFFFF0000000]:
                    emit(bits, 0, 0, CHANGE_PRECISION, rm)
                for bits in (0, S.sign, 1, S.normal - 1, S.normal, S.inf, S.inf + 1, S.nan):
                    emit(bits, 1, 0, CHANGE_PRECISION, rm)
            for i in range(random_count):
                emit(rng.getrandbits(32 if i % 2 else 64), i % 2, 0, CHANGE_PRECISION, rng.randrange(5))
    return count


def divide_sqrt(a: int, b: int, sqrt_op: bool, rm: int, fp: Format) -> tuple[int, int]:
    """Evaluate at full product resolution, jamming any finer residue into bit zero."""
    ma, mb = a & (fp.sign - 1), b & (fp.sign - 1)
    if ma > fp.inf or (not sqrt_op and mb > fp.inf):
        signaling = (ma > fp.inf and not a & fp.quiet) or (not sqrt_op and mb > fp.inf and not b & fp.quiet)
        return fp.nan, NV if signaling else 0
    if sqrt_op:
        if ma == 0 or a == fp.inf:
            return a, 0
        if a & fp.sign:
            return fp.nan, NV
        # Square the target scale before isqrt.
        radicand = units(a, fp) << (3 * fp.scale)
        root = isqrt(radicand)
        return pack(root | int(root * root != radicand), rm, fp, 2 * fp.scale)

    sign = (a ^ b) & fp.sign
    if ma == mb and ma in (0, fp.inf):
        return fp.nan, NV
    if ma == fp.inf:
        return sign | fp.inf, 0
    if mb == 0:
        return sign | fp.inf, DZ
    if ma == 0 or mb == fp.inf:
        return sign, 0
    quotient, remainder = divmod(abs(units(a, fp)) << (2 * fp.scale), abs(units(b, fp)))
    magnitude = quotient | int(remainder != 0)
    return pack(-magnitude if sign else magnitude, rm, fp, 2 * fp.scale)


def write_divsqrt_vectors(path: Path, random_count: int = 4096, fp: Format = S) -> int:
    one, normal = fp.one, fp.normal
    edges = [0, fp.sign, 1, fp.sign | 1, 2, normal - 1, normal, 2 * normal - 1,
             one - normal, one - 1, one, one + 1, one + normal, one + normal + fp.quiet,
             one + 2 * normal, fp.sign | one, fp.inf - 1, fp.inf, fp.sign | fp.inf,
             fp.nan | 123, fp.sign | fp.nan, fp.inf | 1, fp.sign | fp.inf | 0x123]
    rng = Random(0xD175)
    count = 0
    with path.open("w") as stream:
        def emit(a: int, b: int, sqrt_op: bool, rm: int) -> None:
            nonlocal count
            value, flags = divide_sqrt(a, b, sqrt_op, rm, fp)
            print(f"{a:08x} {b:08x} {int(sqrt_op)} {rm} {value:08x} {flags:02x}", file=stream)
            count += 1

        for a, b, rm in product(edges, edges, range(5)):
            emit(a, b, False, rm)
        for a, rm in product(edges, range(5)):
            emit(a, fp.inf | 1, True, rm)  # FSQRT ignores the second operand.
        for i in range(random_count):
            sqrt_op = bool(i % 2)
            emit(rng.getrandbits(fp.width - int(sqrt_op)), rng.getrandbits(fp.width), sqrt_op, rng.randrange(5))
    return count
