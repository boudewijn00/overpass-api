#!/bin/sh
set -eu

merge_input_pbfs() {
  if [ "${OVERPASS_AUTO_MERGE_PBFS:-true}" = "false" ]; then
    return
  fi

  input_dir="${OVERPASS_PBF_INPUT_DIR:-/input/pbfs}"
  output_file="${OVERPASS_MERGED_PBF_PATH:-/db/merged.osm.pbf}"

  if [ ! -d "$input_dir" ]; then
    echo "Missing PBF input directory: $input_dir" >&2
    exit 1
  fi

  set --

  if [ -n "${OVERPASS_PBF_FILES:-}" ]; then
    old_ifs="$IFS"
    IFS=','
    for selected_file in ${OVERPASS_PBF_FILES}; do
      [ -n "$selected_file" ] || continue

      case "$selected_file" in
        /*)
          resolved_file="$selected_file"
          ;;
        *)
          resolved_file="$input_dir/$selected_file"
          ;;
      esac

      if [ ! -f "$resolved_file" ]; then
        echo "Configured PBF file not found: $resolved_file" >&2
        exit 1
      fi

      case "$resolved_file" in
        *.pbf|*.osm.pbf)
          set -- "$@" "$resolved_file"
          ;;
        *)
          echo "Configured file is not a .pbf: $resolved_file" >&2
          exit 1
          ;;
      esac
    done
    IFS="$old_ifs"
  else
    while IFS= read -r file; do
      [ -n "$file" ] || continue
      set -- "$@" "$file"
    done <<EOF
$(find "$input_dir" -maxdepth 1 -type f \( -name '*.pbf' -o -name '*.osm.pbf' \) | sort)
EOF
  fi

  if [ "$#" -eq 0 ]; then
    echo "No .pbf files found in $input_dir" >&2
    exit 1
  fi

  mkdir -p "$(dirname "$output_file")"
  rm -f "$output_file"

  if [ "$#" -eq 1 ]; then
    osmium cat -o "$output_file" "$1"
  else
    osmium merge "$@" -o "$output_file"
  fi

  if [ "${OVERPASS_MERGE_SORT:-true}" = "true" ]; then
    sorted_output="${output_file}.sorted.osm.pbf"
    osmium sort "$output_file" -o "$sorted_output"
    mv -f "$sorted_output" "$output_file"
  fi
}

fix_overpass_permissions() {
  if [ "${OVERPASS_FIX_PERMISSIONS:-true}" = "false" ]; then
    return
  fi

  # The upstream image can leave the named volume root as 0700 after init.
  # fcgiwrap serves queries as a different user, so it needs directory traversal
  # permission to reach the Overpass dispatcher sockets in /db/db.
  i=0
  while [ "$i" -lt "${OVERPASS_FIX_PERMISSIONS_ATTEMPTS:-900}" ]; do
    if [ -e /db/init_done ] && [ -S /db/db/osm3s_osm_base ]; then
      chmod 755 /db /db/db
      return
    fi
    i=$((i + 1))
    sleep "${OVERPASS_FIX_PERMISSIONS_SLEEP:-2}"
  done
}

merge_input_pbfs
fix_overpass_permissions &
exec /docker-entrypoint.sh "$@"
