"use strict";

// ESP32-C6-LCD-1.47 custom firmware (ESPRESSIF ESP32C6-DISPLAY):
// endpoint 2 = standard ZCL Color Dimmable Light (on-board WS2812),
// endpoint 3 = temperature measurement (on-chip die temperature),
// endpoint 1 = On/Off switch client (button -> coordinator commands:
// Toggle = single click, On = double click, like SONOFF/eWeLink buttons).
// The default endpoint is 2 so root light properties address the RGB LED.

const fz = require("zigbee-herdsman-converters/converters/fromZigbee");
const tz = require("zigbee-herdsman-converters/converters/toZigbee");
const exposes = require("zigbee-herdsman-converters/lib/exposes");

const e = exposes.presets;

const buttonAction = {
    cluster: "genOnOff",
    type: ["commandOn", "commandOff", "commandToggle"],
    convert: (model, msg) => {
        const lookup = { commandToggle: "single", commandOn: "double", commandOff: "long" };
        return { action: lookup[msg.type] };
    },
};

const definition = {
    zigbeeModel: ["ESP32C6-DISPLAY"],
    model: "ESP32C6-DISPLAY",
    vendor: "ESPRESSIF",
    description: "ESP32-C6 LCD display router with RGB light and temperature sensor",
    meta: { supportsHueAndSaturation: true },
    fromZigbee: [
        fz.on_off, fz.brightness, fz.color_colortemp, fz.temperature,
        buttonAction,
    ],
    toZigbee: [tz.light_onoff_brightness, tz.light_color_colortemp, tz.ignore_transition],
    exposes: [
        e.light().withBrightness().withColor(["hs", "xy"]).withColorTemp([100, 500]),
        e.temperature(),
        e.action(["single", "double"]),
    ],
    endpoint: () => ({ default: 2, temperature: 3 }),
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
