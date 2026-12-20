# Kaštan CLI Container Image

[← Documentation](README.md)

`ghcr.io/glutexo/kastan-cli` runs on AMD64 and ARM64 Linux. Use `latest` for the newest stable release,
a full version such as `0.20.0` for a fixed release, or a minor-version tag such as `0.20` for compatible patch
updates. The rolling `main` tag tracks the default branch and `sha-<commit>` identifies its exact source revision.

The container runs as the unprivileged numeric user `65532` and includes the CA certificates and libraries
required to reach IDOS over HTTPS.
Add `--detail` to a connection search or station board, then pass the [reference](cli.md#journey-and-service-details)
to `detail` to open the entire itinerary or one dated service. Containers run on Linux, so use
`--format ics` and redirect the calendar to a host file.

## CLI Image

Run CLI arguments directly after the image name:

```sh
docker run --rm ghcr.io/glutexo/kastan-cli:latest Praha Brno --time 12:00 --detail
docker run --rm ghcr.io/glutexo/kastan-cli:latest departures --station Praha --detail --format json
docker run --rm ghcr.io/glutexo/kastan-cli:latest detail '<reference>' --format ics > journey.ics
docker run --rm ghcr.io/glutexo/kastan-cli:latest --language cs --help
```

Each container is otherwise ephemeral. Mount a named volume at `/home/kastan/.config` to preserve stop aliases
between commands:

```sh
docker volume create kastan-config
docker run --rm \
  --volume kastan-config:/home/kastan/.config \
  ghcr.io/glutexo/kastan-cli:latest \
  aliases add home --station "Frýdek,Na Veselé" --timetable odis
docker run --rm \
  --volume kastan-config:/home/kastan/.config \
  ghcr.io/glutexo/kastan-cli:latest \
  aliases list
```

Alternatively, mount one host file and set `KASTAN_ALIAS_DATABASE` to its in-container path. The
[complete CLI guide](cli.md) documents all commands, output formats, aliases, and timetables.

## Local builds

Build and smoke-test the image from the repository root:

```sh
make test-container-images
```

The default local name is `kastan-cli:local`. Set `CLI_IMAGE`, `CONTAINER_VERSION`, or
`CONTAINER_REVISION` to override its name and build metadata. Docker can also build the image directly with
`docker build --tag kastan-cli:local .`.
