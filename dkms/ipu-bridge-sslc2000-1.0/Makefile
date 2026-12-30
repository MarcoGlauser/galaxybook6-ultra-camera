# ipu-bridge with an SSLC2000 entry, for whichever kernel DKMS builds for.
#
# ipu-bridge.c is not part of the kernel headers, so the copy matching the
# target kernel (tag vX.Y.Z, falling back to vX.Y) is fetched from kernel.org
# stable or its GitHub mirror and the two-line SSLC2000 entry is added to it.
# The one for Linux 7.0, Ubuntu 26.04's kernel, is in bundled/, so building for
# that kernel needs no network.

KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
# Kernels built with clang (e.g. XanMod) need LLVM=1
CLANG := $(if $(shell grep -s '^CONFIG_CC_IS_CLANG=y' $(KDIR)/.config),LLVM=1)

KMM    := $(shell echo $(KVER) | sed -E 's/^([0-9]+\.[0-9]+).*/\1/')
KPATCH := $(shell echo $(KVER) | sed -nE 's/^[0-9]+\.[0-9]+\.([1-9][0-9]*).*/\1/p')
# Release candidates: 7.4.0-070400rc7-generic (Ubuntu mainline), 7.4.0-rc7
KRC    := $(shell echo $(KVER) | sed -nE 's/.*[-0-9](rc[0-9]+).*/\1/p')
TAGS   := $(if $(KPATCH),v$(KMM).$(KPATCH)) $(if $(KRC),v$(KMM)-$(KRC)) v$(KMM)

# Two sources, since kernel.org rate-limits and has outages. What was fetched
# is kept in CACHE, so rebuilding for the same kernel works offline.
SRC    := drivers/media/pci/intel/ipu-bridge.c
KORG   := https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain
GITHUB := https://raw.githubusercontent.com/gregkh/linux
CACHE  ?= /var/cache/galaxybook6-camera
CURL   := curl -fsSL --connect-timeout 10 --retry 2 --retry-delay 2 \
	  --retry-all-errors --retry-max-time 60

# Samsung/SmartSens SC200PC. No link frequencies listed, so the fwnode
# property is omitted and ISYS takes the rate from the sensor driver's
# V4L2_CID_LINK_FREQ control.
ENTRY  := \t/* Samsung/SmartSens SC200PC (link frequency from the sensor driver) */\n\tIPU_SENSOR_CONFIG("SSLC2000", 0),

all: ipu-bridge.c
	$(MAKE) -C $(KDIR) M=$(CURDIR) $(CLANG) modules

ipu-bridge.c:
	@set -e; src=; for tag in $(TAGS); do \
		dir='$(CACHE)'/$$tag; \
		if [ -s bundled/$$tag/$@ ]; then \
			cp bundled/$$tag/$@ $@.tmp; src="$$tag (bundled)"; break; \
		fi; \
		if [ -s "$$dir/$@" ]; then \
			cp "$$dir/$@" $@.tmp; src="$$tag (cached)"; break; \
		fi; \
		for url in '$(KORG)/$(SRC)?h='$$tag '$(GITHUB)/'$$tag'/$(SRC)'; do \
			$(CURL) -o $@.tmp "$$url" || continue; \
			grep -q 'ipu_supported_sensors\[\] = {' $@.tmp || continue; \
			src=$$tag; \
			{ mkdir -p "$$dir" && cp $@.tmp "$$dir/$@.tmp" && \
				mv "$$dir/$@.tmp" "$$dir/$@"; } 2>/dev/null || true; \
			break 2; \
		done; \
	done; \
	[ -n "$$src" ] || { echo "cannot fetch ipu-bridge.c for $(KVER) (tried: $(TAGS))" >&2; exit 1; }; \
	if grep -q '"SSLC2000"' $@.tmp; then mv $@.tmp $@; \
	else sed 's|\(ipu_supported_sensors\[\] = {\)|\1\n$(ENTRY)|' $@.tmp > $@; \
	     rm -f $@.tmp; grep -q '"SSLC2000"' $@; fi; \
	echo "ipu-bridge.c from $$src"

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -f ipu-bridge.c ipu-bridge.c.tmp

.PHONY: all clean
