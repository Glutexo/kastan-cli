# 🌰 Kaštan CLI

Search for public-transport connections, station boards, timetables, and service details from macOS, Windows,
or Linux. The CLI uses the [Kaštan Swift library](https://github.com/Glutexo/kastan) and ships with IDOS as its
default data source.

```sh
docker run --rm ghcr.io/glutexo/kastan-cli:latest Praha Brno --time 12:00
```

To build from this checkout with Git and Swift 6.3 or newer, run `swift run kastan-cli --help`.
The [documentation](docs/README.md) covers native installation, all commands, and container use.
