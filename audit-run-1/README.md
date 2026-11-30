# Hướng dẫn đọc báo cáo & chạy lại kiểm chứng bằng Docker

## 1. Các tệp báo cáo tiếng Việt
- [REPORT.md](REPORT.md): Báo cáo tổng quan (bảng đối chiếu 13 mục PDF, 25 lỗ hổng đã xác nhận, 17 mục cần kiểm chứng thêm và tổng kết độ phủ).
- [FINDINGS-DETAIL.md](FINDINGS-DETAIL.md): Chi tiết từng lỗ hổng đã xác nhận, vị trí dòng code, log thực tế và hướng vá.
- [NEEDS-VALIDATION.md](NEEDS-VALIDATION.md): 17 mục cần môi trường bổ sung (Java JDK / 32-bit `-m32` / LLP64 / mẫu thử chuyên biệt).
- Dữ liệu chuẩn hóa: [findings.json](findings.json), [coverage-ledger.json](coverage-ledger.json), [architecture.md](architecture.md), [run-metadata.json](run-metadata.json).

## 2. Chuẩn bị môi trường Docker
1. Đảm bảo thư mục gốc repo có sẵn hai cây mã nguồn `libjpeg-turbo-2.0.90/` và `libjpeg-turbo-2.1.0/` (đã nằm trong `.gitignore` của repo).
2. Build Docker image (nếu chưa có):
   ```bash
   docker build -t libjpeg-turbo-fuzz:latest .
   ```
   *(Image này sẽ tự động biên dịch sẵn `build-asan` cho cả `2.0.90` và `2.1.0` thông qua `build_asan.sh`.)*

## 3. Chạy lại các script kiểm chứng trong Docker cô lập
Mỗi bộ kiểm chứng nằm dưới `agents/<tên-verifier>/scratch/*.sh`, và toàn bộ log kết quả đã lưu sẵn ở `agents/<tên-verifier>/artifacts/*.log`.

Ví dụ chạy lại bộ kiểm chứng GCC ASan+UBSan (`verifier-gcc-asan/scratch/run_gcc.sh`) từ thư mục gốc repo:

**PowerShell (Windows):**
```powershell
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges:true --memory 1g --cpus 2 --pids-limit 128 `
  -v "${PWD}:/src:ro" `
  -v "${PWD}/audit-run-1/agents/verifier-gcc-asan/scratch:/scratch:rw" `
  --tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m `
  --tmpfs /work:rw,exec,nosuid,nodev,size=1g `
  -w /work libjpeg-turbo-fuzz:latest `
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/work TMPDIR=/tmp `
  bash -c "tr -d '\r' < /scratch/run_gcc.sh > /work/run.sh && bash /work/run.sh"
```

**Bash (Linux/macOS):**
```bash
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges:true --memory 1g --cpus 2 --pids-limit 128 \
  -v "$PWD:/src:ro" \
  -v "$PWD/audit-run-1/agents/verifier-gcc-asan/scratch:/scratch:rw" \
  --tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m \
  --tmpfs /work:rw,exec,nosuid,nodev,size=1g \
  -w /work libjpeg-turbo-fuzz:latest \
  env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/work TMPDIR=/tmp \
  bash -c "tr -d '\r' < /scratch/run_gcc.sh > /work/run.sh && bash /work/run.sh"
```

*(Thay `verifier-gcc-asan` và `run_gcc.sh` bằng các bộ khác như `verifier-resources-210/scratch/run_batch1_fix.sh`, `verifier-core-210/scratch/run_batch3.sh`, `verifier-turbojpeg-210/scratch/run_batch4.sh`, `verifier-2090-diff/scratch/run_batch2.sh`, `verifier-clean-nopie/scratch/run_nopie.sh`.)*
