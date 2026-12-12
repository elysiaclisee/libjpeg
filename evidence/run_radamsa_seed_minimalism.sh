#!/usr/bin/env bash
set -u

OUT=/workspace/evidence/tv1
LOG="$OUT/radamsa_seed_minimalism.log"
mkdir -p "$OUT" /workspace/seeds /tmp/radamsa_min

echo "=== [1] GENERATE VALID ~4.9 KB 64x64 GIF87a SEED ==="
python3 - << 'PY'
def build_valid_gif(width, height):
    # GIF87a Header + Logical Screen Descriptor (256-color Global Color Table, 768 bytes)
    out = bytearray()
    out += b"GIF87a"
    out += width.to_bytes(2, "little") + height.to_bytes(2, "little")
    out += bytes([0xF7, 0x00, 0x00])  # GCT flag=1, color res=7, sort=0, size=7 (256 entries)
    for i in range(256):
        out += bytes([i, (i * 3) & 0xFF, (255 - i) & 0xFF])

    # Local Image Descriptor (10 bytes: 0x2C, left=0, top=0, w, h, packed=0)
    out += b"\x2c" + (0).to_bytes(2, "little") + (0).to_bytes(2, "little")
    out += width.to_bytes(2, "little") + height.to_bytes(2, "little") + b"\x00"

    # Uncompressed 8-bit LZW stream: min_code_size=8, clear=256, eoi=257, 9-bit codes
    # Emit Clear (256) every 120 pixels so code width stays 9 bits forever!
    bits = 0
    nbits = 0
    lzw_bytes = bytearray()

    def write_code(code):
        nonlocal bits, nbits
        bits |= (code << nbits)
        nbits += 9
        while nbits >= 8:
            lzw_bytes.append(bits & 0xFF)
            bits >>= 8
            nbits -= 8

    write_code(256)  # Initial Clear code
    total_px = width * height
    for idx in range(total_px):
        if idx > 0 and idx % 120 == 0:
            write_code(256)
        write_code((idx * 7) & 0xFF)
    write_code(257)  # End of Information
    if nbits > 0:
        lzw_bytes.append(bits & 0xFF)

    out.append(8)  # LZW Minimum Code Size
    pos = 0
    while pos < len(lzw_bytes):
        chunk = lzw_bytes[pos:pos + 255]
        out.append(len(chunk))
        out += chunk
        pos += len(chunk)
    out.append(0)    # Block Terminator
    out.append(0x3B) # GIF Trailer
    return bytes(out)

data = build_valid_gif(64, 64)
path = "/workspace/seeds/large_64x64.gif"
with open(path, "wb") as f:
    f.write(data)
print(f"Wrote {path}: {len(data)} bytes (64x64 valid GIF87a)")
PY

# Verify cjpeg accepts large_64x64.gif cleanly
ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /workspace/seeds/large_64x64.gif
echo "Baseline large_64x64.gif cjpeg exit code: $?"

echo ""
echo "=== [2] CONTROLLED RADAMSA SEED MINIMALISM BENCHMARK (500 ITERATIONS EACH) ==="
{
  echo "Black-Box Mutation Seed Minimalism Experiment (Radamsa + build-asan/cjpeg 2.0.90)"
  echo "Target Bug: A1 (CVE-2021-20205, 0-width GIF division by zero at jmemmgr.c:457 / rdgif.c:504)"
  echo "Budget per seed: 500 deterministic Radamsa mutations (-s 1..500)"
  echo "--------------------------------------------------------------------------------"

  for seed in /workspace/seeds/sample.gif /workspace/seeds/large_64x64.gif; do
    sz=$(wc -c < "$seed")
    density=$(python3 -c "print(f'{2.0/$sz*100:.4f}%')")
    crashes=0
    first_iter="None"
    first_ms=0
    t0=$(date +%s%N)

    for i in $(seq 1 500); do
      radamsa -s "$i" "$seed" > /tmp/radamsa_min/mut.gif
      out=$(ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /tmp/radamsa_min/mut.gif 2>&1)
      if echo "$out" | grep -qE "AddressSanitizer: FPE|Floating point exception"; then
        crashes=$((crashes + 1))
        if [ "$first_iter" = "None" ]; then
          t_hit=$(date +%s%N)
          first_ms=$(( (t_hit - t0) / 1000000 ))
          first_iter="$i"
        fi
      fi
    done

    t1=$(date +%s%N)
    total_ms=$(( (t1 - t0) / 1000000 ))
    rate=$(python3 -c "print(f'{500.0/($total_ms/1000.0):.2f}')")
    echo "Seed: $(basename "$seed")"
    echo "  Size (bytes):            $sz"
    echo "  Width-field density:     2 / $sz = $density"
    echo "  Iterations run:          500"
    echo "  Crashes (A1 FPE hits):   $crashes / 500"
    echo "  First crash iteration:   $first_iter (at ${first_ms} ms)"
    echo "  Total time:              ${total_ms} ms (${rate} exec/s)"
    echo ""
  done
} | tee "$LOG"
