#!/bin/sh
# Copy selected kernel modules and their dependencies into an initramfs.
#
# Usage: stage-initrd-modules.sh <module-dir> <stage-dir> <module>...
#
# <module-dir> is the artifacts directory for one kernel release (for example
# build/kernel-artifacts/7.3.0). Modules are looked up by name without .ko and
# with '-' treated like '_'. Dependencies are extracted from the NUL-separated
# .modinfo strings in each .ko with grep, so no host depmod/kmod is required.
# The load order is written to initrd-modules.order; the initramfs init loads
# that list with insmod before touching the root filesystem.
set -eu
export LC_ALL=C

if [ "$#" -lt 3 ]; then
    echo "usage: $0 <module-dir> <stage-dir> <module>..." >&2
    exit 2
fi

module_dir=$1
stage_dir=$2
shift 2

if [ ! -d "$module_dir" ]; then
    echo "module directory not found: $module_dir" >&2
    exit 1
fi
if ! command -v grep >/dev/null 2>&1; then
    echo "grep not found" >&2
    exit 1
fi

module_dir=$(cd "$module_dir" && pwd)
mkdir -p "$stage_dir"
stage_dir=$(cd "$stage_dir" && pwd)

tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/stage-initrd-modules.XXXXXX")
trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM

(cd "$module_dir" && find . -type f -name '*.ko' -print |
    sed 's|^\./||' | sort) > "$tmpdir/mods"
if [ -s "$tmpdir/mods" ]; then
    :
else
    echo "no kernel modules found in $module_dir" >&2
    exit 1
fi

if [ -f "$module_dir/modules.builtin" ]; then
    cp "$module_dir/modules.builtin" "$tmpdir/builtin"
else
    : > "$tmpdir/builtin"
fi

: > "$tmpdir/requested"
for name in "$@"; do
    printf '%s\n' "$name" >> "$tmpdir/requested"
done

(cd "$module_dir" && sed 's|^|./|' "$tmpdir/mods" |
    xargs -r grep -azH -E '^(depends|alias)=' 2>/dev/null ||
    true) | tr '\0' '\n' > "$tmpdir/meta"

: > "$tmpdir/order"
: > "$tmpdir/modules.dep"
: > "$tmpdir/modules.alias"

count=$(awk \
    -v modsfile="$tmpdir/mods" \
    -v builtinfile="$tmpdir/builtin" \
    -v metafile="$tmpdir/meta" \
    -v reqfile="$tmpdir/requested" \
    -v orderfile="$tmpdir/order" \
    -v depfile="$tmpdir/modules.dep" \
    -v aliasfile="$tmpdir/modules.alias" '
function norm(s,    b) {
    b = s
    sub(/^.*\//, "", b)
    sub(/\.(xz|zst|gz|lz4)$/, "", b)
    sub(/\.ko$/, "", b)
    gsub(/-/, "_", b)
    return b
}
function fail(msg) {
    print msg > "/dev/stderr"
    err = 1
}
function visit(rel,    n, arr, i, depname, deprel) {
    if (rel in seen)
        return
    seen[rel] = 1
    n = split(deps[rel], arr, " ")
    for (i = 1; i <= n; i++) {
        depname = arr[i]
        if (depname == "")
            continue
        if (depname in builtin)
            continue
        if (!(depname in by_name)) {
            fail("missing dependency module " depname " required by " rel)
            continue
        }
        deprel = by_name[depname]
        dep_paths[rel] = dep_paths[rel] " " deprel
        visit(deprel)
    }
    selected[++count] = rel
}
BEGIN {
    while ((getline line < builtinfile) > 0) {
        if (line != "")
            builtin[norm(line)] = 1
    }
    close(builtinfile)

    while ((getline rel < modsfile) > 0) {
        if (rel == "")
            continue
        name = norm(rel)
        if ((name in by_name) && by_name[name] != rel)
            fail("duplicate module name " name ": " rel " and " by_name[name])
        by_name[name] = rel
    }
    close(modsfile)

    while ((getline line < metafile) > 0) {
        colon = index(line, ":")
        if (colon == 0)
            continue
        rel = substr(line, 1, colon - 1)
        entry = substr(line, colon + 1)
        if (substr(rel, 1, 2) == "./")
            rel = substr(rel, 3)
        if (entry ~ /^depends=/) {
            n = split(substr(entry, 9), arr, ",")
            for (i = 1; i <= n; i++) {
                depname = norm(arr[i])
                if (depname != "")
                    deps[rel] = deps[rel] " " depname
            }
        } else if (entry ~ /^alias=/) {
            alias_data[rel] = alias_data[rel] substr(entry, 7) "\n"
        }
    }
    close(metafile)

    while ((getline line < reqfile) > 0) {
        if (line == "")
            continue
        name = norm(line)
        if (name in builtin)
            continue
        if (!(name in by_name)) {
            fail("initrd module not found: " line)
            continue
        }
        visit(by_name[name])
    }
    close(reqfile)
}
END {
    if (err)
        exit 1
    for (i = 1; i <= count; i++)
        print selected[i] > orderfile
    close(orderfile)
    for (i = 1; i <= count; i++) {
        rel = selected[i]
        print rel ":" dep_paths[rel] > depfile
    }
    close(depfile)
    for (i = 1; i <= count; i++) {
        rel = selected[i]
        n = split(alias_data[rel], arr, "\n")
        for (j = 1; j <= n; j++)
            if (arr[j] != "")
                print "alias " arr[j] " " norm(rel) > aliasfile
    }
    close(aliasfile)
    print count
}
' /dev/null)

while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    dir=${rel%/*}
    if [ "$dir" = "$rel" ]; then
        dir=.
    fi
    mkdir -p "$stage_dir/$dir"
    cp -p "$module_dir/$rel" "$stage_dir/$rel"
done < "$tmpdir/order"

cp "$tmpdir/order" "$stage_dir/initrd-modules.order"
cp "$tmpdir/order" "$stage_dir/modules.order"
cp "$tmpdir/requested" "$stage_dir/initrd-modules"
cp "$tmpdir/modules.dep" "$stage_dir/modules.dep"
cp "$tmpdir/modules.alias" "$stage_dir/modules.alias"

for name in modules.builtin modules.builtin.modinfo modules.builtin.alias; do
    if [ -f "$module_dir/$name" ]; then
        cp "$module_dir/$name" "$stage_dir/$name"
    fi
done

printf '%s\n' "$count"
