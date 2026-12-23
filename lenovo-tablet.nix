# Machine: Lenovo Yoga 7 2-in-1 Gen 10, 14AKP10, order code 83JRCTO1WWNL2.
# Identify it from a dump before chasing anything: DMI "LENOVO
# 83JR/LNVNB161216", BIOS QXCN20WW 10/09/2025 (QXCN21WW of 2025-10-28
# exists), AMD Ryzen AI 7 350 with Radeon 860M (Strix Point), 6.18 kernel
# since the NixOS 26.05 upgrade of 16 sep 2026. Input hardware as the DSDT
# and dumps of 22/23 sep 2026 name it: touchpad ELAN06FA (04F3:327E) at i2c
# 0x15 on \_SB.I2CD = AMDI0010:03, its interrupt GPIO 9 on \_SB.GPIO;
# touchscreen and pen Wacom WACF2200 (056A:53FD) on \_SB.I2CC = AMDI0010:02;
# EC RAM at 0xFEEC2300, ideapad VPC2004:00 for EC commands; tablet-mode via
# the Yoga WMI (lenovo_ymc). The touchpad saga lives in nix/touchpad*.nix.
  {  pkgs, ... }:
let

  # Push every successful build to the megavid binary cache.
  # Only on this machine — the work machines are used for client projects.
  # The hook appends paths to a queue file and kicks the drain service.
  # The service processes one path at a time, so we never spam the network.
  cacheQueueDir = "/var/lib/nix-cache-queue";

  pushToCacheScript = pkgs.writeShellScript "push-to-binary-cache" ''
    mkdir -p ${cacheQueueDir}
    echo "$OUT_PATHS" >> ${cacheQueueDir}/queue
    ${pkgs.systemd}/bin/systemctl start --no-block nix-cache-push.service
  '';
in
{

  # my son, this is the magic spell that gives you rasberry pi and other aarch
  # buildng magic. use it wisely.
boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # give nix access to private keys
  systemd.services."nix-daemon".serviceConfig = {
    # force git to always use our new key:
    Environment = ''
      GIT_SSH_COMMAND=ssh -i /etc/ssh/nix_flakes_id_rsa -o IdentitiesOnly=yes
    '';
  };
  imports = [
    # Include the results of the hardware scan.
    # note that this is a different device than the lenovo amd
    # the uuid's are different.
    # I accidently bought the same one
    ./hardware/lenovo-tablet.nix
    ./emacs
    ./nix/config.nix
    ./nix/delta-block-bypass.nix
    ./nix/claude-launcher-sudo.nix
    ./nix/environment.nix
    ./nix/email.nix
    ./nix/services.nix
    ./nix/sway.nix
    ./nix/steam-bedtime-reminder.nix
    ./nix/touchpad.nix
    ./nix/touchpad-ssdt.nix
  ];

  # Use the systemd-boot EFI boot loader.
  boot = {
    /*
   solves:

    VirtualBox can't enable the AMD-V extension. Please disable the KVM kernel extension, recompile your kernel and reboot (VERR_SVM_IN_USE).
    Result Code:
    NS_ERROR_FAILURE (0x80004005)
    Component:
    ConsoleWrap
    Interface:
    IConsole {6ac83d89-6ee7-4e33-8ae6-b257b2e81be8}
    */
    blacklistedKernelModules = [ "kvm_amd" "kvm" ];
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
    plymouth = {
      enable = false;
      theme = "spinfinity"; # spinfinity
    };
    # kernelPackages = pkgs.linuxPackages_4_9; # fix supsend maybe?
  };

  environment = {
    systemPackages = [pkgs.gamescope];
    variables = {
  # This is the big one. It tells GTK applications to use
  # modern touch events instead of legacy mouse clicks.
  GDK_CORE_DEVICE_EVENTS = "1";

};
  };

  security.sudo.extraRules = [
    # A systemd store path never matches `sudo poweroff`, see the path
    # Decision in nix/claude-launcher-sudo.nix.
    { groups = [ "wheel" ]; commands = [{ command = "/run/current-system/sw/bin/poweroff"; options = [ "NOPASSWD" ]; }]; }
  ];
  security.sudo.extraConfig = ''
    Defaults        timestamp_timeout=120
  '';
  security.pam = {
    # this doesn't work
    # it's supposed to open my keys automatically with share my user
    # name passphrase,
    # it doesn't.

    # ❯ journalctl --reverse --user -u gpg-agent
    #  journalctl -u display-manager --reverse
    # journalctl -p7 -g pam --reverse

    # also all service names are listed in /etc/pam.d
    # u just pick your display manager I guess
    # read the readme https://github.com/cruegge/pam-gnupg
    # I did that and it still doesn't work.
    # I give up, pam sux

    # services.jappie.enableGnomeKeyring = true;
    # eg see /etc/pam.d/ to figure out service names
    # use the enabled display service
    # services.sddm.gnupg.enable = true;
    # services.sddm.gnupg.storeOnly = true;
    # services.sddm.gnupg.noAutostart = true;
    #     services.sddm.text = ''
    # # Account management.
    # account required pam_unix.so

    # # Authentication management.
    # auth required pam_unix.so nullok  likeauth
    # auth optional /nix/store/54iidsa6kf3wrywvmbn527227a9v63fw-kwallet-pam-5.24.5/lib/security/pam_kwallet5.so kwalletd=/nix/store/5njp31mynfl8jg599qs0gl7bfk11npqf-kwallet-5.93.0-bin/bin/kwalletd5
    # auth optional /nix/store/wlcgls5fk9ln73z2yhpvy1mlimlwl5jd-pam_gnupg-0.3/lib/security/pam_gnupg.so debug store-only
    # auth sufficient pam_unix.so nullok  likeauth try_first_pass
    # auth required pam_deny.so

    # # Password management.
    # password sufficient pam_unix.so nullok sha512

    # # Session management.
    # session required pam_env.so conffile=/etc/pam/environment readenv=0
    # session required pam_unix.so
    # session required pam_loginuid.so
    # session optional /nix/store/9fhmhbfkdcarrl1d75h1zbfsnbmwrw57-systemd-250.4/lib/security/pam_systemd.so
    # session required /nix/store/ih5kdlzypfnsxhpx0dka24yvcr0spqfh-linux-pam-1.5.2/lib/security/pam_limits.so conf=/nix/store/dhkw6agr8cw6n5m6qhqgk272g5yp85yz-limits.conf
    # session optional /nix/store/54iidsa6kf3wrywvmbn527227a9v63fw-kwallet-pam-5.24.5/lib/security/pam_kwallet5.so kwalletd=/nix/store/5njp31mynfl8jg599qs0gl7bfk11npqf-kwallet-5.93.0-bin/bin/kwalletd5

    # session optional /nix/store/wlcgls5fk9ln73z2yhpvy1mlimlwl5jd-pam_gnupg-0.3/lib/security/pam_gnupg.so  no-autostart debug
    #     '';

    # services.systemd-user.gnupg.enable = true;
    # services.systemd-user.gnupg.noAutostart = true;
    # services.systemd-user.gnupg.storeOnly = true;
    # # services.sddm.enableenableKwallet = false;

    loginLimits = [{
      domain = "@users";
      type = "hard";
      item = "data";
      value = "16000000"; # kill process if it goes over this
    }
      {
        domain = "@users";
        type = "soft";
        item = "data";
        value = "8000000"; # notify process if it eats more than 8gig
      }];
  };


  networking = {
    hostName = "lenovo-tablet"; # Define your hostname.
    # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.
    networkmanager.enable = true;
    # these are sites I've developed a 'mental hook' for, eg
    # randomly checking them, even several times in a row.
    # Blocking them permenantly for a week or so gets rid of that behavior
    extraHosts = ''
      0.0.0.0 news.ycombinator.com
      0.0.0.0 www.understandingwar.org
      0.0.0.0 www.reddit.com
      0.0.0.0 www.linkedin.com
    '';
    #   0.0.0.0 discord.com
    #   0.0.0.0 discourse.haskell.org


    # #   0.0.0.0 www.linkedin.com
    #   0.0.0.0 linkedin.com
    # # interfaces."lo".ip4.addresses = [
    #     { address = "192.168.0.172"; prefixLength = 32; }
    # ];

    # lmfao, why do I ope nall this?!
    # firewall.allowedTCPPorts = [ 6868 4713 8081 3000 22 8000];
  };

  # Select internationalisation properties.
  console = {
    # font = "firacode-14";
    keyMap = "us";
  };
  i18n = {
    # consoleFont = "Lat2-Terminus16";
    defaultLocale = "nl_NL.UTF-8";
    supportedLocales = [ "en_US.UTF-8/UTF-8" "nl_NL.UTF-8/UTF-8" ];
    inputMethod = {
      enable = true;
      type = "ibus";
      ibus.engines = [ pkgs.ibus-engines.libpinyin ];
    };
  };

  # Set your time zone.
  # https://en.wikipedia.org/wiki/List_of_tz_database_time_zones
  # time.timeZone = "Europe/Sofia";
  # time.timeZone = "Europe/London";
  time.timeZone = "Europe/Amsterdam";
  # time. timeZone = "Europe/Reykjavik";
  # time.timeZone = "America/New_York";
  # time.timeZone = "US/Central"; # houston

  # List packages installed in system profile. To search, run:
  # $ nix search wget

  hardware.cpu.amd.updateMicrocode = true;

  # # https://github.com/NixOS/nixpkgs/blob/master/nixos/modules/config/qt5.nix
  # qt5 = {
  #   enable = true;
  #   platformTheme = "gnome";
  #   style = "adwaita-dark";
  # };


  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      fira-code
      fira-code-symbols
      inconsolata
      ubuntu-classic
      corefonts
      font-awesome_4
      font-awesome_5
      siji
      jetbrains-mono
      noto-fonts-cjk-sans
      ipaexfont
      helvetica-neue-lt-std
    nerd-fonts.jetbrains-mono
    nerd-fonts.fira-code
    nerd-fonts.ubuntu-mono
    ];
    fontconfig = {
      defaultFonts = {
        # we need to set in in qt5ct as well.
        sansSerif = [ "Noto Sans" ];
        monospace = [ "Fira Code" ];
      };
    };
  };

  hardware.bluetooth.enable = true;
  # supposedly fixes my bleutooth surround sound system.

  # # reverse search sync
  # services.atuin.enable = true;

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      libGL
    ];
  };
  services = {

    blueman.enable = true;

    # factored out because instead of a full graph we describe devices
    # we're conecting with from this device perspective
    syncthing.settings.folders = {
        "/home/jappie/phone" = {
          id = "Phone";
          devices = [
            "work-machine"
            "lenovo-tablet"
            "macbook-2024"
            "phone"
            "pixel"
            "lenovo-amd-2022"
          ];
        };
        "/home/jappie/docs" = {
          id = "docs";
          devices = [
            "work-machine"
            "lenovo-tablet"
            "macbook-2024"
            "lenovo-amd-2022"
          ];
        };
        "/home/jappie/pixel_8_fmnx-photos" = {
          id = "pixel_8_fmnx-photos";
          devices = [
            "work-machine"
            "pixel"
            "lenovo-tablet"
          ];
        };
        "/home/jappie/sm-a515f_nca9-foto's" = {
          id = "sm-a515f_nca9-foto's";
          devices = [
            "work-machine"
            "phone"
            "lenovo-tablet"
          ];
        };
        # Shared client-deliveries inbox (merchant uploads: Elizabeth/kruidje,
        # Ellen/waardegebaar). The vibes runner (jappeace/vibes claude.sh)
        # read-only-mounts this same path into every instance at
        # ~/aanleveringen, so instances can read what lands here.
        "/home/jappie/aanleveringen" = {
          id = "aanleveringen";
          devices = [
            "work-machine"
            "lenovo-amd-2022"
            "lenovo-tablet"
          ];
        };
    };

    logind = {
      # https://www.freedesktop.org/software/systemd/man/logind.conf.html
      # https://man.archlinux.org/man/systemd-sleep.conf.5
      # https://unix.stackexchange.com/questions/620202/how-to-redefine-action-for-power-button-on-nixos
      # https://discourse.nixos.org/t/run-usr-id-is-too-small/4842
      settings.Login = {
        IdleAction = "suspend-then-hibernate";
        IdleActionSec= "5min";
        HandlePowerKey= "ignore";
        RuntimeDirectorySize= "2G";

        # logout after 10 minutes of inactivity
        StopIdleSessionSec = 600;
        HandleLidSwitch = "suspend-then-hibernate";
      };
    };

  };

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.jappie = {
    createHome = true;
    extraGroups = [
      "wheel"
      "video"
      "audio"
      "disk"
      "networkmanager"
      "docker"
      "vboxusers"
      "podman"
    ];
    # openssh.authorizedKeys.keys = (import ./encrypted/keys.nix); # TODO renable
    group = "users";
    home = "/home/jappie";
    isNormalUser = true;
    uid = 1000;
    packages = [
      pkgs.obs-studio
    ];
  };
  users.users.streamer = {
    createHome = true;
    extraGroups = [
      "video"
      "audio"
      "disk"
      "networkmanager"
    ];
    # we only make obs available to the streamer so we don't accidently start it from another user
    packages = [
      pkgs.obs-studio
    ];
    # openssh.authorizedKeys.keys = (import ./encrypted/keys.nix); # TODO renable
    group = "users";
    home = "/home/streamer";
    isNormalUser = true;
  };

  system = {

    # we use NPINS now to upgrade!!
    # we can upgrade per release via
    # npins add github nixos nixpkgs --branch nixos-25.05

    # This value determines the NixOS release with which your system is to be
    # compatible, in order to avoid breaking some software such as database
    # servers. You should change this only after NixOS release notes say you
    # should. # (I never read the comment)
    stateVersion = "25.05"; # Did you read the comment?

    # 🕙 2021-06-13 19:59:36 in ~ took 14m27s
    # ✦ ❯ nixos-version
    # 20.09.4321.115dbbe82eb (Nightingale)

    # 🕙 2021-06-13 22:09:58 in ~
    # ✦ ❯ uname -a
    # Linux work-machine 5.4.72 #1-NixOS SMP Sat Oct 17 08:11:24 UTC 2020 x86_64 GNU/Linux

  };
  powerManagement = {
    enable = true;
    cpuFreqGovernor = "ondemand";
  };

  nix.settings.post-build-hook = "${pushToCacheScript}";

  # Drain the cache push queue one path at a time.
  # Atomically swaps the queue file so new pushes don't get lost.
  systemd.services.nix-cache-push = {
    description = "Push queued nix store paths to binary cache";
    path = [ pkgs.openssh ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "drain-cache-queue" ''
        set -uf
        QUEUE="${cacheQueueDir}/queue"
        WORK="${cacheQueueDir}/queue.work"

        [ -s "$QUEUE" ] || exit 0

        mv "$QUEUE" "$WORK"

        # Expand runtime closures so deps are also checked
        ALL_CLOSURE=""
        while IFS= read -r path; do
          [ -z "$path" ] && continue
          ALL_CLOSURE="$ALL_CLOSURE
$(${pkgs.nix}/bin/nix-store -qR "$path" 2>/dev/null || true)"
        done < "$WORK"
        rm -f "$WORK"

        # Dedup before any IO
        DEDUPED=$(echo "$ALL_CLOSURE" | sort -u | grep '^/nix/store/')

        export NIX_SSHOPTS="-i /home/jappie/.ssh/id_ed25519 -o StrictHostKeyChecking=accept-new"

        echo "$DEDUPED" | while IFS= read -r path; do
          HASH=$(basename "$path" | cut -d- -f1)
          echo "checking https://cache.nixos.org/$HASH.narinfo"
          if ${pkgs.curl}/bin/curl -sf "https://cache.nixos.org/$HASH.narinfo" > /dev/null 2>&1; then
            echo "skipping (on cache.nixos.org): $path" >&2
            continue
          fi
          echo "pushing: $path" >&2
          ${pkgs.nix}/bin/nix copy --to ssh-ng://root@videocut.org $path 2>&1 || \
            echo "WARNING: failed to push $path" >&2
        done
      '';
    };
  };

}
