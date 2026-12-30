# PawMiaw Negocios (PawMiaw Business) — porting table

Native iOS (SwiftUI) app for PawMiaw's business users: the web's business
workspace (`/provider` in `~/code/pawmiaw-web`) ported screen by screen,
against the same backend (`~/code/paw-miaw-backend`, everything under `/api`).

**Web baseline:** `pawmiaw-web@33c5df56` (2026-11-04, online booking v1).
**Backend baseline:** `paw-miaw-backend@7b00a17`.

Status: ⬜ not started · 🟡 partial (works, more of the web to port; see the note) · ✅ ported

---

## How to port (read before touching a file)

### Where things are
| Folder | What |
|---|---|
| `PawMiawNegocios/Core` | `API` (Bearer-signed requests, `APIError`, `Page<T>`, `JSONValue`), `SessionStore`, `L()/LF()/LP()`, `Money`, `DateText`, `NameText` |
| `PawMiawNegocios/Workspace` | `Workspace` (the business, the place, permissions, `moneyLevel`, `offers(...)`, `locationId`, `timeZone`, `currency`), `Permission`, `MoneyLevel`, `WorkspaceRole`, `BusinessCategory` |
| `PawMiawNegocios/Design` | `Theme`, `ProviderState` (the six status colours) and `Hue`, `PMButton`/`.pm(...)`, `Card`, `PageScroll`, `PageSection`, `ListRow`, `FactRow`, `StatusChip`, `HueChip`, `CountBadge`, `FilterChip`/`FilterBar`, `ToneChip`, `Segmented`, `ToneTabs`, `Chip`, `TagChip`, `Tick`, `LoadingState`, `EmptyState`, `ErrorState`, `NoAccessState`, `NoticeCard`, `ListCard` + the list pieces, `Avatar`, `PetAvatar`, `RequireLocation`, `SearchField`, `Pager` + `PagedContent` + `PagerFooter`, `Loader` + `LoadedContent`, `Toast`, `FormState` + `FormScroll` + `FormField` + `PMTextField` + `MoneyField` + `ToggleRow` + `ChoiceCards` + `MenuField`, `ProviderModal` + `ModalSteps` + `ModalAction` + `ModalSection`, `ConfirmSheet` (the full list with signatures: `design/IOS-DESIGN-KIT.md`) |
| `PawMiawNegocios/App` | the app, the frame (`AppShell`), what a folding phone asks of it (`Foldable`), `ProviderSection` (the sidebar's rules), `ProviderRoute` + `RouteView`, `Badges` |
| `PawMiawNegocios/Auth` | sign-in, password reset, business chooser, "no business yet" |
| `PawMiawNegocios/Modules/<Module>` | one folder per part of the workspace |
| `PawMiawNegocios/{es,en}.lproj/<Module>.strings` | each module's words (Spanish first; the key is the English sentence; a module's files read its table first) |
| `scripts/strings-map.py` | regenerates `Core/StringTables.swift` (file → table) after adding a module file |

### Rules every screen follows (the owner's standing conventions)
- **One shared component per control.** Use the pieces in `Design/`. Never draw a second
  look-alike card, chip, button or empty state on a screen.
- **One button.** `PMButton` / `.buttonStyle(.pm(...))`: variants `.primary`, `.outline`,
  `.destructive`; sizes `.regular` (48 pt) and `.compact` (40 pt). Never repaint a button's
  height, corners or colour. Small round icon controls (`IconCircleButton`) are not buttons.
- **Every sheet is a `ProviderModal`** (the owner, 29 Dec 2026; the same on Android and the web): a
  short white header with the title and a small Cancel, the steps as thin bars with their names, the
  content on the whole drawer with no boxes in boxes, and one big button at the bottom. A step that
  can't go on yet says what is missing (`primaryHint: L("Choose a service to continue")`) instead of
  showing a dead button. No ✕, no line under the title that only describes the form, and
  "¿Descartar los cambios?" when dirty (what the asking screen filled in is not a change). Plain
  yes/no and "with a reason" confirmations are `ConfirmSheet`: the icon, the question, the "yes"
  and a quiet "no" under it. A drawer that isn't a `ProviderModal` starts with `DrawerHead`.
- **Clients and pets are chosen with `ClientPetPicker`**: one list on the whole drawer where the pets
  are the buttons (one tap chooses the pet and its person), the search on top, what was chosen over
  the button. `inline: true` when it is one part of a longer form. Phone and next or last visit, and
  in red what they owe; never the email or "Family linked".
- **A button that opens a form opens a drawer**, never a page, from every screen. A screen opens a
  route with `.opensRoute($route)` or `RouteLink`, never its own `.navigationDestination` with a
  `RouteView`: `ProviderRoute.opensAsDrawer` says which are forms (`.bookVisit`, `.newRecord`,
  `.storeCheckout`), and `DrawerPage` holds one that isn't a `ProviderModal`. "Collect" on a row is
  `.collectsFrom($clientId)`. Lists and details stay pages.
- **A double booking is asked, not refused**: `ClashNotice` beside the time as soon as it is known,
  and on saving `.clashQuestion($question)` ("Change the time" / "Book anyway"). "Change" scrolls to
  the field and marks it (`form.point`). No "I know they overlap" switches.
- **Choosing a person for a service** is `StaffField` (`Design/StaffFit.swift`): "Does this service"
  first, with titles, then "Others on the team"; only someone of the first group is preselected.
- **A menu field opens from its whole box** (`MenuField`, or `FormField(menu:)`).
- **Invalid forms** mark every invalid field, show one toast and scroll to the FIRST invalid
  field: `FormState.check([...])` in field order; server refusals go through
  `form.apply(error, known:)`.
- **Lists load 20 at a time with infinite scroll** (`Pager` + `PagedContent`). **Counts come
  from the server's totals**, never from what is loaded. Summaries (Home) show a capped number
  with "Ver todo".
- **Money access levels** (backend `docs/money-access-levels.md`): `workspace.moneyLevel`
  (`.charging` = the bill in front of you, `.frontDesk` = who owes, today's cash, Cortes, the
  last 7 days, the bills list, `.finances` = period totals, reports, margins, costs, history).
  The server enforces; the app only hides what a level can't read.
- **Permissions**: `workspace.can(.appointmentsCreate)` etc. hide what a role can't do.
- **Locations**: location-scoped pages (Home, Agenda, Stays, Rooms, Availability, the
  register) wrap their content in `RequireLocation { }` and send `workspace.locationId`;
  business-wide lists (Finance, Invoices, Clients, Records) send `workspace.listLocationFilter`
  as `locationId` when it is not nil.
- **Every size**: phone and iPad (regular width). Use `PageScroll` (readable column) and
  `LazyVGrid(columns: [GridItem(.adaptive(minimum: 300))])` where the web shows columns.
- **Status colours** come from `ProviderState` (`.appointment(status)`, `.stay`, `.hospital`,
  `.groom`, `.invoice`, `.slot`, `.vaccine`, `.confirmation`); categories from `Hue`.
- **Words**: every sentence through `L("English sentence")`; formatted ones `LF("%@ at %@", a, b)`;
  plurals `LP(n, "%d visit", "%d visits")` (or an `LF` that starts with `%d`, with its singular under
  the same key plus `@one` in both `Localizable.strings`). Add the Spanish to your module's
  `es.lproj/<Module>.strings` (`"English" = "Español";`), copying the web's Spanish
  (`src/lib/*-copy.ts`, `NAV_SPANISH`, the paraglide messages) word for word where it exists.
- **Reload** with `.reloadsOnScope { await load() }` (runs on appear, when the business or the
  place changes, and after `announceDataChanged()`). Call `announceDataChanged()` after a save
  other screens show.
- **Navigation**: push with `RouteLink(ProviderRoute.client(id)) { … }`, or a route in
  `.navigationDestination(item:)`. Never `NavigationLink(value:)`: it goes under a page opened
  with `item:` (see `RouteLink`). Never push another module's private view.
- **Names**: a module's top-level types are `private`/`fileprivate` or start with the module's
  prefix (`Sched…`, `Clients…`), so modules never collide. No `extension` on shared types
  unless `private`/`fileprivate`.
- **Out of scope** (left for the owner): push notifications, the RevenueCat project and the products in
  App Store Connect, env files and secrets.
- **Free first, 7 days, paid in the App Store** (`docs/plans.md` in PawMiawIos): "Open my business" makes it on
  Free, setup's steps are native (`Onboarding/Setup*.swift`), and "… is ready" asks to try Business for the free
  days or stay on Free. `Workspace/PlanOffer.swift` is the server's answer (free days left, Home's card, files,
  stores open); `Workspace/PlanPurchase.swift` buys through RevenueCat, whose public key comes from the server
  (App User ID = the organization's id), and the server reads the purchase (`store/sync`). The pages with the
  corgis are `Workspace/PlanPages.swift`. A debug build pointed at the backend's lab buys in a pretend store.

### Build (never boot a simulator)
```bash
./build.sh            # xcodebuild build … -destination 'generic/platform=iOS Simulator'
```

---

### Apple and Google

Each button has its own check (`SocialSignIn.appleReady`, `googleReady`): without its setup a release
build doesn't have that button, and a debug build shows it and says it isn't set up. **Both are set up**
(24 Dec 2026, first in TestFlight build 9). The same person is the same account in both apps.

- **Apple**: Sign in with Apple is on for `com.pawmiaw.business`, grouped with the family app's
  `com.pawmiaw.app` (one consent for both, and Apple's sheet shows the family app's icon the first
  time). `PawMiawNegocios.entitlements` and `PAWMIAW_APPLE_SIGN_IN = YES`. The backend accepts the bundle id.
  Deleting an account that has Apple still asks for Apple again on the web.
- **Google**: the iOS client "PawMiaw Business iOS" is in the Google Cloud project `pawmiaw`
  (960014443772), the project of `GOOGLE_SERVER_CLIENT_ID`; `GOOGLE_IOS_CLIENT_ID` and
  `GOOGLE_IOS_REVERSED_CLIENT_ID` in both configurations.

A hidden password's plain text field is empty (`AuthField.readable`): anything that reads the screen
would find the password there.

### A pet's history from a visit

On a visit, a stay or a hospital patient, `PetHistoryButton` (and the pet's photo in the visit's and
hospital's header) opens the chart only to read: `ProviderRoute.petHistory` → `PetHistoryScreen`,
which sets `chartReading`. Anything new on the chart that writes, signs, charges or leads to another
page asks it; only prescriptions and hospital stays open theirs.

### Whose history opens

`docs/patient-access.md` in PawMiawIos. A chart asks only for `clients.view`: the server says whose opens. On it,
`viewer.canChange` is for what writes on the pet, and `viewer.opensClient` is for the client's link and whatever
reads the client first (booking, a new record, collecting). Each visit's `opens` and each record's `signs` decide
its own button. What an older server leaves out is as before. `RecordsAccess.works` is the same rule on a record's
page, and `Workspace.onlyOwnCare` is for what the care role isn't asked about. **Only someone with
`clients.assign_anyone` can be told the business has no clients**: anyone else may just have none of their own.

### Choosing and looking at photos

The owner's design, 29 Dec 2026; the same on Android and the web.

- One photo: `FormPhoto`/`PhotoField` open `PhotoDrawer` (take or choose, drag and pinch to place it,
  Turn, Change, Delete). `cut` says how much of it is kept: `.circle` a face, `.square` a product,
  `.logo` a logo (it may be smaller than its square), `.whole` everything else (never cut).
- Several: `FormPhotos` (squares across the whole width; hold one and drag it to change the order; the
  last square adds more). Give it `onMove` wherever the order is kept.
- A photo already on a page is a `PhotoThumb`: a tap opens `PhotoViewer`, with the ones beside it one
  swipe away.
- A saved photo that can be deleted goes when the form is saved, with "Undo" until then.

### Cards and rows with a photo

**A photo never takes a column of its own down the card** (the owner's rule, 30 Nov 2026). On a phone
it stands beside the name and one or two lines of details, and nothing else. Everything below (chips,
notes, facts, addresses, totals, buttons) starts at the card's left edge: never a
`.padding(.leading, 52)` to line it up with the name. The same goes for a person's photo, a product's
picture and a round icon. A row with a time or a date has it on a line of its own, with the state at
the right. On an iPad a row may keep real columns.

Home's rows are `EdgeRow` and `EdgeRowBody` (`Design/Components.swift`). Buttons under an `EmptyState`
go in a `FlowLayout(centered: true)`.

### The bar of an opened page

A page opened from another says what it is in its own bar (the owner, 29 Dec 2026). `ModuleHeader` does it
by itself (`PageBar`, set by `providerPage`): a page never draws its bar.

- **Phone** (and a folding one closed): no wordmark. Back, the real photo (else the icon on its pale
  colour, or initials), the name, one line, and the header's round buttons (`tool`, the fold's). The card
  under it starts with its chips and has no title row; with nothing else to say it isn't drawn. Folded,
  the card still shows its numbers and its actions.
- **Tablet, iPad and an open fold**: the card stays whole and the bar has the wordmark beside the back
  button (never an empty bar); the photo and the name take its place once the card is scrolled past.
- `barLine` is the bar's line where the subtitle is too long or says something else first (whose pet it
  is): keep it to one short fact or two. A sentence never goes in the bar. What the bar cuts (a long
  name) or leaves out is in the card.
- A page with no `ModuleHeader`, or one still loading, has its page title in the bar. A section's own page
  keeps the wordmark. In a drawer
  or a form nothing changes. The page's own ground lies under the bar (`groundUnderBar`), and iOS 27
  doesn't hide it while scrolling.

### Moving between days

`glidesBetweenDays(shown:asked:)` (`Design/DayGlide.swift`) on every page with a day or a week to
move through: Home, the Agenda's grid, the stays board, the day's care, Domicilio, a request's free
times and Finance's day closes. A new one follows it:

- Two values: the day **asked** (what the arrows show and count from, so quick taps all count) and
  the day **shown**. The day shown changes together with its data, never before it.
- Meanwhile the day on screen stays, faded, and can't be tapped. The next one starts as faded, at its
  side, and glides in. No spinner and nothing empty. A day already read waits
  `DayGlideTiming.leaving` first. With Reduce Motion it only fades.
- An answer for a day (person, place) no longer asked is dropped, and so is one older than the last
  that **answered**. Never compare with the last one asked: a pull to refresh can be cancelled, and
  the page would wait for an answer that never comes. A day that can't be read shows its
  error as that day, or the page goes back to the one shown: never faded for good, and never one
  day's data under another's date.

### The week

Every page that moves between days has the same week (`Design/WeekStrip.swift`; updated 30 Nov 2026):
**defaulting to Today with the 7-day strip tucked behind the header's calendar button (`HeaderWeek` / `WeekButton`)**,
opening inside `ModuleHeader`'s `drawer` starting on Today on the left when tapped. No page has its own
arrows or date pill. (A hospital stay's sheet limits `HeaderWeek` to that stay's days; filters and form
dates such as online booking slot selection use `WeekCard(framed: false)`.)

- A day is chosen with a tap. The month opens a calendar to go straight to any day. Weeks count from
  today. The arrows or a swipe turn the week and leave the chosen day alone, except where the page
  shows several days (`turnsDay`): there they move it too.
- `first` and `last` are the days that can be chosen: the server's or the role's limits. Where no day
  ahead can be opened, the week ends today (`endsToday`: Finance's day closes).
- `wholeWeek` marks the seven days: the Agenda's week view, whose grid is exactly those days. A tap on
  one of them opens it in the day view. The stays board starts the day before the chosen one.
- Dots (`DayMarks`, `GET /provider-day-marks`): blue for visits, mango for stays arriving or leaving,
  and only what the page shows (`dots`). None on Domicilio (they count every visit), a request's free
  times (it may be another location's), the day's care or the day closes. Without an answer there are
  none. Days are plain calendar days (`WeekDays`): no time zone.
- On Home the week is inside the header that changes with the day, so Home uses
  `glidesBetweenDaysInParts` and only the parts that say `movesWithDay()` move. The week and its
  button (the header's `drawer` and `tool`) stay still, and answer while a day is being read. Other
  days have "Back to today", for when the week is hidden.

### What the app sells

Starter and Business by the month or the year, and Clínica ($199) by the month only. Clínica by the year ($1,990) and
Enterprise (a custom quote) are sold on the web only: the app never mentions them, and never sends anyone to the web to
buy a plan (Apple's and Google's rules; the owner, 29 Dec 2026). "See plans" always opens `OnboardPlansScreen`. A plan
already paid on the web is still managed there from Subscription (card, cancelling). Clínica's code is `clinic`
(it was `enterprise`).

Each plan has a paywall drawn in RevenueCat (offerings `starter`, `business` and `clinic`, packages `$rc_monthly` and
`$rc_annual`; Clínica monthly only), shown by `Workspace/PlanPaywall.swift` (Android: `PlanPaywall.kt`). It is only the
screen: its button and "Restore purchases" are stopped and answered by `PlanPurchase`, so the server's `prepare` still
decides. Once the three are published, "See plans" drops its Monthly/Annual switch and the paywall asks; until then, or
if they can't be read, the plans page sells as before. During the 7 free days offer no paywall is shown. A paywall never
names a trial, Enterprise, the website or Clínica by the year. Texts are edited in RevenueCat, in English and Spanish (`es_MX`).

### The plan's limits (the Free plan)

Every refusal of the plan's limits opens one sheet, `Workspace/PlanLimitSheet.swift`: `PlanLimit.show(error)`
(true when it was one) or `PlanLimit.show(PlanLimitRefusal(code: …))` for a check made before asking the server.
The codes: `seat_limit_reached` (inviting, reactivating someone), `location_plan_required` / `location_limit_reached`
(adding or reactivating a location), `storage_limit_reached` (any upload of a Free business: `API.data` opens it on
its own, and `Toast.error(error)` stays quiet for it), `olfato_plan_required` / `olfato_plan_quota` (Olfato's gates).
It is drawn from its own window (`.planLimitHost()` at the root, as the toast), so it opens over the sheet that
refused. Whoever manages the plan gets the plans with room for it (the free days, or the App Store) and "Not now"; anyone else is told
who to ask and "OK". A Free business's `access.phase` is `free`: open, no end date, no banners.

### The menu: one frame for every size

`WorkspaceFrame` (`App/AppShell.swift`) holds the pages once and only moves the menu, so a folding phone
opened or closed (or an iPad's window resized) keeps the page, the drawer and what is being written.

- **A phone**: the whole menu slides in from the left (the top bar's button, or a swipe from the edge).
- **iPad, or an open folding phone** (regular width): `DockedSidebar` beside the page, not a split view
  (that hides it where there is little room): 256 pt whole, or a 72 pt rail of icons, by the button in it
  or ⌘B, remembered on the device. `sidebarRail` says which. Folding it changes the page's width, never
  its size class.
- **A closed folding phone** (iPhone Duo): iOS keeps a strip at the screen's side for the clock. `MenuStrip`
  (`App/Foldable.swift`) puts the menu's icons there, light blue (`Theme.menuStrip`), under the clock, and
  the whole menu slides out from that side. On an opened page iOS puts its own back button in the strip and
  the icons start under it. Never run a page under the strip, and never turn iOS's vertical bar off
  (`toolbarVerticalBehavior(.disabled)`): the clock would then lie over the page.

Every iPhone stays upright except a folding one, told by its screen's shape (`AppOrientation`): held to
upright, an open Duo shows the app in a narrow column.

Rules for a page: draw its ground with `PageGround` (`PageScroll` and `providerPage` do); put the work and
its side cards in `BesideLayout`, never in an `if sizeClass` with two stacks (that throws away what is being
written when the phone opens); a handful of cards or fields go in `FilledGrid`, which always fills the row.

To see the open size without the hinge: `xcrun devicectl device appResize start -d <udid> --preferred-size
951x669`, then `xcrun simctl io <udid> screenshot --display=5 out.png`.

## Route → Swift file → status

| Web route | iOS screen (file) | Status | Note |
|---|---|---|---|
| (sign-in, business choice) | `Auth/SignInView.swift`, `Auth/WorkspaceChooserView.swift` | ✅ | `Auth/AuthViews.swift` has what the screens are made of. Sign in, sign up, the six-digit code and asking for a new password are in the app; the new password itself is chosen from the emailed link. Every step has the same logo header and opens at its top. Apple and Google: "Apple and Google" below. |
| `provider.tsx` (shell, sidebar, switcher) | `App/AppShell.swift`, `App/Sections.swift`, `App/Badges.swift` | ✅ | Tabs on a phone, the sidebar on an iPad; the sidebar's permission, category and money rules; its numbers. Hand-off routes between modules: `.bookVisit`, `.storeCheckout`, `.schedule(filter)`, `.newRecord`, `.olfatoPetChat`. |
| `provider.index.tsx` | `Modules/Home/` | ✅ | Every row's visit steps (Agenda's sheets), grooms, groups, home visits, emergency arrivals, requests, region form, setup checklist sheets, member welcome. |
| `provider.schedule.tsx` (+ `provider.agenda.tsx`) | `Modules/Schedule/ScheduleScreen.swift`, `SchedAgendaViews.swift` | ✅ | Day by person/room, week, list; filter by day/person/room; group sessions; online requests. Tap empty time for half an hour, or press, hold and drag for a span up to 3 hours (web's drag across empty time). Visits aren't dragged (the edit sheet moves them). |
| (booking hand-off) | `Modules/Schedule/SchedBookVisitScreen.swift`, `SchedBookingSheet.swift`, `SchedBookingExtras.swift` | ✅ | Prefilled booking, follow-up tied after booking, repeating series, groom request, client-home address, walk-in triage. |
| `provider.appointments.tsx` | `Modules/Schedule/AppointmentsListScreen.swift` | ✅ | |
| `provider.appointments.$appointmentId.tsx` | `Modules/Schedule/AppointmentDetailScreen.swift` and `Sched*` cards | ✅ | Missing only: the e-sign "Evidence" sheet, the home-visit address card, confirming the groom request at check-in, "keep as usual style" offer here. |
| `provider.clients.tsx` / `provider.patients.tsx` | `Modules/Clients/ClientsListScreen.swift` | ✅ | Incl. possible matches and combining. |
| `provider.clients.$clientId.tsx` | `Modules/Clients/ClientDetailScreen.swift`, `ClientsLinking`, `ClientsMovePet`, `ClientsVault`, `ClientsAudit` | ✅ | Account through Money's account screen. |
| `provider.clients.$clientId.pets.$petId.tsx` + patient chart | `Modules/Clients/PatientChartScreen.swift`, `ClientsChartBrief`, `ClientsChartExtras` | ✅ | Opening by pet id alone looks the client up (no backend route returns one pet). |
| `provider.invitations.tsx` | `Modules/Clients/InvitationsScreen.swift` | ✅ | |
| `provider.due.tsx` | `Modules/Clients/DueScreen.swift` | ✅ | Books on the due day; `BookingPrefill` can't carry a service label/category. |
| `provider.records.tsx` | `Modules/Records/RecordsScreen.swift` | ✅ | |
| `provider.records.$recordId.tsx` (+ record sheet, new-record hand-off) | `Modules/Records/RecordDetailScreen.swift`, `RecordsRecordSheet.swift`, `RecordsNewRecordScreen.swift` | ✅ | Not ported: dropping files from another app (iPad). |
| `provider.stays.tsx` | `Modules/Stays/` | ✅ | Consents, incidents, deposit, every home-stay action. |
| `provider.hospital.tsx` | `Modules/Hospital/HospitalScreen.swift` | ✅ | |
| `provider.hospital.$hospitalizationId.tsx` | `Modules/Hospital/HospitalDetailScreen.swift` and tabs | ✅ | |
| `provider.grooming.tsx` | `Modules/Services/GroomingScreen.swift`, `GroomingTabs.swift`, `SvcGroomRequest.swift` | ✅ | |
| `provider.home-visits.tsx` | `Modules/Services/HomeVisitsScreen.swift`, `SvcOutbox`, `SvcLocation` | ✅ | Offline outbox and saved day; location stamps and walk routes while the app is open (no background location). |
| `provider.groups.tsx` | `Modules/Services/GroupsScreen.swift`, `GroupsSession.swift` | ✅ | |
| `provider.store.tsx` (+ store hand-off) | `Modules/Money/StoreScreen.swift`, `CashStoreCheckout.swift`, `CashCounter.swift` | ✅ | Prefilled counter (prescription hand-over, bill with products), camera scan, quick edit. |
| `provider.invoices.tsx` | `Modules/Money/InvoicesScreen.swift`, `InvoiceDetailScreen.swift` | ✅ | |
| `provider.finance.tsx` | `Modules/Money/FinanceScreen.swift`, `CashFinanceExports.swift` | ✅ | CSV exports by money level. |
| `provider.billing.tsx` | `Modules/Money/BillingScreen.swift` | ✅ | The plan, the days left, what it holds and what is used, and what to do next. A store plan is managed in its store; one paid on the web, there. |
| Setup and joining a team (`provider-setup.tsx`, `setup/`, `onboarding-plans.tsx`, `member-onboarding/`) | `Onboarding/`, `Workspace/PlanCatalog.swift`, `Modules/Home/HomeWelcome*.swift` | ✅ | One question a page, in the drawers' frame (`ProviderModal` as a page): money, business, services, location, spaces, then "… is ready": try Business for the free days or stay on Free (`SetupReady.swift`). What is typed is kept on the device per business (`SetupDraft.swift`) until it is saved, and dropped on sign-out. The button waits, and its grey hint goes to the field it is about (`onHint`). The business opens on Free (`POST /provider-subscriptions/free`) before setup. |
| `provider.catalog.tsx` | `Modules/Money/CatalogScreen.swift`, `CashCatalog*.swift` | ✅ | "Receive stock" opens Inventory, not the item. |
| `provider.inventory.tsx` | `Modules/Stock/StockInventory.swift` and sheets | ✅ | |
| `provider.pharmacy.tsx` | `Modules/Stock/StockPharmacy*.swift`, `StockPrescription*.swift` | ✅ | |
| `provider.rooms.tsx` | `Modules/Places/PlacesRooms.swift` | ✅ | |
| `provider.locations.tsx` | `Modules/Places/PlacesLocations.swift`, `PlacesSwitcher.swift` | ✅ | `PlacesSwitcherMenu` is the one place/business switcher: the shell's header and every page toolbar (`LocationMenu`). |
| `provider.relocate.tsx` | `Modules/Places/PlacesRelocate.swift` | ✅ | |
| `provider.staff.tsx` | `Modules/Team/StaffScreen.swift` | ✅ | |
| `provider.staff.$memberId.tsx` | `Modules/Team/StaffMemberScreen.swift` and `TeamMember*` | ✅ | |
| `provider.settings.tsx` | `Modules/Team/SettingsScreen.swift`, `TeamConsentTemplates`, `TeamOlfatoSettings` | ✅ | |
| `provider.settings.notifications.tsx` | `Modules/Team/NotificationSettingsScreen.swift` | ✅ | |
| `provider.availability.tsx` | `Modules/Team/AvailabilityScreen.swift` | ✅ | The back button and sidebar ask before leaving unsaved edits. |
| `provider.account.security.tsx` | `Modules/Team/AccountSecurityScreen.swift`, `TeamAccountDeletion.swift` | 🟡 | Apple re-authorization links to the web (no Sign in with Apple in this app yet). |
| `provider.notifications.tsx` | `Modules/Inbox/InboxNotifications.swift`, `InboxNotificationWork.swift` | ✅ | Rows open their work (prefilled booking/record, bill, visit). |
| `provider.olfato.tsx` / `.index` / `.$chatId` (+ pet chat) | `Modules/Inbox/InboxOlfato*.swift` | ✅ | |

One shared component per control (the owner's rule), merged 2026-11-04 after the parallel ports:
`Design/` holds every control used by more than one screen — `FlowLayout`, `FilterChip` /
`FilterMenuLabel` / `FilterBar`, `PillPicker`, `PetStack`,
`DocumentButton` (server PDF/CSV + Quick Look), `ShareSheet`, `PhotoField` + `PhotoDraft`,
`DayField` / `TimeField` / `DateTimeField` / `OptionalDateField`, `SignaturePad`,
`SignatureCapture` ("Mi firma", typed signatures, e-sign terms), `ConsentsCard` (+ sign, view,
evidence), `IncidentsCard`, `DepositSheet`, `AuditHistoryCard`, `OlfatoNotice`, `CountryPicker`,
`ClientPetPicker`, `BarcodeScanner`, `WalkRouteView`, `ContactLinks` / `ContactButtons` /
`PhoneLink`. `Core/` has `API.multipart`, `API.download`, `APIError.body` (the whole refusal),
`ImageUpload`, `Barcode` (scan rules) and `VisitLocation` (arrival stamps). Before building a
control in a module, look there first.

Second merge, 2026-11-04 (after the restyle to the web workspace): the local copies the ten module
ports had built were folded into `Design/`, one piece per control, matched to the web — `ChipTone`
(the `TONE_FILLS` table) with `ToneTabs`, `ToneChip`, `ToneMenuLabel`, `ToneIcon`, `ToneCount`;
`Segmented` with counts, badges, tones and `fill`; `Chip` in any tone and size (every row pill and
status tag), `StatusChip(brand:)`, `TagChip(tone:size:)`, `FilterChip(solid:)` / `(face:onRemove:)`;
`PMButton` `.ghost` / `.link`, sizes `.slim` 32 and `.small` 28, `PMButtonContent`; `IconCircleLabel`
(every ⋯ menu); `ModalSteps`, `ModalAction`, and `ProviderModal(steps:onBack:secondaryActions:)` (steps
in the header with the back arrow, Archive/Save draft in the footer, never in the body); `ModalAccent` `.grey`,
`.peach`, `.hue`; `Tick`; `FieldLabel` and `caps`/`number` on `FormField`/`PMTextField`; `ListCard` /
`.listCard()`, `CardToolbar`, `ListFooter`, `ListCount`, `LoadMoreRow`, `DayBand`, `RowList`;
`NoticeCard` looks (`.inline`, `.banner`, `.page`, custom content); `Eyebrow`, `SectionHeading`,
`StitchedDivider(lineWidth:)`, `ProgressBar`; `ContextPills`, `AttachmentTile`, `ChoiceCards(tiles:)`;
`SettingsCard` + `SettingsRule` + `SaveBar`; `Card(flat:)`; `ModuleHeader(titleAccessory:)` and its
fold rule (an iPhone starts folded, an iPad open, the person's choice remembered per `storageKey`).
`StatTile`/`StatGrid` were removed (unused). A module now keeps only functions that map its data onto
a kit piece (`stockStateChip`, `teamRoleChip`, `recordsTypeChip`, `clientsStatusTag`, `homeDayStepper`,
`schedDayBand`).

Still per module on purpose: the charge choice of a visit (`SchedChargeChoice`) and a stay's bill
(`StaysBillChoice`) mirror two different web flows; `TeamConfirmSheet` (a confirmation with custom
content); Team's `TeamSaveSection` / `TeamPanel` (the web's `SaveSection` / `SettingsPanel` /
`MemberPanel`, drawn only on Team's pages, framed by `.listCard()`); Services' `SvcHandlingChips`,
`SvcChoiceChip`, `SvcAskedBox`, `SvcLoadError`, `SvcMessagePreview` (web pieces only Services draws); data models that only mirror an endpoint (e.g. Money's `CashStoreSettings` and Team's
`TeamStoreSettings`, the member models of Schedule/Services/Stays/Hospital), which could be merged
later without changing any screen.

Words: each module file reads its own `<Module>.strings` first (`Core/StringTables.swift`,
generated by `python3 scripts/strings-map.py` — run it after adding or renaming a module file).

Not ported on purpose: `provider-confirmations.*` and `providers.tsx` are public/family pages,
not the business workspace.
