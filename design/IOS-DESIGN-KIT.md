# PawMiaw Business iOS design kit

The redesigned Home sets the visual direction for Business on iPhone and iPad. The shell, blue hero, card surfaces,
section bands and capsule filters live in `Design/`. Screens supply localized labels, data, actions and semantic colors.
Use the shared controls for new screens and give an existing control a new case when the same interaction needs another
appearance. The web spec remains the reference for corresponding business workflows and state meanings.

## What a colour means (28 Dec 2026)
- **Red is for four things: missing and needed, an error, overdue, refused.** Nothing else is red, except the bell's and the
  sidebar's unread count (the iPhone's own convention). In the feed itself unread is blue.
  - Missing: `Chip.missing(L("No price"))` (red wash, red edge, the alert mark), the same on every screen. In a row of
    `NeedsRow` or a settings row, pass `missing:`. Never grey words for something that has to be there.
  - A field that was refused: `form` paints it (red edge, red ground) and says why with `FieldError(text)`. Use `FieldError` for any
    error sentence inside a form or sheet. Never a bare red `Text`.
  - Something that didn't load: `ErrorState`. A page or box notice: `NoticeCard(tone: .problem)`.
- **Mango** waits on someone, or is due soon (to sign, to confirm, low stock). **Grey** is optional and not given. **Lime** is done.
- The red inks: `Theme.destructive` for edges, icons, asterisks and figures; `Theme.coralText` for sentences; `Theme.coralWash` for
  the ground; `Theme.coral` only as a solid fill under white ink.
- **Cards are neutral**: `surface`, a `surfaceMuted` band, a `borderSoft` edge. A card's colour lives in its small `BandIcon` and its count,
  never in its frame or band. Only a red card (`Theme.isUrgent`) has a coloured band and edge. The helpers are `Theme.cardBand`,
  `cardRule` and `cardEdge`; a hand-drawn card uses them too.
- **Chosen is PAW Blue** on every switch and tab bar, whatever the option's tone.

## The frame
- Phone: the shell draws the web's top bar (sidebar button, wordmark, bell) and the slide-in sidebar. **There is no tab bar.**
  A section's root screen has its system navigation bar hidden: **no `.toolbar` items on a root screen** (they would not show).
  Move every root toolbar action into the page's `ModuleHeader` actions (or a card's header).
- Use `Theme.borderWidth` for visible iOS outlines. It sets a 2 pt stroke on cards, controls, fields and focus rings.
- The phone drawer works as Gmail's (the owner, 15 Dec 2026): on a section's own page (every page the drawer lists) the menu
  button or a swipe in from the left edge opens it, following the finger; on a page pushed from one the same swipe goes back
  (the navigation stack's own gesture), and there is no menu button. A sideways drag on the drawer or its backdrop takes it back
  with the finger (an up-and-down drag scrolls it, and the row under the finger isn't opened); a tap on the backdrop closes it.
- A screen pushed from another (a visit, a client, a record…): `.providerPage(title)` shows the back button with the centered
  `Wordmark` on iPhone (and `<` alone on iPad, with no duplicate inline text title) above the page's own `ModuleHeader`.
- Use `PageScroll { … }` for the page body. It supplies the warm neutral canvas (`#fafaf8` in light appearance), a 16 pt gutter,
  20 pt between sections by default. The page fills the full width on every device; never cap it. Use more columns on iPad.

## The page header (every page)
`ModuleHeader(icon:title:subtitle:accent:media:titleAccessory:stats:actionsOnRow:storageKey:) { actions } footer: { … }`
- Every module hero uses a light PAW Blue wash (`Theme.heroFill`: 13% by day, 22% by night), an outline in full PAW Blue, adaptive heading ink, and a faint paw.
  For the module icon use `ProviderSection.x.headerAccent` and `.headerIcon`. The chat toolbar shares the hero surface.
- With a summary, iPhone starts folded and iPad starts open. Pass a stable `storageKey` to remember the user's choice per page.
  A title-only header has no fold control. Status badges stay visible in both modes.
- Use `titleAccessory: AnyView` for badges such as a client's link status or a record's Draft/Signed state. They wrap below the title
  on a phone. Use `media:` for a patient or client photo.
- `stats`: `[ModuleStat("key", label:, value:, hint:, icon:, accent:, attention:, active:, muted:, action:)]` — the web's `stats`
  array one to one (labels, hints, icons, accents, attention, active, onClick).
- Use `PMButton` for hero actions. The primary button uses MIAW Yellow with navy text. Outline buttons use a light surface.
  On the hero every button and round control (⋯, the week, the fold) has the same 2 pt PAW Blue edge as the hero and its chips.
  Actions wrap when the available width is too narrow for one row. Content passed through `footer` sits on the card's neutral surface.
- See the Today header in `Modules/Home/HomeBoard.swift` for a date picker, stat filters and quick actions.

## Cards
- The module hero, standalone `WeekCard` calendars, agenda grids and main cards share a 2 pt outline and a short, soft shadow.
  The outline is `borderSoft`; a red card's outline is red, at the same width. Use `.cardSurface()` for specialized content.
- `SectionCard(title, subtitle:, icon:, accent:) { trailing } content: { … }` uses a neutral section band inside the outer frame; `accent` colours its icon only (red also colours the band and edge).
  Draw bands edge to edge and let the card clip its outer corners. Divide rows with `RowDivider()`.
- In a detail view, put contact details, times, and other standalone information in titled `SectionCard` sections.
  Use `DetailContact(name:phone:route:)` for the person and phone, with a client route only when access permits it.
  Use the card’s left inset for content below an avatar or icon. Empty-state copy belongs in the body beneath the section band.
- `Card(padding:tint:spacing:flat:)` uses the common rounded surface. Reserve `tint` for semantic states such as warnings.
  Use `flat: true` for nested cards.
- Lists (`Design/Lists.swift`): `ListCard(style: .card | .panel | .box) { rows }` or `.listCard(style)` on a stack — rows run
  edge to edge. `.card` and `.panel` use the main card frame. `.box` provides a smaller flat frame in a sheet.
  `CardToolbar(spacing:) { … }` (a card's 16/12 strip over a hairline), `ListFooter(count:detail:) { trailing }`
  ("12 ventas · $4,300"), `ListCount(shown:total:one:many:)` ("Mostrando 25 de 81", words already localized), `LoadMoreRow(hasMore:busy:load:)`
  (the next 20 when the last row shows), `DayBand(title:lead:highlighted:trailing:style:)` (`.agenda` "Hoy · 4 de nov",
  `.records`, `.bills` with its count, `.caps` uppercase), `RowList(items:) { row }` (rows between hairlines).
- `SettingsCard(icon:tone:title:hint:note:) { rules } footer: { SaveBar(…) }` + `SettingsRule(icon:tone:title:hint:) { control }` —
  a service's settings (Estética, Domicilio). `SaveBar(dirty:working:saveTitle:floating:onDiscard:onSave:)` — "Cambios sin guardar"
  on mango with Descartar / Guardar (`size: .small` buttons); `floating` = its own card (Hospital's settings).
- `NeedsCard(title:icon:count:hint:tone:attention:more:seeAll:) { NeedsRow(title:hint:first:) { trailing } … }` — Home's "Te necesita" blocks.
- `LinkLine(title:icon:hint:attention:)` — a one-line card that opens a page.
- Use `BoardSectionCard(title:count:tone:linkTitle:link:accessory:folded:)` for operational groups such as Home’s Grooming,
  Stays arrivals and departures, hospital wards, and grooming stages. Its neutral band carries the count and available actions.
  The group retains its own rows and empty state. Supply a binding when the group can be collapsed.
- `EdgeRow(edge:time:timeNote:timeNoteColor:showsChevron:dimmed:) { … }` — a row with the 3 pt state edge and the 84 pt time column.
- `NoticeCard(tone:title:message:icon:look:byline:actionTitle:action:)` or `NoticeCard(tone:title:icon:look:) { content }` — every
  notice. Tones `.info .warning .problem .success .lime` (an Rx "all good") `.custom(color)`. `icon: ""` = the tone's own, `nil` =
  none. Looks: `.inline` (§3.5, edge at 55%, wash 10%; no title = icon + text on one row), `.banner` (page banner: 2 pt edge
  at 45%, wash 14%, bold first sentence, one primary action — the clock check, a legal note), `.page` (the hospital page's notice:
  card corners, 2 pt edge, a white 40 disc, title + byline).
- `Eyebrow(text, size:, color:, tracking:)` — a micro-label. `SectionHeading(title:count:hint:dot:style:bubble:showsZero:) { action }`
  — a part's heading (Fredoka 18, or a 14 extrabold `.label` with a state dot, a count bubble). `StitchedDivider(lineWidth:)` — the
  2 pt dashed modal rule, or 1 pt `border-dashed`. `ProgressBar(value:height:width:track:fill:label:)` — a filling bar.
- `ContextPills(client:linked:pets:) { extra }` — whose visit/record a sheet is about (web `ModalContextPills`).
- `AttachmentTile(fileName:sizeText:isImage:isPDF:fileExtension:caption:isOpening:action:) { thumbnail }` — a file as a square
  tile (`caption` = name under it, the record page; without = inside it, a chart's history).
- `EmptyState(systemImage:title:message:actionTitle:action:accent:panel:)` — the web's empty state (`panel: true` = dashed card).
- `LoadingState`, `ErrorState`, `NoAccessState`.

## Controls
- `PMButton(title, systemImage:, trailingIcon:, variant:, size:, fullWidth:, isWorking:, tint:)`. Variants `.primary .outline
  .destructive .ghost` (no edge/fill, ink-strong; `tint` for a red "Rechazar") `.link` (blue bold words, no inset — 12 at `.slim`).
  Sizes `.regular` 48, `.modal` 44, `.compact` 40, `.header` 36, `.slim` 32 (Home's links, web `h-8`), `.small` 28 (web `size="sm"`).
  Never repaint a button. A row's action = `.outline` `.compact`. A `NavigationLink`/`Menu` drawn as a button:
  `{ PMButtonContent(title:icon:variant:size:) }.buttonStyle(.pm(variant, size:))`.
- A quick action that would immediately save a status or contact a family uses `QuickConfirmation` with `.quickConfirmation($pending)`.
  Put the action and the affected pet, person, or record in the sheet. Run the action after confirmation. A form with its own
  submit step already provides a chance to review it.
- `IconCircleButton(systemImage:label:tint:size:bordered:)` — the round icon control (⋯, a row's +, a ghost icon with
  `bordered: false`). `IconCircleLabel(systemImage:size:tint:bordered:)` — the same look as a `Menu`'s label (every ⋯ menu).
- `Segmented(options: [.init(value, title, icon:, count:, badge:, attention:, tone:)], selection:, look: .solid | .raised, label:, fill:)` —
  `.solid` = Día/Semana/Lista (blue, 42); `.raised` = page tabs and switches beside a 40 search (Clientes/Pacientes, Todos/Mías, the
  Records views, the Catalog's switch): white raised, or PAW Blue when the options wear a `tone` (the icons of the others stay on tinted chips). `count` = a
  quiet number (iPad only), `badge` = a bubble (red with `attention`, else mango). `fill` = phones share the width and drop plain
  icons. Never a system segmented `Picker`.
- `ToneTabs(tabs: [.init(value, title, icon:, tone:, count:)], selection:, look: .toned | .solid, height:, label:)` — a page's tab
  bar in a 2 pt white capsule. `.toned` (Tienda, Farmacia, Finanzas): the open tab PAW Blue, the closed ones' icons on tinted 28
  chips, swapping count bubbles. `.solid` (Estancias, Hospital, Estética, Paseos, Domicilio at `height: 44`): the open tab PAW
  Blue, a pink count. On a phone the closed tabs show their icon only.
- `ChipTone` (Theme): `.page`, `.hue(Hue)`, `.state(ProviderState)`, `.expired` (+ `.waiting`, `.sky`… shorthands): the web's
  `TONE_FILLS` — `color` (tint) and `fill` (the deep shade, light/dark). The one table of those shades.
- `ToneChip(title, icon:, tone:, count:, dot:, isOn:)` — a 40 toned filter (§5.3 B); `ToneChip(title, icon:, plain: color, dot:, count:,
  countInk:, isOn:)` — the plain one (§5.3 C). `ToneMenuLabel(title:icon:tone:isOn:)` — a toned chip as a `Menu` label.
  `ToneIcon`, `ToneCount` — their icon chip and count bubble. `ChipRule()` — the 1 × 24 rule between chip groups.
- `StatusTabs(options:selection:tones:)` uses navy for the selected general filter and a saturated color for a selected semantic filter.
- `FilterChip(title:count:isSelected:tone:dot:icon:solid:action:)` and `FilterBar` use surface and a semantic outline at rest, with
  a filled selection. The notification feed uses `solid: true` for PAW Blue selection.
  `FilterChip(title:face:removeLabel:onRemove:)` — a choice made elsewhere, always on, with a ✕ ("Luna · Carmen").
- `FilterMenuLabel(title:selected:)` as a `Menu` label — a 36 capsule select. `PillField(text:)` — a 40 capsule value with a chevron.
- `DayStepper(isToday:todayTitle:washesAway:previous:today:next:)`, `PillDatePicker(text:date:zone:)` — ‹ Hoy › and the date pill
  (`washesAway`: Home's middle on a blue wash away from today).
- `SearchField(prompt:text:height:)` — the capsule search (48; 40 inside a card toolbar).
- Forms: `FormField(label:key:hint:form:optional:caps:required:strongHint:)`, `PMTextField(…, caps:, required:, strongHint:, number: .large/.plain,
  suffix:, lines:)`, `FieldLabel(title, caps:, required:, optional:)` — `caps` is the Store/Inventory/Pharmacy modals' 12 bold uppercase
  label (§6.5); `number` a bold tabular quantity box. `MoneyField`, `MenuField`, `ToggleRow` (the web SwitchCard), `PMSwitchStyle`
  (`.toggleStyle(PMSwitchStyle())` for any other `Toggle`), `ChoiceCards(options:selection:)` (the modal's yes/no rows) and
  `ChoiceCards(tiles:selection:)` (side-by-side tiles with an icon: Hembra/Macho, kg/lb), `DayField`/`TimeField`/`DateTimeField`.
  Inputs are grey-bordered, 48 tall, mango focus ring.
- `Tick(on:mixed:invalid:style:)` — `.checkbox` (20, the web Checkbox), `.choice` (24, the location/service lists), `.radio` (20 round).

## Chips, people, icons
- `StatusChip(text:state:outlined:small:)` uses a semantic dot and outline on the card surface. Pending bookings use a dashed edge.
  `StatusChip(text:brand:small:)` uses the brand fill supplied by the caller.
- `Chip(text:tone:icon:pending:dot:count:percent:ink:iconInk:iconSize:weight:border:outlined:ring:size:)` — **every small pill**:
  tones `.muted .danger .warn .good .info .online` (§9.3) or `.custom(color)` at `percent` (24 unless told; 100 = solid). `dot` (6),
  `count`, `border` (edge at that percentage), `outlined` (grey outline, no fill), `ring` (triage: uppercase,
  tone ring). Sizes `.small` 11.2 (a row's chip), `.medium` 12 at 24 (a role, a status tag), `.large` 12.8 at 28 (a state pill),
  `.wide` 14 at 28, `.header` 14 at 36 (a state among header actions: the Store's register). `Chip(text, color:, percent:, icon:, dot:)`
  is the short form for a status/hue colour.
- `DisconnectedMark(at:by:withDetail:)` — "Se desconectó de PawMiaw el 6 nov" / "Desvinculado el 6 nov" (web `DisconnectedMark`):
  the amber pill a client carries after an unlink, with the money line under it where there is room. Nothing while linked.
- `TagChip(text:icon:linked:tone:size: .xs/.sm/.header)` — "SOLO EN LA CLÍNICA" / "FAMILIA VINCULADA"; with `tone` a client status
  pill ("PROSPECTO" lavender). `HueChip(text:hue:systemImage:)` — a category (Lucide via `Glyph`). `CountBadge(count:)`.
- `Avatar(name:imageURL:size:tint:)` (client initials on yellow 25%), `PetAvatar(name:species:photoURL:size:)` (warm face, cocoa glyph),
  `PetChip(name:species:photoURL:)`, `PetStack`, `AccountAvatar`, `BusinessMarkView`, `IconBadge(icon:accent:size:iconSize:ink:washPercent:)`.
- Icons: **`Glyph("lucide-name", size:)`** — the web's Lucide icon by its kebab name (`CalendarDays` → `"calendar-days"`,
  `AlertTriangle` → `"triangle-alert"`). SF names still work (mapped). **Never `Image(systemName:)` on a screen**; in a `Menu`/`Label`
  use `GlyphLabel(title, icon:)`. If a Lucide icon is missing from `Assets.xcassets/Lucide`, report its name (don't add assets).

## Colours, type, shape
- `Theme.*` tokens only: `canvas`, `surface`, `surfaceMuted`, `borderSoft`, `inkStrong`, `inkSoft`, `blue` (PAW Blue; flips in dark),
  `onBlue`, `destructive`, `mango`, `lime`, `aqua`, `pink`, `butter`, `lavender`, `apricot`, `petFace`; `ProviderState.x.color/.ink/.wash`;
  `Hue.x.color/.ink`. Washes: `Theme.wash(color, percent)` (= `color-mix(in srgb, c p%, surface)`), `Theme.mix(a, p, with: b)`.
- Type: `.brandHeading(size)` (Fredoka) for titles, numbers and times; `Theme.text(size, weight:)` (Nunito Sans) for the rest.
  Micro-labels: `Theme.text(11, weight: .heavy)` + `.uppercased()` + `.tracking(size * 0.12)`, `inkSoft`.
- Corners: `Theme.cardRadius` 28 (cards), `boxRadius` 16 (boxes, rows in a card, notices), `fieldRadius` 16, `chipRadius` 14, capsules for pills.
  **No raw corner numbers.** Shadow: `.cardShadow()` on cards only.

## Sheets (the web's drawers/modals)
`ProviderModal(title:subtitle:systemImage:accent:isDirty:form:primaryTitle:primaryVariant:isWorking:cancelTitle:steps:onBack:secondaryActions:primaryIcon:primaryDisabled:onPrimary:) { … }`
uses a neutral header (red for `coral`) with a handle and round icon or photo, a neutral body and the shared footer.
- `steps: ModalSteps(["The place", "Clock and hours"], icons:, current:)` or `ModalSteps(steps: [(title, icon)], current:)` — the web's
  `ProviderModalSteps`, on its own row under the title. Never in the body.
- `onBack:` — past the first step the footer's Cancel becomes "‹ Atrás". `secondaryActions: [ModalAction(title, icon:, variant:, tint:) { }]`
  — more footer buttons between the primary and Cancel ("Archivar", "Guardar borrador", "Copiar solo el enlace"). Never in the body.
- Accents (`ModalAccent`) colour a question's icon (a form's header has none): `butter` (default), `aqua`, `pink`, `mango`, `lime`, `lavender`, `mint`, `coral`, `sky` (`--brand-sky`
  #eaf4ff), `grey` (`--ink-soft`: a death, an ending), `peach` (`--hue-peach`), `.hue(Hue)` (a room's kind, a role).
Inside: `ModalSection(title:subtitle:systemImage:tint:)` (a hairline between parts). Small yes/no: `ConfirmSheet`. Every sheet a
business screen opens goes through these.

## Owner decisions, 2026-11-04 (also on the web)
- **Sheet header and footer** (29 Dec 2026, replaces the two half buttons): Cancel is small, at the top right; the arrow before the title goes back a step; the bottom has one big button, over a line that says what was chosen, and any other action quiet under it. While nothing can go on, `primaryHint` says what is missing in its place. Never build a header or a footer by hand.
- **Forward button** on a stepped sheet is just `L("Continue")`; the last step keeps its own words.
- **Client and pet:** always `ClientPetPicker`. The pets are the buttons: one tap chooses the pet and its person, and the list stays. Only `inline: true` folds to the chosen client (with "Cambiar").
- **Search rule** for every searched list: server search, 250 ms after typing (`.debounced`), from 2 characters (`ClientSearch.query`), 20 at a time with infinite scroll, the server's count.
- **Sheets opened as pages** (booking, a new record from another screen): `.environment(\.modalAsPage, true)` — the header runs under the status bar and has no grab handle; `ProviderModal` hides the system bar itself.

## Added 2026-11-04 (gap fill)
- `OptionCards(options: [OptionCard(value, title:, description:, icon:, accent:, unavailableReason:)], selection:, invalid:)` — the web's
  `OptionCardGrid`: a choice of a TYPE/KIND/SERVICE drawn as cards with an icon badge, Fredoka title, a line under it; chosen = the
  card washed in its colour + PAW Blue edge + check on the corner. Use it wherever the web uses `OptionCardGrid` (service and service
  category, record type, room kind, catalog kind, invoice kind, group session kind, the type pickers). `ChoiceCards` stays for plain
  yes/no-style radio rows (the web's `.provider-modal-toggle`). `Hue.category(id)` / `Hue.categoryIcon(id)` give a business category's colour and icon.
- `ProviderModal(…, footerSummary: AnyView?, showsCancel: Bool, pebbleImageURL: String?, showsBody: Bool)` — a total or a status line
  over the footer buttons (web footer summaries), no Cancel where the web has none, a pet photo in the pebble, and a body-less question.
  Two buttons share a row even without Cancel. `ModalAccent.blue` added. A swipe down or Cancel on a sheet with changes shows `DiscardChangesDialog` (`.discardQuestion`): a card in the middle over the dimmed screen.
  A step change slides (web ProviderModalStage); never animate steps yourself.
- `ModalSection(…, required: true)` — the red * after a section title ("Why *").
- `required:` on `MenuField`, `MoneyField` (+ `caps:`), `DayField`, `DateTimeField`, `OptionalDateField`, `TimeField`.
- `ConfirmSheet(…, cancelTitle:, accent: (.pink default), icon: ("triangle-alert" default), confirmIcon:, confirmWord:, confirmHint:)` —
  the web's `ProviderConfirmSheet`: pink header with the triangle, the question under the title, the sheet's own Cancel words
  ("Keep it", "Not now"), a word to type before a dangerous action. A plain confirm fits itself (title + buttons only).

## Added 2026-11-09 (signed corrections)
- `ProviderModal(…, primaryNote: String?)` / `ConfirmSheet(…, confirmNote:)` — one line under the primary action saying what it
  does ("Tu firma queda en la nueva versión y la familia verá qué cambió." under "Guardar y firmar la corrección"). With a note the
  footer stacks (the action on top, its line, then Cancel), so a long action reads in full instead of shrinking to half a row.

## Added 2026-12-01 (the web's form kit, `Design/FormKit.swift` and friends)
- `FormQuestion` (`.who .contact .what .when .where .staff .health .price .stock .save .settings .notes`): each question's `hue`
  and Lucide `icon`, the same in every sheet. `FormMark(icon, hue:)` — the 40 pt hue chip.
- `FormFlow { blocks }` (24 apart, a hairline between; no dashed rules inside sheets or cards: dashes only mark an empty place to fill), `FormBlock(question:hue:title:hint:systemImage:required:action:) { answers }`
  (title beside the answers from 736 pt wide), `FormGrid(minimum:) { fields }` (one column on a phone). `ModalSection(…, question:)`
  draws a `FormBlock`; an older `tint` maps to the nearest hue (`Hue.nearest`).
- `FormField(…, icon:, hue:, suffix:, picks:, below:)`: around ONE `.fieldChrome()` control it is the web's tile (mark, suffix,
  arrow; mango focus, coral invalid; error and hint both under it). The name is inside only beside a mark (`icon:`); without one
  the name is above the box (`FieldLabel`: red * with `required:`, "(optional)" with `optional:`), as `PhoneField` and the sign-in
  fields. Every field the form refuses empty says `required:` (its condition when it is only sometimes needed). `PMTextField`/`MoneyField`/`MenuField`/
  `DayField`/`TimeField`/`DateTimeField`/`OptionalDateField`/`CountryField` draw through it (`icon:` on each).
- `FormChoices(options: [OptionCard], selection: Value | Value? | Set<Value>)` (checkboxes with a `Set`), `FormChoice`, `ChoiceTick`;
  `OptionCard(…, hue:, footer:)`. `OptionCards` and `ChoiceCards` draw through them. `FormToggle` (`ToggleRow(…, icon:, hue:)`),
  `FormFacts([FormFact(label, value:, icon:, hue:)])`, `FormNotice(tone: .info/.warn/.danger/.good, title:, message:) { action }`,
  `PetTile` on `PetTile.grid`.
- `FormPhoto(label:currentURL:draft:placeholder: .initials/.species/.image, …)` (in `FormBlock(action:)`), `PhotoField` draws as it;
  `FormPhotos(label:items:max:onAdd:onRemove:)` (+ `onPick`, `onMove`, `face`, `extra`); `Initials(name)`.
- `PhoneField(label, phone:, key:, form:)` (E.164, flag + code, `PhoneText`); `DayPicker`, `DateRangeField`, `TimePicker`
  (`DayPicker.swift`); `matchParts` + `MatchText` (searched words marked, accents ignored).

## Added 2026-12-02 (form kit gaps)
- `ClientPetPicker(…, rowState:, canAdd:, emptyText:, unlinked:, inline:)` — the web's `ClientList` options. `rowState`
  returns a `ClientRowState(hidden:disabled:note:)` per client (`.hidden` leaves it out of the list and the count; disabled rows
  are faded and can't be chosen; the note is a semibold line under the contact). `canAdd: false` hides "Add “…”".
  `pets: .none` with `petIds: .constant([])` picks a client only. Move pet, Combine client and the invite picker use it.
- Lucide marks added (`scripts/lucide-icons.py` EXTRA, copied from the web's lucide-react): `hash` (counts, references, codes,
  postal codes, lots), `align-left` (descriptions, summaries), `barcode` (`BarcodeField`'s default mark; `icon: "hash"` for a
  SKU), `scan-search`, `timer` (CRT), `ruler` (length, units), `smile` (mood, behaviour), `fence` / `blocks` (run, playroom
  rooms), `brush` (coat), `truck` (supplier, delivery), `file-signature` (= `file-pen-line`). Groom style stays `sparkles`
  (the web's).
- `FormMark(icon, hue:, emoji:, photoURL:)`; `FormChoice(…, emoji:, photoURL:)`; `OptionCard(…, emoji:, photoURL:)`: a mood's
  emoji as the mark, or a photo that fills it (a location's, web `LocationThumb`).
- `FormChoices(options:selection: Binding<Value?>, allowsClear: true)` — a second tap on the chosen card clears it (iOS only;
  the web's radios don't). Visit mood, groom style, the stay report card's mood.
- `FormNotice(tone:title:message:icon:) { content } action: { … }` — words, then its own content (a list, a link button); pass
  `action: {}` for none. The single trailing closure is still the action. Money's CSV "How the file is read", Stock's
  prescription blockers.
- `FormFact(label, icon:, hue:) { view }` — a fact whose value is a view (a dot, a chip). Grooming's "Due" (`SvcDueCell`),
  the brief source sheet's staff-only fields.
- `FormStepper(label, value:, in:, icon: "hash", hue:, hint:, key:, form:, text:)` — a tile with the value and − / +, kept in
  range, read by VoiceOver as a stepper (web `CountStepper` in a `FormField`). Booking's repeat ("Every", "How many times").
- `TimePicker(…, inline: true)` — the times grid in place (no scroll, rounded butter bands, a pick closes nothing);
  `TimeGridField(label:value:options:key:form:icon:emptyTitle:columns:timeLabel:onPick:)` is it in its own tile. A request's
  free times use it.
- `MenuField(…, none: (value, title), unavailable: [Value: String], problem:)` — the "nothing chosen" entry (first, soft in
  the tile), options shown but not choosable with why (the chosen one stays), a coral line under the tile. Money's
  `CashPrescriptionPicker` draws through it.
- `ModalSection` inside a `FormFlow` leaves out its own rule (`\.inFormFlow`): the flow draws the one between blocks.
