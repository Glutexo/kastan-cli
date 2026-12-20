# Kaštan CLI

[← Documentation](README.md)

Kaštan CLI provides personal, low-frequency IDOS queries from a terminal. Swift builds an executable named
`kastan-cli`, and the container runs it as `kastan`. It supports macOS,
Windows, and Linux, with the exception of direct calendar opening, which is available only on macOS.

## Requirements and Building

A prebuilt AMD64 and ARM64 Linux image is available for users who have Docker but do not need a local Swift
toolchain. The [container guide](containers.md#cli-image) documents direct commands, tags, and persistent aliases.
The source builds below remain the supported route for native macOS, Windows, and Linux executables.

Kaštan requires Git and Swift 6.3 or newer. Download Swift only from the
[official Swift installation page](https://www.swift.org/install/); development snapshots are not required.

### macOS

Install Apple's command-line developer tools if necessary:

```sh
xcode-select --install
```

Install the latest stable Swift release with Swiftly:

```sh
curl -O https://download.swift.org/swiftly/darwin/swiftly.pkg
installer -pkg swiftly.pkg -target CurrentUserHomeDirectory
~/.swiftly/bin/swiftly init --quiet-shell-followup
. "${SWIFTLY_HOME_DIR:-$HOME/.swiftly}/env.sh"
hash -r
```

These commands are also available in the [official macOS instructions](https://www.swift.org/install/macos/).
Clone and build Kaštan after verifying the tools:

```sh
swift --version
git --version
git clone https://github.com/Glutexo/kastan-cli.git
cd kastan-cli
swift build -c release --product kastan-cli
swift test
"$(swift build -c release --show-bin-path)/kastan-cli" --help
```

The package declares macOS 12 as its minimum deployment target.

### Windows

This installation route requires Windows 10 version 1809 or newer and WinGet. Enable **Developer Mode** in
Windows Settings, then install the Visual Studio C++ toolchain, Windows SDK, and stable Swift toolchain from
PowerShell:

```powershell
winget install --id Microsoft.VisualStudio.2022.Community --exact --force --custom "--add Microsoft.VisualStudio.Component.Windows11SDK.22621 --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.VC.Tools.ARM64" --source winget
winget install --id Swift.Toolchain --exact --source winget
```

See the official [WinGet](https://learn.microsoft.com/en-us/windows/package-manager/winget/),
[Developer Mode](https://learn.microsoft.com/en-us/windows/advanced-settings/developer-mode), and
[Swift for Windows](https://www.swift.org/install/windows/) instructions if a prerequisite is missing. Close
and reopen PowerShell after installation, then build Kaštan:

```powershell
swift --version
git --version
git clone https://github.com/Glutexo/kastan-cli.git
Set-Location kastan-cli
swift build -c release --product kastan-cli
swift test
$binPath = swift build -c release --show-bin-path
& "$binPath\kastan-cli.exe" --help
```

### Linux

Swiftly supports Ubuntu, Debian, Fedora, Red Hat Enterprise Linux, and Amazon Linux. On Ubuntu or Debian,
install the download and verification tools first:

```sh
sudo apt update
sudo apt install -y curl ca-certificates gnupg tar git
```

Install the latest stable Swift release:

```sh
curl -O https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz
tar zxf swiftly-$(uname -m).tar.gz
./swiftly init --quiet-shell-followup
. "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
hash -r
```

See the [official Linux instructions](https://www.swift.org/install/linux/) for distribution-specific
dependencies, then clone and build Kaštan:

```sh
swift --version
git --version
git clone https://github.com/Glutexo/kastan-cli.git
cd kastan-cli
swift build -c release --product kastan-cli
swift test
"$(swift build -c release --show-bin-path)/kastan-cli" --help
```

All query, alias, and output-format commands build on all three platforms. On Windows and Linux, use
`kastan detail '<reference>' --format ics` to export a calendar file.

### Install on Your PATH

On macOS and Linux, build and install the release executable and its language resources with Make.

```sh
make install-cli
kastan
```

The installer creates `~/.local/bin/kastan` and a relative symlink `kaštan` pointing to `kastan` in the
same directory. Include `~/.local/bin` in your `PATH` to run either spelling from any directory.
Run `make install-cli` again after updating the checkout or to restore a missing symlink. Set
`PREFIX` to another directory if you want to install into a different `bin` directory.

## Commands

Run `kastan` without arguments to see the commands and their descriptions in three groups.

- Search for journeys and station boards with `connections`, `departures`, `arrivals`, and `station-timetables`.
- Look up timetables, places, and journey details with `timetables`, `suggest`, [`detail`](#journey-and-service-details), [`calendar`](#service-operating-calendar), and `delay-history`.
- Manage saved stop names with `aliases`.

The Help section below the list shows both ways to get more information.
Run `kastan --help` for the command list and shared options. For a specific command’s syntax and options,
run `kastan <command> --help`, for example `kastan departures --help`.

```sh
swift run kastan-cli
swift run kastan-cli --help
swift run kastan-cli station-timetables --help
```

Help groups options by purpose and wraps at 80 columns by default. Set `COLUMNS` to fit a different terminal width.
Lists of values pair each command-line spelling with a description. In a command's help, the `--timetable`
entry lists each timetable ID and its [shortcuts](#city-shortcuts) before the name, for example
`idsjmk, jmk, brno, bm – IDS JMK / Brno`. Run `kastan timetables --help` for the shortcut rules
or `kastan timetables` for the full list. The connection command's `--help` entry shows how to list
filters for a timetable.

### Places and Stations

Use `suggest` to find places by name. Add `--stations-only` to search the selected data source's
stations and stops directly. In IDOS this uses the same catalog as place type filters on the departure board.

```sh
swift run kastan-cli suggest Praha
swift run kastan-cli suggest Svinov --timetable ostrava
swift run kastan-cli suggest 'Frýdek-Místek (obec)' -T vlaky
swift run kastan-cli suggest --stations-only Praha
swift run kastan-cli suggest --stations-only Svinov -T ostrava -l 5
swift run kastan-cli suggest --stations-only 'Frýdek-Místek (stanice)' -T vlaky
```

Both forms of `suggest` return matches in the `suggestions` JSON array. For compatibility, the old
`stations` alias still returns the `stations` array. When migrating a script to `suggest --stations-only`,
update the JSON key as well.

In IDOS, a type qualifier or `--place-type` filters the results of either search before the result limit
is applied. For example, `--stations-only` includes both railway stations and public transport stops.
Add `--place-type only:station` to keep just railway stations.

Use `--place-type only:<type>` to keep selected types or `--place-type exclude:<type>` to omit them. Repeat
the option with the same operation to list several types. The options accept `station`, `stop`, `municipality`,
`borough`, `address`, `accessible-entrance`, and the Czech or English type labels shown in IDOS descriptions.

```sh
swift run kastan-cli suggest Frýdek-Místek -T vlaky --place-type only:station
swift run kastan-cli suggest Frýdek-Místek -T vlaky --place-type exclude:municipality --place-type exclude:borough
```

The filter applies to names looked up by `suggest`, `connections`, `departures`, `arrivals`,
`station-timetables`, and `aliases add`. It combines with type qualifiers in parentheses. Saved aliases
and exact selections copied from the list already identify their place.

### Connections

Search with named options, positional endpoints, or a route expression:

```sh
swift run kastan-cli connections --from Praha --to Brno --time 12:00
swift run kastan-cli connections --from "Frýdek-Místek" --to Ostrava --timetable odis
swift run kastan-cli connections frýdek-místek ostrava
swift run kastan-cli connections Praha Brno --time 12:00
swift run kastan-cli connections "Praha → Brno"
swift run kastan-cli Praha→Brno
```

With two separate places, you can put a known timetable ID or alias before them. For example,
`kastan vlaky Praha Brno` and `kastan connections vlaky Praha Brno` both mean
`kastan Praha Brno -T vlaky`. With just two arguments, Kaštan treats both as places.
Use `-T` for custom IDOS slugs, route expressions, or named endpoints.

Kaštan sends plain origin, destination, and via names directly to IDOS. You can enter a city name even
when a railway station has the same name. IDOS decides how to interpret it. If you get no connections,
use `suggest` to check the available names and types.

To select a specific type of place, use a qualifier. For example, `Frýdek-Místek (stanice)`, `Frýdek-Místek stanice`,
`Frýdek-Místek, stanice`, and `Frýdek-Místek s` select the railway station. The qualifier accepts Czech and English
labels, including `stanice` / `station`, `zastávka` / `stop`, and `obec` / `municipality`.
Run `connections --help` for examples under `--from`, `--to`, and `--via`.

If a qualifier or `--place-type` still leaves several matches, copy the option and value shown under the
intended result, for example `--from 'Frýdek-Místek (stanice)'`. If several places share a name and type,
Kaštan shows a separate value for each match. Keep the same `--source` and
`--timetable`. With positional arguments, replace the ambiguous name with the quoted value.

Connection searches support the complete library journey-option contract. For example:

```sh
swift run kastan-cli connections Praha Brno --direct
swift run kastan-cli connections Praha Brno --via Pardubice --via Olomouc
swift run kastan-cli connections Praha Brno --time 15:00 --arrival
swift run kastan-cli connections Praha Brno --max-transfers 0
swift run kastan-cli connections Praha Brno --min-transfer-time -1 --max-transfer-time 360
swift run kastan-cli connections Praha Brno --transport-mode only:regional-train --transport-mode only:long-distance-bus
swift run kastan-cli connections 'Nemocnice Motol' Bořislavka --timetable pid --transport-mode only:city-metro
swift run kastan-cli connections Praha Brno --carrier 'only:České dráhy' --carrier only:RegioJet --line exclude:R19
swift run kastan-cli connections Praha Brno --wheelchair-accessible-connections-only true
swift run kastan-cli connections Praha Košice --timetable vlaky --bed-or-couchette-preference use
swift run kastan-cli connections Praha Brno --timetable vlaky --trains-without-compulsory-reservation-only true
swift run kastan-cli connections Praha Brno --limit 3
```

Every library option has a stable English CLI spelling:

| CLI option | Value and behavior |
| --- | --- |
| `--direct`, `--only-direct`, `-x` | Flag that returns direct connections only. |
| `--via`, `-V` | Via place; repeat the option to preserve an ordered list. |
| `--transport-mode` | `only:<mode>` or `exclude:<mode>`; repeat it to combine detailed means-of-transport rules. |
| `--carrier` | `only:<name>` or `exclude:<name>`; repeat it to list multiple carriers. |
| `--line` | `only:<name>` or `exclude:<name>`; repeat it to list multiple line numbers or names. |
| `--max-transfers`, `-X` | Non-negative maximum number of transfers, including zero. |
| `--min-transfer-time`, `-M` | Minimum transfer time in minutes. Use `-1` to explicitly select the timetable standard. Omit the option to use the IDOS form default, which may be the standard or a fixed number of minutes. |
| `--max-transfer-time` | Non-negative maximum transfer time in minutes. |
| `--max-walking-time` | Non-negative walking-transfer limit in minutes. |
| `--max-city-walking-time` | Separate non-negative walking-transfer limit where Urban Public Transport is available. |
| `--walk-to-nearby-stops` | `true` or `false`; controls walking to a nearby stop at the beginning or end. |
| `--same-name-walking-transfers-only` | `true` or `false`; limits walking transfers to stops with the same name. |
| `--wheelchair-accessible-connections-only` | `true` or `false`; limits results to wheelchair-accessible connections. |
| `--low-floor-connections-only` | `true` or `false`; limits results to low-floor connections. |
| `--prefer-trains-over-buses` | `true` or `false`; prefers trains over bus alternatives. |
| `--train-connections-for-wheelchair-passengers` | `true` or `false`; applies the train-only wheelchair-passenger filter. |
| `--train-connections-for-passengers-with-children` | `true` or `false`; applies the train-only passengers-with-children filter. |
| `--connections-for-passengers-with-bicycles` | `true` or `false`; applies the bicycle filter to trains and buses. |
| `--prefer-busy-routes` | `true` or `false`; prefers routes served more frequently. |
| `--bed-or-couchette-preference` | `no-limitation`, `use`, or `do-not-use`; available only for compatible train timetables. |
| `--trains-without-compulsory-reservation-only` | `true` or `false`; limits train journeys to services without compulsory seat reservations. |

Repeat `--transport-mode` to select several modes, but use one operation throughout a request: `only` and `exclude`
are mutually exclusive. Repeated `only` values form the permitted union; repeated `exclude` values are all removed
from the complete catalog. The grouped mode values are:

- Trains: `highest-quality-train`, `higher-quality-train`, `interregional-train`, and `regional-train`.
- General: `bus`, `ship`, and `other`.
- Buses: `local-bus`, `long-distance-bus`, and `international-bus`.
- City transport includes `city-tram`, `city-bus`, `city-cableway`, `city-trolleybus`, `city-metro`,
  `city-regional-bus`, `city-accessible-line`, `city-ship`, `city-night-bus`, `city-night-tram`,
  `city-replacement-bus`, `city-school-bus`, `city-contract-bus`, `city-rail-replacement`, `city-train`,
  `city-replacement-tram`, `city-regional-night-bus`, `city-other`, and `city-demand-responsive`.

Repeat `--carrier` or `--line` once per item and use the same operation within each list. The carrier and line lists
choose their operations independently. Quote a value that contains spaces.

Omitting a value-backed option preserves the IDOS default. Kaštan checks the supplied options and transport modes
against the selected timetable's published IDOS form before submitting the search. If a choice is unavailable, the
command reports which option or mode the timetable does not support.

Kaštan asks IDOS for later connections until the requested limit is reached or no more results are available.

#### Filters for a Timetable

Run `connections --help` for the connection search syntax and options. Add `--timetable` or `-T` to see which
filters the selected timetable supports and which values it accepts for `--transport-mode`. This view uses the
same group headings and option descriptions as the command help. Each listed transport-mode value has a
localized description.

```sh
swift run kastan-cli connections --help --timetable pid
swift run kastan-cli connections -h -T vlaky --language cs
```

For IDOS, Kaštan reads the timetable's current search form. The command needs no endpoints and only loads the
filter information. It shows published defaults in parentheses for transfer and walking limits and the bed or
couchette preference where available. Run `--help` for the command list and shared options.

### Journey and Service Details

Add `--detail` to show commands you can copy and run. Each command uses the name you invoked,
such as `kastan` or `kaštan`. Commands appear in cyan, without a label or icon. With `--plain`
they appear without color and include `--plain`. JSON keeps the references as data.

| Where the command appears with `--detail` | What it opens |
| --- | --- |
| Below the journey time in a search result | [The whole journey](#connection-details), including transfers |
| Below a line in search results or journey details | [The complete route of that service](#service-details) on the selected date |
| In departure or arrival results | [The complete route of one service](#service-details) on the selected date |
| Below the operating days in service details | [The service calendar](#service-operating-calendar) |

For either compact reference or a full IDOS connection URL, you can omit the command name
and run `kastan '<reference>'`. Use `detail` explicitly for a custom timetable ID, a reference
that matches a saved stop alias, or a quoted [service ID from JSON](#service-details).

```sh
kastan detail '<reference>'
kastan '<reference>' --format json
kastan detail '<reference>' --format ics > journey.ics
kastan detail '<reference>' -c
```

Use `--format ics` to export a calendar file or, on macOS, `-c` (`--add-to-calendar`) to open
the calendar import. Choose one calendar action per invocation.

#### Connection Details

```sh
kastan connections Praha Brno --timetable vlaky --limit 1 --detail
kastan vlaky Praha Brno --limit 1 --detail
kastan detail 'vlaky:abc.123'
kastan detail 'vlaky:abc.123' --detail
```

Replace `vlaky:abc.123` with the whole reference from your search, including the timetable
prefix. You can use a [shortcut](#city-shortcuts) for the prefix, so `kaštan 'v:abc.123'` opens
the same connection. Keep everything after the first colon unchanged. The shortcut also works
with `delay-history`. JSON output uses the full timetable ID.

The connection reference has the form `<timetable>:<p>`, where `p` is the value from the IDOS permanent link.
It carries the whole itinerary and can be copied to another machine. Kaštan uses the current output
language when it opens the link. When IDOS supplies a permanent link, `--detail` prints a `kastan detail`
command in text, Markdown, and HTML. You can also pass the full IDOS URL from `shareURL` directly.

Both `connections --detail` and the shorthand search above show a separate `kastan detail` command
for each non-walking leg with a dated service ID. These references use `@` between the date and time.
Kaštan builds them without extra requests, even when IDOS supplies no link for the whole journey.
When opening a journey, use `kastan detail '<reference>' --detail` or `kastan '<reference>' --detail`
to show these links. They stay hidden by default, even with `--verbose`.

In search JSON, `--detail` adds available references to `connections[].detailReference` for the whole
journey and `connections[].legs[].detailReference` for each linked service. Raw IDs remain available.

Text, Markdown, and HTML list each leg's boarding, intermediate, and alighting stops with their scheduled
times when IDOS supplies them. Human-readable dates spell out the weekday and month in the output language.
Use `--verbose` (`-v`) to show each service's full route, with a continuous line marking the section from
boarding to alighting. It also shows the full six-digit bus line number when IDOS supplies it, for example
`Bus 980 (863980)`, and reports when the full route, basic fares, or traffic restrictions are unavailable.
Only verbose output includes basic fares and carrier details, including contact links. Traffic restrictions
and other notes remain visible by default. Basic fares are grouped by journey section, with one line per
tariff. Fare descriptions use en dashes
between parts and keep hyphens within names and zone numbers. JSON retains the original wording.
Each tariff and note has an emoji for
its category. General notes follow any published fares and traffic restrictions directly. Use `--plain`
to hide the markers.

Journey detail JSON returns the compact reference as `id`, its `timetable`, and arrays for
`fares`, `trafficRestrictions`, and `information`. With `--detail`, the result also includes a top-level
`legs` array if at least one service link is available. Read each link from `legs[].detailReference`. Fare entries contain
`section` and `tariffs`. Notes contain
`text` and a `links` array with `label` and `url` fields. Empty arrays mean IDOS supplied no entries.
The calendar-import confirmation in JSON contains `reference`, `timetable`, and `path`.

#### Service Operating Calendar

Use `calendar` to see when one service runs. Copy the dated link containing `@` from
`departures --detail`, `arrivals --detail`, or an individual leg of `connections --detail`.
A whole journey can include several services with different operating days, so its link is
not accepted. You can also quote the service ID from JSON and supply `-T` if it lacks a timetable.

```sh
kastan departures -T vlaky 'Praha hl.n.' --detail
kastan calendar 'vlaky:1-252877-18.12.2026@08:01:00'
kastan calendar 'vlaky:1-252877-18.12.2026@08:01:00' --detail
kastan calendar 'vlaky:1-252877-18.12.2026@08:01:00' --verbose
kastan calendar 'vlaky:1-252877-18.12.2026@08:01:00' --plain
kastan calendar 'vlaky:1-252877-18.12.2026@08:01:00' -d 24.12.2026
kastan calendar '1-252877-18.12.2026 08:01:00' -T vlaky --date 2026-12-24 -o json
```

Replace the example link or ID with one from your search. Keep the date in the link unchanged.
Text, Markdown, and HTML show the month and year of the date in the service link or ID.
Weeks start on Monday. Use `--verbose` (`-v`) to see all available months, including when
the provider has no data for the selected month. The verbose view adds the timetable name
and the first and last stops of the service below the heading. If the route is unavailable,
only the timetable name appears on that line.

Only the verbose monthly view includes a legend for operating status and date markers.
Use `-d` or `--date` to check one day. With `-v -d`, the heading still includes the
timetable and route, and the single-day result has no grid or legend.
In the monthly grid, square brackets mark the selected date from the service link or ID,
and parentheses mark today. For example, `[17]+` means the service runs on the selected
17th, and `(19)−` means it does not run today, the 19th. If both dates match, only square
brackets appear. These markers stay visible with `--plain`. By default the selected date
also appears in bold. With `-d`, the requested date appears in bold instead.
Below the grid, **Today** gives the current date in the provider's time zone and the service
status, even when today falls outside the displayed month. **Selected day** shows the date
from the link and its status. When the dates match, only **Today** appears.
Use `--detail` to print a `kastan calendar` command below each summary. Each command keeps the
original service reference and adds `-d` with the date to check. If both dates match, only one
command appears. With `-d` and `--detail` together, the requested date and today's date appear
as commands below the single-day result. These commands work independently of `--verbose`.
Use `--plain` to keep the labels and status markers without color,
bold dates or emoji.
`+` means the service runs, `−` means it does not run, and `?` means the information is unavailable.
The terminal shows these states in green, red and gray respectively, including in the legend and
single-day results.
Dates outside the returned calendar also give an unavailable result. Kaštan uses the published
operating days and makes no guesses from service notes. If IDOS cannot supply the calendar,
the command reports an error. For an iCalendar event, use `detail --format ics`.

JSON returns `serviceID`, `name`, `timetable`, and a chronological `days` array with all published
days regardless of `--verbose`, or one entry when `-d` is used. `--detail` leaves JSON unchanged.
Each entry contains a `date` object with `year`, `month`, and `day`, plus
a `status` of `runs`, `doesNotRun`, or `informationUnavailable`. All three are successful lookups.

#### Delay History

`delay-history` accepts the whole journey reference from `connections --detail` or a full IDOS
connection URL. Individual service references containing `@` are unsupported.

```sh
swift run kastan-cli delay-history '<reference>'
swift run kastan-cli delay-history '<reference>' --format json
```

The report shows daily departure and arrival delays for each leg, measured at the boarding and
alighting stops. `0 min` means the service was on time. A dash means IDOS did not report a value.
Dates spell out the weekday and month using the day supplied by IDOS, which does not include a year.
Some legs have no history. When IDOS explicitly reports that the vehicle's position is unavailable
and supplies no report, the leg is marked as unavailable. If a leg's report fails to load,
the other reports are still shown.

The report supports text, Markdown, HTML, and JSON. JSON returns the compact `reference`, the
`timetable`, and the ordered `legs`. Each leg has a `number` and a `status` of `available`,
`unavailable`, or `failed`. For an available leg, `history` contains `departureStop`,
`arrivalStop`, and `days`. Each day has a `date` as shown by IDOS, plus `departureDelay` and
`arrivalDelay` in minutes where available.

### Departures and Arrivals

Use `departures` for services leaving a stop and `arrivals` for services reaching it.
Both commands accept the same options. `arrivals --departure` (`-p`) shows the same board as
`departures`. Likewise, `departures --arrival` (`-a`) shows the same board as `arrivals`.
Use only one of the two flags per search.

```sh
swift run kastan-cli departures frýdek-místek
swift run kastan-cli departures fm "Frýdek,Na Veselé"
swift run kastan-cli arrivals fm "Frýdek,Na Veselé"
swift run kastan-cli arrivals fm "Frýdek,Na Veselé" --departure
swift run kastan-cli frýdek-místek --arrival
swift run kastan-cli departures --station 'Frýdek-Místek (stanice)' --timetable vlaky
swift run kastan-cli 'Frýdek-Místek (stanice)' --timetable vlaky
swift run kastan-cli departures --station "Ostrava,Hrabůvka,Benzina" --timetable odis --time 16:00
swift run kastan-cli departures --station "Ostrava,Hrabůvka,Benzina" --timetable odis --arrival
swift run kastan-cli "Ostrava,Hrabůvka,Benzina" --timetable odis --time 16:00
```

With either command, you can put a known timetable ID, name or shortcut before the station.
For example, `kastan departures fm "Frýdek,Na Veselé"` is equivalent to
`kastan departures -T fm "Frýdek,Na Veselé"`. A single argument always names the station.
Use `-T` for custom IDOS slugs or when specifying the station with `--station` or `--from`.
Without a command name, two positional arguments select a connection between two places.

Both commands return the same JSON structure. The `departures` array contains the results.
`request.isArrival` is `true` for arrivals and `false` for departures, including when a flag changes the mode.

Use `--detail` with either command or the single-station shorthand to get a reference for each
dated IDOS service. Kaštan builds it from a valid service ID by replacing the space between the
date and time with `@`. This requires no extra network request. The `--verbose` flag independently
adds information such as the full bus line number, which may require a lookup.

```sh
kastan departures fm "Frýdek,Na Veselé" --detail -l 3
kastan arrivals fm "Frýdek,Na Veselé" --detail --verbose
kastan "Frýdek,Na Veselé" -T fm --detail
```

Run the command under a departure or arrival to [open the service route](#service-details).
In Markdown and HTML, copy it from the last column. JSON retains
`departures[].id` and adds `departures[].detailReference` when available with `--detail`.
If an older station-board link fails, rerun the board search with `--detail` to get a dated
reference. [Connection links](#connection-details) from `connections` are unchanged.

Kaštan sends plain station names directly to IDOS for both departures and arrivals. You can narrow the
search with a place type qualifier or `--place-type`. If the board is empty, check the available names
with `suggest --stations-only`. If several stops match an explicit filter, use the `--station`
argument shown under the intended stop.

In the shorthand form, a hyphen can be part of a name or separate two places. Kaštan treats a saved
alias or an exact station name such as `Frýdek-Místek` as a station board. It checks the IDOS station
catalog to distinguish a name from a route such as `Praha-Brno`. Use `departures`, `arrivals` or `connections` to
choose the search explicitly and skip this check.

### Station Timetables

Search the third IDOS mode, **Station Timetables**, for an MHD or integrated-transport line and direction:

```sh
swift run kastan-cli station-timetables --line 154 --from "Strašnická" --to "Sídliště Libuš" --timetable pid
swift run kastan-cli station-timetables -L 154 -f 'Strašnická (zastávka)' -t 'Sídliště Libuš (zastávka)' -T pid
swift run kastan-cli station-timetables -L "Bus 154" -f "Strašnická" -t "Sídliště Libuš" -T pid
swift run kastan-cli station-timetables -L "Bus 154" -f "Strašnická" -t "Sídliště Libuš" -T pid --whole-week
swift run kastan-cli station-timetables -L "Bus 301" -f "Řepiště,,U kříže" -t "Místek,Riviéra" -T odis -u "Frýdek-Místek"
```

`--from` selects the stop whose departures are displayed, while `--to` selects the line direction.
Kaštan sends both names directly to IDOS. If you add `stanice` / `station` or `zastávka` / `stop`,
Kaštan first looks up the qualified name within the selected line and municipality.
IDOS reports a single stop type for line lookups, so `--place-type` treats `station` and `stop` as equivalent here.
The result includes the complete route with minute offsets, tariff zones, and platforms or stands, departures grouped by
service day and hour, lockout status, keyed explanations for markers used beside concrete departures, and general
notes. Human-readable output places explanations directly after the schedules and keeps notes at the very bottom.
Platform legends are attached directly to their route stops instead of being repeated as notes.
`station-timetable` is accepted as a singular command alias.
The built-in integrated-system catalog mirrors the current IDOS choices: `pid`, `idsjmk`, `odis`, `idol`, `idsok`,
`iredo`, `duk`, `idpk`, `idzk`, and `ideska`. Select one of these or an MHD catalog for unambiguous line results.
For a catalog with local networks, `--municipality` / `-u` selects the municipality used for line and stop
suggestions. The choices and defaults follow the corresponding IDOS Station Timetable forms:

| Timetable | Municipalities | Default |
| --- | --- | --- |
| ODIS | Bruntál, Český Těšín, Frýdek-Místek, Havířov, Karviná, Krnov, Nový Jičín, Opava, Orlová, Ostrava, Studénka, Třinec | Ostrava |
| IDOL | Česká Lípa, Jablonec nad Nisou, Liberec, Turnov | Česká Lípa |
| IDSOK | Hranice, Olomouc, Prostějov, Přerov, Šumperk, Zábřeh | Hranice |
| IREDO | Dvůr Králové nad Labem, Chrudim, Náchod, Přelouč, Rychnov nad Kněžnou, Týniště nad Orlicí, Vrchlabí | Dvůr Králové nad Labem |
| DÚK | Bílina, Děčín, Chomutov, Klášterec nad Ohří, Most-Litvínov, Roudnice nad Labem, Teplice, Ústí nad Labem, Varnsdorf | Ústí nad Labem |
| IDPK | Domažlice, Klatovy, Plzeň, Rokycany, Stříbro, Tachov | Plzeň |
| IDZK | Uherské Hradiště, Vsetín | Uherské Hradiště |
| IDESKA | České Budějovice, Český Krumlov, Jindřichův Hradec, Milevsko, Písek, Strakonice, Tábor, Vimperk | České Budějovice |

Names are case- and diacritic-insensitive, and short IDOS identifiers such as `FM`, `DvurKral`, `UL`, or `CesBud`
are also accepted. Omitting the option uses the listed IDOS default. Supplying a municipality for a timetable
without that chooser is rejected before a network request.

### Service Details

Run the `kastan detail` command shown with `--detail` for a journey leg or a station board entry.
These examples open the same service using its full timetable ID or the [shortcut](#city-shortcuts)
`fm`. Replace the reference with one from your results.

```sh
kastan detail frydekmistek:0-1066-17.12.2026@11:07:00
kaštan fm:0-1066-17.12.2026@11:07:00
```

For compact references, `--detail` includes the command to reopen the service above the route.
JSON returns `service` and `detailReference`.

You can also pass a raw service ID to `detail`. Copy `departures[].id` from `departures` or
`arrivals` JSON, or `connections[].legs[].id` from a connection search. Keep the space between
the date and time and quote the entire ID. If the ID lacks a timetable prefix, supply `-T`.

```sh
kastan detail 'frydekmistek:0-1066-17.12.2026 11:07:00'
kastan detail '0-1066-17.12.2026 11:07:00' -T fm --format json
```

With a raw ID, `detail` shows the service ID and returns the `service` object in JSON.
Scripts should treat connection, service, and departure IDs as opaque values.

Service details include all stops supplied by IDOS, arrival and departure times, tariff zones, platforms or
tracks, distance, stop notes, and service information. In terminal output, each stop starts with its
number and a 📍 marker. Times appear before the stop name.
In `11:53 → 12:04 Praha hl.n.`, the train arrives at 11:53 and departs at 12:04.
If both times are the same, Kaštan shows the time once. By default, the tariff zone and symbols for
common stop notes follow the name. The distance appears under the stop number. The platform or track
lines up with the time across the entire route.

```text
25. 📍 14:57 Náměstí Republiky 1-2 🚉
14 km  nástupiště D
```

In this example, `1-2` is the tariff zone and 🚉 marks a train transfer. Notes without a specific symbol
keep their full text. Use `--plain` to hide the pins and read all notes as text. Stop numbers remain visible.
With `--verbose` (`-v`), the distance appears below the stop number alongside labelled details and full notes.
When IDOS lists operating days, `--detail` adds a command to open the service calendar immediately
below the last operating rule in text, Markdown and HTML. This works independently of `--verbose`.
With `--plain`, it appears as plain text and includes `--plain` so the calendar uses the same style.

```text
📅 jede v X
   kastan calendar odis:2-6919-17.12.2026@14:53:00
```

Markdown and HTML show the map in the column heading. JSON stores the zone value (for example, `1-2`) in `tariffZone` and keeps the
transfer text in `notes`.

Text, Markdown, and HTML round distances to the nearest kilometre by default, with half kilometres
rounded up. Use `--verbose` (`-v`) to keep the published decimal places. For example, `6 km` becomes
`6,019 km` in Czech or `6.019 km` in English when IDOS supplies that precision. JSON keeps the original value.

Human-readable details mark service metadata and every
information line with a semantic emoji for details such as replacement buses, sleeping and couchette cars,
through coaches, train-designation changes, first-class availability and second-class-only restrictions,
onboard amenities, accessibility including low-floor vehicles, family and bicycle services, tickets, baggage,
passenger and reservation restrictions, cancellation policies, routes including skipped-stop instructions,
carriers, and operating rules. Carrier details appear only with `--verbose` (`-v`). IDOS contact rows
are recognized from their `name; address[; phone]` structure.
Dining and bistro cars are visually distinct from lighter refreshment trolley or vending-machine service.
Tickets accepted from integrated transport systems are distinct from carrier fares and broader fare conditions.
Warning headings use ⚠️, and instructions to book stops marked with a phone symbol use 📞.
Tariff measures use 🎫. Zone descriptions between stops use 🗺️ and appear indented under the heading
in text, Markdown, and HTML. The grouping remains visible with `--plain`. JSON keeps the original lines.
Uncategorized information keeps its full text and uses a generic information marker.

## Output Formats

Data and alias commands support `text`, `markdown`, `html`, and `json`; text is the default. HTML output is a
self-contained UTF-8 document with the same localized semantic labels, transport symbols, line colors, and
result details as the other human-readable formats. Redirect it to a file to open the result in a browser or
use it as a rich message body. `detail --format ics` exports the linked itinerary or dated
service as iCalendar. On macOS, `detail --add-to-calendar` opens it in the system calendar
application. Human-readable text in either calendar form follows the selected CLI language.

```sh
swift run kastan-cli suggest Praha --format json
swift run kastan-cli connections Praha Brno --format markdown
swift run kastan-cli connections Praha Brno --format html > connections.html
swift run kastan-cli connections Praha Brno --plain
swift run kastan-cli connections Praha Brno --verbose
swift run kastan-cli detail '<reference>' --format ics > connection.ics
swift run kastan-cli detail '<reference>' --add-to-calendar
swift run kastan-cli departures --station Praha --format json
swift run kastan-cli station-timetables -L 154 -f "Strašnická" -t "Sídliště Libuš" -T pid --format markdown
swift run kastan-cli timetables --format json
```

Text retains IDOS line colors as ANSI colors. Markdown and HTML retain them as portable inline styles.
Use `--plain` before or after any command to omit colors, emoji and emphasis on times and dates
in results, help and errors. Terminal output contains no ANSI styling. Markdown and HTML
keep their document structure.

JSON and iCalendar exports retain their data. Terminal lists have a blank line after their heading
and between numbered results.

HTML escapes values received from IDOS before placing them in the document. Each connection heading shows
its departure time, arrival time, and duration when available. It includes the route's stop names when
the first and last legs don't already show both endpoints. With `--verbose`, labels for direct and shortest
connections follow the time summary. The output also shows tariff zones, platforms, carriers, and delay
information when IDOS supplies them. In
verbose terminal output, each leg shows the departure and arrival stops on separate lines, with tariff zones
and platform details indented below the stop they belong to. The verbose terminal output of `departures` and `arrivals`
also puts the tariff zone and platform on separate indented lines below each result.
With `--verbose`, the text, Markdown, and HTML results of `connections`, `departures`, and `arrivals` show the full bus line
number when IDOS supplies it, for example `Bus 980 (863980)`.
Human-readable results use 🗺️ for tariff zones, 🏢 for carriers, and ⏱️ for delays. Table headings
carry the same markers. An unknown transport mode uses a generic route marker. Text output expands a compact
railway value such as `2/3` to localized `platform 2 track 3`, while JSON, Markdown, and HTML retain the original
compact value in their structured fields or table cells. Known Czech and English
IDOS on-time and delayed arrival or departure states follow the selected language in text, Markdown, and HTML,
while JSON exposes the original stable fields without relying on presentation styling. Connection-leg and
station-board JSON also includes each compact IDOS service-information item with its complete text and classified
category when available.

Successful commands write to standard output and exit with status 0. Errors, including ambiguous places and network
failures, write to standard error and exit with status 1. Errors use the selected output format. For example, JSON
errors contain an `error` field, while iCalendar export errors use plain text. This lets you redirect the result to
a file or pipe it to another command while keeping diagnostics separate. Network, provider, and file errors use
the selected language. An unexpected system error includes its diagnostic domain and numeric code.

```sh
swift run kastan-cli connections Praha Brno --format json > connections.json
```

## Common Options

`--verbose` (`-v`) adds information to the result. `--detail` adds commands you can run next.
Use either option independently or combine them. Commands appear on separate lines in cyan,
without icons or prompts. With `--plain`, the commands include `--plain` and use no color.

| Command | Additional information with `--verbose` | Commands with `--detail` |
| --- | --- | --- |
| `timetables` | Timetable count and available municipalities for local networks | Search filters for each timetable |
| `suggest`, `stations` | Available coordinates, selection ID and any distinct selected name | Departures and arrivals for stations and stops |
| `connections` | Journey labels, full bus numbers, zones, platforms, carriers and delays | Journey and service details |
| `departures`, `arrivals` | Full bus numbers, zones, platforms, carriers and delays | Details of each dated service |
| `station-timetables` | Stop count and number of departures per schedule | Departures and arrivals at the selected stop, retaining the requested date |
| `detail` for a journey | Full routes, fares, carriers and missing data notices | Delay history and details of individual services |
| `detail` for a service | Published distance precision, carriers and full terminal stop notes | Reopen a compact reference and check the calendar when operating days are listed |
| `calendar` | Route, timetable, all available months and legend | Date checks for today and the selected day |
| `delay-history` | Highest recorded departure and arrival delay per leg, excluding missing values | Open the original journey |
| `aliases list`, `aliases add` | Timetable ID and shortcuts | Departures and arrivals using the saved alias |

These options also apply to shorthand searches. `aliases remove` and `aliases path` accept neither
option. JSON keeps structured data and never includes shell commands. For journey and board
results, `--detail` adds the available references documented above.

Common short switches are `-f` (`--from`), `-t` (`--to`), `-s` (`--station`), `-L` (`--line`), `-T`
(`--timetable`), `-u` (`--municipality`), `-d` (`--date`), `-m` (`--time`), `-w` (`--whole-week`), `-a` (`--arrival`), `-p`
(`--departure`), `-V` (`--via`), `-x` (`--direct`),
`-c` (`--add-to-calendar`), `-v` (`--verbose`), `-X` (`--max-transfers`), `-M`
(`--min-transfer-time`), `-o` (`--format`), and `-l` (`--limit`).
The remaining connection-search controls are long-only and are listed in [Connections](#connections).

Short flags can be combined. For example, `-vx` is the same as `-v -x`; an option with a value can end the
group, as in `-vxT odis`.

Options that take a value accept both `--option value` and `--option=value`. Use the attached form for
non-numeric values starting with a hyphen. Kaštan rejects unknown options and missing values.
`--date` / `-d` accepts `d.m.yyyy` or `yyyy-mm-dd`. `--time` / `-m` accepts `h:mm`.
IDOS searches start at the current date and time by default. The `arrivals` command uses arrival time.
Connections and departure boards use departure time by default. The default output format is `text`.
`--limit` / `-l` accepts a positive integer. Its defaults are 8 for `suggest`, 5 for
`connections`, and 10 for both `departures` and `arrivals`.
Help shows concrete defaults in parentheses where the options are listed. Use timetable-specific help to see the
defaults IDOS publishes for that timetable.

## Language

Human-readable text, Markdown, help, and errors are available in English and Czech. Kaštan selects a supported
system language and falls back to English. Override it with `--language en`, `--language cs`, or `--lang`:

```sh
swift run kastan-cli --language cs --help
swift run kastan-cli connections Praha Brno --lang en
```

Regional identifiers such as `en-US`, `cs-CZ`, and `cs_CZ.UTF-8` are accepted. Command and option names, JSON
keys, and domain values remain language-independent. The selected language also applies to iCalendar text and
recognized labels in IDOS place descriptions, such as the type of place and district. Place names and other free-form
descriptions are displayed as supplied by IDOS.

## Stop Aliases

Store personal station aliases together with their timetable:

```sh
swift run kastan-cli aliases add frydek --station 'Frýdek-Místek (stanice)' --timetable vlaky
swift run kastan-cli aliases add home --station "Frýdek,Na Veselé" --timetable odis
swift run kastan-cli aliases add work --station "Ostrava,Hrabůvka,Benzina" --timetable odis
swift run kastan-cli aliases list
swift run kastan-cli aliases remove home
swift run kastan-cli aliases path
```

Use aliases as endpoints and via places in `connections`, as the station in `departures` or `arrivals`, or as the
stop and direction in `station-timetables`:

```sh
swift run kastan-cli connections home→work --time 16:00
swift run kastan-cli departures --station work --time 16:00
```

When saving an alias, Kaštan still checks for ambiguous station names so you can choose the intended stop.
When you qualify a place with its type, Kaštan saves the exact station selection for `connections`, `departures`, and `arrivals`.
When all aliases use the same timetable, Kaštan selects it automatically. A timetable specified before the
places or with `--timetable` must match every used alias. Each saved alias stays bound to its data source and
stable timetable identifier. Kaštan refreshes its display name from the active catalog and refuses to send
an alias to another source. The default database is `~/.config/kastan/aliases.json`. Set `KASTAN_ALIAS_DATABASE`
to use a different JSON file.

## Timetables

The default is `vlakyautobusymhdvse`, called **All timetables** by English IDOS. With `-T` or
`--timetable`, you can use an ID, a shortcut, a Czech or English name from `kastan timetables`,
or a custom IDOS URL slug. Names work in either output language. Case and diacritics are optional.

Quote names containing spaces. For city timetables, `Žďár nad Sázavou`, `MHD Žďár nad Sázavou`
and `Urban Public Transport Žďár nad Sázavou` all select the same timetable. You can also put
a quoted catalog name before two places in a connection search or before the station in `departures` or `arrivals`.

You can also type the first letters of each word in order. For example, `kastan 'vla aut' Praha Brno`
selects **Vlaky + autobusy**. Use `-T 'ž n s'`, `-T 'z n s'` or `-T 'ž sá'` for **Žďár nad Sázavou**.
You can omit connecting words such as `nad`, `na` and `a`. Exact IDs, names and shortcuts take
precedence, so `vla` still selects Vlašim. If several names match, Kaštan lists the choices.

```sh
kastan Praha Brno -T 'Vlaky + autobusy'
kastan suggest Nádraží --timetable 'Žďár nad Sázavou'
swift run kastan-cli connections Praha Beroun --timetable pid
swift run kastan-cli connections Ostrava "Frýdek-Místek" --timetable odis
swift run kastan-cli timetables
```

For IDOS, Kaštan accepts these case-insensitive shortcuts before two places in a connection search,
before the station in `departures` or `arrivals`, and anywhere you can use `-T` or `--timetable`.

| Czech | English | Timetable ID | Example |
| --- | --- | --- | --- |
| `v` | `t` | `vlaky` | `kastan v Praha Brno` |
| `a` | `b` | `autobusy` | `kastan a Praha Brno` |
| `va`, `av` | `tb`, `bt` | `vlakyautobusy` | `kastan va Praha Brno` |
| `vše` | `all` | `vlakyautobusymhdvse` | `kastan vše Praha Brno` |

You can also type `vse` without diacritics. Both `kastan Praha Brno -T vse` and `kastan all Praha Brno`
search all timetables.

The built-in catalog includes 118 IDOS timetables, including 104 standalone Urban Public Transport city catalogs.
Prague is represented by `pid`. The historical slug `vlakyautobusymhd` resolves to All timetables. Run `timetables`
to list every current built-in slug and display name.

### City shortcuts

Like `--help`, `kastan timetables` lists the ID and shortcuts before the name, for example
`idsjmk, jmk, brno, bm – IDS JMK / Brno`. In Markdown and HTML tables the ID and shortcuts share
the first column. JSON keeps the original IDs and names.

City shortcuts follow the same rules. For example, `kastan departures Praha Muzeum` searches
the Praha + PID timetable, while `kastan Praha Brno` searches between two cities.

All 104 urban transport timetables have a short spelling. Many use a two-letter district code.
Kaštan shows Czech diacritics in the list. You can type either `žr` or `zr` for Žďár nad Sázavou,
`dč` or `dc` for Děčín, and `šu` or `su` for Šumperk.
For multiword names, try the initials with or without the preposition or conjunction. Case and
diacritics are optional, so `ÚnL`, `unl`, `ÚL` and `ul` all select Ústí nad Labem.

| Timetable | Short spellings |
| --- | --- |
| Praha + PID | `pid`, `praha`, `pha` |
| IDS JMK / Brno | `idsjmk`, `jmk`, `brno`, `bm` |
| Ostrava | `ov`, `ova` |
| Havířov | `ha`, `hav` |
| Frýdek-Místek | `fm` |
| Český Těšín | `čt`, `ct` |
| Nové Město na Moravě | `nmnm`, `nmm` |
| Zlín a Otrokovice | `zl`, `zao`, `zo` |
| Žďár nad Sázavou | `žr`, `zr`, `žns`, `zns`, `žs`, `zs` |

If you enter `vm` or `kno`, Kaštan lists the matching cities and their unambiguous shortcuts.
Use `val` for Valašské Meziříčí, `vel` for Velké Meziříčí, `klá` for Klášterec nad Ohří and
`kos` for Kostelec nad Orlicí.

Three shorter spellings already identify other timetables. `kv` selects Karlovy Vary, `ko` selects
Kolín and `ml` selects Mariánské Lázně. Use `knv` for Kralupy nad Vltavou and `mal` for Most a Litvínov.

## Data Source

Select a registered provider by its stable ID with the global `--source` option. Both separated and attached forms
are accepted, and the option may appear before or after the command:

```sh
swift run kastan-cli --source idos connections Praha Beroun
swift run kastan-cli timetables --source=idos
```

When the registry contains one regular provider, `--source` is optional and Kaštan uses that provider by default.
The shipped registry currently has only IDOS as a regular provider, so omitting the option selects `idos`. Once two
or more regular providers are available, every command must select one explicitly. `--help` and `--version` remain
available without a source; provider-neutral help then lists the regular IDs and marks `--source` as required.

Kaštan also ships a deterministic mock source for automated tests. It is deliberately absent from the regular source
list, never becomes the default, and does not make `--source` mandatory while IDOS remains the only regular provider.
Tests can select it explicitly without making a network request:

```sh
swift run kastan-cli --source mock timetables --format json
```

An unknown ID or a missing option value produces a localized error that lists the regular provider IDs.
Every connection-specific option is accepted only when the selected provider advertises the corresponding
`TransitConnectionOption` for the selected timetable; otherwise Kaštan reports a localized error before making a
provider request. The exhaustive CLI-to-library mapping is checked by tests so adding a future library option cannot
silently leave the command-line interface incomplete.

`CommandRunner` depends on the provider-neutral `TransitDataSourceRegistry`, resolves timetables from the selected
provider's catalog, and checks the capability required by a command or native export. This composition boundary lets
a future built-in provider reuse CLI parsing and presentation without imitating IDOS identifiers.
`CommandRunner` itself remains an implementation detail of the executable rather than a public library API.

For compatibility with the existing CLI and its structured output, timetable catalog and alias fields continue to
call the provider-owned timetable identifier a `slug`. A non-IDOS provider can use any value in that field; Kaštan
preserves its display name instead of applying IDOS catalog localization to a coincidentally matching identifier.

Kaštan is intended for low-frequency personal use. Changes to IDOS HTML or its internal JSONP suggestion
endpoint can require parser updates.
