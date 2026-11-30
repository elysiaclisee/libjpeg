# Chi Tiết Các Lỗ Hổng Đã Xác Nhận (`FINDINGS-DETAIL.md`)

Tài liệu này liệt kê chi tiết các lỗ hổng đã xác nhận (`confirmed` mức **High** và **Medium**, kèm tóm tắt **Low**) cùng vị trí mã nguồn, lệnh kiểm chứng trong sandbox Docker cô lập, đường dẫn log đã lưu và hướng sửa gọn nhất.

> **Lệnh vỏ Docker sandbox an toàn dùng chung cho mọi kiểm chứng:**
> ```powershell
> docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges:true --memory 1g --cpus 2 --pids-limit 128 -v "d:/Libjpeg:/src:ro" -v "<thu-muc-scratch>:/scratch:rw" --tmpfs /tmp:rw,noexec,nosuid,nodev,size=128m --tmpfs /work:rw,exec,nosuid,nodev,size=1g -w /work libjpeg-turbo-fuzz:latest env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/work TMPDIR=/tmp <lệnh>
> ```

---

## PHẦN 1: CÁC LỖ HỔNG MỨC CAO (`HIGH`) — 8 LỖ HỔNG

### H1. Tràn ghi Heap trong `jdcol565.c` do underflow `num_cols` về `0xFFFFFFFF` (`2.0.90` & `2.1.0`)
- **Mã định danh:** `jdcol565-num-cols-underflow-oob-write`
- **Vị trí:** `libjpeg-turbo-2.1.0/jdcol565.c:29,58,108,139,164` (và 4 hàm anh em ở các dòng `192,248,305,346`).
- **Nguyên nhân:** Biến `JDIMENSION num_cols = cinfo->output_width;` được khởi tạo **bên ngoài** vòng lặp `while (--num_rows >= 0)`. Khi xử lý nhiều hàng cùng lúc qua `sep_upsample` với con trỏ hàng không chia hết cho 4 byte (`PACK_NEED_ALIGNMENT`), mỗi hàng trừ `num_cols--`. Với ảnh rộng 1 pixel (`1x4`), trừ 2 lần làm `num_cols` tràn ngược từ `0` thành `0xFFFFFFFF`, dẫn tới ghi tràn Heap liên tiếp.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_gcc.sh](agents/verifier-gcc-asan/scratch/run_gcc.sh) (Check 4: nén ảnh `1x4` bằng `cjpeg -sample 1x4`, giải nén bằng `jpeg_read_scanlines(&cinfo, rows, 4)` với `JCS_RGB565` vào mảng stride 2 byte).
  - File log kết quả: [210_jdcol565_gcc.log](agents/verifier-gcc-asan/artifacts/210_jdcol565_gcc.log)
  - Kết quả thực tế: `ERROR: AddressSanitizer: heap-buffer-overflow WRITE of size 4` tại `ycc_rgb565D_convert_le (jdcol565.c:164)`.
- **Cách vá:** Chuyển `JDIMENSION num_cols = cinfo->output_width;` vào **bên trong** vòng lặp `while (--num_rows >= 0)` ở cả 6 hàm trong `jdcol565.c`.

### H2. Tràn ghi Heap trong `tjDecompressToYUV2()` do quên cập nhật kích thước đã scale (`2.0.90` & `2.1.0`)
- **Mã định danh:** `libjpeg-turbo-2.1.0/turbojpeg.c:tjDecompressToYUV2:unscaled-dims-heap-overflow`
- **Vị trí:** `libjpeg-turbo-2.1.0/turbojpeg.c:1825-1848` -> sink `turbojpeg.c:1776`.
- **Nguyên nhân:** Hàm tính ra `scaledw` và `scaledh` nhưng **quên gán** `width = scaledw; height = scaledh;`. Sau đó hàm dùng `width/height` chưa thu phóng để tính `strides` và con trỏ mặt phẳng U/V. Khi người gọi dùng cách scale theo tỷ lệ hợp lệ (`width=0, height=50`) vào bộ đệm cấp phát theo `tjBufSizeYUV2(50, 4, 50, TJSAMP_420)`, dữ liệu bị ghi vượt xa cuối bộ đệm.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_gcc.sh](agents/verifier-gcc-asan/scratch/run_gcc.sh) (Check 2: ảnh `100x100` 4:2:0, cấp phát 4000 byte, gọi `tjDecompressToYUV2(..., 0, 4, 50, 0)`).
  - File log kết quả: [210_tjDecompressToYUV2_gcc.log](agents/verifier-gcc-asan/artifacts/210_tjDecompressToYUV2_gcc.log)
  - Kết quả thực tế: `AddressSanitizer: heap-buffer-overflow WRITE of size 25` tại vị trí **vượt 1000 byte** ngoài vùng 4000 byte (`turbojpeg.c:1776`).
- **Cách vá:** Thêm `width = scaledw; height = scaledh;` ngay sau vòng chọn hệ số thu phóng tại `turbojpeg.c:1833`.

### H3. Tràn ghi Heap trong `merged_2v_upsample()` sau khi cắt ảnh bằng `jpeg_crop_scanline()` (`2.0.90` & `2.1.0`)
- **Mã định danh:** `jdmerge-crop-stale-out-row-width-oob`
- **Vị trí:** `libjpeg-turbo-2.1.0/jdmerge.c:235-238, 549`, `jdapistd.c:210`.
- **Nguyên nhân:** `jinit_merged_upsampler()` lưu độ rộng hàng gốc vào `upsample->out_row_width`. Khi gọi `jpeg_crop_scanline()` thu hẹp `cinfo->output_width`, `out_row_width` không được cập nhật. Ở lần đọc dòng thứ 2 vào bộ đệm đã cắt (48 byte), `merged_2v_upsample()` vẫn chép đủ 681 byte gây tràn ghi Heap.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_batch3.sh](agents/verifier-core-210/scratch/run_batch3.sh) (Check 4: giải nén `testorig.jpg` với `do_fancy_upsampling=FALSE`, cắt rộng 16px, đọc 2 lần mỗi lần 1 dòng).
  - File log kết quả: [210_jdmerge_crop_stale_width_oob.log](agents/verifier-core-210/artifacts/210_jdmerge_crop_stale_width_oob.log)
  - Kết quả thực tế: `AddressSanitizer: heap-buffer-overflow WRITE of size 681` vào vùng 48 byte (`jdmerge.c:238`).
- **Cách vá:** Tính `size = cinfo->output_width * cinfo->out_color_components;` trực tiếp trong `merged_2v_upsample()` (hoặc cập nhật `out_row_width` trong `jpeg_crop_scanline()`).

### H4. Tràn số nguyên 32-bit không dấu trong `djpeg -crop` / `jpeg_crop_scanline()` gây tràn ghi Heap (`2.0.90` & `2.1.0`)
- **Mã định danh:** `jdapistd-crop-scanline-u32-wraparound-oob`
- **Vị trí:** `libjpeg-turbo-2.1.0/djpeg.c:762`, `jdapistd.c:170` -> sink `jdsample.c:395`.
- **Nguyên nhân:** Phép cộng 32-bit không dấu `*xoffset + *width > cinfo->output_width` bị tràn vòng modulo $2^{32}$. Ví dụ `width = 4294967056`, `xoffset = 256` có tổng quay vòng về `16 <= 227`, lọt qua kiểm tra và ghi tràn bộ đệm upsampler.
- **Cách kiểm chứng & Log:**
  - Lệnh: `djpeg-static -crop 4294967056x16+256+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg`
  - File log kết quả: [210_crop_u32_wrap_gcc.log](agents/verifier-gcc-asan/artifacts/210_crop_u32_wrap_gcc.log)
  - Kết quả thực tế: `AddressSanitizer: heap-buffer-overflow WRITE of size 1` ngoài vùng 511 byte tại `h2v2_fancy_upsample (jdsample.c:395)`.
- **Cách vá:** Đổi sang phép trừ an toàn: `*xoffset >= cinfo->output_width || *width > cinfo->output_width - *xoffset`.

### H5. Nhầm kiểu cấu trúc (`type confusion`) ghi đè Heap trong `jpeg_crop_scanline()` (`2.0.90` & `2.1.0`)
- **Mã định danh:** `jdapistd-crop-merged-upsample-type-confusion-oob`
- **Vị trí:** `libjpeg-turbo-2.1.0/jdapistd.c:244-248`, `jdsample.c:430,454`.
- **Nguyên nhân:** Khi tắt `do_fancy_upsampling`, `cinfo->upsample` là struct `my_merged_upsampler` (~88 byte). Khi cắt hẹp về rộng 1px, `jdapistd.c:244` gọi nhầm `jinit_upsampler()` (không kiểm tra `!using_merged_upsample`), ép kiểu con trỏ 88 byte thành `my_upsampler` (256 byte) và ghi đè sang vùng nhớ kế cận trong `JPOOL_IMAGE`.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_gcc.sh](agents/verifier-gcc-asan/scratch/run_gcc.sh) (Check 5: chụp bộ nhớ từ byte 88..255 sau `cinfo.upsample` trước và sau khi gọi `jpeg_crop_scanline(&cinfo, 0, 1)` trên `testorig.jpg`).
  - File log kết quả: [210_typeconf_gcc.log](agents/verifier-gcc-asan/artifacts/210_typeconf_gcc.log)
  - Kết quả thực tế: **36 byte bộ nhớ ngoài biên struct 88 byte bị ghi hỏng** trong slab `JPOOL_IMAGE`.
- **Cách vá:** Thêm điều kiện `&& !((my_master_ptr)cinfo->master)->using_merged_upsample` tại `jdapistd.c:244`.

### H6. Đọc tràn Heap (`do_crop_ext_flat`) và treo vòng lặp vô hạn (`do_crop_ext_reflect`) trên ảnh hẹp `< 1 iMCU` (`2.0.90` & `2.1.0`)
- **Mã định danh:** `libjpeg-turbo-2.1.0/transupp.c:do_crop_ext_flat:comp-width-underflow-oob`
- **Vị trí:** `libjpeg-turbo-2.1.0/transupp.c:404,453,485,545`.
- **Nguyên nhân:** Với ảnh hợp lệ rộng `< 8px` (hoặc `< 16px` ở 4:2:0), `MCU_cols = output_width / iMCU_width = 0` khiến `comp_width = 0`. Nhánh mở rộng `f` (`do_crop_ext_flat`) trừ `comp_width - 1` thành `0xFFFFFFFF` gây đọc tràn Heap; nhánh `r` (`do_crop_ext_reflect`) không bao giờ giảm `dst_blk_x` gây treo vô hạn.
- **Cách kiểm chứng & Log:**
  - Lệnh: `jpegtran-static -crop 32fx8+0+0 -outfile /dev/null g4x8.jpg` và `timeout 2 jpegtran-static -crop 32rx8+0+0 -outfile /dev/null g4x8.jpg`
  - File log kết quả: [210_transupp_crop_ext_flat_oob_and_reflect_hang.log](agents/verifier-turbojpeg-210/artifacts/210_transupp_crop_ext_flat_oob_and_reflect_hang.log)
  - Kết quả thực tế: Nhánh `f` -> ASan `heap-buffer-overflow READ of size 2` tại `transupp.c:453` (lùi 104 byte trước vùng nhớ). Nhánh `r` -> treo hết 2 giây (`EXIT=124`).
- **Cách vá:** Kiểm tra `if (comp_width == 0)` trong cả hai hàm (chuyển sang điền 0 hoặc dùng `width_in_blocks`).

### H7. Đọc tràn Heap & underflow `bytes_in_buffer` trong `2.0.90/jdhuff.h` (đã vá ở `2.1.0`)
- **Mã định danh:** `libjpeg-turbo-2.0.90/jdhuff.h::HUFF_DECODE_FAST::fast-path-buffer-overread-and-size-underflow`
- **Vị trí:** `libjpeg-turbo-2.0.90/jdhuff.h:237`, `jdhuff.c:689,723`.
- **Nguyên nhân:** `2.0.90` thiếu `if (nb > 16) s = 0;`, cho phép chuỗi bit toàn 1 (`0xFF 0x00`) với bảng DHT 256 ký hiệu tiêu thụ 516 byte > `BUFSIZE` (512 byte), đọc tràn bộ đệm đầu vào và làm `size_t bytes_in_buffer` tràn ngược về `SIZE_MAX - 3`.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_batch2.sh](agents/verifier-2090-diff/scratch/run_batch2.sh) (Check 6).
  - File log kết quả: [2090_jdhuff_fast_overread.log](agents/verifier-2090-diff/artifacts/2090_jdhuff_fast_overread.log)
  - Kết quả thực tế: `AddressSanitizer: heap-buffer-overflow READ of size 1` tại `decode_mcu_fast (2.0.90/jdhuff.c:689)`.
- **Cách vá:** Nâng cấp lên `2.1.0` (đã thêm `if (nb > 16) s = 0;`).

### H8. Double-free và rò rỉ bộ nhớ ở nhánh lỗi `bailout` của TurboJPEG `2.0.90` (đã vá ở `2.1.0`)
- **Mã định danh:** `libjpeg-turbo-2.0.90/turbojpeg.c:bailout-missing-term-destination-uaf`
- **Vị trí:** `libjpeg-turbo-2.0.90/turbojpeg.c:692,1060,1977`.
- **Nguyên nhân:** Khi bộ đệm tự mở rộng (`realloc`) vượt 4096 byte rồi gặp lỗi, `bailout` bỏ qua `term_destination()` nên con trỏ trả về cho caller vẫn trỏ tới khối cũ đã bị `free()`. Khi caller dọn dẹp bằng `tjFree()` sẽ gây `double-free`.
- **Cách kiểm chứng & Log:**
  - Script chạy: [run_batch2.sh](agents/verifier-2090-diff/scratch/run_batch2.sh) (Check 5: ảnh có COM 5000 byte + `customFilter` trả về `-1` + `tjFree`).
  - File log kết quả: [2090_turbojpeg_bailout_double_free.log](agents/verifier-2090-diff/artifacts/2090_turbojpeg_bailout_double_free.log)
  - Kết quả thực tế: `2.0.90` -> ASan `attempting double-free` trong `tjFree`; `2.1.0` -> thoát sạch `EXIT=0`.
- **Cách vá:** Nâng cấp lên `2.1.0` (đã gọi `term_destination` trước `jpeg_abort_compress`).

---

## PHẦN 2: CÁC LỖ HỔNG MỨC TRUNG BÌNH (`MEDIUM`) — 14 LỖ HỔNG

1. **`JCS_RGB565` + `quantize_colors` (`2.0.90` & `2.1.0`)** — `jdcolor.c:828`, `jdpostct.c:288`, `jquant2.c:383`.
   - *Tóm tắt:* Bộ đệm `post->buffer` cấp 3 byte/pixel nhưng RGB565 chỉ ghi 2 byte/pixel. 1-pass đọc rác bộ nhớ (33.823 lỗi Valgrind); 2-pass đọc ngoài mảng `c_scales[-1]` (UBSan).
   - *Log:* [210_jdpostct_rgb565_quantize.log](agents/verifier-core-210/artifacts/210_jdpostct_rgb565_quantize.log)
   - *Sửa:* Từ chối `quantize_colors` khi `out_color_space == JCS_RGB565`.

2. **Đọc ngoài mảng tĩnh `xformtypes[8]` trong `tjTransform()` (`2.0.90` & `2.1.0`)** — `turbojpeg.c:1934`.
   - *Tóm tắt:* Không kiểm tra `0 <= t[i].op < TJ_NUMXOP` trước khi truy cập `xformtypes[t[i].op]`.
   - *Log:* [210_tjTransform_op_gcc.log](agents/verifier-gcc-asan/artifacts/210_tjTransform_op_gcc.log) (`index 8 out of bounds for type 'JXFORM_CODE [8]'`).
   - *Sửa:* Kiểm tra `t[i].op < 0 || t[i].op >= TJ_NUMXOP` trước khi tra bảng.

3. **Underflow nhánh dọc `last_iMCU_row - 1` chưa vá ở `2.1.0` (`2.0.90` & `2.1.0`)** — `jdcoefct.c:478,563`.
   - *Tóm tắt:* `CVE-2021-29390` chỉ vá chiều ngang (`line 592`), bỏ sót chiều dọc. Ảnh Progressive hợp lệ cao `<= 8px` (`dc16x8.jpg`) gây thoát đột ngột `Bogus virtual array access`.
   - *Log:* [210_jdcoefct_vertical_gcc.log](agents/verifier-gcc-asan/artifacts/210_jdcoefct_vertical_gcc.log)
   - *Sửa:* Đổi thành `cinfo->output_iMCU_row + 1 < last_iMCU_row` tại dòng 478 và 563.

4. **Thiếu cộng `access_rows` ở hàng `iMCU == 1` gây đọc Heap chưa khởi tạo (`2.0.90` & `2.1.0`)** — `jdcoefct.c:498-503`.
   - *Tóm tắt:* Nhánh `else if (cinfo->output_iMCU_row > 0)` quên cộng `compptr->v_samp_factor` vào `access_rows`, khiến hàng cao nhất không được điền 0 trước trong chế độ `buffered_image` (92 lỗi Valgrind).
   - *Log:* [210_jdcoefct_row1_uninit_nopie.log](agents/verifier-clean-nopie/artifacts/210_jdcoefct_row1_uninit_nopie.log)
   - *Sửa:* Thêm `access_rows += compptr->v_samp_factor;` tại `jdcoefct.c:498`.

5. **Tràn số 32-bit trong `jpeg_skip_scanlines()` gây treo CPU (`2.0.90` & `2.1.0`)** — `jdapistd.c:421`, `jmemmgr.c:909`.
   - *Tóm tắt:* `output_scanline + num_lines >= output_height` quay vòng về 0 khi truyền `UINT_MAX` sau 1 dòng, vượt chốt chặn và treo vượt `timeout 5s` (`exit=124`).
   - *Log:* [210_skip_u32_wrap_gcc.log](agents/verifier-gcc-asan/artifacts/210_skip_u32_wrap_gcc.log)
   - *Sửa:* Kiểm tra `num_lines >= cinfo->output_height - cinfo->output_scanline` và `end_row < start_row` ở `jmemmgr.c:909`.

6. **Tràn nhân số nguyên 32-bit trong `tjBufSize()` / `TJBUFSIZE()` (`2.0.90` & `2.1.0`)** — `turbojpeg.c:536,554`.
   - *Tóm tắt:* `PAD(width, mcuw) * PAD(height, mcuh)` nhân kiểu `int` 32-bit trước khi nhân `ULL`. Với `65536 x 65536` bị tràn `int` (UBSan) và quay vòng trả về chỉ 2048 byte.
   - *Log:* [210_tjBufSize_int32_overflow.log](agents/verifier-turbojpeg-210/artifacts/210_tjBufSize_int32_overflow.log)
   - *Sửa:* Ép kiểu `(unsigned long long)` cho từng thừa số trước khi nhân.

7. **Tràn nhân 32-bit tính địa chỉ mặt phẳng YUV (`2.0.90` & `2.1.0`)** — `turbojpeg.c:942,1137,1604,1846`.
   - *Tóm tắt:* `strides[0] * ph0` nhân `int` 32-bit ở cả 4 hàm (`tjEncodeYUV3`, `tjCompressFromYUV`, `tjDecodeYUV`, `tjDecompressToYUV2`), tràn âm lùi con trỏ trước bộ đệm khi ảnh lớn hoặc `pad` lớn.
   - *Log:* [210_yuv_plane_offset_int32_overflow.log](agents/verifier-turbojpeg-210/artifacts/210_yuv_plane_offset_int32_overflow.log)
   - *Sửa:* Ép `(size_t)strides[0] * ph0` và `(size_t)strides[1] * ph1`.

8. **`-verbose` / `-debug` vô hiệu hóa `-maxscans` trong `djpeg` và `jpegtran` (`2.0.90` & `2.1.0`)** — `cdjpeg.c:67`.
   - *Tóm tắt:* `start_progress_monitor()` bỏ qua việc gắn `cinfo->progress` khi `trace_level != 0`, làm mất hoàn toàn chốt chặn `-maxscans`.
   - *Lệnh & Log:* `djpeg -maxscans 2 -verbose /src/seeds/progressive.jpg` ([cdjpeg_verbose_bypasses_maxscans.log](agents/verifier-resources-210/artifacts/cdjpeg_verbose_bypasses_maxscans.log), [jpegtran_drop_nopie.log](agents/verifier-clean-nopie/artifacts/jpegtran_drop_nopie.log)).
   - *Sửa:* Luôn gắn `cinfo->progress` khi cần kiểm soát `max_scans`, chỉ dùng `trace_level == 0` để bật/tắt in tiến độ (`progress->report`).

9. **`jpegtran -drop` bỏ qua `-maxscans`, `-maxmemory`, `-strict` (`2.0.90` & `2.1.0`)** — `jpegtran.c:586-597`.
   - *Tóm tắt:* Cấu trúc `dropinfo` cho ảnh ghép thứ hai không kế thừa bất kỳ giới hạn tài nguyên/lỗi nào từ dòng lệnh.
   - *Lệnh & Log:* `jpegtran-static -maxscans 2 -drop +0+0 /src/seeds/progressive.jpg -outfile /dev/null /src/seeds_baseline/baseline.jpg` ([jpegtran_drop_nopie.log](agents/verifier-clean-nopie/artifacts/jpegtran_drop_nopie.log)).
   - *Sửa:* Sao chép `max_memory_to_use`, `strict` và gắn `progress_monitor` cho `dropinfo`.

10. **`save_marker()` khuếch đại CPU $O(N^2)$ và bộ nhớ vượt `-maxmemory` (`2.0.90` & `2.1.0`)** — `jdmarker.c:778,822`.
    - *Tóm tắt:* Mặc định bật ở `jpegtran` và `tjTransform`. Mỗi marker duyệt lại từ đầu danh sách liên kết và gọi `alloc_large` không tính vào `max_memory_to_use`. File 160 KB (40.000 COM rỗng) mất 3,9 giây và >10 MB RSS dù đặt `-maxmemory 1m`.
    - *Log:* [save_marker_quadratic_and_maxmemory.log](agents/verifier-resources-210/artifacts/save_marker_quadratic_and_maxmemory.log)
    - *Sửa:* Lưu con trỏ đuôi `marker_list_tail` ($O(1)$) và tính dung lượng marker vào `max_memory_to_use`.

11. **`max_memory_to_use` âm biến thành 18.4 EB (`2.0.90` & `2.1.0`)** — `jmemnobs.c:75`, `jmemmgr.c:655,1173`.
    - *Tóm tắt:* Ép `(size_t)max_memory_to_use` làm giá trị âm (`-1000`) biến thành `0xfffffffffffffc18`, vô hiệu hóa hạn mức RAM.
    - *Log:* [jmemmgr_negative_maxmemory.log](agents/verifier-resources-210/artifacts/jmemmgr_negative_maxmemory.log)
    - *Sửa:* Chặn số âm/tràn `long` khi đọc `JPEGMEM` / `-maxmemory` và dùng `size_t` an toàn trong `realize_virt_arrays()`.

12. **Đọc `prev_coef_bits_latch` chưa khởi tạo (PDF #2, chỉ ở `2.0.90`)** — `2.0.90/jdcoefct.c:407`.
    - *Log:* [pdf2_jdcoefct_uninit_valgrind.log](agents/verifier-2090-diff/artifacts/pdf2_jdcoefct_uninit_valgrind.log) (`2.0.90`: 213 lỗi; `2.1.0`: 0 lỗi).

13. **Đọc bảng `rescale` chưa khởi tạo trong `rdppm.c` (PDF #14, chỉ ở `2.0.90`)** — `2.0.90/rdppm.c:712`.
    - *Log:* [pdf14_rdbmp_ubsan_and_rdppm_valgrind.log](agents/verifier-2090-diff/artifacts/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log) (`2.0.90`: 16 lỗi; `2.1.0`: 0 lỗi).

14. **Thiếu `TJFLAG_LIMITSCANS` trong TurboJPEG `2.0.90` (PDF #6, đã thêm ở `2.1.0`)** — `2.0.90/turbojpeg.c:1290`.
    - *Log:* [pdf6_tjflag_limitscans_2090_vs_210.log](agents/verifier-resources-210/artifacts/pdf6_tjflag_limitscans_2090_vs_210.log)

---

## PHẦN 3: TÓM TẮT 3 LỖ HỔNG MỨC THẤP (`LOW`)
1. **`djpeg -memsrc` bỏ qua `-maxmemory`** (`2.1.0/djpeg.c:649`): `realloc(+4096)` tuyến tính đọc toàn bộ 8.39 MB vào RAM (319 MB RSS dưới ASan) dù đặt `-maxmemory 1m`. Log: [djpeg_memsrc_bypasses_maxmemory.log](agents/verifier-resources-210/artifacts/djpeg_memsrc_bypasses_maxmemory.log).
2. **Tràn `signed long` trong `rdswitch.c:67`** (`2.0.90` & `2.1.0`): File `-scans`/`-qtables` có số 20 chữ số gây UBSan `signed integer overflow`. Log: [210_rdswitch_and_rdcolmap_gcc.log](agents/verifier-gcc-asan/artifacts/210_rdswitch_and_rdcolmap_gcc.log).
3. **Tràn `signed int` trong `2.0.90/rdbmp.c:578,634`** (PDF #14, đã vá ở `2.1.0`): Ảnh BMP 54 byte với `biWidth=0x2AAAAAAB` gây UBSan overflow. Log: [pdf14_rdbmp_ubsan_and_rdppm_valgrind.log](agents/verifier-2090-diff/artifacts/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log).
