#!/bin/bash
# /usr/bin/brave: Brave's own wrapper, with the flags the user keeps in
# ${XDG_CONFIG_HOME:-~/.config}/brave-flags.conf (one per line; lines
# starting with # are skipped).
conf=${XDG_CONFIG_HOME:-$HOME/.config}/brave-flags.conf
flags=()
if [[ -r $conf ]]; then
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line#"${line%%[![:space:]]*}"}
        [[ -z $line || $line == \#* ]] && continue
        flags+=("$line")
    done <"$conf"
fi
exec /opt/brave-browser/brave-browser "${flags[@]}" "$@"
