_: {
  flake.modules.homeManager.velaris-rustic-backup = {
    pkgs,
    lib,
    config,
    ...
  }: let
    home = config.home.homeDirectory;
    nasHost = "synology1.savannah-basilisk.ts.net";
    stateDir = "${home}/.local/state/rustic-backup";
    logFile = "${home}/Library/Logs/rustic-backup.log";
    # Only nag about an unreachable NAS once backups are this stale
    staleAfterHours = 72;

    sysPath = "/usr/bin:/bin:/usr/sbin:/sbin"; # ssh (opendal sftp), security, osascript, nc, caffeinate
    profileDir = "Library/Application Support/rustic";

    # Hook scripts run as children of rustic (rustic execs them directly, no shell), so they
    # inherit rustic's Full Disk Access responsibility. They live in the read-only nix store.
    hookLib = ''
      set -u
      export PATH=${sysPath}:${lib.makeBinPath [pkgs.rustic pkgs.coreutils]}
      mkdir -p "${stateDir}"
      lastOk="${stateDir}/last-success"
      skipped="${stateDir}/skipped"
      notify() {
        osascript -e "display notification \"$1\" with title \"rustic backup\" subtitle \"$2\" sound name \"Basso\"" || true
      }
      log() { echo "$(date '+%F %T') [hook] $*"; }
    '';

    # run-before: keep awake, wait for NAS. Exiting nonzero aborts the backup and fires run-failed.
    preflight = pkgs.writeShellScript "rustic-preflight" ''
      ${hookLib}
      rm -f "$skipped"
      log "starting scheduled backup (rustic pid $PPID)"
      # Keep the machine from idle-sleeping until rustic ($PPID) exits. fds detached so rustic doesn't wait on it.
      caffeinate -i -w "$PPID" </dev/null >/dev/null 2>&1 &

      # After wake the network/tailscale may not be up yet. Wait up to ~10 min for the NAS.
      for i in $(seq 1 20); do
        if nc -z -G 5 ${nasHost} 22 >/dev/null 2>&1; then exit 0; fi
        sleep 30
      done

      ageHours=$(( ($(date +%s) - $(cat "$lastOk" 2>/dev/null || echo 0)) / 3600 ))
      if [ "$ageHours" -ge ${toString staleAfterHours} ]; then
        log "NAS unreachable; last success ''${ageHours}h ago - notifying"
        notify "NAS unreachable and no successful backup in ''${ageHours}h. See ~/Library/Logs/rustic-backup.log" "Backups are stale"
      else
        log "NAS unreachable; skipping (last success ''${ageHours}h ago)"
      fi
      touch "$skipped"
      exit 1
    '';

    # run-failed: fires for any failure (repo open, password, backup, or preflight skip).
    onFailed = pkgs.writeShellScript "rustic-on-failed" ''
      ${hookLib}
      if [ -e "$skipped" ]; then
        rm -f "$skipped"
        exit 0
      fi
      log "backup FAILED"
      notify "rustic backup failed. See ~/Library/Logs/rustic-backup.log" "Backup failed"
    '';

    # run-after: record success, then forget/prune via the default profile (which has no hooks).
    onSuccess = pkgs.writeShellScript "rustic-on-success" ''
      ${hookLib}
      date +%s > "$lastOk"
      log "backup ok; running forget/prune"
      if ! rustic forget; then
        log "forget/prune FAILED"
        notify "Backup succeeded but forget/prune failed. See ~/Library/Logs/rustic-backup.log" "Prune failed"
        exit 1
      fi
      log "done"
    '';
  in {
    home.packages = [pkgs.rustic];

    home.file."${profileDir}/rustic.toml".text = ''
      # rustic config — managed by nix: modules/apps/velaris-rustic-backup.nix
      # Docs: https://rustic.cli.rs/docs/  |  run `rustic show-config` to verify parsing

      [global]
      log-level = "info"

      [repository]
      # rustic has no native "sftp:host:path" scheme like restic; sftp goes through opendal.
      # opendal's sftp backend shells out to the system `ssh`, so ~/.ssh/config and ssh-agent apply.
      repository = "opendal:sftp"
      # Password from macOS keychain (see setup steps). Item service name: rustic-synology1
      password-command = "security find-generic-password -s rustic-synology1 -a rustic -w"

      [repository.options]
      endpoint = "ssh://${nasHost}"
      user = "pwalsh"
      # Optional if ssh-agent / ~/.ssh/config already supplies the key:
      # key = "/Users/pwalsh/.ssh/CHANGEME_KEY"
      # opendal needs an absolute root. On Synology SFTP, shared folders appear at /<share>,
      # so a "backups" shared folder is usually "/backups/restic". If "backups" lives in your
      # home dir instead, use "/homes/CHANGEME_SYNOLOGY_USER/backups/restic".
      root = "/homes/pwalsh/backups/restic"
      # Strict | Accept | Add — host must already be in known_hosts with Strict
      known_hosts_strategy = "Strict"

      [backup]
      host = "velaris"
      git-ignore = false
      exclude-if-present = [".nobackup", "CACHEDIR.TAG"]
      globs = [
        "!.DS_Store",
        "!**/.Trash",
        "!**/node_modules",
        "!**/target",
        "!**/.direnv",
        "!**/result",
        "!**/@eaDir",
        "!**/.mypy_cache"
      ]

      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Documents"]
      label = "documents"
      globs = [
        "!/Users/pwalsh/Documents/Magic/static/videos"
      ]

      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Notes"]
      label = "notes"

      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Desktop"]
      label = "desktop"
      
      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Downloads"]
      label = "downloads"
      
      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Music"]
      label = "music"
        
      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Pictures"]
      label = "pictures"
        
      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Movies"]
      label = "movies"
          
      [[backup.snapshots]]
      sources = ["/Users/pwalsh/Sync"]
      label = "sync"
          
      [[backup.snapshots]]
      sources = [
        "/Users/pwalsh/Library/Mobile Documents/com~apple~CloudDocs/Notes",
        "/Users/pwalsh/Library/Mobile Documents/com~apple~CloudDocs/Ledger",
        "/Users/pwalsh/Library/Mobile Documents/com~apple~CloudDocs/Keepass",
        "/Users/pwalsh/Library/Mobile Documents/com~apple~CloudDocs/dashboard"
      ]
      label = "icloud"
          
      # [[backup.snapshots]]
      # sources = ["/Users/pwalsh/src"]
      # label = "src"

      [forget]
      keep-daily = 7
      keep-weekly = 4
      keep-monthly = 12
      keep-yearly = 1
      prune = true
    '';

    # Profile used only by the scheduled job: layers hooks on top of rustic.toml, so manual
    # `rustic backup` runs stay hook-free. repository.hooks (not backup.hooks) so failures to
    # open the repo (NAS down, password-command error) still fire run-failed.
    home.file."${profileDir}/velaris-scheduled.toml".text = ''
      # managed by nix: modules/apps/velaris-rustic-backup.nix
      [global]
      use-profiles = ["rustic"]

      [repository.hooks]
      run-before = ["${preflight}"]
      run-after = ["${onSuccess}"]
      run-failed = ["${onFailed}"]
    '';

    launchd.agents.velaris-rustic-backup = {
      enable = true;
      config = {
        # rustic is launched directly so it is the TCC "responsible process": grant Full Disk
        # Access to this rustic binary (re-grant when the rustic store path changes).
        ProgramArguments = ["${pkgs.rustic}/bin/rustic" "-P" "velaris-scheduled" "backup"];
        EnvironmentVariables.PATH = sysPath;
        # Calendar interval (not StartInterval): if asleep at 2:30, runs once on wake.
        StartCalendarInterval = [
          {
            Hour = 2;
            Minute = 30;
          }
        ];
        ProcessType = "Background";
        LowPriorityIO = true;
        Nice = 10;
        StandardOutPath = logFile;
        StandardErrorPath = logFile;
      };
    };
  };
}
