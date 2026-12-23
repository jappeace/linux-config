# Bedtime reminders that only fire while the Steam client runs: a polite
# notification at 21:50, a stern one at 22:00, then an alarm and a bar over
# the game every five minutes until 07:00.
#
# Decision: nag instead of killing Steam at 22:00. A kill throws away unsaved
# progress, and a curfew that frustrating gets switched off within the week
# (Jappie, 23 dec 2026).
#
# Decision: watch the Steam client rather than the session or a single game.
# Films and work after 22:00 are fine, and an open Steam is one click away
# from another round, so the nagging only stops once Steam has exited. Closing
# its window leaves Steam running, and waybar here has no tray to exit it
# from, so the messages name the command that does: steam -shutdown.
#
# Decision: a round every five minutes after 22:00 instead of the ten Jappie
# first named, because he then asked for this stage to be properly annoying.
{ pkgs, lib, ... }:
let
  alarmSound = "${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga";

  # A timer does not start a service that is still running, so a bar left on
  # screen has to be gone before the next five minute tick or that tick's
  # alarm is skipped.
  barSeconds = 290;

  # pgrep exits 1 for "no match" and higher for its own failures; only the
  # first may pass for a closed Steam.
  exitUnlessSteamRuns = ''
    steam_lookup=0
    pgrep --exact steam > /dev/null || steam_lookup=$?
    if [ "$steam_lookup" -eq 1 ]; then
      exit 0
    elif [ "$steam_lookup" -ne 0 ]; then
      echo "pgrep failed with exit code $steam_lookup" >&2
      exit "$steam_lookup"
    fi
  '';

  stages = {
    polite = {
      onCalendar = [ "*-*-* 21:50" ];
      commands = ''
        notify-send "Ten to ten, boss" "Find a save point and wind it down."
      '';
    };

    stern = {
      onCalendar = [ "*-*-* 22:00" ];
      # The alarm runs beside the notification so a broken sound setup cannot
      # hold back the message; the wait still fails the unit for it.
      commands = ''
        pw-play ${alarmSound} &
        alarm=$!
        notify-send --urgency=critical "It's ten o'clock" "Save the game, then exit Steam. Closing the window leaves it running; steam -shutdown ends it."
        wait "$alarm"
      '';
    };

    annoying = {
      onCalendar = [
        "*-*-* 22:05/5"
        "*-*-* 23,00..06:00/5"
      ];
      # The overlay layer is the only one sway draws above a fullscreen game.
      # Message and button are kept short: swaynag cuts off what does not fit
      # beside the button, and the tablet in portrait is about 900 wide.
      commands = ''
        pw-play ${alarmSound} &
        alarm=$!
        bar=0
        timeout ${toString barSeconds} swaynag \
          --layer overlay \
          --type error \
          --font "Georgia 24" \
          --message "$(date +%H:%M) and Steam still runs. Save, steam -shutdown, bed." \
          --dismiss-button "Aye" || bar=$?
        # 124 is timeout removing a bar nobody clicked, the normal end of an
        # ignored round.
        if [ "$bar" -ne 0 ] && [ "$bar" -ne 124 ]; then
          echo "swaynag failed with exit code $bar" >&2
          exit "$bar"
        fi
        wait "$alarm"
      '';
    };
  };

  reminderScript = stage: commands: pkgs.writeShellApplication {
    name = "steam-bedtime-reminder-${stage}";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.libnotify
      pkgs.pipewire
      pkgs.procps
      pkgs.sway
    ];
    text = exitUnlessSteamRuns + commands;
  };

  reminderService = stage: { commands, ... }: {
    description = "Bedtime reminder while Steam runs (${stage})";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe (reminderScript stage commands);
    };
  };

  # Bound to the sway session like dunst: both the notifications and the bar
  # need its display.
  reminderTimer = stage: { onCalendar, ... }: {
    description = "Bedtime reminder while Steam runs (${stage})";
    wantedBy = [ "sway-session.target" ];
    partOf = [ "sway-session.target" ];
    timerConfig.OnCalendar = onCalendar;
  };

  unitName = stage: "steam-bedtime-reminder-${stage}";
in
{
  systemd.user.services = lib.mapAttrs'
    (stage: settings: lib.nameValuePair (unitName stage) (reminderService stage settings))
    stages;

  systemd.user.timers = lib.mapAttrs'
    (stage: settings: lib.nameValuePair (unitName stage) (reminderTimer stage settings))
    stages;
}
