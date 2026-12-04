{ pkgs, lib, ... }:

# Decision: a month of sent mail per business address lands in
# ~/aanleveringen/emails/<account>/ as .eml files, so the agents (which mount
# ~/aanleveringen read-only) can see what went out instead of asking Jappie to
# paste it; they copy what is worth keeping into the jappiesoft repo. Done with
# a small imaplib script rather than a second mbsync channel: mbsync would pull
# the whole Sent history on its first run and has no age-based expiry
# (MaxMessages is a count), and Gmail's Sent folder name follows the account
# language, which the script finds through the \Sent flag instead. It runs only
# on panorama-tower, where the instances live, so two machines never write the
# same syncthing folder, and as a system service so it needs no login session.
let
  archiveDays = 30;
  archiveRoot = "/home/jappie/aanleveringen/emails";

  sentMailArchive = pkgs.writers.writePython3Bin "sent-mail-archive" { }
    (builtins.readFile ./sent-mail-archive.py);

  # The zoho hosts repeat the business entry in email.nix. Zoho's Sent folder
  # is named explicitly because its \Sent flag has not been checked.
  accounts = {
    jappiesoft = {
      host = "imappro.zoho.eu";
      user = "hallo@jappiesoftware.com";
      passwordFile = "/run/agenix/mail-business";
      folderArguments = [ "--folder" "Sent" ];
    };
    webwinkelverhuis = {
      host = "imap.gmail.com";
      user = "jappie@webwinkelverhuis.nl";
      passwordFile = "/run/agenix/mail-webwinkelverhuis";
      folderArguments = [ ];
    };
  };

  archiveService = name: account: {
    description = "Copy the last ${toString archiveDays} days of ${account.user} Sent mail to aanleveringen";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      User = "jappie";
      ExecStart = lib.escapeShellArgs ([
        "${sentMailArchive}/bin/sent-mail-archive"
        "--host" account.host
        "--user" account.user
        "--password-file" account.passwordFile
        "--target" "${archiveRoot}/${name}"
        "--days" (toString archiveDays)
      ] ++ account.folderArguments);
    };
  };

  archiveTimer = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
    };
  };
in
{
  # Encrypted only to panorama-tower's host key and kept out of this public
  # repo, like the other mail secrets in email.nix.
  age.secrets.mail-webwinkelverhuis = {
    file = "/home/jappie/docs/email/secrets/mail-webwinkelverhuis.age";
    owner = "jappie";
  };

  systemd.services = lib.mapAttrs'
    (name: account: lib.nameValuePair "sent-mail-archive-${name}" (archiveService name account))
    accounts;

  systemd.timers = lib.mapAttrs'
    (name: _: lib.nameValuePair "sent-mail-archive-${name}" archiveTimer)
    accounts;
}
