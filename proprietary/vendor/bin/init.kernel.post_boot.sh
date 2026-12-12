#!/vendor/bin/sh
# xpeng 5.10: the vendor's lahaina post-boot (init.kernel.post_boot-lahaina.sh,
# written for the 5.4 kernel, run by this file's SoC dispatch) translated to 5.10
# QTI WALT, following the paths of a 5.10 vendor script (bronco
# init.kernel.post_boot-cape.sh):
#  - governor "walt" (sched-walt.ko) instead of 5.4's WALT-enabled schedutil;
#    tunables under policyN/walt/
#  - scheduler sysctls in /proc/sys/walt/ instead of /proc/sys/kernel/sched_*
#  - input boost in /proc/sys/walt/input_boost/ (one frequency per CPU)
#  - bus-dcvs on /sys/devices/system/cpu/bus_dcvs (qcom-dcvs/memlat/bwmon,
#    lahaina-xpeng-dcvs.dtsi) instead of 5.4's bw_hwmon/mem_latency devfreq nodes
# All values are lahaina's (5.4 script). Runs as the kernel-post-boot service
# (init.qti.kernel.rc), started directly so init gives it its label's domain.

function configure_zram_parameters() {
	# Moto: skip if zram comes from fstab
	using_zram_from_fstab=`getprop ro.vendor.zram.swapon`
	if [ "$using_zram_from_fstab" == "true" ]; then
		return
	fi
	MemTotalStr=`cat /proc/meminfo | grep MemTotal`
	MemTotal=${MemTotalStr:16:8}
	low_ram=`getprop ro.config.low_ram`
	let RamSizeGB="( $MemTotal / 1048576 ) + 1"
	diskSizeUnit=M
	if [ $RamSizeGB -le 2 ]; then
		let zRamSizeMB="( $RamSizeGB * 1024 ) * 3 / 4"
	else
		let zRamSizeMB="( $RamSizeGB * 1024 ) / 2"
	fi
	if [ $zRamSizeMB -gt 4096 ]; then
		let zRamSizeMB=4096
	fi
	if [ "$low_ram" == "true" ]; then
		echo lz4 > /sys/block/zram0/comp_algorithm
	fi
	if [ -f /sys/block/zram0/disksize ]; then
		if [ -f /sys/block/zram0/use_dedup ]; then
			echo 1 > /sys/block/zram0/use_dedup
		fi
		echo "$zRamSizeMB""$diskSizeUnit" > /sys/block/zram0/disksize
		if [ -e /sys/kernel/slab/zs_handle ]; then
			echo 0 > /sys/kernel/slab/zs_handle/store_user
		fi
		if [ -e /sys/kernel/slab/zspage ]; then
			echo 0 > /sys/kernel/slab/zspage/store_user
		fi
		mkswap /dev/block/zram0
		swapon /dev/block/zram0 -p 32758
	fi
}

function configure_read_ahead_kb_values() {
	MemTotalStr=`cat /proc/meminfo | grep MemTotal`
	MemTotal=${MemTotalStr:16:8}
	dmpts=$(ls /sys/block/*/queue/read_ahead_kb | grep -e dm -e mmc)
	if [ $MemTotal -le 3145728 ]; then
		ra_kb=128
	else
		ra_kb=512
	fi
	for dm in $dmpts; do
		echo $ra_kb > $dm
	done
}

rev=`cat /sys/devices/soc0/revision`

# Core control: gold
echo 2 > /sys/devices/system/cpu/cpu4/core_ctl/min_cpus
echo 60 > /sys/devices/system/cpu/cpu4/core_ctl/busy_up_thres
echo 30 > /sys/devices/system/cpu/cpu4/core_ctl/busy_down_thres
echo 100 > /sys/devices/system/cpu/cpu4/core_ctl/offline_delay_ms
echo 3 > /sys/devices/system/cpu/cpu4/core_ctl/task_thres
# Core control: gold+ (prime)
echo 0 > /sys/devices/system/cpu/cpu7/core_ctl/min_cpus
echo 60 > /sys/devices/system/cpu/cpu7/core_ctl/busy_up_thres
echo 30 > /sys/devices/system/cpu/cpu7/core_ctl/busy_down_thres
echo 100 > /sys/devices/system/cpu/cpu7/core_ctl/offline_delay_ms
echo 1 > /sys/devices/system/cpu/cpu7/core_ctl/task_thres
echo 1 > /sys/devices/system/cpu/cpu7/core_ctl/nr_prev_assist_thresh
# Core control off on silver
echo 0 > /sys/devices/system/cpu/cpu0/core_ctl/enable

# b.L scheduler parameters (WALT)
echo 95 95 > /proc/sys/walt/sched_upmigrate
echo 85 85 > /proc/sys/walt/sched_downmigrate
echo 100 > /proc/sys/walt/sched_group_upmigrate
echo 85 > /proc/sys/walt/sched_group_downmigrate
echo 1 > /proc/sys/walt/sched_walt_rotate_big_tasks
echo 400000000 > /proc/sys/walt/sched_coloc_downmigrate_ns
echo 39000000 39000000 39000000 39000000 39000000 39000000 39000000 5000000 > /proc/sys/walt/sched_coloc_busy_hyst_cpu_ns
echo 240 > /proc/sys/walt/sched_coloc_busy_hysteresis_enable_cpus
echo 10 10 10 10 10 10 10 95 > /proc/sys/walt/sched_coloc_busy_hyst_cpu_busy_pct
# low latency task boost (binder activity)
echo 325 > /proc/sys/walt/walt_low_latency_task_threshold

# cpusets
echo 0-3 > /dev/cpuset/background/cpus
echo 0-3 > /dev/cpuset/system-background/cpus

# scheduler boost off at the end of boot
echo 0 > /proc/sys/walt/sched_boost

# silver
echo "walt" > /sys/devices/system/cpu/cpufreq/policy0/scaling_governor
echo 0 > /sys/devices/system/cpu/cpufreq/policy0/walt/down_rate_limit_us
echo 0 > /sys/devices/system/cpu/cpufreq/policy0/walt/up_rate_limit_us
if [ "$rev" == "1.0" ]; then
	echo 1190400 > /sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_freq
else
	echo 1209600 > /sys/devices/system/cpu/cpufreq/policy0/walt/hispeed_freq
fi
echo 595200 > /sys/devices/system/cpu/cpufreq/policy0/scaling_min_freq
echo 1 > /sys/devices/system/cpu/cpufreq/policy0/walt/pl

# input boost (5.4 "0:<freq>" = cpu0's cluster; 5.10 takes one value per CPU)
if [ "$rev" == "1.0" ]; then
	echo 1382800 0 0 0 0 0 0 0 > /proc/sys/walt/input_boost/input_boost_freq
else
	echo 1305600 0 0 0 0 0 0 0 > /proc/sys/walt/input_boost/input_boost_freq
fi
echo 120 > /proc/sys/walt/input_boost/input_boost_ms

# gold
echo "walt" > /sys/devices/system/cpu/cpufreq/policy4/scaling_governor
echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/down_rate_limit_us
echo 0 > /sys/devices/system/cpu/cpufreq/policy4/walt/up_rate_limit_us
if [ "$rev" == "1.0" ]; then
	echo 1497600 > /sys/devices/system/cpu/cpufreq/policy4/walt/hispeed_freq
else
	echo 1555200 > /sys/devices/system/cpu/cpufreq/policy4/walt/hispeed_freq
fi
echo 1 > /sys/devices/system/cpu/cpufreq/policy4/walt/pl

# gold+ (prime)
echo "walt" > /sys/devices/system/cpu/cpufreq/policy7/scaling_governor
echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/down_rate_limit_us
echo 0 > /sys/devices/system/cpu/cpufreq/policy7/walt/up_rate_limit_us
if [ "$rev" == "1.0" ]; then
	echo 1536000 > /sys/devices/system/cpu/cpufreq/policy7/walt/hispeed_freq
else
	echo 1670400 > /sys/devices/system/cpu/cpufreq/policy7/walt/hispeed_freq
fi
echo 1 > /sys/devices/system/cpu/cpufreq/policy7/walt/pl

echo s2idle > /sys/power/mem_sleep
configure_zram_parameters
configure_read_ahead_kb_values
echo 100 > /proc/sys/vm/swappiness

# bus-dcvs: lahaina's 5.4 bw_hwmon / mem_latency values on the 5.10 knobs
# (layout as bronco's script). The MB/s maxima become kHz: LLCC 12298 MB/s =
# 806 MHz x 16 B, DDR 6515 MB/s = 1708 MHz x 4 B, L3 snoop 9155 MB/s = 300 MHz
# x 32 B. memlat's defaults (sample_ms 8, ipm_ceil 400) are 5.4's
# polling_interval / ratio_ceil.
bus_dcvs="/sys/devices/system/cpu/bus_dcvs"

# drop the boot boost (qcom-dcvs starts with boost_freq = hw_max_freq)
for device in $bus_dcvs/*
do
	[ -f $device/boost_freq ] && cat $device/hw_min_freq > $device/boost_freq
done

for llccbw in $bus_dcvs/LLCC/*bwmon-llcc
do
	echo "4577 7110 9155 12298 14236 15258" > $llccbw/mbps_zones
	echo 4 > $llccbw/sample_ms
	echo 80 > $llccbw/io_percent
	echo 20 > $llccbw/hist_memory
	echo 10 > $llccbw/hyst_length
	echo 30 > $llccbw/down_thres
	echo 0 > $llccbw/guard_band_mbps
	echo 250 > $llccbw/up_scale
	echo 1600 > $llccbw/idle_mbps
	echo 806000 > $llccbw/max_freq
	echo 40 > $llccbw/window_ms
done

for ddrbw in $bus_dcvs/DDR/*bwmon-ddr
do
	case "`od -An -tx1 /proc/device-tree/memory/ddr_device_type`" in
	*07*)	echo "1720 2086 2929 3879 5931 6515 8136" > $ddrbw/mbps_zones ;;
	*)	echo "1720 2086 2929 3879 6515 7980 12191" > $ddrbw/mbps_zones ;;
	esac
	echo 4 > $ddrbw/sample_ms
	echo 80 > $ddrbw/io_percent
	echo 20 > $ddrbw/hist_memory
	echo 10 > $ddrbw/hyst_length
	echo 30 > $ddrbw/down_thres
	echo 0 > $ddrbw/guard_band_mbps
	echo 250 > $ddrbw/up_scale
	echo 1600 > $ddrbw/idle_mbps
	echo 1708000 > $ddrbw/max_freq
	echo 40 > $ddrbw/window_ms
done

for l3bw in $bus_dcvs/L3/*bwmon-l3
do
	echo 4 > $l3bw/sample_ms
	echo 10 > $l3bw/io_percent
	echo 20 > $l3bw/hist_memory
	echo 10 > $l3bw/hyst_length
	echo 0 > $l3bw/down_thres
	echo 0 > $l3bw/guard_band_mbps
	echo 0 > $l3bw/up_scale
	echo 1600 > $l3bw/idle_mbps
	echo 300000 > $l3bw/max_freq
	echo 40 > $l3bw/window_ms
done

# memlat ipm ceilings (5.4 ratio_ceil): prime DDR floor, gold / prime L3
for latfloor in $bus_dcvs/*/*latfloor
do
	echo 25000 > $latfloor/ipm_ceil
done

for l3gold in $bus_dcvs/L3/*gold
do
	echo 4000 > $l3gold/ipm_ceil
done

for l3prime in $bus_dcvs/L3/*prime
do
	echo 20000 > $l3prime/ipm_ceil
done

# image version / variant for the soc0 driver
if [ -f /sys/devices/soc0/select_image ]; then
	image_version="10:"
	image_version+=`getprop ro.build.id`
	image_version+=":"
	image_version+=`getprop ro.build.version.incremental`
	image_variant=`getprop ro.product.name`
	image_variant+="-"
	image_variant+=`getprop ro.build.type`
	oem_version=`getprop ro.build.version.codename`
	echo 10 > /sys/devices/soc0/select_image
	echo $image_version > /sys/devices/soc0/image_version
	echo $image_variant > /sys/devices/soc0/image_variant
	echo $oem_version > /sys/devices/soc0/image_crm_version
fi

console_config=`getprop persist.vendor.console.silent.config`
if [ "$console_config" == "1" ]; then
	echo 0 > /proc/sys/kernel/printk
fi

setprop vendor.post_boot.parsed 1
