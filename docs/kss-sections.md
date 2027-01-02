# KSS sections, apps and items

The KSS home page opens the current categories as sections: AirLink Company,
Transport, Restaurant, Market and the other existing categories. Opening a
section shows its apps. Opening an app shows its existing items or service.
The Back control returns one level at a time.

From the KSS sections home page, open **Manage KSS** (`/KSS/manage`). This
management area is alongside the service sections, outside Transport. It reuses
the existing KSS office sign-in. Owners manage all sections, apps, accounts and
advertisements; managers see their permitted apps and item tools. The customer
launcher does not show this staff entry. Returning to the sections home reloads
the catalogue so saved changes appear immediately.

Transport remains one section beside Restaurant, Market and the other sections.
Its existing `/KSS/office` app contains transport operations, without the global
Sections & Apps or AirLink advertisement pages. The separate owner admin panel
at `/KSS/admin` remains available with its existing overview and controls.

In **Manage KSS**, the owner opens **Sections & Apps**:

1. Use **Add section** to create a category.
2. Use **Add app** on a section to add a restaurant, shop or other business.
3. Use **Items** on an app to manage its products and services.

In **Owner Dashboard → Home layout → Show on Home**, the owner chooses which
sections and apps appear on Home, then selects **Save**. Search the list or use
the buttons to show/hide the listed entries together. Turning on an app adds a
direct Home shortcut; turning off a section removes its Home tile. These choices
are independent: a selected app can appear directly even when its section is
not on Home. Apps and sections remain available through the Apps tab.

Home visibility also applies to popular shortcuts, the AirLink Home card and
promotions targeting a hidden app. Existing sections stay visible until the
owner changes their switches. All customers follow the owner's shortcut ordering
and visibility. The customer **Customize home** button is removed; customer
preference requests cannot edit Home shortcuts. Legacy shortcut preferences are
preserved but no longer affect Home. Language, appearance, favorites and balance
privacy remain customer settings. Globally
hidden or disabled catalog entries cannot be enabled from this screen. Managers
cannot save Home settings. Customer devices refresh the saved configuration
within 60 seconds, or immediately when Home is refreshed; offline devices use
their last saved configuration. Saving Home settings preserves catalog entries,
items, manager assignments, orders, accounts and customer preferences.

In **Owner Dashboard → Home layout → Add shortcut / Edit shortcut**, choose
**Upload logo** to attach a PNG, JPG or WebP image up to 8 MB. Transparent logos
are supported. **Replace logo** changes the picture and **Remove logo** restores
the linked app/section logo or the standard shortcut icon. Save the shortcut,
then select **Save** on Home layout to publish it. The logo appears in Services,
Popular Services and the owner's shortcut list. Only owners may upload shortcut
artwork or publish the Home configuration. Uploaded images use the existing
image storage and optimization service; replacing or removing one does not
delete assets that other entries might share.


The **Add/Edit section** and **Add/Edit app** pages show a **Logo** control at
the top. Upload a PNG, JPG or WebP image up to 8 MB, preview it, then save.
Transparent and wide logos keep their proportions on Home services, section
and app cards, search results and management cards. **Replace logo** changes
only the logo; **Remove logo** restores the default icon without removing the
cover image. Uploads preserve transparency and are resized to at most 1600 px.
Owners manage section logos. App managers can upload a logo while creating an
app and replace or remove logos on their assigned apps.

In **Orders**, the assigned app or item manager can choose a preparation time
when accepting an order (15, 30, 45 or 60 minutes, or a custom whole number from
1 to 1440). Accepted orders also have **Set/Change preparation time**. Times
start when saved and survive reloads. The customer and manager see a countdown
in the order and order list, synchronized to the server clock. Orders refresh
every 5 seconds while open; lists refresh every 15 seconds. The countdown is
an estimate: reaching zero shows that the estimate has passed. The manager
still selects **Done** to confirm completion. Courier delivery estimates remain
separate. Unrelated managers and customers cannot change preparation times.

Editing an app also lets the owner move it to another section. Sections and apps
retain translation, ordering and visibility controls. Apps retain manager controls.
Managers continue to manage only their assigned apps or items; section management
is restricted to the owner. AirLink and Transport keep their built-in pages.

Every app type can have one or more managers, including AirLink Company,
Transport, flight apps, website links and apps marked Coming soon. Choose managers
in the app editor, or use **Managers → Choose apps**. Section containers are not
assigned to managers.

Managers see their assignments under **Manage KSS → My apps**. **Edit app** lets them change
the name, description, icon, colour and website link. Item apps also let their
managers edit business details, phone/WhatsApp numbers, address, map location,
offer text and the offer's last day. Item apps retain their
item, order and message controls. App type, section placement, visibility and
manager assignments remain owner controls. Service-specific permissions for
Transport, AirLink and flight operations continue to use their existing controls.
Removing an assignment blocks the next edit request, including an already-open
editor. Conflicting saves preserve the draft and ask the manager to reload.

Managers can also use **My apps → Add app**, even before they have an assignment.
They choose an existing visible section, enter the app's details, and select
items, a website link, flight tickets or Coming soon. Saving publishes the app
and assigns it to its creator in one transaction. The manager can then use
**Edit app** and, for item apps, **Manage items**. Other managers' assignments remain
unchanged. An owner must create a section before a manager can add apps to it.

For item apps, manager cards show **Add item** and **Manage items**. App managers
can add items and edit existing items. Managers assigned individual items can
also add new items, which are assigned to that manager automatically; they still
see and edit only their assigned items. They cannot change other managers'
assignments or the app's contact settings. Item saves update one item at a
time, and failed saves keep the editor and its draft open.

Items now have only **Photos** and **Price in IQD** in their editor. Set the
business name, description, contact details, location and offers in **Edit app**.
Customers see this shared information once above the photo-and-price catalogue.
Visibility, ordering and deletion remain actions in the item list. Assign new
managers to the app; existing individual-item permissions remain enforced.

For older catalogues, visible item names/text and differing contact information
are collected into the app's editable **App details**. A shared address/location
becomes the app's address/location; app contact numbers take precedence. This is
a read-only compatibility view until the app is saved. Hidden item details are
not published. Original item records and order snapshots remain intact.
Photo-only edits preserve existing timed prices; changing an item's price
replaces its old discount. Orders retain photos, prices and a stable app-based
reference for items without names.

Existing app IDs, items, orders and manager assignments remain unchanged. Legacy
category lists are presented as sections without writing to the database. The
owner's next catalog save persists the new layout. Existing category apps remain
available inside their sections, including any items already stored on them.

Customer section links use `/KSS/customer?section=SECTION_ID`; owner links use
`/KSS?section=SECTION_ID`. Existing `?app=APP_ID` and built-in service links still
work. Browser Back and Forward follow the section and app navigation.


### Manager workspace and per-shop layout

Managers signing in at `/KSS/manage` open their assigned shop workspace. They can
switch shops, view shop details, edit their assigned apps and items, and open an
order inbox with new, preparation, message and all-order filters. The inbox
refreshes every 15 seconds and shows the latest 200 accessible orders; opening an
order uses the existing accept/refuse, preparation timer, chat and completion
workflow. All assigned orders remains available for historical orders. Existing
flight, service and cash-withdrawal tools retain their original permissions.

The owner can use **Owner Dashboard → Manager panels** to select a shop, add or
remove dashboard tools, move them up, choose an accent and edit the panel title
and welcome message in English, Badini, Sorani and Arabic. Only tools applicable
to the app mode and manager scope appear. Changes reach open manager workspaces
within 30 seconds or on refresh. These are presentation controls, not permission
grants; use the existing manager assignments and account permissions for access.

Each app's layout is stored independently in `kss_manager_panel:<app_id>`, using
owner-only `GET/PUT /api/zos/kss/apps/{app_id}/panel`, validation, optimistic
version checks and audit records. `/apps/mine` includes only the layouts for
accessible apps; customer catalog responses do not include internal panel text.
No database migration is required. The orders management endpoint accepts an
optional `app_id`, enforcing existing order visibility before its result limit.


### Manager activation with SMS or WhatsApp

In **Owner Dashboard → Managers & permissions**, new manager forms include a
phone number and **Require phone activation**. This is on by default when at
least one channel is enabled in the existing SMS & WhatsApp signup settings.
The owner can opt out for an account; older API clients that omit the new fields
keep their previous account-creation behaviour. Existing accounts are not forced
to verify by the migration.

The manager signs in using the username and temporary password, chooses an
available channel, consents to the verification message, and enters the code.
The number is set by the owner and cannot be changed on the activation screen.
The manager still changes their temporary password before entering the panel.
The owner can add or change a number using **Update phone** on the account row;
changing a required number revokes sessions and requires fresh verification.

Verification uses the existing encrypted Twilio Verify configuration. Manager
and customer sends share the 60-second cooldown, five sends per phone per day,
and the owner's total daily limit. Manager challenges expire after 10 minutes,
allow at most five code checks, and are bound to the staff account, signed-in
session, phone, channel and configuration version. Successful activation rotates
the session and is audited. Stopped accounts cannot self-reactivate. The usual
manager permissions and app assignments still apply after verification.

Endpoints: authenticated `/api/zos/manager/phone/status`, `/start`, `/confirm`,
and owner-only `PUT /api/zos/staff/{staff_id}/phone`. Staff responses include
verification status; no OTP or provider credentials are returned. Deployments
must apply Alembic revision `d3f5a7b9c1e4`. The local preview applies the migration
with a SQLite backup on restart. Automated tests use mocked Twilio responses;
real handset delivery is verified by the manager when requesting their code.
