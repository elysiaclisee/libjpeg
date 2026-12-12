#!/usr/bin/env bash
set -u

OUT=/workspace/evidence/static
SRC=/workspace/libjpeg-turbo-2.0.90
WORK=/tmp/static_work
mkdir -p "$OUT" "$WORK"

echo "=== [1] GCC -fanalyzer FULL CMAKE BUILD SCAN (libjpeg-turbo 2.0.90) ==="
rm -rf "$WORK/gcc_analyzer"
mkdir -p "$WORK/gcc_analyzer"
cd "$WORK/gcc_analyzer"
t0=$(date +%s)
cmake -G "Unix Makefiles" \
  -DCMAKE_C_COMPILER=gcc \
  -DCMAKE_C_FLAGS="-fanalyzer -O1 -g" \
  -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 \
  "$SRC" >/dev/null 2>&1
make -j"$(nproc)" >"$OUT/gcc_fanalyzer_build_stdout.log" 2>"$OUT/gcc_fanalyzer_2090.log" || true
t1=$(date +%s)
gcc_sec=$((t1 - t0))
gcc_warns=$(grep -cE "warning: .*\[-Wanalyzer-" "$OUT/gcc_fanalyzer_2090.log" || true)
echo "GCC -fanalyzer finished in ${gcc_sec}s | Analyzer warnings: ${gcc_warns}"

echo ""
echo "=== [2] CLANG STATIC ANALYZER (clang --analyze) FULL CMAKE BUILD SCAN ==="
rm -rf "$WORK/clang_sa"
mkdir -p "$WORK/clang_sa"
cd "$WORK/clang_sa"
cmake -G "Unix Makefiles" \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
  -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 \
  "$SRC" >/dev/null 2>&1

python3 - "$WORK/clang_sa/compile_commands.json" "$OUT/clang_sa_2090.log" << 'PY'
import json, subprocess, sys, time, shlex, os
from concurrent.futures import ThreadPoolExecutor

cc_path, log_path = sys.argv[1], sys.argv[2]
cmds = json.load(open(cc_path))
seen = set()
tasks = []
for entry in cmds:
    f = entry["file"]
    if not f.endswith(".c") or f in seen:
        continue
    seen.add(f)
    args = shlex.split(entry["command"])
    clean = [args[0], "--analyze", "-Xanalyzer", "-analyzer-output=text"]
    skip_next = False
    for a in args[1:]:
        if skip_next:
            skip_next = False
            continue
        if a == "-o":
            skip_next = True
            continue
        if a == "-c":
            continue
        clean.append(a)
    clean += ["-o", "/dev/null"]
    tasks.append((entry["directory"], f, clean))

t0 = time.time()
def run_one(t):
    d, f, cmd = t
    p = subprocess.run(cmd, cwd=d, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return f, p.stdout

outputs = []
with ThreadPoolExecutor(max_workers=os.cpu_count() or 2) as ex:
    for f, out in ex.map(run_one, tasks):
        if out.strip():
            outputs.append(f"=== {f} ===\n{out}")

elapsed = int(round(time.time() - t0))
full_log = "\n".join(outputs)
with open(log_path, "w") as fp:
    fp.write(f"# Clang Static Analyzer scan_time_sec={elapsed} files_analyzed={len(tasks)}\n")
    fp.write(full_log)

warns = sum(1 for line in full_log.splitlines() if ": warning:" in line)
print(f"Clang Static Analyzer finished in {elapsed}s ({len(tasks)} C files) | Total warnings: {warns}")
PY

echo ""
echo "=== [3] CPPCHECK FULL C TREE SCAN (if installed) ==="
if command -v cppcheck >/dev/null 2>&1; then
  t0=$(date +%s)
  cppcheck -j"$(nproc)" --enable=all --suppress=missingIncludeSystem --inline-suppr \
    -i "$SRC/build-asan" -i "$SRC/build-afl" -i "$SRC/build-plain" \
    -I "$SRC" -I "$WORK/clang_sa" \
    "$SRC" >"$OUT/cppcheck_stdout.log" 2>"$OUT/cppcheck_2090.log" || true
  t1=$(date +%s)
  cpp_sec=$((t1 - t0))
  cpp_warns=$(grep -cE ":(error|warning|style|performance|portability):" "$OUT/cppcheck_2090.log" || true)
  echo "Cppcheck finished in ${cpp_sec}s | Total findings: ${cpp_warns}"
else
  echo "Cppcheck not installed in container (skipped)."
fi

echo ""
echo "=== [4] CROSS-CHECK ALL STATIC WARNINGS AGAINST 28-BUG GROUND TRUTH ==="
python3 - "$OUT" "$gcc_sec" << 'PY' | tee "$OUT/static_tp_cross_check.log"
import os, re, sys

out_dir = sys.argv[1]
gcc_sec = sys.argv[2]

BUGS = {
    "M1":  ("jdcoefct.c", 580, 610, "unsigned underflow last_block_column - 1"),
    "M2":  ("rdppm.c",    515, 555, "16-bit PPM grayscale heap OOB write"),
    "M3":  ("jdcol565.c", 145, 185, "num_cols underflow OOB write"),
    "M4":  ("jdmerge.c",  200, 260, "stale output_width OOB write"),
    "M5":  ("turbojpeg.c",1550,1650,"tjDecompressToYUV2 scaled OOB"),
    "M6":  ("jdapistd.c", 220, 275, "crop_x + crop_width u32 wrap"),
    "M7":  ("jdapistd.c", 235, 260, "JPOOL_IMAGE upsampler type confusion"),
    "M8":  ("transupp.c", 700, 900, "do_crop_ext_flat/reflect OOB & hang"),
    "M9":  ("jdhuff.h",   220, 250, "HUFF_DECODE_FAST overread"),
    "M10": ("turbojpeg.c",800, 960, "bailout double-free"),
    "M11": ("turbojpeg.c",1915,1950,"xformtypes[8] OOB"),
    "U1":  ("jquant2.c",  360, 420, "RGB565 quantize uninit / c_scales[-1]"),
    "U2":  ("jdcoefct.c", 485, 520, "buffered_image row-1 uninit"),
    "U3":  ("jdcoefct.c", 330, 390, "prev_coef_bits_latch uninit"),
    "U4":  ("rdppm.c",    640, 720, "rescale uninit lookup"),
    "A1":  ("rdgif.c",    300, 390, "width=0 div-by-zero"),
    "A2":  ("jdcoefct.c", 200, 290, "narrow vertical progressive abort"),
    "A3":  ("jdapistd.c", 360, 440, "jpeg_skip_scanlines u32 wrap hang"),
    "A4":  ("turbojpeg.c",520, 555, "tjBufSize PAD(w)*PAD(h) int32 overflow"),
    "A5":  ("turbojpeg.c",920, 965, "YUV plane offset int32 overflow"),
    "A6":  ("rdswitch.c", 50,  90,  "signed long overflow val*=10"),
    "A7":  ("rdbmp.c",    560, 600, "biWidth*3 signed int32 overflow"),
    "R1":  ("cdjpeg.c",   55,  80,  "-verbose disables -maxscans"),
    "R2":  ("jpegtran.c", 450, 560, "-drop bypasses -maxscans"),
    "R3":  ("jdmarker.c", 1040,1110,"save_marker O(N^2) linked list"),
    "R4":  ("jmemnobs.c", 90,  125, "negative max_memory_to_use wrap"),
    "R5":  ("turbojpeg.c",110, 160, "missing TJFLAG_LIMITSCANS"),
    "R6":  ("djpeg.c",    550, 650, "-memsrc bypasses -maxmemory"),
}

def analyze_log(name, path, pat):
    if not os.path.exists(path):
        print(f"\n[{name}] Log not found: {path}")
        return
    txt = open(path, errors="replace").read()
    lines = txt.splitlines()
    warns = []
    for ln in lines:
        m = pat.search(ln)
        if m:
            fname = os.path.basename(m.group(1))
            lno = int(m.group(2))
            msg = m.group(3).strip()
            warns.append((fname, lno, msg))
    print(f"\n=== {name} ({len(warns)} warnings parsed) ===")
    file_hits = {}
    bug_hits = []
    for fname, lno, msg in warns:
        file_hits[fname] = file_hits.get(fname, 0) + 1
        for bid, (bf, lo, hi, desc) in BUGS.items():
            if fname == bf and lo <= lno <= hi:
                bug_hits.append((bid, fname, lno, msg))
    print(f"Warnings inside ANY of the 28 bug line-windows: {len(bug_hits)}")
    for bh in bug_hits:
        print(f"  CANDIDATE {bh[0]} @ {bh[1]}:{bh[2]} -> {bh[3]}")
    if len(warns) <= 80:
        for fname, lno, msg in warns:
            print(f"  WARN {fname}:{lno} -> {msg}")
    else:
        sev = {}
        for ln in lines:
            sm = re.search(r":(error|warning|style|performance|portability):", ln)
            if sm:
                sev[sm.group(1)] = sev.get(sm.group(1), 0) + 1
        if sev:
            print("  Severity breakdown:", sev)
        top = sorted(file_hits.items(), key=lambda kv: -kv[1])[:10]
        print("  Top 10 files by warning count:", top)

analyze_log(
    "GCC -fanalyzer (time=" + gcc_sec + "s)",
    os.path.join(out_dir, "gcc_fanalyzer_2090.log"),
    re.compile(r"([^:\s/]+\.[ch]):(\d+):\d+:\s*warning:\s*(.*\[-Wanalyzer-[^\]]+\])")
)
analyze_log(
    "Clang Static Analyzer",
    os.path.join(out_dir, "clang_sa_2090.log"),
    re.compile(r"([^:\s/]+\.[ch]):(\d+):\d+:\s*warning:\s*(.*)")
)
analyze_log(
    "Cppcheck",
    os.path.join(out_dir, "cppcheck_2090.log"),
    re.compile(r"([^:\s/]+\.[ch]):(\d+):\d+:\s*(?:error|warning|style|performance|portability):\s*(.*)")
)
PY
