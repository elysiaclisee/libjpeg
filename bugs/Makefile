VER       ?= 2.0.90
MODE      ?= asan
ROOT_DIR  ?= /workspace
SRC_DIR   := $(ROOT_DIR)/libjpeg-turbo-$(VER)
BUILD_DIR ?= $(SRC_DIR)/build-$(MODE)
BIN_DIR   := bin/$(VER)-$(MODE)

CC        := gcc
BASE_CFL  := -g -O1 -fno-omit-frame-pointer -Wall -Wextra \
             -DROOT_DIR=\"$(ROOT_DIR)\" -DSRC_DIR=\"$(SRC_DIR)\" -DBUILD_DIR=\"$(BUILD_DIR)\" \
             -I$(SRC_DIR) -I$(BUILD_DIR)

ifeq ($(MODE),asan)
  SAN_FLAGS := -fsanitize=address,undefined -fno-sanitize-recover=all
else ifeq ($(MODE),ubsan)
  SAN_FLAGS := -fsanitize=undefined -fno-sanitize-recover=all
else
  SAN_FLAGS :=
endif

CFLAGS   := $(SAN_FLAGS) $(BASE_CFL)
LDFLAGS  := $(SAN_FLAGS)
LIBJPEG  := $(BUILD_DIR)/libjpeg.a
LIBTJ    := $(BUILD_DIR)/libturbojpeg.a

TJ_TARGETS := \
  $(BIN_DIR)/M2_cve_2021_46822_rdppm_overflow \
  $(BIN_DIR)/M4_tjDecompressToYUV2_oob \
  $(BIN_DIR)/M9_jdhuff_fast_overread \
  $(BIN_DIR)/M10_turbojpeg_bailout_double_free \
  $(BIN_DIR)/M11_tjTransform_op_oob \
  $(BIN_DIR)/A4_tjBufSize_int32_overflow \
  $(BIN_DIR)/A5_yuv_plane_offset_overflow \
  $(BIN_DIR)/R5_tjflag_limitscans

CORE_TARGETS := \
  $(BIN_DIR)/M1_cve_2021_29390_smooth_overread \
  $(BIN_DIR)/M3_jdcol565_num_cols_oob \
  $(BIN_DIR)/M5_jdmerge_crop_stale_width_oob \
  $(BIN_DIR)/M6_crop_u32_wrap_oob \
  $(BIN_DIR)/M7_jdapistd_type_confusion \
  $(BIN_DIR)/M8_transupp_crop_ext_oob_hang \
  $(BIN_DIR)/U1_jdpostct_rgb565_quantize \
  $(BIN_DIR)/U2_jdcoefct_row1_uninit \
  $(BIN_DIR)/U3_jdcoefct_prev_coef_bits_uninit \
  $(BIN_DIR)/U4_rdppm_uninit_rescale \
  $(BIN_DIR)/A1_cve_2021_20205_gif_divzero \
  $(BIN_DIR)/A2_jdcoefct_vertical_underflow \
  $(BIN_DIR)/A3_jpeg_skip_scanlines_wrap \
  $(BIN_DIR)/A6_rdswitch_long_overflow \
  $(BIN_DIR)/A7_rdbmp_biwidth_overflow \
  $(BIN_DIR)/R1_verbose_bypasses_maxscans \
  $(BIN_DIR)/R2_jpegtran_drop_bypasses_maxscans \
  $(BIN_DIR)/R3_save_marker_quadratic_dos \
  $(BIN_DIR)/R4_jmemmgr_negative_maxmemory \
  $(BIN_DIR)/R6_djpeg_memsrc_bypasses_maxmemory

ALL_TARGETS := $(CORE_TARGETS) $(TJ_TARGETS)

.PHONY: all clean list

all: $(ALL_TARGETS)

$(BIN_DIR):
	@mkdir -p $(BIN_DIR)

# Category source lookup
vpath %.c 01_memory_corruption/harnesses 02_uninitialized_reads/harnesses 03_arithmetic_errors/harnesses 04_resource_limit_bypass/harnesses

$(CORE_TARGETS): $(BIN_DIR)/%: %.c | $(BIN_DIR)
	$(CC) $(CFLAGS) $< $(LIBJPEG) $(LDFLAGS) -lm -o $@

$(TJ_TARGETS): $(BIN_DIR)/%: %.c | $(BIN_DIR)
	$(CC) $(CFLAGS) $< $(LIBTJ) $(LDFLAGS) -lm -o $@

list:
	@for f in $(ALL_TARGETS); do echo "$$f"; done

clean:
	rm -rf bin
