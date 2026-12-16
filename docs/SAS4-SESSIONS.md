# ISP Card subscriber session history

Open a subscriber from **ISP Card → Users** or **Online users**, then expand **User information → Sessions**. This section shows **History** only, fetched ten records at a time from SAS4, newest first, with Previous/Next and manual refresh. History can include a session that is still active according to RADIUS.

Accounting fields include start/end time, reported duration, client IP/MAC, downloaded/uploaded bytes, NAS, NAS port, profile, service, RADIUS session ID and termination cause. Missing readings remain unavailable; measured zero traffic remains zero. Start/end timestamps are displayed as supplied by SAS4 in its server time zone.

History also displays **Signal**, **SSID**, and **Ethernet speed**. These are the last saved device readings for that particular session, with a collection timestamp. The background customer collector saves readings from the existing configured device probes; it never probes a historical IP or substitutes today's device reading for an unrelated old session. Old sessions without captured readings show **Unavailable**. This begins capturing readings after installation; it cannot reconstruct earlier device conditions.

Saved readings are scoped to the local account and its saved SAS4 connection, and matched by accounting ID, username, session start, IP and MAC. Only fresh measured fields are stored; retained stale fields are excluded. The table keeps the most recent captured sample per session, not every sample. Schema revision `c43f758fb034` adds `sas4_session_telemetry`. Local development creates the table on restart.

The UI uses `GET /api/integrations/sas4/users/{id}/sessions?view=history&page=1&count=10`. The read-only API still supports `view=current` for existing clients. Every history request uses the requesting account's encrypted SAS4 credentials, checks SAS4 `prm_users_sessions_index` or system-administrator permission, and verifies access to the specific subscriber before attaching saved device readings. History uses the vendor's `POST index/UserSessions/{id}` read operation. Credentials, raw user records and NAS secrets are never included in session responses. No disconnect, accounting deletion or user modification is performed.

Automated coverage checks authorization, account and connection isolation, exact session matching, persisted device readings, collector integration, missing/stale readings, pagination, measured zero traffic, mobile layout, navigation, and requests completing after leaving the page.
