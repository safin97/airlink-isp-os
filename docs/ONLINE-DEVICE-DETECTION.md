# ISP card online device types

The **ISP card → Online users → Device type** column recognizes MikroTik, Ubiquiti (including M5/AC), Mimosa, Tenda, TP-Link, Ruijie / Reyee and Hikvision.

With automatic device readings enabled in **My account → Customer device access**, the background collector checks only device IP addresses supplied by the signed-in account's AirLink online sessions. Results remain isolated by account, AirLink connection, customer and session. Disabling automatic device readings stops both identity and telemetry probes.

- Configured read-only SNMP communities are tried using v2c and v1. The device's sysObjectID and sysDescr identify its manufacturer. Standard interface tables can provide Ethernet readings.
- If SNMP is unavailable or identifies only a generic device, AirLink checks public HTTPS/HTTP login-page branding. This requires no device password. The HTTP and TLS verification preferences still apply. The check has a six-second budget, sends no login credentials and does not follow redirects to other hosts, ports or protocols.
- Tenda, TP-Link, Ruijie / Reyee and Hikvision have brand recognition and standard SNMP support. Their proprietary web-login, configuration, SSID and radio-signal APIs are not implemented. Identifying their public branding does not trigger password attempts through the MikroTik/Ubiquiti adapters.
- When only the brand is available, the Device type column shows it, while missing speed/signal/SSID readings remain unavailable. A generic router title or an ambiguous model such as “AC1200” remains **Unknown / Generic**. A manufacturer name does not establish whether the hardware is a router, switch or camera.
- Devices that do not expose branding, have no accessible management service, or fail the configured TLS checks can remain unknown. When a device does not identify itself, AirLink uses the maker of the MAC address in its AirLink session, from the public IEEE list. This names the brand, not the model, and can be wrong if a router copies another device's MAC address. A device's own answer always wins, and the MAC address is never used to decide where a password is sent. No new ports or remote-management settings are enabled on customer devices.

## Logging in to Ubiquiti devices

airOS devices ship with a self-signed HTTPS certificate. When someone presses **Connect** for an online user, AirLink first checks the certificate normally. If it is rejected, AirLink records the certificate it was shown, confirms that the page is the airOS login page, and only then sends the username and password. The certificate must stay the same for that whole login. It is not remembered afterwards, so this cannot prove the identity of a device that was already being impersonated.

MikroTik, unrecognized devices and all automatic background checks still require a valid certificate. A saved login whose connection type is a RouterOS API is only used for MikroTik; save Ubiquiti passwords as a separate login using the web connection type.

## Ping from the customer device

After a device login, **Device overview → Ping from device** sends four pings from that device to an IP address or DNS name. It uses the login that is already connected and changes nothing, so View access to ISP Card and Online user device login is enough. Only one ping runs on a device at a time, and each one is written to the audit log.

- MikroTik runs it through the connected RouterOS API or REST. The device user needs the RouterOS `test` policy.
- Ubiquiti runs it over SSH on port 22 with the same username and password, so the device's SSH server must be on. The SSH key is trusted the first time and must then stay the same while the window is open.

The local preview must be running the current backend and rebuilt frontend to display these changes. No publication or software-version change is needed to refresh the local preview.

Enterprise identifiers are verified against the [IANA Private Enterprise Numbers registry](https://www.iana.org/assignments/enterprise-numbers/): Tenda 59646; TP-Link 11863 and 65855; Ruijie 4881; Hikvision 39165. See also [TP-Link SNMP documentation](https://www.tp-link.com/us/configuration-guides/configuring_snmp_rmon/).
