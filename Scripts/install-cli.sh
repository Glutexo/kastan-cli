#!/bin/sh
set -eu

build_dir=$1
prefix=$2
case "$(uname -s)" in
    Darwin) resource_bundle=kastan-cli_KastanCommandLine.bundle ;;
    Linux) resource_bundle=kastan-cli_KastanCommandLine.resources ;;
    *)
        printf '%s\n' 'The installer supports macOS and Linux.' >&2
        exit 1
        ;;
esac

mkdir -p "$prefix"
prefix=$(cd "$prefix" && pwd -P)
bin_dir="$prefix/bin"
install_root="$prefix/libexec/kastan-cli"
command_path="$bin_dir/kastan"
alias_path="$bin_dir/kaštan"
mkdir -p "$bin_dir" "$install_root"

# Leave unrelated commands untouched, including dangling symlinks.
if [ -e "$alias_path" ] || [ -L "$alias_path" ]; then
    if [ "$(readlink "$alias_path" || :)" != kastan ]; then
        printf 'An existing command is installed at %s. Choose another PREFIX.\n' "$alias_path" >&2
        exit 1
    fi
fi

# Follow the stable command across upgrades, even when only the alias is missing.
install_alias() {
    if [ ! -L "$alias_path" ]; then
        ln -s kastan "$alias_path"
    fi
}

previous_install=
if [ -e "$command_path" ] || [ -L "$command_path" ]; then
    previous_target=$(readlink "$command_path" || :)
    case "$previous_target" in
        "$install_root"/build.????????/kastan)
            previous_install=${previous_target%/kastan}
            case "${previous_install#"$install_root/build."}" in
                *[![:alnum:]]*) previous_install= ;;
            esac
            ;;
    esac
    if [ -z "$previous_install" ]; then
        printf 'An existing command is installed at %s. Choose another PREFIX.\n' "$command_path" >&2
        exit 1
    fi

    if cmp -s "$build_dir/kastan-cli" "$previous_target" &&
        diff -qr "$build_dir/$resource_bundle" "$previous_install/$resource_bundle" >/dev/null 2>&1
    then
        install_alias
        printf 'Kaštan CLI is already current at %s\n' "$command_path"
        exit 0
    fi
fi

new_install=
link_dir=
published=false
cleanup() {
    if [ -n "$link_dir" ]; then
        rm -f "$link_dir/kastan"
        rmdir "$link_dir"
    fi
    if [ "$published" = false ] && [ -n "$new_install" ]; then
        rm -rf "$new_install"
    fi
}
trap cleanup EXIT

new_install=$(mktemp -d "$install_root/build.XXXXXXXX")
chmod 755 "$new_install"
install -m 755 "$build_dir/kastan-cli" "$new_install/kastan"
cp -R "$build_dir/$resource_bundle" "$new_install/"
"$new_install/kastan" --language cs --help >/dev/null

link_dir=$(mktemp -d "$bin_dir/.kastan.XXXXXXXX")
ln -s "$new_install/kastan" "$link_dir/kastan"
mv -f "$link_dir/kastan" "$command_path"
published=true

if [ -n "$previous_install" ]; then
    rm -rf "$previous_install"
fi
install_alias
printf 'Installed Kaštan CLI at %s\n' "$command_path"
