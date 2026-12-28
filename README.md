# My updated nix config now more 'dendritic'

This is a port of my [previous nix configuration](https://github.com/zmre/nix-config/) to a more modular and more ["dendritic"](https://github.com/mightyiam/dendritic) pattern where every file is a [flake-parts module](https://flake.parts/index.html).  Additionally, I'm using [flake-file](https://github.com/vic/flake-file/) to generate the flake.nix so that I can sprinkle inputs around inside of modules making them more self contained.

I made this port in a fresh repository because the changes are simply too extensive to mess with in a branch.

## Automatic Building

Once first installed, there are aliases to use to deploy and update configs:

* On home-manager only installs (eg, aironcore): `hmswitch` and `hmupdate`
* On linux nixos machines (eg, avalon): `noswitch` and `noupdate`
* On mac machine (eg, attolia): `dwswitch` and `dwupdate`

## Flake File Generation

The flake is now built up from configs that are scattered across modules. This allows flake input specifications to sit with their configuration in a more logical place. To update the flake.nix file, use this command:

`nix run .#write-flake`

But note: this is done for you if you use the automatic switch/update aliases above.

## Manual Building

`nix build '.#nixosConfigurations.avalon.config.system.build.toplevel'`

`nix build '.#darwinConfigurations.attolia.system'`

## Manual Switching

Not sure you need to specify hostname since I think that's the default, but I always have, so here it is:

* `sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake .#$(hostname -s)`
* `home-manager switch --flake .#$(hostname -s)`
* `sudo nixos-rebuild switch --flake .#$(hostname -s)`

## Full Building

## Helpful Nix Command Flags

* `--extra-experimental-features 'nix-command flakes'`
* `--log-format raw` 
* `--verbose` 
* `--show-trace`

## Nix Verify

If you get segfaults, try this:

`nix-store --verify --check-contents --repair`


## Module Architecture

### Module Types

This config uses three distinct module types, each exposed via `flake.*`:

1. **`flake.darwinModules.*`** - nix-darwin system modules (macOS only)
2. **`flake.nixosModules.*`** - NixOS system modules (Linux only)
3. **`flake.modules.homeManager.*`** - home-manager modules (cross-platform)

Then each host needs to reference the modules it wants in two places: home-manager list of modules and the os list of modules, if applicable.

## E-reader Services (avalon)

Audiobookshelf ebooks and reading progress for the CrossPoint e-reader. Defined in `modules/services/opds-abs.nix` and `modules/services/crosspoint-sync.nix`.

| Service                 | E-reader / LAN (by IP)            | Tailnet                                             | Login                   |
| ----------------------- | --------------------------------- | --------------------------------------------------- | ----------------------- |
| OPDS feed (get books)   | `https://192.168.37.10:8093/opds` | `https://avalon.savannah-basilisk.ts.net:8093/opds` | Audiobookshelf account  |
| CrossPoint Sync server  | `https://192.168.37.10:8094`      | `https://avalon.savannah-basilisk.ts.net:8094`      | CrossPoint Sync account |
| CrossPoint Sync web app | `https://192.168.37.10:8094/app/` | `https://avalon.savannah-basilisk.ts.net:8094/app/` | CrossPoint Sync account |

* The reader can't join the tailnet, so it uses the IP addresses. Those have self-signed certs: the reader accepts them, browsers warn.
* On the road, the travel router needs Tailscale with subnet routes accepted, and its own LAN must not be `192.168.37.x`.
* To link Audiobookshelf in the sync web app, use `http://127.0.0.1:7999` as its server URL (both run on avalon).
* New sync accounts need `registration = true` in `crosspoint-sync.nix` and a rebuild. Set it back to `false` afterwards.
