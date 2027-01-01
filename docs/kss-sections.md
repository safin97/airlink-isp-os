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
