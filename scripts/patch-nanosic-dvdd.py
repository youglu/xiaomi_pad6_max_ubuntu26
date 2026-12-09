#!/usr/bin/env python3
"""Add optional dvdd-supply support to hid-nanosic (yudi uses two rails)."""
import sys

SRC = "/opt/src/linux-sm8450-liuqin"
drv = SRC + "/drivers/hid/hid-nanosic.c"
yaml = SRC + "/Documentation/devicetree/bindings/input/nanosic,wn8030.yaml"

s = open(drv).read()
if "struct regulator *dvdd;" in s:
    print("driver already patched")
else:
    s = s.replace("""	struct regulator *vdd;
	struct gpio_desc *reset_gpio;""",
"""	struct regulator *vdd;
	struct regulator *dvdd;
	struct gpio_desc *reset_gpio;""", 1)
    s = s.replace("""	gpiod_set_value_cansleep(nano->reset_gpio, 1);
	regulator_disable(nano->vdd);""",
"""	gpiod_set_value_cansleep(nano->reset_gpio, 1);
	regulator_disable(nano->dvdd);
	regulator_disable(nano->vdd);""", 1)
    s = s.replace("""	ret = regulator_enable(nano->vdd);
	if (ret)
		return ret;
""",
"""	ret = regulator_enable(nano->vdd);
	if (ret)
		return ret;

	ret = regulator_enable(nano->dvdd);
	if (ret) {
		regulator_disable(nano->vdd);
		return ret;
	}
""", 1)
    s = s.replace("""	nano->vdd = devm_regulator_get(dev, "vdd");
	if (IS_ERR(nano->vdd))
		return dev_err_probe(dev, PTR_ERR(nano->vdd),
				     "failed to get vdd supply\\n");
""",
"""	nano->vdd = devm_regulator_get(dev, "vdd");
	if (IS_ERR(nano->vdd))
		return dev_err_probe(dev, PTR_ERR(nano->vdd),
				     "failed to get vdd supply\\n");

	nano->dvdd = devm_regulator_get_optional(dev, "dvdd");
	if (IS_ERR(nano->dvdd)) {
		if (PTR_ERR(nano->dvdd) != -ENODEV)
			return dev_err_probe(dev, PTR_ERR(nano->dvdd),
					     "failed to get dvdd supply\\n");
		nano->dvdd = NULL;
	}
""", 1)
    if "nano->dvdd = NULL" not in s:
        print("ERROR: probe anchor not found", file=sys.stderr)
        sys.exit(1)
    open(drv, "w").write(s)
    print("driver patched")

y = open(yaml).read()
if "dvdd-supply" in y:
    print("yaml already patched")
else:
    y = y.replace("""  vdd-supply:
    description: Supply feeding the connector's pogo pins.
""",
"""  vdd-supply:
    description: Supply feeding the connector's pogo pins.

  dvdd-supply:
    description: Optional digital-core supply (second rail on some boards).
""", 1)
    open(yaml, "w").write(y)
    print("yaml patched")
