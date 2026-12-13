/*
 * unicorn (Xiaomi 12S Pro, Snapdragon 8+ Gen 1 / SM8475, taro platform).
 *
 * The live copy of this struct is in xnuloader/loader.c, next to platform_redwood and
 * platform_dada, with &platform_unicorn in platforms[].  Every value is explained in
 * docs/PORTING.md ("The loader"); the numbers come from this phone's own device tree
 * (`su -c cat /sys/firmware/fdt` -> tools/facts-from-dtb.py --reserved), recorded in
 * docs/UNICORN.md.
 *
 * MPIDR: unlike dada (two clusters, Oryon-M at Aff1 and Oryon-L at Aff2), unicorn numbers all
 * eight cores in the second affinity field: the live tree's cpu@0..cpu@700 have
 * reg = 0x000, 0x100, ... 0x700.  core_shift=8 therefore addresses every core directly and
 * the loader's single-shift core model needs no extension here.
 */
static const struct platform platform_unicorn = {
	.name = "unicorn",
	/* io_base must be non-zero (XNU treats a zero SoC base as "no SoC"); one window over the SoC
	 * peripherals below DRAM (0x80000000): UFS 0x1d84000, GIC 0x17100000 all fall inside
	 * 0x00400000..0x40000000. */
	.io_base = 0x00400000, .io_size = 0x3FC00000,
	.gic_dist = 0x17100000, .gic_redist = 0x17180000,   /* APSS: interrupt-controller@17100000 */
	.gic_redist_size = 0x200000,                        /* live tree: reg = 0x17180000 + 0x200000 */
	.gic_redist_stride = 0x40000,                       /* 0x200000 / 8 cores, as taro lays them out */
	.uart = 0,                                          /* the phone's debug UART is wired as SPMI: log via xl log */
	.log_other_cpu = 1,
	.cores = 8, .core_shift = 8,                        /* Qualcomm numbers cores in MPIDR Aff1 (shift 8) */
	.small_cores = 0x0F,                                /* cpu0..cpu3 are the four Cortex-A510s */
	.fb_base = 0xB8000000,                              /* splash_region (live tree), 1440x3200 stride to confirm */
};
