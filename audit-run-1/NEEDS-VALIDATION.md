# Các Mục Cần Kiểm Chứng Thêm (`NEEDS-VALIDATION.md`)

Danh sách 17 mục dưới đây đều có dấu vết rõ ràng trong mã nguồn nhưng **chưa gán mức độ nghiêm trọng** vì thiếu công cụ/môi trường cục bộ hoặc cần mẫu kiểm thử chuyên biệt hơn để xác nhận động.

---

## Nhóm A: 8 lỗi giao tiếp Java JNI (`libjpeg-turbo-2.1.0/turbojpeg-jni.c`, còn trên cả `2.0.90` & `2.1.0`)
**Lý do bị chặn chung:** Docker sandbox không cài sẵn JDK offline, và máy chủ Windows thiếu CMake cùng trình biên dịch C có ASan để build thư viện động JNI.

1. **`jni:use-after-release:GetPrimitiveArrayCritical-yuv-planes`** — `turbojpeg-jni.c:386,469,849,968`
   - *Vấn đề:* Cả 4 hàm YUV planar (`compressFromYUV`, `encodeYUV`, `decompressToYUV`, `decodeYUV`) đều gọi `ReleasePrimitiveArrayCritical` **ngay trong vòng lặp thiết lập**, trước khi truyền con trỏ cho `tj*Planes()`. Trên JVM copy mảng hoặc GC di chuyển vùng nhớ, đây là lỗi Use-After-Free trực tiếp.
   - *Kế hoạch kiểm chứng:* Build `-DWITH_JAVA=1` + ASan trên máy có JDK và chạy test YUV với `java -Xcheck:jni` (GC ZGC/Shenandoah).

2. **`jni:oob-write:TJDecompressor_decompress-zero-desired-dims`** — `turbojpeg-jni.c:699-701`
   - *Vấn đề:* Khi truyền `desiredWidth=0` hoặc `desiredHeight=0` (giá trị hợp lệ theo tài liệu API), `arraySize <= 0` lọt qua kiểm tra độ dài mảng Java trong khi `tjDecompress2()` ghi ảnh đầy đủ gây tràn bộ đệm.
   - *Kế hoạch kiểm chứng:* Chạy JUnit gọi `decompress(smallBuf, 0, 0, 0, 0, 0, TJ.PF_RGB, 0)` với JNI ASan.

3. **`jni:int-overflow:buffer-bounds-checks`** — `turbojpeg-jni.c:236,240,294,435,700,749,843,934`
   - *Vấn đề:* Các phép tính `arraySize`, `stride * sizeof(jint)`, `offsets[i] + planeSize`, và ép `(jsize)tjBufSize` đều dùng `int` 32-bit có dấu, dễ tràn âm để lọt qua kiểm tra biên mảng.
   - *Kế hoạch kiểm chứng:* Chạy JUnit truyền `pitch`/`x`/`y`/`offset` lớn với JNI UBSan/ASan.

4. **`jni:oob-read:TJCompressor_encodeYUV-negative-srcX-srcY`** — `TJCompressor.java:173,449`, `turbojpeg-jni.c:419,473`
   - *Vấn đề:* Hàm `setSourceImage` 5 tham số đặt `srcX = srcY = -1`, nhưng `encodeYUV` truyền thẳng sang C không kiểm tra `< 0`, gây đọc lùi trước mảng Java.
   - *Kế hoạch kiểm chứng:* Gọi `setSourceImage` 5 tham số rồi gọi `encodeYUV(4, 0)` trên bản JNI ASan.

5. **`jni:spec-violation:JNICustomFilter-under-critical-lock`** — `turbojpeg-jni.c:1050-1088,1186-1191`
   - *Vấn đề:* Giữ khóa `GetPrimitiveArrayCritical` trong khi gọi lại JNI (`NewDirectByteBuffer`, `FindClass`, `CallVoidMethod`), vi phạm đặc tả JNI (nguy cơ deadlock GC/hỏng Heap) và rò rỉ local ref.
   - *Kế hoạch kiểm chứng:* Chạy `TJTransformer.transform()` có `TJCustomFilter` dưới `java -Xcheck:jni`.

6. **`jni:oob-write:TJTransformer_transform-uncropped-bufsize-bypass`** — `turbojpeg-jni.c:1179-1180`
   - *Vấn đề:* Kiểm tra kích thước bộ đệm đích theo `t[i].r.w/h` mà quên kiểm tra cờ `TJXOPT_CROP`, trong khi `tjTransform()` lại ghi ảnh đầy đủ khi không có `OPT_CROP`.
   - *Kế hoạch kiểm chứng:* Gọi `TJTransformer.transform()` với `r.w/h` nhỏ, không bật `OPT_CROP` và `dstBufs[0]` nhỏ trên bản JNI ASan.

7. **`jni:uaf-double-free:handle-lifecycle-and-protected-handle`** — `TJDecompressor.java:861,922`, `turbojpeg-jni.c:586-587`
   - *Vấn đề:* `close()` không đồng bộ, `destroy()` xóa `handle = 0` sau khi đã `tjDestroy()` (double-free khi chạy đa luồng), và trường `protected long handle` có thể bị lớp con sửa.
   - *Kế hoạch kiểm chứng:* Chạy kiểm thử đa luồng gọi `close()` song song với `decompress()` dưới ASan/TSan.

8. **`jni:oob-read:negative-jpegSize-unsigned-wrap`** — `TJDecompressor.java:924`, `turbojpeg-jni.c:653,697,791,875,1115`
   - *Vấn đề:* C không kiểm tra `jpegSize < 1` trước khi ép sang `unsigned long`; lớp con có thể gán `protected int jpegBufSize = -1` để đọc tràn Heap.
   - *Kế hoạch kiểm chứng:* Tạo lớp con `TJDecompressor` đặt `jpegBufSize = -1` và gọi `decompress()` dưới JNI ASan.

---

## Nhóm B: 5 lỗi phụ thuộc kiến trúc 32-bit / Windows LLP64 / Cấu hình tùy biến
1. **`libjpeg-turbo-2.1.0/jdhuff.h::HUFF_DECODE_FAST::32bit-bits-left-underflow-negative-shift`** (`jdhuff.c:420`, `jdhuff.h:166,234`): Trên 32-bit, nạp 16 bit nhưng đọc tối đa 17 bit làm `bits_left = -1` (dịch bit âm). *Chặn:* Docker thiếu multilib `-m32`.
2. **`libjpeg-turbo-2.1.0/jdatadst-tj.c:empty_mem_output_buffer:size-t-doubling-overflow`** (`jdatadst-tj.c:98`, `jdatadst.c:138`): `dest->bufsize * 2` tràn `size_t` về `0` trên 32-bit -> `malloc(0)` rồi `MEMCOPY` 2 GiB. *Chặn:* Docker thiếu `-m32`.
3. **`libjpeg-turbo-2.1.0/jdatasrc-tj.c:skip_input_data:signed-long-truncation-oob`** (`jdatasrc-tj.c:119`, `jdatasrc.c:172`): Ép `bytes_in_buffer >= 2 GiB` sang `signed long` trên LLP64/ILP32 gây đọc tràn `mybuffer[4]`. *Chặn:* Thiếu toolchain LLP64/32-bit có ASan và giới hạn RAM sandbox 1 GiB.
4. **`libjpeg-turbo-2.1.0/turbojpeg.c:tjTransform:neg-crop-jdimension-overflow`** (`turbojpeg.c:1945`, `transupp.c:368,1366,1794`): Tọa độ crop âm (`-1`) ép sang `0xFFFFFFFF` -> ép `(long)-1L` trên LLP64/ILP32 cấp phát 0 block rồi ghi tràn trong `do_crop_ext_zero`. *Chặn:* Thiếu toolchain LLP64/32-bit có ASan.
5. **`libjpeg-turbo-2.1.0/rdbmp.c:start_input_bmp:row-width-wrap-zero`** (`rdbmp.c:583,603`): `biWidth = 0x55555555` (24-bit) làm `row_width` từ `0xFFFFFFFF` cộng làm tròn thành `0`. *Chặn:* Mặc định bị chặn bởi `MAX_ALLOC_CHUNK=1e9`; cần build tùy biến `MAX_ALLOC_CHUNK > 4 GiB` và RAM > 5 GiB.

---

## Nhóm C: 4 lỗi đã rõ mã nguồn nhưng mẫu thử ban đầu chưa chạm đúng nhánh kích hoạt
1. **PDF #5 (`2.0.90/simd/x86_64/jcphuff-sse2.asm:506`)**: Thiếu `test LEN, 15 / je .PADDINGR` (đã vá ở `2.1.0:507`). Ảnh `testorig.ppm` + `test.scan` thoát `0` ([log](agents/verifier-gcc-asan/artifacts/pdf5_sse2_jcphuff_gcc.log)); cần khối ảnh tổng hợp có hệ số AC khác 0 ở vị trí zigzag 41 và bằng 0 ở 10..40 để kích hoạt `symbol >= 257`.
2. **PDF #13 (`2.0.90/jdphuff.c:131` & `jdarith.c:673`)**: Thiếu gán `prev_coef_bit_ptr = 0` ở scan 1 (đã vá ở `2.1.0`). Mẫu thử 2 thành phần đầu tiên ra 0 lỗi Valgrind ([log](agents/verifier-2090-diff/artifacts/pdf13_jdphuff_jdarith_uninit_valgrind.log)); cần mẫu có scan 1 đủ điều kiện bật `smoothing_ok()` trên thành phần 0 khi scan 2 bị cắt cụt.
3. **`jchuff-sse2-dc-nbits-table-oob-read` (`2.1.0/simd/x86_64/jchuff-sse2.asm:382`)**: Hiệu DC `[-65536, 65535]` đọc ngoài bảng `jpeg_nbits_table` (`[-32768, 32767]`). ASan không đo mã hợp ngữ NASM nên chương trình đọc vào vùng `.rodata` kế cận mà không crash ([log](agents/verifier-turbojpeg-210/artifacts/210_jchuff_sse2_dc_nbits_oob.log)); cần kiểm tra địa chỉ thanh ghi bằng GDB tại lệnh `movzx nbitsq, byte [NBITS(codeq)]`.
4. **`rdcolmap-ppm-unbounded-sample-12bit-oob` (`2.1.0/rdcolmap.c:158`, `jquant2.c:992`)**: Mẫu bảng màu 2 màu (`30000` và `0`) trên `testorig12.jpg` không kích hoạt ([log](agents/verifier-gcc-asan/artifacts/210_rdswitch_and_rdcolmap_gcc.log)) vì điểm ảnh khớp gần màu `0`; cần bảng màu P3 chỉ có đúng 1 màu `30000 30000 30000`.
