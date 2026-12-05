# ISP Card user export and SAS4 recovery

Open **ISP Card → Users List → Export all users to Excel**. Export includes every
user visible to the signed-in account's own SAS4 connection, across all pages,
including expired/offline accounts. Search filters do not limit the export.
SAS4 manager/site restrictions still apply: this is not access to other managers'
users unless SAS4 returns them. Point-of-sale connections may return an empty list
without a search; an export cannot include users the source does not return.

The default export is a report without passwords. Select **Include passwords for
SAS4 recovery** to create a subscriber recovery file. AirLink does not require
SAS4's **Users - Export to Excel** permission and does not call SAS4's permission-list
endpoint. It uses the connection's ordinary user-list and detail reads. Recovery
includes passwords only when SAS4 returns actual values; there is no separate
AirLink check for SAS4 password-view permission. SAS4 still enforces access to its
data. Hidden/missing passwords, invalid import expiry dates,
missing profile names, inconsistent pagination or renamed users fail the job;
AirLink never offers a partial file as a complete export. AirLink makes no user
changes or password resets while exporting.

The Excel workbook contains:

- **Users**, first sheet: import-compatible username, password, profile name,
  manager username, expiry, contact and address fields, contract/national IDs and
  static IP. All cells are literal text to preserve leading zeros and prevent
  user values being treated as formulas. Dates retain SAS4 server time.
- **Recovery guide**: scope, export time, password inclusion and recovery steps.
- **Account status**: enabled/status/last-online reference. These fields are not
  automatically restored by SAS4's user spreadsheet importer.

## Recover through SAS4

1. Make matching service profile names and manager usernames available on the
   destination SAS4 server.
2. Open **Tools → Import Data**, upload the workbook, then select **Users**.
3. Map columns by their headers and select **Ignore Header**. SAS4 reads the first
   sheet. Import requires **Tools - Import Data** and **Users - Create**.
4. Review validation. Use **Update Existing Records** only when deliberately
   replacing matching accounts and the SAS4 version provides that option.
5. Reapply disabled state, MAC locks, site assignments and other access rules
   before allowing subscriber access. Blank expiry creates an expired user.

Do not import a report with blank passwords. The workbook is not a full RADIUS
backup: it does not restore billing, financial balances, remaining quotas, session
history, custom RADIUS attributes, managers or profile definitions. Use SAS4's
system backup/restore for full recovery. Store password-containing files privately.

## Implementation and limits

Exports run in two background threads, with at most four temporary jobs and one
active job per AirLink user. Cancel stops collection at the next checkpoint. No
credentials or workbook contents are written to audit logs or the AirLink database;
files remain in API process memory and expire 15 minutes after completion. An API
restart discards them. This follows the appliance's single API worker deployment.
Large exports are bounded at 100,000 users, 32 MiB of field data and 30 minutes;
exceeding a bound produces an error, never a truncated file. User IDs/usernames are
checked again at the end, but individual settings can change during collection;
this is not a transactional database snapshot.

Jobs are bound to the AirLink user and saved SAS4 credentials. Read/download require
current ISP Card access and unchanged connection credentials. A completed file
downloads directly from AirLink without another SAS4 request or permission check.
Creating/cancelling an export requires ISP Card read access, since no SAS4 records
are changed. The browser polls progress and downloads `.xlsx` only when complete.

Vendor references: [Import Data](https://help.snono-systems.com/books/sas-radius/page/import-data),
[Users List](https://help.snono-systems.com/books/sas-radius/page/users-list),
[User Details](https://help.snono-systems.com/books/sas-radius/page/user-details-page).
The public SAS4 client served by airlinkcom.online uses `GET user/{id}` for profile
fields and `GET user/overview/{id}` for the displayed subscriber password; neither
route modifies a user. Recovery import itself is performed in SAS4 by the operator.
