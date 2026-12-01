// SPDX-License-Identifier: GPL-2.0-only
/*
 * Novatek NT36532 SPI touchscreen driver.
 *
 * Target: Xiaomi Pad 6 Max 14 ("yudi", SM8475), Novatek NT36532 on spi@990000
 * (GENI QUPv3 SE4, chip select 0).  The touch controller shares its die with
 * the MIPI panel, so the panel's prepare() sequence resets the touch MCU and
 * wipes its RAM firmware.  The firmware therefore has to be downloaded after
 * every panel prepare; that is done from the DRM panel follower callbacks.
 *
 * Ported from the vendor driver shipped with the Xiaomi open source kernel:
 *   branch yudi-t-oss,
 *   drivers/input/touchscreen/nt36xxx/{nt36xxx.c,nt36xxx_fw_update.c,
 *                                    nt36xxx_mem_map.h}
 * The NT36532 register maps (single and cascade) and the HW-CRC/auto-copy
 * download flow follow that source.  Android-only pieces (xiaomi_touch platform
 * device, procfs/debugfs interfaces, CONFIG_DRM_PANEL_NOTIFY, trusted-touch,
 * MP tests, gesture mode) are intentionally dropped.
 *
 * SPI wire format (Novatek NT36xxx):
 *   - a 23-bit register space is selected with the 0xFF "set page" command:
 *     [0xFF, addr >> 15, addr >> 7]
 *   - the low 7 bits of the address are then the first byte of the frame,
 *     with bit 7 set for writes and cleared for reads
 *   - reads shift out one dummy byte: rx[0] is the echoed command, rx[1] is
 *     a dummy, data starts at rx[2]
 * There is no separate 0x03/0x04 opcode on this transport; 0x03/0x04 appear
 * only in the flash-command path of the I2C variant, which is not used here.
 */

#include <linux/delay.h>
#include <linux/firmware.h>
#include <linux/gpio.h>
#include <linux/input.h>
#include <linux/input/mt.h>
#include <linux/interrupt.h>
#include <linux/ktime.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_gpio.h>
#include <linux/slab.h>
#include <linux/spi/spi.h>
#include <linux/workqueue.h>

#include <drm/drm_panel.h>

#define NVT_NAME			"nt36532-spi"
#define NVT_TS_NAME			"NVTCapacitiveTouchScreen"
#define NVT_PEN_NAME			"NVTCapacitivePen"

#define NVT_MAX_FINGERS			10
#define NVT_MAX_PRESSURE		1000
#define NVT_PEN_PRESSURE_MAX		4095
#define NVT_PEN_DISTANCE_MAX		1
#define NVT_PEN_TILT_MIN		(-60)
#define NVT_PEN_TILT_MAX		60

/* 面板有效区域，用于给手写笔设备填 X/Y 分辨率（libinput 必需）。 */
#define NVT_PANEL_WIDTH_MM		301
#define NVT_PANEL_HEIGHT_MM		188

/* Firmware reports tenths of a pixel; the input device reports pixels. */
#define NVT_COORD_SCALE			10
#define NVT_DEFAULT_WIDTH		1800
#define NVT_DEFAULT_HEIGHT		2880

/*
 * 手写笔与手指共用同一颗 TDDI，报告同样是 1/10 像素、传感器坐标系。
 * 手机的厂商驱动里 stylus-resol-double 只用于打印日志（stock
 * nt36532_touch.ko 的笔量程硬编码为 10 倍），因此默认仍按 10 处理；
 * 若某块板子的笔确实只有 1 倍，可通过 pen_scale=1 覆盖。
 */
static int nvt_pen_scale = NVT_COORD_SCALE;
module_param_named(pen_scale, nvt_pen_scale, int, 0644);
MODULE_PARM_DESC(pen_scale, "Pen report units per panel pixel (default 10)");

#define NVT_DUMMY_BYTES			1
#define NVT_TRANSFER_LEN		(63 * 1024)
#define NVT_READ_LEN			(2 * 1024)

#define NVT_ENG_RST_ADDR		0x7FFF80

#define NVT_EVENT_MAP_HOST_CMD		0x50
#define NVT_EVENT_MAP_HANDSHAKING	0x51
#define NVT_EVENT_MAP_RESET_COMPLETE	0x60
#define NVT_EVENT_MAP_FWINFO		0x78

#define NVT_RESET_STATE_INIT		0xA0
#define NVT_RESET_STATE_REK		0xA1
#define NVT_RESET_STATE_REK_FINISH	0xA2
#define NVT_RESET_STATE_MAX		0xAF

#define NVT_POINT_DATA_LEN		65
#define NVT_PEN_DATA_LEN		14
#define NVT_POINT_CHECKSUM_LEN		65

#define NVT_FLASH_SECTOR_SIZE		4096
#define NVT_FLASH_END_FLAG_LEN		3

struct nvt_mem_map {
	u32 event_buf_addr;
	u32 boot_rdy_addr;
	u32 por_cd_addr;
	u32 tx_auto_copy_en;
	u32 spi_dma_tx_info;
	u32 bld_length_addr;
	u32 ilm_length_addr;
	u32 dlm_length_addr;
	u32 bld_des_addr;
	u32 ilm_des_addr;
	u32 dlm_des_addr;
	u32 g_ilm_checksum_addr;
	u32 g_dlm_checksum_addr;
	u32 r_ilm_checksum_addr;
	u32 r_dlm_checksum_addr;
	u32 bld_ilm_dlm_crc_addr;
};

/*
 * NT36532 register map.  "yudi" firmware is a cascade build (two TDDI dies),
 * which is what the vendor driver selects for the 0x32/0x65/0x03 trim ID.
 */
static const struct nvt_mem_map nvt_nt36532_cascade_map = {
	.event_buf_addr		= 0x125800,
	.boot_rdy_addr		= 0x1FB50D,
	.por_cd_addr		= 0x1F61C,
	.tx_auto_copy_en	= 0x1FC925,
	.spi_dma_tx_info	= 0x1FC914,
	.bld_length_addr	= 0x1FB538,
	.ilm_length_addr	= 0x1FB518,
	.dlm_length_addr	= 0x1FB530,
	.bld_des_addr		= 0x1FB514,
	.ilm_des_addr		= 0x1FB528,
	.dlm_des_addr		= 0x1FB52C,
	.g_ilm_checksum_addr	= 0x1FB500,
	.g_dlm_checksum_addr	= 0x1FB504,
	.r_ilm_checksum_addr	= 0x1FB520,
	.r_dlm_checksum_addr	= 0x1FB524,
	.bld_ilm_dlm_crc_addr	= 0x1FB533,
};

struct nvt_bin_map {
	u32 bin_addr;
	u32 sram_addr;
	u32 size;
	u32 crc;
	char name[12];
};

/* 供面板驱动在 prepare 后调用（symbol_get 软依赖） */
void nvt_touch_force_reinit(void);

struct nvt_ts_data {	struct spi_device *spi;
	struct input_dev *input;
	struct input_dev *pen_input;
	struct drm_panel_follower panel_follower;

	struct mutex lock;		/* serializes report and firmware access */
	struct mutex buf_lock;		/* serializes SPI transfers */
	u8 *txbuf;
	u8 *rxbuf;
	u8 *fwbuf;

	const struct nvt_mem_map *mmap;
	struct nvt_bin_map *bin_map;
	u32 partition;
	bool cascade;

	u8 hw_crc;
	u8 fw_ver;
	u8 x_num;
	u8 y_num;
	u16 abs_x_max;
	u16 abs_y_max;
	u8 max_touch_num;

	int irq;
	int irq_gpio;
	u32 swrst_n8_addr;

	bool pen_support;
	bool wgp_stylus;
	u8 pen_scale;
	bool inverted_x;
	bool inverted_y;

	const char *fw_name;
	bool follower_registered;
	bool ready;
	bool stopping;
	bool irq_enabled;
	struct work_struct fw_work;
};

static const u16 nvt_spi_trim_id[6] = { 0xFF, 0xFF, 0xFF, 0x32, 0x65, 0x03 };

/*
 * 片内 trim/软复位寄存器组。NT36532 的 trim 在 0x1FB104，复位在 0x1FB43E；
 * 0x3F004（旧 w/ ISP）和 0x1F64E（legacy w/ ISP）是厂商按顺序回退的地址。
 * 依据：yudi 厂商 nt36532_touch.ko 中 nvt_ts_check_chip_ver_trim 的三组
 * 候选地址，以及 nt36523/nt36xxx_mem_map.h 的 hw_reg_addr_info
 * （0x1FB104/0x1FB43E/0x1FB535）。
 */
struct nvt_hw_reg_addr {
	u32 trim_addr;
	u32 swrst_addr;
};

static const struct nvt_hw_reg_addr nvt_trim_addr_table[] = {
	{ 0x1FB104, 0x1FB43E },
	{ 0x03F004, 0x03F0FE },
	{ 0x01F64E, 0x01F01A },
};

/*
 * SPI transport.
 */
static int nvt_spi_raw_xfer(struct nvt_ts_data *ts, u8 *buf, size_t len,
			    bool read)
{
	struct spi_transfer xfer = {
		.tx_buf = ts->txbuf,
		.rx_buf = read ? ts->rxbuf : NULL,
		.len = len + (read ? NVT_DUMMY_BYTES : 0),
	};
	int ret;

	memset(ts->txbuf, 0, len + NVT_DUMMY_BYTES);
	memcpy(ts->txbuf, buf, len);
	if (read)
		memset(ts->rxbuf, 0, len + NVT_DUMMY_BYTES);

	ret = spi_sync_transfer(ts->spi, &xfer, 1);
	if (ret)
		return ret;

	if (read)
		memcpy(buf + 1, ts->rxbuf + 2, len - 1);

	return 0;
}

static int nvt_spi_read(struct nvt_ts_data *ts, u8 *buf, u16 len)
{
	int ret = -EIO;
	int retries;

	if (len < 2 || len > NVT_READ_LEN)
		return -EINVAL;

	mutex_lock(&ts->buf_lock);
	buf[0] &= 0x7F;
	for (retries = 0; retries < 5; retries++) {
		ret = nvt_spi_raw_xfer(ts, buf, len, true);
		if (!ret)
			break;
	}
	/* 与厂商一致：重试耗尽一律返回 -EIO，不把底层错误码带出去。 */
	if (retries == 5)
		ret = -EIO;
	mutex_unlock(&ts->buf_lock);

	if (ret)
		dev_err(&ts->spi->dev, "SPI read failed: %d\n", ret);

	return ret;
}

static int nvt_spi_write(struct nvt_ts_data *ts, u8 *buf, u16 len)
{
	int ret = -EIO;
	int retries;

	mutex_lock(&ts->buf_lock);
	buf[0] |= 0x80;
	for (retries = 0; retries < 5; retries++) {
		ret = nvt_spi_raw_xfer(ts, buf, len, false);
		if (!ret)
			break;
	}
	if (retries == 5)
		ret = -EIO;
	mutex_unlock(&ts->buf_lock);

	if (ret)
		dev_err(&ts->spi->dev, "SPI write failed: %d\n", ret);

	return ret;
}

static int nvt_set_page(struct nvt_ts_data *ts, u32 addr)
{
	u8 buf[4] = { 0xFF, (addr >> 15) & 0xFF, (addr >> 7) & 0xFF };

	return nvt_spi_write(ts, buf, 3);
}

static int nvt_write_addr(struct nvt_ts_data *ts, u32 addr, u8 data)
{
	u8 buf[4] = { addr & 0x7F, data };
	int ret;

	ret = nvt_set_page(ts, addr);
	if (ret)
		return ret;

	return nvt_spi_write(ts, buf, 2);
}

/*
 * Reset and boot helpers.
 */
static void nvt_eng_reset(struct nvt_ts_data *ts)
{
	nvt_write_addr(ts, NVT_ENG_RST_ADDR, 0x5A);
	mdelay(1);
}

static void nvt_bootloader_reset(struct nvt_ts_data *ts)
{
	nvt_write_addr(ts, ts->swrst_n8_addr, 0x69);
	mdelay(5);
}

static void nvt_fw_crc_enable(struct nvt_ts_data *ts)
{
	u8 clear_cmd[7] = { NVT_EVENT_MAP_RESET_COMPLETE & 0x7F };
	u8 crc_cmd[3] = { NVT_EVENT_MAP_HOST_CMD & 0x7F, 0xAE };

	nvt_set_page(ts, ts->mmap->event_buf_addr);
	nvt_spi_write(ts, clear_cmd, sizeof(clear_cmd));
	nvt_spi_write(ts, crc_cmd, sizeof(crc_cmd));
}

static void nvt_boot_ready(struct nvt_ts_data *ts)
{
	nvt_write_addr(ts, ts->mmap->boot_rdy_addr, 1);
	mdelay(5);

	if (!ts->hw_crc) {
		nvt_write_addr(ts, ts->mmap->boot_rdy_addr, 0);
		nvt_write_addr(ts, ts->mmap->por_cd_addr, 0xA0);
	}
}

static void nvt_tx_auto_copy_mode(struct nvt_ts_data *ts)
{
	/* NT36532 uses SPI_MST_AUTO_COPY with command 0x56. */
	nvt_write_addr(ts, ts->mmap->tx_auto_copy_en, 0x56);
}

static int nvt_wait_auto_copy(struct nvt_ts_data *ts)
{
	u8 buf[8];
	int i;

	for (i = 0; i < 200; i++) {
		nvt_set_page(ts, ts->mmap->tx_auto_copy_en);
		buf[0] = ts->mmap->tx_auto_copy_en & 0x7F;
		buf[1] = 0xFF;
		if (!nvt_spi_read(ts, buf, 2) && buf[1] == 0x00)
			return 0;
		usleep_range(1000, 1100);
	}

	dev_err(&ts->spi->dev, "auto copy did not complete\n");
	return -EIO;
}

static int nvt_check_fw_reset_state(struct nvt_ts_data *ts, u8 state)
{
	u8 buf[8];
	int retry;
	int retry_max = (state == NVT_RESET_STATE_INIT) ? 10 : 50;

	nvt_set_page(ts, ts->mmap->event_buf_addr |
		     NVT_EVENT_MAP_RESET_COMPLETE);

	for (retry = 0; retry <= retry_max; retry++) {
		buf[0] = NVT_EVENT_MAP_RESET_COMPLETE;
		buf[1] = 0x00;
		if (!nvt_spi_read(ts, buf, 6) &&
		    buf[1] >= state && buf[1] <= NVT_RESET_STATE_MAX)
			return 0;
		usleep_range(10000, 11000);
	}

	dev_err(&ts->spi->dev,
		"firmware reset state 0x%02x not reached (read 0x%02x)\n",
		state, buf[1]);
	return -EIO;
}

static int nvt_get_fw_info(struct nvt_ts_data *ts)
{
	u8 buf[64];
	int retries = 0;
	int ret;

retry:
	nvt_set_page(ts, ts->mmap->event_buf_addr | NVT_EVENT_MAP_FWINFO);
	memset(buf, 0, sizeof(buf));
	buf[0] = NVT_EVENT_MAP_FWINFO;
	ret = nvt_spi_read(ts, buf, 39);
	if (ret)
		return ret;

	if ((u8)(buf[1] + buf[2]) != 0xFF) {
		if (retries++ < 3) {
			msleep(20);
			goto retry;
		}
		dev_warn(&ts->spi->dev,
			 "broken FW info (0x%02x/0x%02x), keeping defaults\n",
			 buf[1], buf[2]);
		return -EINVAL;
	}

	ts->fw_ver = buf[1];
	ts->x_num = buf[3];
	ts->y_num = buf[4];
	ts->abs_x_max = ((u16)buf[5] << 8 | buf[6]) / NVT_COORD_SCALE;
	ts->abs_y_max = ((u16)buf[7] << 8 | buf[8]) / NVT_COORD_SCALE;
	ts->cascade = buf[34] & 0x01;

	dev_info(&ts->spi->dev,
		 "fw 0x%02x type 0x%02x, %ux%u grid, %ux%u abs, cascade=%d\n",
		 ts->fw_ver, buf[14], ts->x_num, ts->y_num,
		 ts->abs_x_max, ts->abs_y_max, ts->cascade);

	return 0;
}

static int nvt_check_chip_id(struct nvt_ts_data *ts)
{
	u8 buf[8];
	size_t set;
	int retry;
	int i;
	int ret = -ENODEV;

	/*
	 * 厂商按候选表依次尝试芯片内部寄存器组：NT36532 使用第一组，
	 * 0x3F004/0x1F64E 只是旧 bootloader 的后备地址。读错地址时
	 * SPI 会稳定返回 0xFF，从而误判为不受支持的芯片。
	 */
	for (set = 0; set < ARRAY_SIZE(nvt_trim_addr_table); set++) {
		const struct nvt_hw_reg_addr *regs = &nvt_trim_addr_table[set];

		ts->swrst_n8_addr = regs->swrst_addr;

		/* MCU 可能还在启动，按厂商做法每组重试 5 次。 */
		for (retry = 0; retry < 5; retry++) {
			nvt_bootloader_reset(ts);

			nvt_set_page(ts, regs->trim_addr);

			/*
			 * 厂商在读取前先按同样长度写一帧（内容为 0），
			 * 再读 7 字节；保持这一时序。
			 */
			memset(buf, 0, sizeof(buf));
			buf[0] = regs->trim_addr & 0x7F;
			nvt_spi_write(ts, buf, 7);

			memset(buf, 0, sizeof(buf));
			buf[0] = regs->trim_addr & 0x7F;
			ret = nvt_spi_read(ts, buf, 7);
			if (ret) {
				msleep(20);
				continue;
			}

			dev_info(&ts->spi->dev,
				 "trim ID %02x %02x %02x %02x %02x %02x @0x%06x\n",
				 buf[1], buf[2], buf[3], buf[4], buf[5], buf[6],
				 regs->trim_addr);

			for (i = 0; i < 6; i++) {
				if (nvt_spi_trim_id[i] != 0xFF &&
				    buf[i + 1] != nvt_spi_trim_id[i])
					break;
			}

			if (i == 6) {
				ts->mmap = &nvt_nt36532_cascade_map;
				ts->hw_crc = 2;
				return 0;
			}

			msleep(20);
		}

		ret = -ENODEV;
	}

	dev_err(&ts->spi->dev, "not a supported NT36532 (trim mismatch)\n");
	return ret;
}

/*
 * Firmware download.
 */
static int nvt_fw_need_write_size(struct nvt_ts_data *ts,
				  const struct firmware *fw, size_t *size)
{
	int sectors = fw->size / NVT_FLASH_SECTOR_SIZE;
	int i;

	for (i = sectors; i > 0; i--) {
		const u8 *flag = fw->data + i * NVT_FLASH_SECTOR_SIZE -
				 NVT_FLASH_END_FLAG_LEN;

		if (!memcmp(flag, "NVT", NVT_FLASH_END_FLAG_LEN) ||
		    !memcmp(flag, "MOD", NVT_FLASH_END_FLAG_LEN)) {
			*size = i * NVT_FLASH_SECTOR_SIZE;
			return 0;
		}
	}

	dev_err(&ts->spi->dev, "firmware end flag not found\n");
	return -EINVAL;
}

static u32 nvt_checksum(const u8 *data, size_t len)
{
	u32 checksum = 0;
	size_t i;

	for (i = 0; i < len + 1; i++)
		checksum += data[i];

	checksum += len;
	return ~checksum + 1;
}

static u32 nvt_byte_to_word(const u8 *data)
{
	return data[0] | data[1] << 8 | data[2] << 16 | (u32)data[3] << 24;
}

static int nvt_bin_header_parser(struct nvt_ts_data *ts, const u8 *data,
				 size_t fwsize)
{
	u32 partition;
	u32 pos;
	u32 end;
	u8 info_sec_num = 0;
	u8 ovly_sec_num = 0;
	u8 ovly_info;
	bool find_bin_header = false;
	u32 list;

	end = nvt_byte_to_word(data);
	ts->cascade = (data[0x20] & 0x02) >> 1;

	if (ts->cascade) {
		pos = 0x30;
		while (pos < end / 2) {
			info_sec_num++;
			pos += 0x10;
		}
		info_sec_num++;
	} else {
		pos = 0x30;
		while (pos < end) {
			info_sec_num++;
			pos += 0x10;
		}
	}

	ovly_info = (data[0x28] & 0x10) >> 4;
	ovly_sec_num = ovly_info ? (data[0x28] & 0x0F) : 0;
	partition = 2 + ovly_sec_num + info_sec_num;
	ts->partition = partition;

	dev_info(&ts->spi->dev,
		 "fw header: cascade=%d ovly=%u info=%u partitions=%u\n",
		 ts->cascade, ovly_sec_num, info_sec_num, partition);

	ts->bin_map = kcalloc(partition, sizeof(*ts->bin_map), GFP_KERNEL);
	if (!ts->bin_map)
		return -ENOMEM;

	for (list = 0; list < partition; list++) {
		struct nvt_bin_map *b = &ts->bin_map[list];

		if (list < 2) {
			b->bin_addr = nvt_byte_to_word(&data[list * 12]);
			b->sram_addr = nvt_byte_to_word(&data[4 + list * 12]);
			b->size = nvt_byte_to_word(&data[8 + list * 12]);
			if (ts->hw_crc)
				b->crc = nvt_byte_to_word(&data[0x18 + list * 4]);
			else if (b->bin_addr + b->size < fwsize)
				b->crc = nvt_checksum(&data[b->bin_addr], b->size);
			else
				return -EINVAL;
			strscpy(b->name, list ? "DLM" : "ILM", sizeof(b->name));
		}

		if (list >= 2 && list < 2 + info_sec_num) {
			if (!find_bin_header)
				pos = 0x30 + 0x10 * (list - 2);
			else if (ts->cascade)
				pos = end - 0x10;

			b->sram_addr = nvt_byte_to_word(&data[pos]);
			b->size = nvt_byte_to_word(&data[pos + 4]);
			b->bin_addr = nvt_byte_to_word(&data[pos + 8]);
			if (ts->hw_crc)
				b->crc = nvt_byte_to_word(&data[pos + 12]);
			else if (b->bin_addr + b->size < fwsize)
				b->crc = nvt_checksum(&data[b->bin_addr], b->size);
			else
				return -EINVAL;

			if (b->bin_addr < end && b->size) {
				strscpy(b->name, "Header", sizeof(b->name));
				find_bin_header = true;
			} else {
				snprintf(b->name, sizeof(b->name), "Info-%u",
					 list - 2);
			}
		}

		if (list >= 2 + info_sec_num) {
			pos = ts->bin_map[1].bin_addr;
			pos += 0x10 * (list - 2 - info_sec_num);

			b->sram_addr = nvt_byte_to_word(&data[pos]);
			b->size = nvt_byte_to_word(&data[pos + 4]);
			b->bin_addr = nvt_byte_to_word(&data[pos + 8]);
			if (ts->hw_crc)
				b->crc = nvt_byte_to_word(&data[pos + 12]);
			else if (b->bin_addr + b->size < fwsize)
				b->crc = nvt_checksum(&data[b->bin_addr], b->size);
			else
				return -EINVAL;
			snprintf(b->name, sizeof(b->name), "Overlay-%u",
				 list - 2 - info_sec_num);
		}

		if (b->bin_addr + b->size > fwsize) {
			dev_err(&ts->spi->dev,
				"partition %u out of firmware bounds\n", list);
			return -EINVAL;
		}
	}

	return 0;
}

static int nvt_write_sram(struct nvt_ts_data *ts, const u8 *fwdata,
			  u32 sram_addr, u32 size, u32 bin_addr)
{
	u32 count = DIV_ROUND_UP(size, NVT_TRANSFER_LEN);
	u32 i;
	int ret;

	for (i = 0; i < count; i++) {
		u16 len = min(size, (u32)NVT_TRANSFER_LEN);

		ret = nvt_set_page(ts, sram_addr);
		if (ret)
			return ret;

		ts->fwbuf[0] = sram_addr & 0x7F;
		memcpy(ts->fwbuf + 1, &fwdata[bin_addr], len);
		ret = nvt_spi_write(ts, ts->fwbuf, len + 1);
		if (ret)
			return ret;

		sram_addr += NVT_TRANSFER_LEN;
		bin_addr += NVT_TRANSFER_LEN;
		size -= NVT_TRANSFER_LEN;
	}

	return 0;
}

static int nvt_write_firmware(struct nvt_ts_data *ts, const u8 *fwdata,
			      size_t fwsize)
{
	u32 list;
	int ret;

	memset(ts->fwbuf, 0, NVT_TRANSFER_LEN + 1);

	for (list = 0; list < ts->partition; list++) {
		struct nvt_bin_map *b = &ts->bin_map[list];
		u32 size = b->size;

		if (!size)
			continue;

		if (b->bin_addr + size > fwsize)
			return -EINVAL;

		ret = nvt_write_sram(ts, fwdata, b->sram_addr, size + 1,
				     b->bin_addr);
		if (ret) {
			dev_err(&ts->spi->dev, "write %s failed: %d\n",
				b->name, ret);
			return ret;
		}
	}

	return 0;
}

static void nvt_set_bld_crc_bank(struct nvt_ts_data *ts, u32 des_addr,
				 u32 sram_addr, u32 length_addr, u32 size,
				 u32 checksum_addr, u32 crc)
{
	nvt_set_page(ts, des_addr);
	ts->fwbuf[0] = des_addr & 0x7F;
	ts->fwbuf[1] = sram_addr & 0xFF;
	ts->fwbuf[2] = (sram_addr >> 8) & 0xFF;
	ts->fwbuf[3] = (sram_addr >> 16) & 0xFF;
	nvt_spi_write(ts, ts->fwbuf, 4);

	ts->fwbuf[0] = length_addr & 0x7F;
	ts->fwbuf[1] = size & 0xFF;
	ts->fwbuf[2] = (size >> 8) & 0xFF;
	ts->fwbuf[3] = (size >> 16) & 0xFF;
	nvt_spi_write(ts, ts->fwbuf, ts->hw_crc >= 2 ? 4 : 3);

	ts->fwbuf[0] = checksum_addr & 0x7F;
	ts->fwbuf[1] = crc & 0xFF;
	ts->fwbuf[2] = (crc >> 8) & 0xFF;
	ts->fwbuf[3] = (crc >> 16) & 0xFF;
	ts->fwbuf[4] = (crc >> 24) & 0xFF;
	nvt_spi_write(ts, ts->fwbuf, 5);
}

static void nvt_set_bld_hw_crc(struct nvt_ts_data *ts)
{
	nvt_set_bld_crc_bank(ts, ts->mmap->ilm_des_addr,
			     ts->bin_map[0].sram_addr,
			     ts->mmap->ilm_length_addr,
			     ts->bin_map[0].size,
			     ts->mmap->g_ilm_checksum_addr,
			     ts->bin_map[0].crc);
	nvt_set_bld_crc_bank(ts, ts->mmap->dlm_des_addr,
			     ts->bin_map[1].sram_addr,
			     ts->mmap->dlm_length_addr,
			     ts->bin_map[1].size,
			     ts->mmap->g_dlm_checksum_addr,
			     ts->bin_map[1].crc);
}

static void nvt_read_bld_hw_crc(struct nvt_ts_data *ts)
{
	u8 buf[8] = { 0 };
	u32 g_crc, r_crc;

	nvt_set_page(ts, ts->mmap->bld_ilm_dlm_crc_addr);
	buf[0] = ts->mmap->bld_ilm_dlm_crc_addr & 0x7F;
	nvt_spi_read(ts, buf, 2);
	dev_err(&ts->spi->dev,
		"crc_done=%d ilm_flag=%d dlm_flag=%d\n",
		(buf[1] >> 2) & 1, buf[1] & 1, (buf[1] >> 1) & 1);

	nvt_set_page(ts, ts->mmap->g_ilm_checksum_addr);
	buf[0] = ts->mmap->g_ilm_checksum_addr & 0x7F;
	nvt_spi_read(ts, buf, 5);
	g_crc = nvt_byte_to_word(&buf[1]);

	nvt_set_page(ts, ts->mmap->r_ilm_checksum_addr);
	buf[0] = ts->mmap->r_ilm_checksum_addr & 0x7F;
	nvt_spi_read(ts, buf, 5);
	r_crc = nvt_byte_to_word(&buf[1]);
	dev_err(&ts->spi->dev,
		"ILM bin=0x%08x golden=0x%08x read=0x%08x\n",
		ts->bin_map[0].crc, g_crc, r_crc);

	nvt_set_page(ts, ts->mmap->g_dlm_checksum_addr);
	buf[0] = ts->mmap->g_dlm_checksum_addr & 0x7F;
	nvt_spi_read(ts, buf, 5);
	g_crc = nvt_byte_to_word(&buf[1]);

	nvt_set_page(ts, ts->mmap->r_dlm_checksum_addr);
	buf[0] = ts->mmap->r_dlm_checksum_addr & 0x7F;
	nvt_spi_read(ts, buf, 5);
	r_crc = nvt_byte_to_word(&buf[1]);
	dev_err(&ts->spi->dev,
		"DLM bin=0x%08x golden=0x%08x read=0x%08x\n",
		ts->bin_map[1].crc, g_crc, r_crc);
}

static int nvt_download_firmware_hw_crc(struct nvt_ts_data *ts,
					const struct firmware *fw)
{
	int retry;
	int ret;

	for (retry = 0; retry < 3; retry++) {
		nvt_bootloader_reset(ts);
		nvt_set_bld_hw_crc(ts);

		if (ts->cascade) {
			nvt_tx_auto_copy_mode(ts);
			ret = nvt_write_firmware(ts, fw->data, fw->size);
			if (!ret)
				ret = nvt_wait_auto_copy(ts);
		} else {
			ret = nvt_write_firmware(ts, fw->data, fw->size);
		}
		if (ret)
			continue;

		nvt_fw_crc_enable(ts);
		nvt_boot_ready(ts);

		ret = nvt_check_fw_reset_state(ts, NVT_RESET_STATE_INIT);
		if (!ret)
			return 0;
	}

	nvt_read_bld_hw_crc(ts);
	return ret ?: -EIO;
}

static int nvt_check_fw_checksum(struct nvt_ts_data *ts)
{
	u32 len = ts->partition * 4;
	u32 list;
	int ret;

	memset(ts->fwbuf, 0, len + 1);
	nvt_set_page(ts, ts->mmap->r_ilm_checksum_addr);
	ts->fwbuf[0] = ts->mmap->r_ilm_checksum_addr & 0x7F;
	ret = nvt_spi_read(ts, ts->fwbuf, len + 1);
	if (ret)
		return ret;

	for (list = 0; list < ts->partition; list++) {
		u32 fw_crc = nvt_byte_to_word(&ts->fwbuf[1 + list * 4]);

		if (!ts->bin_map[list].size)
			continue;
		if (ts->bin_map[list].crc != fw_crc) {
			dev_err(&ts->spi->dev,
				"partition %u checksum 0x%08x != 0x%08x\n",
				list, ts->bin_map[list].crc, fw_crc);
			return -EIO;
		}
	}

	return 0;
}

static int nvt_download_firmware_sw_crc(struct nvt_ts_data *ts,
					const struct firmware *fw)
{
	int retry;
	int ret;

	for (retry = 0; retry < 3; retry++) {
		nvt_eng_reset(ts);
		nvt_bootloader_reset(ts);
		nvt_write_addr(ts, ts->mmap->event_buf_addr |
			       NVT_EVENT_MAP_RESET_COMPLETE, 0x00);

		ret = nvt_write_firmware(ts, fw->data, fw->size);
		if (ret)
			continue;

		nvt_boot_ready(ts);
		ret = nvt_check_fw_reset_state(ts, NVT_RESET_STATE_INIT);
		if (!ret)
			ret = nvt_check_fw_checksum(ts);
		if (!ret)
			return 0;
	}

	return ret ?: -EIO;
}

static int nvt_update_firmware(struct nvt_ts_data *ts, const char *name)
{
	const struct firmware *fw;
	size_t need_size;
	ktime_t start;
	int ret;

	if (!name)
		return -ENOENT;

	ret = request_firmware(&fw, name, &ts->spi->dev);
	if (ret) {
		dev_err(&ts->spi->dev, "cannot load %s: %d\n", name, ret);
		return ret;
	}

	ret = nvt_fw_need_write_size(ts, fw, &need_size);
	if (ret)
		goto out;

	if (fw->data[need_size - NVT_FLASH_SECTOR_SIZE] +
	    fw->data[need_size - NVT_FLASH_SECTOR_SIZE + 1] != 0xFF) {
		dev_err(&ts->spi->dev, "bad firmware version pair\n");
		ret = -ENOEXEC;
		goto out;
	}

	ret = nvt_bin_header_parser(ts, fw->data, fw->size);
	if (ret)
		goto out;

	start = ktime_get();

	if (ts->hw_crc)
		ret = nvt_download_firmware_hw_crc(ts, fw);
	else
		ret = nvt_download_firmware_sw_crc(ts, fw);

	if (!ret)
		dev_info(&ts->spi->dev, "firmware %s downloaded in %lld us\n",
			 name, ktime_us_delta(ktime_get(), start));
	else
		dev_err(&ts->spi->dev, "firmware download failed: %d\n", ret);

out:
	kfree(ts->bin_map);
	ts->bin_map = NULL;
	release_firmware(fw);
	return ret;
}

/*
 * Interrupt and multi-touch reporting.
 */
/*
 * yudi: NT36532 的传感器坐标系相对面板转了 90°（转置），实机验证
 * （A/D 正常、B/C 互换）得到：
 *   screen_x = raw_y * abs_x_max / abs_y_max
 *   screen_y = abs_y_max - raw_x * abs_y_max / abs_x_max
 * raw_x/raw_y 已换算为像素量级，量程分别为 2880/1800。
 */
static void nvt_rotate_xy(struct nvt_ts_data *ts, u32 raw_x, u32 raw_y,
			  u32 *x, u32 *y)
{
	*x = raw_y * ts->abs_x_max / ts->abs_y_max;
	*y = ts->abs_y_max - raw_x * ts->abs_y_max / ts->abs_x_max;
}

static bool nvt_fw_recovery(u8 *point_data)
{
	int i;

	for (i = 1; i < 7; i++)
		if (point_data[i] != 0x77)
			return false;

	return true;
}

static bool nvt_wdt_fw_recovery(u8 *point_data)
{
	static u8 recovery_cnt;
	int i;

	recovery_cnt++;
	for (i = 1; i < 7; i++) {
		if (point_data[i] != 0xFD && point_data[i] != 0xFE) {
			recovery_cnt = 0;
			break;
		}
	}

	if (recovery_cnt > 10) {
		recovery_cnt = 0;
		return true;
	}

	return false;
}

static int nvt_point_checksum(u8 *buf, u8 length)
{
	u8 checksum = 0;
	int i;

	for (i = 0; i < length - 1; i++)
		checksum += buf[i + 1];

	checksum = ~checksum + 1;
	if (checksum != buf[length]) {
		pr_err_ratelimited("nt36532: touch packet checksum mismatch\n");
		return -EIO;
	}

	return 0;
}

static void nvt_report_pen(struct nvt_ts_data *ts, u8 *pen)
{
	u8 format = pen[0];
	u32 x, y, pressure, distance;
	int tilt_x, tilt_y;
	bool btn1, btn2;

	if (format == 0xFF) {
		input_report_abs(ts->pen_input, ABS_X, 0);
		input_report_abs(ts->pen_input, ABS_Y, 0);
		input_report_abs(ts->pen_input, ABS_PRESSURE, 0);
		input_report_abs(ts->pen_input, ABS_TILT_X, 0);
		input_report_abs(ts->pen_input, ABS_TILT_Y, 0);
		input_report_abs(ts->pen_input, ABS_DISTANCE, 0);
		input_report_key(ts->pen_input, BTN_TOUCH, 0);
		input_report_key(ts->pen_input, BTN_TOOL_PEN, 0);
		input_report_key(ts->pen_input, BTN_STYLUS, 0);
		input_report_key(ts->pen_input, BTN_STYLUS2, 0);
		input_sync(ts->pen_input);
		return;
	}

	if (format != 0x01)
		return;

	/*
	 * 手写笔与手指共用同一传感器坐标系（1/10 像素、传感器方向），
	 * 因此必须和 nvt_irq_thread() 里的手指路径做同样的缩放、90° 转置
	 * 与镜像；否则坐标会超出量程，libinput 也会按错误比例映射。
	 */
	x = (u32)pen[1] << 8 | pen[2];
	y = (u32)pen[3] << 8 | pen[4];

	if (x > ts->abs_x_max * ts->pen_scale ||
	    y > ts->abs_y_max * ts->pen_scale)
		return;

	x /= ts->pen_scale;
	y /= ts->pen_scale;

	nvt_rotate_xy(ts, x, y, &x, &y);

	if (ts->inverted_x)
		x = ts->abs_x_max - x;
	if (ts->inverted_y)
		y = ts->abs_y_max - y;

	if (x > ts->abs_x_max - 1)
		x = ts->abs_x_max - 1;
	if (y > ts->abs_y_max - 1)
		y = ts->abs_y_max - 1;

	pressure = (u32)pen[5] << 8 | pen[6];
	distance = (u32)pen[9] << 8 | pen[10];
	tilt_x = (s8)pen[7];
	tilt_y = (s8)pen[8];
	btn1 = pen[11] & 0x01;
	btn2 = (pen[11] >> 1) & 0x01;

	input_report_abs(ts->pen_input, ABS_X, x);
	input_report_abs(ts->pen_input, ABS_Y, y);
	input_report_abs(ts->pen_input, ABS_PRESSURE, pressure);
	input_report_abs(ts->pen_input, ABS_TILT_X, tilt_x);
	input_report_abs(ts->pen_input, ABS_TILT_Y, tilt_y);
	input_report_abs(ts->pen_input, ABS_DISTANCE, distance);
	input_report_key(ts->pen_input, BTN_TOUCH, !!pressure);
	input_report_key(ts->pen_input, BTN_TOOL_PEN, !!distance || !!pressure);
	input_report_key(ts->pen_input, BTN_STYLUS, btn1);
	input_report_key(ts->pen_input, BTN_STYLUS2, btn2);
	input_sync(ts->pen_input);
}

static irqreturn_t nvt_irq_thread(int irq, void *data)
{
	struct nvt_ts_data *ts = data;
	u8 point_data[NVT_POINT_DATA_LEN + NVT_PEN_DATA_LEN + 1];
	u8 press_id[NVT_MAX_FINGERS] = { 0 };
	u8 read_len = NVT_POINT_DATA_LEN + 1;
	int fingers = 0;
	int i;
	int ret;

	if (!READ_ONCE(ts->ready))
		return IRQ_HANDLED;

	mutex_lock(&ts->lock);

	if (ts->pen_support)
		read_len += NVT_PEN_DATA_LEN;

	memset(point_data, 0, sizeof(point_data));
	ret = nvt_spi_read(ts, point_data, read_len);
	if (ret)
		goto out;

	if (nvt_wdt_fw_recovery(point_data) || nvt_fw_recovery(point_data))
		goto out;

	if (nvt_point_checksum(point_data, NVT_POINT_CHECKSUM_LEN))
		goto out;

	for (i = 0; i < ts->max_touch_num; i++) {
		u32 pos = 1 + 6 * i;
		u8 id = point_data[pos] >> 3;
		u32 raw_x, raw_y, x, y, w, p;

		if (!id || id > ts->max_touch_num)
			continue;

		if ((point_data[pos] & 0x07) != 0x01 &&
		    (point_data[pos] & 0x07) != 0x02)
			continue;

		/*
		 * yudi 固件的点数据为 16 位大端、单位为 0.1 像素：
		 *   raw_x = b1 << 8 | b2,  raw_y = b3 << 8 | b4
		 * 固件在 FW info 中给出的量程同样是 10 倍（28800x18000），
		 * 因此先按 10 倍量程校验，再缩放到像素，最后按传感器相对
		 * 面板旋转 90° 的事实做转置（见 nvt_rotate_xy）。
		 */
		raw_x = ((u32)point_data[pos + 1] << 8) | point_data[pos + 2];
		raw_y = ((u32)point_data[pos + 3] << 8) | point_data[pos + 4];
		if (raw_x > ts->abs_x_max * NVT_COORD_SCALE ||
		    raw_y > ts->abs_y_max * NVT_COORD_SCALE)
			continue;

		raw_x /= NVT_COORD_SCALE;
		raw_y /= NVT_COORD_SCALE;

		nvt_rotate_xy(ts, raw_x, raw_y, &x, &y);

		if (ts->inverted_x)
			x = ts->abs_x_max - x;
		if (ts->inverted_y)
			y = ts->abs_y_max - y;

		/*
		 * 16 位格式下点记录只有 6 字节，第 6 字节是压力低字节，
		 * 没有独立的接触面积字段；给出固定的小面积即可。
		 */
		w = 4;
		if (!w)
			w = 1;

		if (i < 2) {
			p = (u32)point_data[pos + 5];
			p |= (u32)point_data[i + 63] << 8;
			if (p > NVT_MAX_PRESSURE)
				p = NVT_MAX_PRESSURE;
		} else {
			p = point_data[pos + 5];
		}
		if (!p)
			p = 1;

		press_id[id - 1] = 1;
		input_mt_slot(ts->input, id - 1);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, true);
		input_report_abs(ts->input, ABS_MT_POSITION_X, x);
		input_report_abs(ts->input, ABS_MT_POSITION_Y, y);
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, w);
		input_report_abs(ts->input, ABS_MT_PRESSURE, p);
		fingers++;
	}

	for (i = 0; i < ts->max_touch_num; i++) {
		if (press_id[i])
			continue;
		input_mt_slot(ts->input, i);
		input_report_abs(ts->input, ABS_MT_TOUCH_MAJOR, 0);
		input_report_abs(ts->input, ABS_MT_PRESSURE, 0);
		input_mt_report_slot_state(ts->input, MT_TOOL_FINGER, false);
	}

	input_report_key(ts->input, BTN_TOUCH, fingers > 0);
	input_sync(ts->input);

	if (ts->pen_support && read_len > NVT_POINT_DATA_LEN + 1)
		nvt_report_pen(ts, &point_data[NVT_POINT_DATA_LEN + 1]);

out:
	mutex_unlock(&ts->lock);
	return IRQ_HANDLED;
}

/*
 * Panel follower: the panel prepare() resets the shared TDDI die, so the RAM
 * firmware must be downloaded again before touch events can be reported.
 * drm_panel_follower is the current mainline replacement for the downstream
 * DRM panel notifier; when the DT node has no "panel" phandle the driver
 * simply initialises itself synchronously from probe().
 */
static void nvt_set_input_params(struct nvt_ts_data *ts);

static void nvt_irq_enable(struct nvt_ts_data *ts)
{
	if (!ts->irq_enabled) {
		enable_irq(ts->irq);
		ts->irq_enabled = true;
	}
}

static void nvt_irq_disable(struct nvt_ts_data *ts)
{
	if (ts->irq_enabled) {
		disable_irq(ts->irq);
		ts->irq_enabled = false;
	}
}

static void nvt_fw_work(struct work_struct *work)
{	struct nvt_ts_data *ts = container_of(work, struct nvt_ts_data,
					      fw_work);
	int ret;

	mutex_lock(&ts->lock);
	if (ts->stopping) {
		mutex_unlock(&ts->lock);
		return;
	}

	if (!ts->ready) {
		nvt_eng_reset(ts);
		ret = nvt_check_chip_id(ts);
		if (ret)
			goto out;

		ret = nvt_update_firmware(ts, ts->fw_name);
		if (ret)
			goto out;

		nvt_check_fw_reset_state(ts, NVT_RESET_STATE_REK);
		nvt_get_fw_info(ts);
		nvt_set_input_params(ts);
		ts->ready = true;
	}

out:
	mutex_unlock(&ts->lock);
	if (ts->ready)
		nvt_irq_enable(ts);
}

static struct nvt_ts_data *nvt_panel_ts;

/*
 * 供面板驱动在每次 prepare 之后调用：面板的 reset 序列会复位共用的 TDDI
 * die 并清掉触摸 MCU 的 RAM 固件，需要重新下发。面板驱动用 symbol_get()
 * 做软依赖，触摸模块未加载时不受影响。
 */
void nvt_touch_force_reinit(void)
{
	struct nvt_ts_data *ts = READ_ONCE(nvt_panel_ts);

	if (!ts)
		return;

	ts->ready = false;
	schedule_work(&ts->fw_work);
}
EXPORT_SYMBOL_GPL(nvt_touch_force_reinit);

static int nvt_panel_prepared(struct drm_panel_follower *follower)
{
	struct nvt_ts_data *ts = container_of(follower, struct nvt_ts_data,
					      panel_follower);

	ts->stopping = false;
	schedule_work(&ts->fw_work);
	return 0;
}

static int nvt_panel_unpreparing(struct drm_panel_follower *follower)
{
	struct nvt_ts_data *ts = container_of(follower, struct nvt_ts_data,
					      panel_follower);

	ts->stopping = true;
	ts->ready = false;
	nvt_irq_disable(ts);
	cancel_work_sync(&ts->fw_work);
	return 0;
}

static const struct drm_panel_follower_funcs nvt_panel_follower_funcs = {
	.panel_prepared = nvt_panel_prepared,
	.panel_unpreparing = nvt_panel_unpreparing,
};

/*
 * Input device setup and probe.
 */
static void nvt_set_input_params(struct nvt_ts_data *ts)
{
	struct input_dev *input = ts->input;

	input_set_abs_params(input, ABS_MT_POSITION_X, 0, ts->abs_x_max, 0, 0);
	input_set_abs_params(input, ABS_MT_POSITION_Y, 0, ts->abs_y_max, 0, 0);
	input_set_abs_params(input, ABS_MT_TOUCH_MAJOR, 0, 255, 0, 0);
	input_set_abs_params(input, ABS_MT_PRESSURE, 0, NVT_MAX_PRESSURE, 0, 0);
}

static int nvt_input_init(struct nvt_ts_data *ts)
{
	int ret;

	ts->input = devm_input_allocate_device(&ts->spi->dev);
	if (!ts->input)
		return -ENOMEM;

	ts->input->name = NVT_TS_NAME;
	ts->input->phys = "nt36532-spi/input0";
	ts->input->id.bustype = BUS_SPI;

	set_bit(EV_SYN, ts->input->evbit);
	set_bit(EV_KEY, ts->input->evbit);
	set_bit(EV_ABS, ts->input->evbit);
	set_bit(BTN_TOUCH, ts->input->keybit);
	set_bit(INPUT_PROP_DIRECT, ts->input->propbit);

	ret = input_mt_init_slots(ts->input, ts->max_touch_num, 0);
	if (ret)
		return ret;

	nvt_set_input_params(ts);

	ret = input_register_device(ts->input);
	if (ret)
		return ret;

	if (!ts->pen_support)
		return 0;

	ts->pen_input = devm_input_allocate_device(&ts->spi->dev);
	if (!ts->pen_input)
		return -ENOMEM;

	ts->pen_input->name = NVT_PEN_NAME;
	ts->pen_input->phys = "nt36532-spi/input1";
	ts->pen_input->id.bustype = BUS_SPI;

	set_bit(EV_SYN, ts->pen_input->evbit);
	set_bit(EV_KEY, ts->pen_input->evbit);
	set_bit(EV_ABS, ts->pen_input->evbit);
	set_bit(BTN_TOUCH, ts->pen_input->keybit);
	set_bit(BTN_TOOL_PEN, ts->pen_input->keybit);
	set_bit(BTN_STYLUS, ts->pen_input->keybit);
	set_bit(BTN_STYLUS2, ts->pen_input->keybit);
	set_bit(INPUT_PROP_DIRECT, ts->pen_input->propbit);

	input_set_abs_params(ts->pen_input, ABS_X, 0, ts->abs_x_max - 1, 0, 0);
	input_set_abs_params(ts->pen_input, ABS_Y, 0, ts->abs_y_max - 1, 0, 0);
	/*
	 * libinput 要求 tablet 类设备（含笔）必须带 X/Y 分辨率，否则直接
	 * 丢弃："missing tablet capabilities: resolution"。单位是 units/mm，
	 * 这里输入设备输出的是像素，故用像素/毫米。
	 */
	input_abs_set_res(ts->pen_input, ABS_X,
			  ts->abs_x_max / NVT_PANEL_WIDTH_MM);
	input_abs_set_res(ts->pen_input, ABS_Y,
			  ts->abs_y_max / NVT_PANEL_HEIGHT_MM);
	input_set_abs_params(ts->pen_input, ABS_PRESSURE, 0,
			     NVT_PEN_PRESSURE_MAX, 0, 0);
	input_set_abs_params(ts->pen_input, ABS_DISTANCE, 0,
			     NVT_PEN_DISTANCE_MAX, 0, 0);
	input_set_abs_params(ts->pen_input, ABS_TILT_X, NVT_PEN_TILT_MIN,
			     NVT_PEN_TILT_MAX, 0, 0);
	input_set_abs_params(ts->pen_input, ABS_TILT_Y, NVT_PEN_TILT_MIN,
			     NVT_PEN_TILT_MAX, 0, 0);

	return input_register_device(ts->pen_input);
}

static int nvt_parse_dt(struct nvt_ts_data *ts)
{
	struct device *dev = &ts->spi->dev;
	struct device_node *np = dev->of_node;
	int ret;

	ts->irq_gpio = of_get_named_gpio(np, "novatek,irq-gpio", 0);
	if (!gpio_is_valid(ts->irq_gpio)) {
		dev_err(dev, "invalid novatek,irq-gpio\n");
		return -EINVAL;
	}

	ret = of_property_read_u32(np, "novatek,swrst-n8-addr",
				   &ts->swrst_n8_addr);
	if (ret) {
		dev_err(dev, "missing novatek,swrst-n8-addr\n");
		return ret;
	}

	ret = of_property_read_string(np, "firmware-name", &ts->fw_name);
	if (ret)
		dev_warn(dev, "no firmware-name, firmware download disabled\n");

	ts->pen_support = of_property_read_bool(np, "novatek,pen-support");
	ts->wgp_stylus = of_property_read_bool(np, "novatek,wgp-stylus");
	ts->pen_scale = nvt_pen_scale > 0 ? nvt_pen_scale : NVT_COORD_SCALE;
	/*
	 * yudi 的 DTBO 带了 novatek,stylus-resol-double，但厂商 .ko 只把它
	 * 打成日志、笔量程仍按 10 倍设置；这里同样以 10 倍为准，必要时用
	 * 模块参数 pen_scale 覆盖。
	 */
	if (of_property_read_bool(np, "novatek,stylus-resol-double"))
		dev_info(dev, "stylus-resol-double in DT (pen_scale kept at %u)\n",
			 ts->pen_scale);
	/* yudi 的触摸 Y 轴与面板方向相反，按标准输入属性处理 */
	ts->inverted_x = of_property_read_bool(np, "touchscreen-inverted-x");
	ts->inverted_y = of_property_read_bool(np, "touchscreen-inverted-y");

	dev_info(dev, "irq-gpio=%d swrst=0x%06x pen=%d pen_scale=%u\n",
		 ts->irq_gpio, ts->swrst_n8_addr, ts->pen_support,
		 ts->pen_scale);
	return 0;
}

static int nvt_spi_probe(struct spi_device *spi)
{
	struct nvt_ts_data *ts;
	int ret;

	ts = devm_kzalloc(&spi->dev, sizeof(*ts), GFP_KERNEL);
	if (!ts)
		return -ENOMEM;

	ts->spi = spi;
	ts->max_touch_num = NVT_MAX_FINGERS;
	ts->abs_x_max = NVT_DEFAULT_WIDTH;
	ts->abs_y_max = NVT_DEFAULT_HEIGHT;
	ts->pen_scale = NVT_COORD_SCALE;
	ts->mmap = &nvt_nt36532_cascade_map;
	spi_set_drvdata(spi, ts);

	/*
	 * txbuf 用于 SPI 写，固件下发时单帧可达 NVT_TRANSFER_LEN + 1 字节，
	 * 必须按厂商 NVT_SPI_XBUF_LEN（TRANSFER_LEN+1+DUMMY）分配，否则
	 * nvt_spi_raw_xfer() 里的 memcpy 会越界。
	 */
	ts->txbuf = devm_kzalloc(&spi->dev, NVT_TRANSFER_LEN + NVT_DUMMY_BYTES + 1,
				 GFP_KERNEL);
	ts->rxbuf = devm_kzalloc(&spi->dev, NVT_READ_LEN + NVT_DUMMY_BYTES,
				 GFP_KERNEL);
	ts->fwbuf = devm_kzalloc(&spi->dev, NVT_TRANSFER_LEN + 2, GFP_KERNEL);
	if (!ts->txbuf || !ts->rxbuf || !ts->fwbuf)
		return -ENOMEM;

	mutex_init(&ts->lock);
	mutex_init(&ts->buf_lock);
	INIT_WORK(&ts->fw_work, nvt_fw_work);

	spi->bits_per_word = 8;
	spi->mode = SPI_MODE_0;
	ret = spi_setup(spi);
	if (ret) {
		dev_err(&spi->dev, "spi_setup failed: %d\n", ret);
		return ret;
	}

	ret = nvt_parse_dt(ts);
	if (ret)
		return ret;

	ret = devm_gpio_request_one(&spi->dev, ts->irq_gpio, GPIOF_IN,
				    "nt36532-irq");
	if (ret) {
		dev_err(&spi->dev, "cannot request irq gpio: %d\n", ret);
		return ret;
	}

	ts->irq = gpio_to_irq(ts->irq_gpio);
	if (ts->irq < 0) {
		dev_err(&spi->dev, "cannot map irq gpio: %d\n", ts->irq);
		return ts->irq;
	}

	ret = nvt_input_init(ts);
	if (ret) {
		dev_err(&spi->dev, "input init failed: %d\n", ret);
		return ret;
	}

	ret = devm_request_threaded_irq(&spi->dev, ts->irq, NULL,
					nvt_irq_thread,
					IRQF_ONESHOT | IRQF_NO_AUTOEN |
					IRQF_TRIGGER_RISING,
					NVT_NAME, ts);
	if (ret) {
		dev_err(&spi->dev, "request_threaded_irq failed: %d\n", ret);
		return ret;
	}

	if (drm_is_panel_follower(&spi->dev)) {
		ts->panel_follower.funcs = &nvt_panel_follower_funcs;
		ret = drm_panel_add_follower(&spi->dev, &ts->panel_follower);
		if (ret) {
			dev_err(&spi->dev,
				"panel follower registration failed: %d\n", ret);
			return ret;
		}
		ts->follower_registered = true;
		dev_info(&spi->dev, "waiting for panel prepare to load firmware\n");
	} else {
		/* No panel phandle: initialise now, SD card style. */
		nvt_fw_work(&ts->fw_work);
		if (!ts->ready)
			dev_warn(&spi->dev, "touch controller not ready\n");
	}

	nvt_panel_ts = ts;

	return 0;
}

static void nvt_spi_remove(struct spi_device *spi)
{
	struct nvt_ts_data *ts = spi_get_drvdata(spi);

	ts->stopping = true;
	ts->ready = false;
	if (nvt_panel_ts == ts)
		nvt_panel_ts = NULL;
	nvt_irq_disable(ts);
	cancel_work_sync(&ts->fw_work);

	if (ts->follower_registered)
		drm_panel_remove_follower(&ts->panel_follower);
}

static const struct of_device_id nvt_of_match[] = {
	{ .compatible = "novatek,NVT-ts-spi" },
	{ }
};
MODULE_DEVICE_TABLE(of, nvt_of_match);

static const struct spi_device_id nvt_spi_id[] = {
	{ "NVT-ts-spi", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, nvt_spi_id);

static struct spi_driver nvt_spi_driver = {
	.driver = {
		.name = NVT_NAME,
		.of_match_table = nvt_of_match,
	},
	.probe = nvt_spi_probe,
	.remove = nvt_spi_remove,
	.id_table = nvt_spi_id,
};
module_spi_driver(nvt_spi_driver);

MODULE_DESCRIPTION("Novatek NT36532 SPI touchscreen driver");
MODULE_LICENSE("GPL");
