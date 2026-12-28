# Intel IPU7 PSYS (hardware ISP) module for kernels with the in-tree staging
# intel_ipu7 driver (6.17+) that do not ship PSYS themselves, e.g. XanMod or
# Ubuntu kernels other than the one linux-modules-ipu7-generic is built for.
#
# The PSYS sources are fetched from intel/ipu7-drivers at a pinned commit and
# checked against SHA256SUMS; staging.patch holds the changes they need. PSYS
# uses the core driver's structures, so it is built against the staging IPU7 headers of the exact target kernel, fetched from
# kernel.org stable or its GitHub mirror (tag vX.Y.Z, falling back to vX.Y),
# not against the copies in ipu7-drivers, which differ.

KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
CLANG := $(if $(shell grep -s '^CONFIG_CC_IS_CLANG=y' $(KDIR)/.config),LLVM=1)

KMM    := $(shell echo $(KVER) | sed -E 's/^([0-9]+\.[0-9]+).*/\1/')
KPATCH := $(shell echo $(KVER) | sed -nE 's/^[0-9]+\.[0-9]+\.([1-9][0-9]*).*/\1/p')
# Release candidates: 7.4.0-070400rc7-generic (Ubuntu mainline), 7.4.0-rc7
KRC    := $(shell echo $(KVER) | sed -nE 's/.*[-0-9](rc[0-9]+).*/\1/p')
TAGS   := $(if $(KPATCH),v$(KMM).$(KPATCH)) $(if $(KRC),v$(KMM)-$(KRC)) v$(KMM)

# Two sources, since kernel.org rate-limits and has outages. What was fetched
# is kept in CACHE, so rebuilding for the same kernel works offline.
SRC    := drivers/staging/media/ipu7
KORG   := https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain
GITHUB := https://raw.githubusercontent.com/gregkh/linux
CACHE  ?= /var/cache/galaxybook6-camera
CURL   := curl -fsSL --connect-timeout 10 --retry 2 --retry-delay 2 \
	  --retry-all-errors --retry-max-time 60
HDRS   := ipu7.h ipu7-bus.h ipu7-boot.h ipu7-buttress.h ipu7-buttress-regs.h \
	  ipu7-dma.h ipu7-mmu.h ipu7-syscom.h ipu7-cpd.h ipu7-platform-regs.h \
	  abi/ipu7_fw_boot_abi.h abi/ipu7_fw_common_abi.h abi/ipu7_fw_config_abi.h \
	  abi/ipu7_fw_msg_abi.h abi/ipu7_fw_psys_config_abi.h abi/ipu7_fw_syscom_abi.h

# Intel's PSYS driver, "IPU7 release for iot on 2026-09-26".
PSYS_COMMIT := a4de245aa8c7475ffe2c64fc6fda8af92e808cd5
PSYS_URL    := https://raw.githubusercontent.com/intel/ipu7-drivers/$(PSYS_COMMIT)
PSYS_DIR    := drivers/media/pci/intel/ipu7/psys
PSYS_CACHE  := $(CACHE)/ipu7-drivers-$(PSYS_COMMIT)
PSYS_FILES  := $(shell sed 's/.*  //' SHA256SUMS)

all: hdr/.fetched psys/.fetched
	$(MAKE) -C $(KDIR) M=$(CURDIR) $(CLANG) modules

# A single target, so parallel make does not fetch twice, and a single curl per
# source, so the headers share one connection.
hdr/.fetched:
	@set -e; src=; for tag in $(TAGS); do \
		dir='$(CACHE)'/$$tag; \
		rm -rf hdr.tmp; mkdir -p hdr.tmp/abi; \
		if [ -d "$$dir/ipu7" ]; then \
			cp -r "$$dir/ipu7/." hdr.tmp; src="$$tag (cached)"; break; \
		fi; \
		for host in korg github; do \
			files=; for h in $(HDRS); do \
				case $$host in \
				korg)   url='$(KORG)/$(SRC)/'$$h'?h='$$tag ;; \
				github) url='$(GITHUB)/'$$tag'/$(SRC)/'$$h ;; \
				esac; \
				files="$$files -o hdr.tmp/$$h $$url"; \
			done; \
			$(CURL) --fail-early $$files || continue; \
			[ -z "$$(cd hdr.tmp && grep -L SPDX-License-Identifier $(HDRS))" ] || continue; \
			src=$$tag; \
			{ mkdir -p "$$dir" && tmp=$$(mktemp -d "$$dir/ipu7.XXXXXX") && \
				cp -r hdr.tmp/. "$$tmp" && chmod 755 "$$tmp" && \
				mv "$$tmp" "$$dir/ipu7"; } 2>/dev/null || true; \
			break 2; \
		done; \
	done; \
	[ -n "$$src" ] || { echo "cannot fetch IPU7 headers for $(KVER) (tried: $(TAGS))" >&2; exit 1; }; \
	rm -rf hdr; mv hdr.tmp hdr; touch $@; echo "IPU7 headers from $$src"

# Every file is written again before patching, so a failed run can be repeated.
psys/.fetched: staging.patch SHA256SUMS
	@set -e; mkdir -p psys/uapi/linux; \
	check() { (cd "$$1" && sha256sum --quiet -c '$(CURDIR)/SHA256SUMS'); }; \
	if check '$(PSYS_CACHE)' 2>/dev/null; then \
		cp -r '$(PSYS_CACHE)/.' psys; from=cached; \
	else \
		files=; for f in $(PSYS_FILES); do \
			case $$f in \
			uapi/*) url='$(PSYS_URL)/include/'$$f ;; \
			*)      url='$(PSYS_URL)/$(PSYS_DIR)/'$$f ;; \
			esac; \
			files="$$files -o psys/$$f $$url"; \
		done; \
		$(CURL) --fail-early $$files; check psys; from=fetched; \
		{ mkdir -p '$(PSYS_CACHE)' && cp -r psys/. '$(PSYS_CACHE)'; } 2>/dev/null || true; \
	fi; \
	patch -s -p1 < staging.patch; \
	touch $@; echo "PSYS sources from ipu7-drivers $(PSYS_COMMIT) ($$from)"

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -rf hdr hdr.tmp psys

.PHONY: all clean
