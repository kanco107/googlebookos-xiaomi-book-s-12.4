// SPDX-License-Identifier: GPL-2.0-only
/*
 * Virtual IIO ALS bridge for Xiaomi Book S 12.4 (a51).
 *
 * Exposes an IIO device named "spx-tcs3430" with the exact sysfs attributes
 * expected by GooglebookOS sensors.spx.so, fed by userspace a51-als-feeder
 * reading live lux from the Book S STK3A5X sensor on SLPI SSC ("ambient_light").
 */
#include <linux/iio/iio.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/sysfs.h>

struct a51_als_state {
	struct mutex lock;
	int raw_x;
	int raw_y;
	int raw_z;
	int raw_ir;
	int gain;
	char itime[32];
};

static struct platform_device *a51_als_pdev;

static ssize_t raw_x_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int v;

	mutex_lock(&st->lock);
	v = st->raw_x;
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%d\n", v);
}

static ssize_t raw_y_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int v;

	mutex_lock(&st->lock);
	v = st->raw_y;
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%d\n", v);
}

static ssize_t raw_z_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int v;

	mutex_lock(&st->lock);
	v = st->raw_z;
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%d\n", v);
}

static ssize_t raw_ir_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int v;

	mutex_lock(&st->lock);
	v = st->raw_ir;
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%d\n", v);
}

static ssize_t hardwaregain_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int v;

	mutex_lock(&st->lock);
	v = st->gain;
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%d\n", v);
}

static ssize_t integration_time_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	char tmp[32];

	mutex_lock(&st->lock);
	strscpy(tmp, st->itime, sizeof(tmp));
	mutex_unlock(&st->lock);
	return sysfs_emit(buf, "%s\n", tmp);
}

static ssize_t set_reading_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	ssize_t n;

	mutex_lock(&st->lock);
	n = sysfs_emit(buf, "%d %d %d %d %d %s\n",
		       st->raw_x, st->raw_y, st->raw_z, st->raw_ir,
		       st->gain, st->itime);
	mutex_unlock(&st->lock);
	return n;
}

static ssize_t set_reading_store(struct device *dev, struct device_attribute *attr,
				 const char *buf, size_t count)
{
	struct a51_als_state *st = iio_priv(dev_to_iio_dev(dev));
	int x, y, z, ir, gain;
	char itime[32];

	if (sscanf(buf, "%d %d %d %d %d %31s", &x, &y, &z, &ir, &gain, itime) != 6)
		return -EINVAL;
	if (x < 0 || y < 0 || z < 0 || ir < 0 || gain <= 0)
		return -EINVAL;

	mutex_lock(&st->lock);
	st->raw_x = x;
	st->raw_y = y;
	st->raw_z = z;
	st->raw_ir = ir;
	st->gain = gain;
	strscpy(st->itime, itime, sizeof(st->itime));
	mutex_unlock(&st->lock);
	return count;
}

static DEVICE_ATTR(in_intensity3_x_raw, 0444, raw_x_show, NULL);
static DEVICE_ATTR(in_intensity1_y_raw, 0444, raw_y_show, NULL);
static DEVICE_ATTR(in_intensity0_z_raw, 0444, raw_z_show, NULL);
static DEVICE_ATTR(in_intensity2_ir_raw, 0444, raw_ir_show, NULL);
static DEVICE_ATTR_RO(hardwaregain);
static DEVICE_ATTR_RO(integration_time);
static DEVICE_ATTR_RW(set_reading);

static struct attribute *a51_als_attrs[] = {
	&dev_attr_in_intensity3_x_raw.attr,
	&dev_attr_in_intensity1_y_raw.attr,
	&dev_attr_in_intensity0_z_raw.attr,
	&dev_attr_in_intensity2_ir_raw.attr,
	&dev_attr_hardwaregain.attr,
	&dev_attr_integration_time.attr,
	&dev_attr_set_reading.attr,
	NULL,
};

static const struct attribute_group a51_als_attr_group = {
	.attrs = a51_als_attrs,
};

static const struct iio_info a51_als_iio_info = {
	.attrs = &a51_als_attr_group,
};

static int a51_als_probe(struct platform_device *pdev)
{
	struct iio_dev *indio_dev;
	struct a51_als_state *st;

	indio_dev = devm_iio_device_alloc(&pdev->dev, sizeof(*st));
	if (!indio_dev)
		return -ENOMEM;

	st = iio_priv(indio_dev);
	mutex_init(&st->lock);
	/* Sensible indoor default (~150 lux) until a51-als-feeder pushes live SLPI lux */
	st->raw_x = 120;
	st->raw_y = 120;
	st->raw_z = 120;
	st->raw_ir = 12;
	st->gain = 64;
	strscpy(st->itime, "0.71168", sizeof(st->itime));

	indio_dev->name = "spx-tcs3430";
	indio_dev->info = &a51_als_iio_info;
	indio_dev->modes = INDIO_DIRECT_MODE;
	indio_dev->num_channels = 0;

	return devm_iio_device_register(&pdev->dev, indio_dev);
}

static struct platform_driver a51_als_driver = {
	.probe = a51_als_probe,
	.driver = {
		.name = "a51-als-bridge",
	},
};

static int __init a51_als_init(void)
{
	int ret;

	ret = platform_driver_register(&a51_als_driver);
	if (ret)
		return ret;

	a51_als_pdev = platform_device_register_simple("a51-als-bridge", -1, NULL, 0);
	if (IS_ERR(a51_als_pdev)) {
		ret = PTR_ERR(a51_als_pdev);
		a51_als_pdev = NULL;
		platform_driver_unregister(&a51_als_driver);
		return ret;
	}
	return 0;
}

static void __exit a51_als_exit(void)
{
	platform_device_unregister(a51_als_pdev);
	platform_driver_unregister(&a51_als_driver);
}

module_init(a51_als_init);
module_exit(a51_als_exit);

MODULE_AUTHOR("Xiaomi Book S 12.4 GooglebookOS Port Contributors");
MODULE_DESCRIPTION("Virtual IIO spx-tcs3430 bridge fed by Book S SLPI STK3A5X ALS");
MODULE_LICENSE("GPL");
