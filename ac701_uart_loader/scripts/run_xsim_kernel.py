#!/usr/bin/env python3
"""Run an XSIM snapshot through the 2025.2 kernel when loopback is unavailable."""

import os
import resource
from pathlib import Path
import subprocess
import sys
from threading import Timer

snapshot = sys.argv[1]
vivado = Path(sys.argv[2])
kernel = Path("xsim.dir") / snapshot / "xsimk"
env = dict(os.environ)
library_dir = str(vivado / "lib" / "lnx64.o")
if env.get("LD_LIBRARY_PATH"):
    library_dir += ":" + env["LD_LIBRARY_PATH"]
env["LD_LIBRARY_PATH"] = library_dir

# Limit the kernel address space so a simulator fault cannot exhaust host RAM.
resource.setrlimit(resource.RLIMIT_AS, (4 * 1024**3, 4 * 1024**3))

with subprocess.Popen(
    [kernel], env=env, text=True, stdin=subprocess.PIPE,
    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
) as proc:
    watchdog = Timer(1200, proc.kill)
    watchdog.start()
    try:
        for line in proc.stdout:
            print(line, end="", flush=True)
            if line.startswith("=elaboration-done,"):
                proc.stdin.write("1-exec-run\n")
            elif line.startswith("1*stopped,"):
                # XSIM reports time in picoseconds. The testbench times out at 20 ms.
                proc.stdin.write("2-exec-continue -time 20100000000\n")
            elif line.startswith("2*stopped,"):
                proc.stdin.write("3-gdb-exit\n")
            else:
                continue
            proc.stdin.flush()
    finally:
        watchdog.cancel()
    if proc.wait() != 0:
        sys.exit("XSIM kernel failed or timed out")
