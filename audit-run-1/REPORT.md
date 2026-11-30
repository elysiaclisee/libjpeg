# Báo Cáo Kiểm Toán Bảo Mật — `Libjpeg` (`libjpeg-turbo` 2.0.90 & 2.1.0)

## 1. Thông tin phiên kiểm toán
- **Mã phiên:** `run-1` (Profile: `standard`, không đặt trần ngân sách tác nhân).
- **Kho mã nguồn:** `d:/Libjpeg` — Commit `f8bdb89789870458431f1eb6a9c727c493c37f41` (nhánh `hang/cve-2021-29390`, worktree có file untracked cục bộ không đưa vào phạm vi đánh giá).
- **Phạm vi kiểm toán:** Toàn bộ mã nguồn C/ASM/JNI trong `libjpeg-turbo-2.0.90` và `libjpeg-turbo-2.1.0`, cùng các script build (`Dockerfile`, `build_asan.sh`, `run_fuzz.ps1`).
- **Loại trừ theo yêu cầu:** Bỏ qua 3 CVE đã tìm thấy trước đó (`CVE-2021-20205`, `CVE-2021-29390`, `CVE-2021-46822`).
- **Chính sách thực thi:** Chỉ phân tích mã nguồn và chạy kiểm chứng cục bộ trong Docker sandbox cô lập (`--network none --read-only --cap-drop ALL --security-opt no-new-privileges:true --memory 1g --cpus 2`, mã nguồn gắn chỉ đọc `/src:ro`, chỉ ghi vào thư mục `scratch/`, sau đó script phía parent kiểm duyệt và chuyển log hợp lệ sang `artifacts/`).
- **Hạn chế công cụ đã tự động bỏ qua:**
  - Không có công cụ **ARM64 / QEMU** cục bộ (bỏ qua chạy thử mục #12).
  - Không có **JDK** trong Docker và không có **CMake + ASan** trên Windows host (8 lỗi Java JNI giữ ở mức `needs_validation`).
  - Không có thư viện **32-bit (`-m32`)** trong Docker và không có compiler ASan LLP64 trên Windows (các lỗi tràn `long` 32-bit/LLP64 giữ ở mức `needs_validation`).
  - `clang 14` MSan bị lỗi ánh xạ shadow memory trên kernel WSL2 hiện tại; đã dùng **Valgrind Memcheck (`--track-origins=yes`)** thay thế.
  - Node.js trên Windows không hỗ trợ cờ POSIX `O_NOFOLLOW | O_NONBLOCK` của `validate-*.cjs` (và WSL/Docker không có Node.js offline); đã kiểm tra schema JSON tương đương bằng Python và đạt 100%.

---

## 2. Đánh giá tổng quan bảo mật
- **Kết quả ngắn gọn:** Kiểm toán đã **xác nhận 25 lỗ hổng (`confirmed`)** đều có log ASan/UBSan/Valgrind thực tế, **17 mục cần kiểm chứng thêm (`needs_validation`)**, và **1 mục bác bỏ (`rejected`)**.
- **Điểm đáng chú ý nhất:** Trong 25 lỗi đã xác nhận, có tới **19 lỗi vẫn còn tồn tại trên bản đã vá `libjpeg-turbo-2.1.0`** (gồm **6 lỗi mức Cao — High**, **10 lỗi mức Trung bình — Medium**, **3 lỗi mức Thấp — Low**). 6 lỗi còn lại thuộc bản `2.0.90` đã được vá ở `2.1.0`.
- **Về 3 nhóm trọng tâm người dùng yêu cầu:**
  1. **An toàn bộ nhớ & mã nhị phân (Native/FFI):** Phát hiện nhiều lỗi nghiêm trọng nhất — tràn bộ đệm Heap (ghi/đọc ngoài biên), nhầm kiểu cấu trúc (`type confusion`), đọc bộ nhớ chưa khởi tạo, tràn số nguyên 32-bit, và 8 lỗi FFI/JNI nghiêm trọng.
  2. **Tài nguyên dùng chung, hạn mức & DoS:** Phát hiện nhiều lỗi vô hiệu hóa hạn mức (`-verbose` làm mất tác dụng `-maxscans`, `jpegtran -drop` bỏ qua mọi giới hạn, `save_marker` tốn CPU bậc hai $O(N^2)$ và vượt `-maxmemory`, `max_memory_to_use` âm biến thành 18.4 EB).
  3. **Giao thức HTTP, Cache & Xác thực:** **Không áp dụng (`not_applicable`)**. Toàn bộ kho mã nguồn là thư viện xử lý ảnh C/ASM/JNI thuần, **không có bất kỳ dòng mã HTTP, socket, cache hay xác thực nào**.

---

## 3. Kết quả kiểm chứng danh sách 13 mục trong tài liệu PDF

| STT (PDF) | Nội dung trong PDF | Trạng thái thực tế (`2.0.90` vs `2.1.0`) | Kết quả & File log |
| :---: | :--- | :--- | :--- |
| **#1** | `CVE-2021-29390` (nhánh ngang `jdcoefct.c`) | **Bỏ qua** (thuộc 3 CVE cũ). *Tuy nhiên phát hiện nhánh dọc tương tự vẫn chưa vá ở `2.1.0`!* | Xem lỗi mới `jdcoefct.c:478,563` |
| **#2** | Block smoothing đọc DCT chưa khởi tạo (`jdcoefct.c:407`) | **Hợp lệ — Đã xác nhận (`confirmed`)** | `2.0.90`: 213 lỗi Valgrind; `2.1.0`: 0 lỗi. Log: [pdf2_jdcoefct_uninit_valgrind.log](agents/verifier-2090-diff/artifacts/pdf2_jdcoefct_uninit_valgrind.log) |
| **#4** | `CVE-2021-20205` (GIF `width=0`) | **Bỏ qua** (thuộc 3 CVE cũ) | — |
| **#5** | Progressive JPEG thiếu bảng Huffman (`jcphuff-sse2.asm`) | **Hợp lệ về mã nguồn (`needs_validation`)** — PDF ghi nhầm sang giải nén `jdphuff.c`, thực tế là lỗi nén SSE2 ghi tràn Heap ở `2.0.90` | File `testorig.ppm` chưa kích hoạt đủ điều kiện `symbol >= 257`. Log: [pdf5_sse2_jcphuff_gcc.log](agents/verifier-gcc-asan/artifacts/pdf5_sse2_jcphuff_gcc.log) |
| **#6** | Cờ `TJFLAG_LIMITSCANS` chống DoS | **Hợp lệ — Đã xác nhận (`confirmed`)** — PDF ghi nhầm tên hàm `tjDecompress3`, thực tế dùng `tjDecompress2` | `2.0.90` không có cờ; `2.1.0` chặn ở scan 501. Log: [pdf6_tjflag_limitscans_2090_vs_210.log](agents/verifier-resources-210/artifacts/pdf6_tjflag_limitscans_2090_vs_210.log) |
| **#7** | `CVE-2021-46822` (PPM/PGM 16-bit) | **Bỏ qua** (thuộc 3 CVE cũ) | — |
| **#9** | `jpeg_skip_scanlines` + `crop` / `do_fancy_upsampling=FALSE` | **Không có thay đổi giữa `2.0.90` và `2.1.0`**, *nhưng phát hiện 4 lỗi tràn bộ đệm/nhầm kiểu vẫn còn trên cả `2.1.0`!* | Đã xác nhận 4 lỗi mới trong `jdapistd.c` và `jdmerge.c` |
| **#10** | `tjDecompressToYUV2` ảnh Grayscale để rác U/V | **Không hợp lệ cho diff `2.0.90->2.1.0`** — Theo thiết kế `TJSAMP_GRAY` chỉ có 1 mặt phẳng Y (ghi nhận ở mục Hardening). *Phát hiện lỗi mới tràn Heap khi scale ở `2.1.0`!* | Xem lỗi mới `tjDecompressToYUV2` |
| **#11** | `djpeg -crop` kết hợp `-scale` / `-colors` | **Không có thay đổi giữa `2.0.90` và `2.1.0`**, *nhưng xác nhận lỗi tràn số `djpeg -crop` trên `2.1.0`!* | Log: [210_crop_u32_wrap_gcc.log](agents/verifier-gcc-asan/artifacts/210_crop_u32_wrap_gcc.log) |
| **#12** | ARM64 Neon SIMD lệch biên | **Không hợp lệ & Bỏ qua** — Diff chỉ đổi `CLZL->CLZLL` cho Visual Studio, không có lỗi alignment và không có máy ARM64 | Đánh dấu `out_of_scope` |
| **#13** | `jcarith.c` / `jdarith.c` cắt cụt SOF9/SOF10 | **PDF mô tả sai nhóm** — `jcarith.c` không đổi, không có lỗi lặp trạng thái; `jdarith.c:673` & `jdphuff.c:131` sửa lỗi biến chưa khởi tạo (`needs_validation`) | Log thử đầu tiên: [pdf13_jdphuff_jdarith_uninit_valgrind.log](agents/verifier-2090-diff/artifacts/pdf13_jdphuff_jdarith_uninit_valgrind.log) |
| **#14** | `rdbmp.c` / `rdppm.c` tràn số nguyên & uninit | **Hợp lệ — Đã xác nhận (`confirmed`)** (riêng `biHeight=INT_MIN` đã được chặn từ `2.0.90`) | `rdbmp` UBSan overflow + `rdppm` 16 lỗi Valgrind ở `2.0.90` (0 lỗi ở `2.1.0`). Log: [pdf14_rdbmp_ubsan_and_rdppm_valgrind.log](agents/verifier-2090-diff/artifacts/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log) |
| **#15** | `tjTransform` thiếu kiểm tra biên MCU | **Không có thay đổi trong `transupp.c`**, *nhưng phát hiện lỗi đọc tràn `xformtypes`, lỗi đọc tràn `do_crop_ext_flat`, và vòng lặp vô hạn `do_crop_ext_reflect` ở `2.1.0`!* | Log: [210_transupp_crop_ext_flat_oob_and_reflect_hang.log](agents/verifier-turbojpeg-210/artifacts/210_transupp_crop_ext_flat_oob_and_reflect_hang.log) |

---

## 4. Bảng tổng hợp 25 lỗ hổng đã xác nhận (`confirmed`)

### A. 19 lỗ hổng VẪN CÒN TỒN TẠI trên `libjpeg-turbo-2.1.0` (và `2.0.90`)

| # | Mức độ | Tên lỗ hổng | Vị trí chính | Kết quả quan sát & Log |
| :-: | :---: | :--- | :--- | :--- |
| 1 | **High** | Tràn ghi Heap trong `jdcol565.c` do underflow `num_cols` về `0xFFFFFFFF` | `2.1.0/jdcol565.c:29,139,164` | ASan `heap-buffer-overflow WRITE` ([log](agents/verifier-gcc-asan/artifacts/210_jdcol565_gcc.log)) |
| 2 | **High** | Tràn ghi Heap trong `tjDecompressToYUV2()` khi giải nén có thu phóng (quên gán `scaledw/scaledh`) | `2.1.0/turbojpeg.c:1826,1776` | ASan `heap-buffer-overflow WRITE` vượt 1000 byte ([log](agents/verifier-gcc-asan/artifacts/210_tjDecompressToYUV2_gcc.log)) |
| 3 | **High** | Tràn ghi Heap trong `merged_2v_upsample()` sau `jpeg_crop_scanline()` do `out_row_width` cũ | `2.1.0/jdmerge.c:238,549` | ASan `WRITE of size 681` vào vùng 48 byte ([log](agents/verifier-core-210/artifacts/210_jdmerge_crop_stale_width_oob.log)) |
| 4 | **High** | Tràn số nguyên 32-bit trong `djpeg -crop` / `jpeg_crop_scanline()` gây tràn ghi Heap | `2.1.0/djpeg.c:762`, `jdapistd.c:170` | ASan `heap-buffer-overflow WRITE` ở `jdsample.c:395` ([log](agents/verifier-gcc-asan/artifacts/210_crop_u32_wrap_gcc.log)) |
| 5 | **High** | Nhầm kiểu cấu trúc (`type confusion`) ghi hỏng Heap trong `jpeg_crop_scanline()` khi bật merged upsampling | `2.1.0/jdapistd.c:244`, `jdsample.c:430` | Ghi đè hỏng 36 byte ngoài vùng 88 byte của struct ([log](agents/verifier-gcc-asan/artifacts/210_typeconf_gcc.log)) |
| 6 | **High** | Đọc tràn Heap (`do_crop_ext_flat`) & vòng lặp vô hạn (`do_crop_ext_reflect`) với ảnh hẹp `< 1 iMCU` | `2.1.0/transupp.c:453,545` | ASan `READ` ngoài biên (lùi 104B) & treo `exit=124` ([log](agents/verifier-turbojpeg-210/artifacts/210_transupp_crop_ext_flat_oob_and_reflect_hang.log)) |
| 7 | **Medium** | Kết hợp `JCS_RGB565` + `quantize_colors` đọc Heap chưa khởi tạo (1-pass) & đọc ngoài mảng `-1` (2-pass) | `2.1.0/jdcolor.c:828`, `jquant2.c:383` | 33.823 lỗi Valgrind & UBSan `index -1 out of bounds` ([log](agents/verifier-core-210/artifacts/210_jdpostct_rgb565_quantize.log)) |
| 8 | **Medium** | Đọc ngoài mảng tĩnh `xformtypes[8]` do không kiểm tra `t[i].op` trong `tjTransform()` | `2.1.0/turbojpeg.c:1934` | UBSan `index 8 out of bounds` ([log](agents/verifier-gcc-asan/artifacts/210_tjTransform_op_gcc.log)) |
| 9 | **Medium** | Underflow nhánh dọc `last_iMCU_row - 1` (chưa vá kèm `CVE-2021-29390`) gây crash ảnh cao `<= 8px` | `2.1.0/jdcoefct.c:478,563` | Lỗi nghiêm trọng `Bogus virtual array access` ([log](agents/verifier-gcc-asan/artifacts/210_jdcoefct_vertical_gcc.log)) |
| 10 | **Medium** | Thiếu cộng `access_rows` ở hàng `iMCU == 1` gây đọc Heap chưa khởi tạo ở chế độ `buffered_image` | `2.1.0/jdcoefct.c:498-503` | 92 lỗi Valgrind trong `decompress_smooth_data` ([log](agents/verifier-clean-nopie/artifacts/210_jdcoefct_row1_uninit_nopie.log)) |
| 11 | **Medium** | Tràn số nguyên 32-bit trong `jpeg_skip_scanlines()` vượt qua chốt chặn cuối ảnh gây treo CPU | `2.1.0/jdapistd.c:421`, `jmemmgr.c:909` | Treo vượt ngưỡng `timeout 5s` (`exit=124`) ([log](agents/verifier-gcc-asan/artifacts/210_skip_u32_wrap_gcc.log)) |
| 12 | **Medium** | Tràn nhân số nguyên 32-bit trong `tjBufSize()` / `TJBUFSIZE()` | `2.1.0/turbojpeg.c:536,554` | UBSan `65536 * 65536` tràn `int` ([log](agents/verifier-turbojpeg-210/artifacts/210_tjBufSize_int32_overflow.log)) |
| 13 | **Medium** | Tràn nhân 32-bit tính địa chỉ mặt phẳng YUV trong 4 hàm TurboJPEG YUV | `2.1.0/turbojpeg.c:942,1137,1604,1846` | UBSan `1073741824 * 4` tràn `int` ([log](agents/verifier-turbojpeg-210/artifacts/210_yuv_plane_offset_int32_overflow.log)) |
| 14 | **Medium** | Cờ `-verbose` / `-debug` âm thầm vô hiệu hóa chống DoS `-maxscans` trong `djpeg` và `jpegtran` | `2.1.0/cdjpeg.c:67` | `-maxscans 2` chặn (`exit=1`); thêm `-verbose` chạy hết 10 scan (`exit=0`) ([log](agents/verifier-resources-210/artifacts/cdjpeg_verbose_bypasses_maxscans.log)) |
| 15 | **Medium** | Ảnh phụ `jpegtran -drop` bỏ qua toàn bộ `-maxscans`, `-maxmemory` và `-strict` | `2.1.0/jpegtran.c:586-597` | Ảnh chính bị chặn (`exit=1`); ảnh `-drop` vượt qua hết (`exit=0`) ([log](agents/verifier-clean-nopie/artifacts/jpegtran_drop_nopie.log)) |
| 16 | **Medium** | `save_marker()` duyệt nối đuôi $O(N^2)$ (khuếch đại CPU) và cấp phát `alloc_large` vượt `-maxmemory` | `2.1.0/jdmarker.c:778,822` | File 160 KB tốn 3.897 ms (gấp 56 lần) & 10.6 MB RSS dù đặt `-maxmemory 1m` ([log](agents/verifier-resources-210/artifacts/save_marker_quadratic_and_maxmemory.log)) |
| 17 | **Medium** | `max_memory_to_use` âm bị ép kiểu thành 18.4 EB trong `jpeg_mem_available()` (vô hiệu hóa hạn mức RAM) | `2.1.0/jmemnobs.c:75`, `jmemmgr.c:655` | `-1000` biến thành `18446744073709550616` (`0xfffffffffffffc18`) ([log](agents/verifier-resources-210/artifacts/jmemmgr_negative_maxmemory.log)) |
| 18 | **Low** | `djpeg -memsrc` dùng `realloc(+4096)` không giới hạn, bỏ qua `-maxmemory` | `2.1.0/djpeg.c:649` | File 8.39 MB dùng 319 MB RSS (ASan) bất chấp `-maxmemory 1m` ([log](agents/verifier-resources-210/artifacts/djpeg_memsrc_bypasses_maxmemory.log)) |
| 19 | **Low** | Tràn số nguyên `signed long` khi đọc file `-scans` / `-qtables` | `2.1.0/rdswitch.c:67` | UBSan `signed integer overflow` ([log](agents/verifier-gcc-asan/artifacts/210_rdswitch_and_rdcolmap_gcc.log)) |

### B. 6 lỗ hổng trên `libjpeg-turbo-2.0.90` (đã được vá ở `2.1.0`, ngoài 3 CVE đã bỏ qua)

| # | Mức độ | Tên lỗ hổng | Vị trí (`2.0.90`) | Kết quả quan sát & Log |
| :-: | :---: | :--- | :--- | :--- |
| 20 | **High** | Đọc tràn Heap & underflow `bytes_in_buffer` trong `HUFF_DECODE_FAST` / `decode_mcu_fast` | `2.0.90/jdhuff.h:237`, `jdhuff.c:689` | ASan `heap-buffer-overflow READ` ([log](agents/verifier-2090-diff/artifacts/2090_jdhuff_fast_overread.log)) |
| 21 | **High** | Giải phóng hai lần (`double-free`) & rò rỉ bộ nhớ khi lỗi sau `realloc` trong TurboJPEG `bailout` | `2.0.90/turbojpeg.c:692,1060,1977` | `2.0.90`: ASan `double-free`; `2.1.0`: sạch `exit=0` ([log](agents/verifier-2090-diff/artifacts/2090_turbojpeg_bailout_double_free.log)) |
| 22 | **Medium** | Đọc `prev_coef_bits_latch` chưa khởi tạo trong `smoothing_ok()` (PDF #2) | `2.0.90/jdcoefct.c:407,521` | `2.0.90`: 213 lỗi Valgrind; `2.1.0`: 0 lỗi ([log](agents/verifier-2090-diff/artifacts/pdf2_jdcoefct_uninit_valgrind.log)) |
| 23 | **Medium** | Đọc bảng `source->rescale` chưa khởi tạo trong `rdppm.c` khi `maxval < 255` (PDF #14) | `2.0.90/rdppm.c:712,422` | `2.0.90`: 16 lỗi Valgrind; `2.1.0`: 0 lỗi ([log](agents/verifier-2090-diff/artifacts/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log)) |
| 24 | **Medium** | Thiếu giới hạn số scan Progressive trong TurboJPEG `2.0.90` (PDF #6) | `2.0.90/turbojpeg.c:1290` | `2.0.90` không có cờ; `2.1.0` chặn ở scan 501 ([log](agents/verifier-resources-210/artifacts/pdf6_tjflag_limitscans_2090_vs_210.log)) |
| 25 | **Low** | Tràn số nguyên 32-bit `biWidth * 3` trong `2.0.90/rdbmp.c` (PDF #14) | `2.0.90/rdbmp.c:578,634` | UBSan `signed integer overflow` ([log](agents/verifier-2090-diff/artifacts/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log)) |

*(Xem hướng dẫn chi tiết từng bước, mã nguồn, lệnh chạy và cách vá trong [FINDINGS-DETAIL.md](FINDINGS-DETAIL.md).)*

---

## 5. Tóm tắt 17 mục cần kiểm chứng thêm (`needs_validation`)
*(Không gán mức độ nghiêm trọng vì bị chặn bởi thiếu công cụ môi trường hoặc cần điều kiện kích hoạt đặc thù — xem chi tiết trong [NEEDS-VALIDATION.md](NEEDS-VALIDATION.md).)*

- **8 lỗi Java JNI (`turbojpeg-jni.c`, còn trên cả `2.0.90` & `2.1.0`):** Dùng con trỏ sau khi đã `ReleasePrimitiveArrayCritical` ở cả 4 hàm YUV planar; tràn bộ đệm khi `desiredWidth/Height == 0`; tràn số 32-bit vượt kiểm tra biên mảng; đọc lùi trước mảng với `srcX=srcY=-1` ở `encodeYUV`; gọi JNI/Java callback khi đang giữ khóa critical (`JNICustomFilter`); tràn bộ đệm `TJTransformer_transform` khi bỏ qua cờ `OPT_CROP`; double-free/UAF do `close()` không đồng bộ; `jpegSize` âm ép sang `unsigned long`. *(Chặn: Docker không có JDK, Windows thiếu CMake/ASan.)*
- **4 lỗi chỉ xảy ra trên nền tảng 32-bit (`-m32`) hoặc Windows LLP64 (`long` 32-bit):** `jdhuff.h` dịch bit âm (`bits_left == -1`), `jdatadst.c`/`jdatadst-tj.c` nhân đôi `size_t` tràn về 0, `jdatasrc.c`/`jdatasrc-tj.c` cắt cụt `bytes_in_buffer >= 2 GiB`, `tjTransform` tọa độ crop âm tràn về `0` block. *(Chặn: Docker thiếu multilib `-m32` và Windows thiếu CMake/ASan.)*
- **1 lỗi cần cấu hình build tùy biến:** `2.1.0/rdbmp.c:603` làm tròn `row_width` tràn `0xFFFFFFFF -> 0` (đã bị chặn mặc định bởi `MAX_ALLOC_CHUNK=1e9`, chỉ nổ nếu tăng `MAX_ALLOC_CHUNK > 4 GiB`).
- **4 lỗi đã xác nhận ở mức mã nguồn nhưng mẫu thử ban đầu chưa chạm đúng nhánh:** PDF #5 (`2.0.90` `jcphuff-sse2.asm`), PDF #13 (`2.0.90` `jdphuff.c`/`jdarith.c`), `2.1.0` `jchuff-sse2.asm` đọc `.rodata` ngoài `jpeg_nbits_table` (ASan không đo mã NASM), và `2.1.0` `rdcolmap.c` 12-bit (`jquant2.c:992`).

---

## 6. Ghi chú gia cố (Hardening) & Mục bị bác bỏ
- **Mục bị bác bỏ (`rejected`):** `2.0.90/jchuff.c:313` (không `MEMZERO(dtbl->ehufco)`) — chạy Valgrind thực tế cho **0 lỗi** vì khi thiếu ký hiệu thì `ehufsi[s] == 0` nên 0 bit được ghi ra luồng ([log](agents/verifier-2090-diff/artifacts/2090_jchuff_uninit_ehufco.log)).
- **Gia cố đề xuất:**
  - `run_fuzz.ps1`: Gỡ bỏ `--privileged --security-opt seccomp=unconfined` và không gắn thư mục máy chủ dạng ghi (`rw`) khi chạy fuzzing.
  - `turbojpeg.c`: Đặt lại `dinfo->progress = NULL` trong nhánh `bailout:` sau khi dùng `TJFLAG_LIMITSCANS` (tránh con trỏ stack lơ lửng); sửa `pad < 1` cho `tjEncodeYUV3`/`tjDecodeYUV`; ép `(size_t)` trong `tjSaveImage`.
  - `turbojpeg.c` (PDF #10): Ứng dụng gọi `tjDecompressToYUV2` cần luôn kiểm tra `jpegSubsamp == TJSAMP_GRAY` để không đọc mặt phẳng U/V chưa khởi tạo.
  - `2.1.0/rdppm.c:111`: Kiểm tra thêm `val > maxval` trước vòng lặp để không bỏ sót số 1 chữ số khi `maxval < 9`.
  - `turbojpeg-jni.c`: Thay `setenv()` (không an toàn đa luồng) trong `ProcessSystemProperties` và vá rò rỉ `handle`/`params` trong `TJTransformer`.

---

## 7. Tổng kết độ phủ (`coverage-ledger.json`)
- **Tổng số đơn vị phủ:** 10 đơn vị (8 đơn vị `candidate` đã rà soát đầy đủ qua 2 wave săn lỗi + 2 lượt Coverage Critic độc lập xác nhận sạch `stop: true`; 1 đơn vị `not_applicable` cho HTTP/Auth; 1 đơn vị `out_of_scope` cho ARM64 Neon).
- **Kiểm định Phase 5:** Toàn bộ 43 bản ghi trong [findings.json](findings.json) đã qua 2 tác nhân kiểm định độc lập đối chiếu mã nguồn và log.
