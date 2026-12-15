# SPDX-License-Identifier: BSD-3-Clause
"""Exercise checker failures with real Spike logs and the normal RTL harness."""

from argparse import Namespace
from pathlib import Path
import tempfile
import unittest

from script import program, reference, verify


class VerificationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory(prefix="rudra-checker-")
        cls.addClassCleanup(temporary.cleanup)
        cls.root = Path(temporary.name)
        cls.settings = dict(i_latency=1, d_latency=1, wave=False, coverage=False,
                            seed=1, max_cycles=10000, timeout=30, watchdog=256)
        cls.binary = verify.build_simulator(cls.root / "build", cls.root, Namespace(**cls.settings))

    def setUp(self):
        self.work = self.root / self._testMethodName
        self.work.mkdir()

    def prepare(self, source):
        program.build(source, self.work)
        self.assertEqual(program.run_spike(self.work, 20000, 10), 0)
        self.count = reference.normalize(self.work, 20000)

    def simulate(self, **settings):
        args = Namespace(**(self.settings | settings))
        return verify.simulate(self.binary, self.work, self.count, args)

    def test_one_bit_data_corruption_stops_at_first_load(self):
        self.prepare(program.ASM / "smoke.s")
        data = self.work / "data.hex"
        words = data.read_text().splitlines()
        words[4] = f"{int(words[4], 16) ^ 1:08x}"
        data.write_text("\n".join(words) + "\n")
        result = self.simulate()
        self.assertEqual(result["status"], "MISMATCH")
        self.assertIn("xor=0x1", result["detail"])
        self.assertIn("PC 0x8", result["detail"])
        self.assertEqual(result["events"], 6)
        self.assertEqual(len((self.work / "rtl.log").read_text().splitlines()), 6)

    def test_fetch_watchdog(self):
        self.prepare(program.ASM / "smoke.s")
        result = self.simulate(watchdog=3)
        self.assertEqual(result["status"], "NO_PROGRESS")
        self.assertEqual(result["cycles"], 3)
        self.assertNotEqual(result["fetch_pending"], "0000")

    def test_retiring_loop(self):
        source = self.work / "spin.s"
        source.write_text(".text\n.global _start\n_start: j _start\n")
        self.prepare(source)
        self.assertEqual(self.count, 0)
        result = self.simulate(max_cycles=80)
        self.assertEqual(result["status"], "CYCLE_LIMIT")
        self.assertGreater(result["retired"], 10)

    def test_incomplete_reference(self):
        self.prepare(program.ASM / "smoke.s")
        log = self.work / "spike.log"
        log.write_text("\n".join(log.read_text().splitlines()[:12]))
        self.count = reference.normalize(self.work, 20000)
        self.assertEqual(self.simulate()["status"], "MISSING_EXIT")

    def test_trap_at_first_user_instruction(self):
        self.prepare(program.ASM / "modes.s")
        result = self.simulate()
        self.assertEqual(result["status"], "PASS")
        self.assertEqual(result["traps"], 2)
        self.assertEqual(result["events"], result["retired"] + 2)
