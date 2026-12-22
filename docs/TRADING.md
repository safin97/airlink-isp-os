# Trading (XAUUSD with MT5)

Trading is an owner-only page in the left menu. It connects one MetaTrader 5
account and runs an automatic gold (XAUUSD) bot. Managers and access roles can
never see or use it.

> Trading gold can lose money quickly. Test on a demo account first.

## How it connects

MetaTrader 5 only offers its trading connection on Windows, with the MT5
program open. AirLink runs on Debian, so a small helper runs on Windows:

```
AirLink server  --HTTPS (pinned certificate + bridge key)-->  Windows PC: MT5 bridge  -->  MetaTrader 5  -->  your broker
```

The bridge is `trading-bridge/airlink_mt5_bridge.py`. It only allows gold
symbols, refuses any order without a stop-loss and take-profit, and can close
only trades the AirLink bot opened.

## Set up the Windows bridge

1. On the Windows PC or VPS, install MetaTrader 5, log in to your broker once,
   and turn on **Tools > Options > Expert Advisors > Allow algorithmic trading**.
2. Install Python 3 from python.org, then in Command Prompt:
   `py -m pip install MetaTrader5 cryptography`
3. Copy `airlink_mt5_bridge.py` to the PC and run:
   `py airlink_mt5_bridge.py`
4. It prints three values: **Bridge address**, **Bridge key** and
   **Certificate fingerprint**. Keep that window open, and keep MT5 open.
5. Allow TCP port 8765 in Windows Firewall for your AirLink server only. If the
   Windows PC is not on the same network, use the AirLink VPN. Never open the
   port to the whole internet.

The bridge key, certificate and private key are stored in
`%LOCALAPPDATA%\AirLinkMT5Bridge`. Delete that folder to make new ones; then
save the new values in AirLink.

## Connect in AirLink

Open **Trading**, fill in **MT5 connection** (bridge address, key, fingerprint,
MT5 login number, MT5 password, MT5 server) and press **Save and connect**.
AirLink logs in through the bridge before saving. The bridge key and MT5
password are stored encrypted and never shown again.

## The bot

* **Rule:** moving-average cross on closed candles. Buy when the fast average
  crosses above the slow one; sell when it crosses below. An opposite signal
  first closes the bot's trades in the other direction. One action per candle.
  After **Start bot** it waits for the next new cross.
* **Stop-loss and take-profit:** every trade is opened with both, set in MT5,
  so they work even if AirLink or the Windows PC goes offline. Distances are in
  USD of gold price (5 = 5 dollars from the entry price).
* **Maximum lot and open trades:** the lot can never be larger than the
  maximum, and no new trade opens when the maximum number of bot trades is open.
* **Daily loss limit:** when today's closed bot results plus open bot profit
  reach the limit, the bot opens no new trades until the next day (server time).
* **Demo first:** the bot trades only demo accounts. To use a real-money
  account, switch on **Allow real money** and confirm with your owner password.
  Connecting a different MT5 account turns the bot and real money off again.

**Stop bot** stops new trades; open trades keep their stop-loss and take-profit.
**Close all bot trades** closes the bot's open trades at market price. Your own
manual trades are never touched (the bot marks its trades with magic number
240917).

The bot runs on the AirLink server every 10 seconds. In the local Mac preview
it runs only when automations are on.
