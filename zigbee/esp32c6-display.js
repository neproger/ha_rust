"use strict";

// ESP32-C6-LCD-1.47 custom firmware (ESPRESSIF ESP32C6-DISPLAY):
// endpoint 2 = color dimmable light (on-board WS2812),
// endpoint 3 = temperature measurement (on-chip die temperature),
// endpoint 1 = On/Off switch client (button -> coordinator toggle).
// The default endpoint is 2 so root light properties address the RGB LED.

const fz = require("zigbee-herdsman-converters/converters/fromZigbee");
const tz = require("zigbee-herdsman-converters/converters/toZigbee");
const exposes = require("zigbee-herdsman-converters/lib/exposes");

const e = exposes.presets;

const definition = {
    zigbeeModel: ["ESP32C6-DISPLAY"],
    model: "ESP32C6-DISPLAY",
    vendor: "ESPRESSIF",
    description: "ESP32-C6 LCD display router with RGB light and temperature sensor",
    fromZigbee: [
        fz.on_off, fz.brightness, fz.color_colortemp, fz.temperature,
        fz.command_on, fz.command_off, fz.command_toggle,
    ],
    toZigbee: [tz.light_onoff_brightness, tz.light_color_colortemp, tz.ignore_transition],
    exposes: [
        e.light().withBrightness().withColor(["hs", "xy"]).withColorTemp([100, 500]),
        e.temperature(),
        e.action(["on", "off", "toggle"]),
    ],
    endpoint: () => ({ default: 2, temp: 3 }),
    configure: async (device, coordinatorEndpoint) => {
        const light = device.getEndpoint(2);
        const temp = device.getEndpoint(3);
        await light.bind("genOnOff", coordinatorEndpoint);
        await light.bind("genLevelCtrl", coordinatorEndpoint);
        await light.bind("lightingColorCtrl", coordinatorEndpoint);
        await temp.bind("msTemperatureMeasurement", coordinatorEndpoint);
    },
};

module.exports = { definitions: [definition] };
