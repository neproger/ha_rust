# ESP32-C6 RCP (Ziggurat + OpenThread RCP)

Готового бинарника для ESP32-C6 у Ziggurat нет: в GitHub Releases пусто, CI собирает только
прошивки для EFR32MG24 (ZBT-2). Но и создавать проект с нуля не нужно — прошивка собирается
из штатного проекта `firmwares/esp32-c6` репозитория `zigpy/ziggurat` (коммит `86662bd`).

## Что здесь лежит

- `ziggurat/` — клон `zigpy/ziggurat` (`86662bd`, Apache-2.0), прошивка в `ziggurat/firmwares/esp32-c6/`.
  Папка добавлена в `.gitignore` — это сторонний исходник, а не код проекта.
- `build.ps1` — сборка под Windows (PowerShell): Rust-стек `ziggurat-ot` → staticlib для
  `riscv32imac-unknown-none-elf`, патченный компонент `openthread` из ESP-IDF, затем `idf.py build`.
  С флагом `-Port COMx` сразу прошивает плату.

## Статус

Прошито на COM3: ESP32-C6FH4 (rev v0.2), USB-Serial/JTAG, MAC `98:88:e0:71:b0:b8`.
Бинарник: 751 936 Б (`ziggurat_rcp.bin`).

## Требования (уже установлены на этой машине)

- ESP-IDF v6.1 в `C:\Users\ASUS\.espressif\esp-idf\v6.1` (переопределяется `IDF_PATH`).
- Rust ≥1.98 с таргетом `riscv32imac-unknown-none-elf` (скрипт доустановит при необходимости).

## Сборка и прошивка

```powershell
.\esp32\build.ps1                 # только собрать
.\esp32\build.ps1 -Port COM3      # собрать и прошить (USB Serial/JTAG)
```

Результат: `esp32/ziggurat/firmwares/esp32-c6/build/ziggurat_rcp.bin` (+ `bootloader`, `partition-table`).

Порт определяется как `COMx` в Диспетчере устройств. Нативная USB-подключение ESP32-C6
(`USB JTAG/serial debug unit`, VID `303A`) — это USB Serial/JTAG; прошивка по умолчанию
настроена именно на него (`CONFIG_OPENTHREAD_RCP_USB_SERIAL_JTAG=y`). Для подключения к
хосту (Pi/телефон) используется тот же COM/`/dev/ttyACM*` — Ziggurat откроет его как
последовательный порт Spinel (baudrate для USB-Serial-JTAG не важен).

Если плата подключена через USB-UART мост (второй USB-разъём DevKit), в
`esp32/ziggurat/firmwares/esp32-c6/sdkconfig.defaults` нужно заменить
`CONFIG_OPENTHREAD_RCP_USB_SERIAL_JTAG=y` на `CONFIG_OPENTHREAD_RCP_UART=y`
(9600–460800, по умолчанию 460800, flow control выключен) и удалить `sdkconfig` перед сборкой.

## Зачем именно эта прошивка

Прошивка Ziggurat — это OpenThread RCP + встроенный Rust-стек Ziggurat за vendor-Spinel
свойством `0x3D5A`. Она совместима с обоими режимами: Ziggurat на хосте (наш план для
`z2m-rs`) и Ziggurat на самом MCU. Дополнительно в ней пропатчен вывод Spinel в USB Serial/JTAG
(в стоковом ESP-IDF `ot_rcp` кадры могут молча теряться при мигании SOF-эвристики).

## Альтернатива без Rust (не обязательна)

Стоковый пример `examples/openthread/ot_rcp` из установленного ESP-IDF тоже подойдёт для
Ziggurat на хосте — он собирается одним `idf.py set-target esp32c6 && idf.py build` без Rust
и патчей. Надёжен только через UART-мост (не USB-Serial-JTAG).
