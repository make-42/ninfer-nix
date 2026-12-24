# ninfer-nix

A Nix flake that serves Qwen4-35B-A3B on a single RTX 3090 with
[NInfer-all](https://github.com/iamwavecut/ninfer-all), a fork of
[NInfer](https://github.com/Neroued/ninfer) that supports Ampere GPUs.

It uses the fork's prebuilt Linux binaries, so nothing is compiled. A scheduled GitHub Action
keeps them up to date.

## Requirements

- NixOS on x86_64 with the NVIDIA driver enabled
- An RTX 3090 or another 24 GB card with `sm_86`
- About 31 GiB of SSD space for the default model files

## Install

Add the input to your system `flake.nix` (replace `YOUR_USER`):

```nix
inputs.ninfer = {
  url = "github:YOUR_USER/ninfer-nix";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

Import the module in a NixOS module that receives `inputs` through `specialArgs`:

```nix
{ inputs, ... }:
{
  imports = [ inputs.ninfer.nixosModules.default ];
  services.ninfer.enable = true;
}
```

Rebuild, then download the model:

```bash
sudo nixos-rebuild switch --flake .
sudo ninfer-download-qwen4
```

For a private repository, Nix needs a GitHub token in `access-tokens`, or use
`git+ssh://git@github.com/YOUR_USER/ninfer-nix`.

## Turning it on and off

| Method | On | Off |
|---|---|---|
| llama-swap | first request to `qwen4-35B-ninfer` | 30 minutes idle, or `curl http://127.0.0.1:9292/unload` |
| Manual service (port 8991) | `sudo systemctl start ninfer` | `sudo systemctl stop ninfer` |

The llama-swap entry is added to `services.llama-swap`, which you enable yourself. The `curl`
command assumes port 9292. Starting the manual service asks llama-swap to unload first, but a
later llama-swap request would compete with it for VRAM.

## Options

All options are under `services.ninfer`.

| Option | Default | Meaning |
|---|---|---|
| `enable` | `false` | Install NInfer and the download command |
| `modelDir` | `/var/lib/llama-cpp/ninfer` | Where the model files live (use an SSD) |
| `ngramTable` | `"iq4_nl"` | `iq4_nl` (10.7 GiB), `q8_0` (20.3 GiB) or `bf16` (38.1 GiB, recommended by NInfer-all) |
| `contextSize` | `131072` | Maximum tokens per request |
| `modelName` | `"qwen4-35B-ninfer"` | Model ID and llama-swap key |
| `extraArgs` | `[ ]` | Extra `ninfer-serve` arguments |
| `llamaSwap.enable` | `true` | Register with llama-swap |
| `llamaSwap.upstreamPort` | `8992` | Loopback port used by llama-swap |
| `standalone.enable` | `true` | Define `ninfer.service` |
| `standalone.port` | `8991` | Port of that service |
| `package` | this flake's package | Override the binary |

After changing `ngramTable`, rebuild and run the download command again.

## Updates

`.github/workflows/update.yml` runs daily and on demand. When NInfer-all publishes a newer
release, it:

1. Reads the CUDA 12.9 package checksums and the model hashes for that release.
2. Builds the package, checks that the runtime's libraries resolve and that the flags this
   module passes still exist.
3. Commits the new `release.json` without asking.

CI has no GPU, so **inference is not tested**. A release can pass and still fail on your card.

Your system keeps the revision in its own `flake.lock` until you move it:

```bash
nix flake update ninfer
sudo nixos-rebuild switch --flake .
sudo ninfer-download-qwen4   # does nothing unless the model files changed
```

### Rolling back

Boot the previous NixOS generation, or restore your earlier `flake.lock` and rebuild. To stay on
a known good version, pin the input to a commit: `github:YOUR_USER/ninfer-nix/<commit>`.

### Trust

Updates run third-party binaries that nobody here has reviewed. The checksums detect a corrupted
or altered download, not a malicious release. To review before updating, disable the workflow and
run `python3 update.py` yourself.

### If updates stop

- A failed run means the release layout, model catalog or a flag changed. Check the Actions log.
- GitHub disables scheduled workflows in public repositories after 60 days without activity.
  Re-enable it from the Actions tab.
- If the push is refused, allow "Read and write permissions" under
  Settings > Actions > General, or adjust branch protection.
