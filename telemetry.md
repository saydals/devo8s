# Telemetry (devo8s)

## Monitor page (telemtest) - kept items

### CRSF / ELRS
- RX RSSI1
- RX RSSI2
- RX Quality (LQI)
- TX RSSI
- TX Power
- Batt Voltage
- RPM1 (first RPM from CRSF frame 0x0C, main rotor speed on Rotorflight)

### FrSky
- RSSI (uplink)
- LRSSI (downlink)
- LQI
- Volt1 / Volt2 / Volt3

### DSM
- RSSI (dBm)
- Volt1 / Volt2

### Devo
- Volt1 / Volt2 / Volt3

### Flysky AFHDS 2A
- FrSky RSSI (single uplink link quality)

## Removed from monitor (enum still present)
Pitch, Roll, Current, Capacity, Remaining, Flight Mode, Yaw, RF Mode,
VSpd, GPS (Lat/Long/Alt/Speed/Time/Sats), SNR, Antenna,
Temp, Altitude, VTX, etc.

## Alarm config (telemconfig)
- Threshold fixed to 1 second.
- Selection is telemetry value only (no seconds setting).
- `@` separator removed from display.
