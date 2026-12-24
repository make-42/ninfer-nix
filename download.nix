# Downloads the model and one n-gram table listed in release.json, resuming partial files and
# checking SHA-256. A file whose pinned hash has changed is downloaded again.
{
  lib,
  writeShellApplication,
  curl,
  coreutils,
  modelDir ? "/var/lib/llama-cpp/ninfer",
  ngramTable ? "iq4_nl",
}:
let
  release = lib.importJSON ./release.json;
  fetchCall =
    f:
    "fetch ${
      lib.escapeShellArgs [
        f.repo
        f.file
        f.sha256
      ]
    }";
in
writeShellApplication {
  name = "ninfer-download-qwen4";
  runtimeInputs = [
    curl
    coreutils
  ];
  text = ''
    dir=''${NINFER_MODEL_DIR:-${modelDir}}
    mkdir -p "$dir"

    fetch() {
      local repo=$1 file=$2 sha=$3
      local out="$dir/$file" marker="$dir/$file.sha256"
      local part="$out.''${sha:0:16}.part"
      if [[ -f $out ]]; then
        if [[ -f $marker && $(<"$marker") == "$sha" ]] || echo "$sha  $out" | sha256sum -c --status; then
          echo "$sha" > "$marker"
          echo "Already present: $out"
          return
        fi
        echo "Pinned hash changed, downloading again: $file"
      fi
      curl -L --fail -C - -o "$part" "https://huggingface.co/$repo/resolve/main/$file"
      echo "$sha  $part" | sha256sum -c -
      mv "$part" "$out"
      echo "$sha" > "$marker"
    }

    ${fetchCall release.model}
    ${fetchCall release.tables.${ngramTable}}
  '';
}
