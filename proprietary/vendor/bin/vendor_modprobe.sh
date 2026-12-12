#! /vendor/bin/sh
#=============================================================================
# Copyright (c) 2019-2021 Qualcomm Technologies, Inc.
# All Rights Reserved.
# Confidential and Proprietary - Qualcomm Technologies, Inc.
#=============================================================================
# xpeng: QTI's 5.10 vendor_modprobe.sh (bronco /vendor/bin) in place of the LOS
# 5.4 vendor's. Two changes:
# - only /vendor_dlkm/lib/modules (/vendor/lib/modules is a link to it);
# - vendor.all.modules.ready is set on every exit path, because init waits for
#   it on post-fs (init.xpeng.rc) and wait_for_prop has no timeout.
# Run by the vendor.modprobe service (init.xpeng.rc) on post-fs; bronco's
# init.qti.kernel.rc runs it on early-init. Ordering beyond symbol
# dependencies: modules.softdep.

VENDOR_DLKM_DIR="/vendor_dlkm/lib/modules"

MODPROBE="/vendor/bin/modprobe"

POSSIBLE_DIRS="${VENDOR_DLKM_DIR}"

for dir in ${POSSIBLE_DIRS} ;
do
	if [ ! -e ${dir}/modules.load ]; then
		continue
	fi
	if [ -e ${dir}/modules.blocklist ]; then
		blocklist_expr="$(sed -n -e 's/blocklist \(.*\)/\1/p' ${dir}/modules.blocklist | sed -e 's/-/_/g' -e 's/^/-e /')"
	else
		# Use pattern that won't be found in modules list so that all modules pass through grep below
		blocklist_expr="-e %"
	fi
	# Filter out modules in blocklist - we would see unnecessary errors otherwise
	load_modules=$(cat ${dir}/modules.load | grep -w -v ${blocklist_expr})
	first_module=$(echo ${load_modules} | cut -d " " -f1)
	other_modules=$(echo ${load_modules} | cut -d " " -f2-)
	if ! ${MODPROBE} -b -s -d ${dir} -a ${first_module} > /dev/null ; then
		continue
	fi
	# Ensure panel backlight prerequisites probe before msm_drm (matches custom softdep)
	${MODPROBE} -b -s -d ${dir} -a qti-fixed-regulator msm_gpi i2c-msm-geni leds_aw99703 > /dev/null 2>&1
	# load modules individually in case one of them fails to init
	for module in ${other_modules}; do
		( ${MODPROBE} -b -s -d ${dir} -a ${module} > /dev/null ) &
	done

	wait

	setprop vendor.all.modules.ready 1
	exit 0
done

echo "vendor_modprobe: no loadable modules.load in ${POSSIBLE_DIRS}" > /dev/kmsg
setprop vendor.all.modules.ready 1
exit 1
