"""Keep the last days of one account's Sent folder as .eml files.

Contract: the server is only examined, never changed. Each message becomes
<local time>-<uidvalidity>-<uid>.eml in the target directory; files of that
shape older than the window are deleted, anything else there is left alone.
Any failure (login, missing folder, bad response) exits non-zero.
"""
import argparse
import datetime
import imaplib
import os
import re
import time

LIST_LINE = re.compile(
    rb'^\((?P<flags>[^)]*)\) (?:"[^"]*"|NIL) (?P<name>.+)$'
)
ARCHIVE_FILE = re.compile(
    r"^(?P<stamp>\d{4}-\d{2}-\d{2}T\d{6})"
    r"-(?P<validity>\d+)-(?P<uid>\d+)\.eml$"
)
STAMP_FORMAT = "%Y-%m-%dT%H%M%S"
# IMAP dates need English month names; strftime("%b") follows the locale.
IMAP_MONTHS = (
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
)


def parse_arguments() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True)
    parser.add_argument("--user", required=True)
    parser.add_argument("--password-file", required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--days", type=int, required=True)
    parser.add_argument(
        "--folder",
        help="Sent folder name; without it the folder flagged \\Sent is used",
    )
    return parser.parse_args()


def read_password(path: str) -> str:
    with open(path, encoding="utf-8") as handle:
        password = handle.read().rstrip("\r\n")
    if password == "":
        raise SystemExit(f"password file {path} is empty")
    return password


def check(response: tuple, what: str) -> list:
    status, data = response
    if status != "OK":
        raise SystemExit(f"IMAP {what} failed: {status} {data!r}")
    return data


def quote_mailbox(name: str) -> str:
    if name.startswith('"'):
        return name
    escaped = name.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def parse_list_entry(entry) -> tuple[list[bytes], str]:
    """Return the flags and mailbox name of one LIST response entry."""
    # imaplib returns a name sent as an IMAP literal as (header, name),
    # where the header ends in "{length}" instead of the name.
    header = entry[0] if isinstance(entry, tuple) else entry
    match = LIST_LINE.match(header)
    if match is None:
        raise SystemExit(f"unexpected LIST line: {entry!r}")
    if isinstance(entry, tuple):
        name = entry[1].decode("utf-8")
    else:
        name = match.group("name").decode("utf-8")
    return match.group("flags").split(), name


def find_sent_folder(connection: imaplib.IMAP4_SSL) -> str:
    names = []
    for entry in check(connection.list(), "LIST"):
        # After each literal imaplib adds the rest of that line, which for
        # LIST is empty, as an entry of its own.
        if entry == b"":
            continue
        flags, name = parse_list_entry(entry)
        names.append(name)
        if b"\\Sent" in flags:
            return name
    raise SystemExit(f"no folder flagged \\Sent among {names}")


def select_read_only(connection: imaplib.IMAP4_SSL, folder: str) -> str:
    check(connection.select(quote_mailbox(folder), readonly=True), "EXAMINE")
    _, values = connection.response("UIDVALIDITY")
    if not values or values[0] is None:
        raise SystemExit(f"server gave no UIDVALIDITY for {folder}")
    return values[0].decode("ascii")


def imap_date(day: datetime.date) -> str:
    return f"{day.day:02d}-{IMAP_MONTHS[day.month - 1]}-{day.year}"


def uids_since(connection: imaplib.IMAP4_SSL, day: datetime.date) -> list:
    data = check(
        connection.uid("SEARCH", None, "SINCE", imap_date(day)), "SEARCH"
    )
    return data[0].decode("ascii").split()


def fetch_message(
    connection: imaplib.IMAP4_SSL, uid: str
) -> tuple[datetime.datetime, bytes]:
    data = check(
        connection.uid("FETCH", uid, "(INTERNALDATE BODY.PEEK[])"), "FETCH"
    )
    for part in data:
        if isinstance(part, tuple):
            stamp = imaplib.Internaldate2tuple(part[0])
            if stamp is None:
                raise SystemExit(f"no INTERNALDATE for uid {uid}")
            moment = datetime.datetime.fromtimestamp(time.mktime(stamp))
            return moment, part[1]
    raise SystemExit(f"no message body for uid {uid}")


def archived_keys(target: str) -> set:
    keys = set()
    for name in os.listdir(target):
        match = ARCHIVE_FILE.match(name)
        if match is not None:
            keys.add((match.group("validity"), match.group("uid")))
    return keys


def write_atomically(target: str, name: str, content: bytes) -> None:
    partial = os.path.join(target, f".{name}.part")
    with open(partial, "wb") as handle:
        handle.write(content)
    os.replace(partial, os.path.join(target, name))


def expire(target: str, cutoff: datetime.datetime) -> int:
    removed = 0
    for name in os.listdir(target):
        match = ARCHIVE_FILE.match(name)
        if match is None:
            continue
        stamp = datetime.datetime.strptime(match.group("stamp"), STAMP_FORMAT)
        if stamp < cutoff:
            os.remove(os.path.join(target, name))
            removed += 1
    return removed


def main() -> None:
    arguments = parse_arguments()
    os.makedirs(arguments.target, exist_ok=True)
    now = datetime.datetime.now()
    cutoff = now - datetime.timedelta(days=arguments.days)

    connection = imaplib.IMAP4_SSL(arguments.host, 993)
    check(
        connection.login(
            arguments.user, read_password(arguments.password_file)
        ),
        "LOGIN",
    )
    folder = arguments.folder or find_sent_folder(connection)
    validity = select_read_only(connection, folder)
    known = archived_keys(arguments.target)

    added = 0
    for uid in uids_since(connection, cutoff.date()):
        if (validity, uid) in known:
            continue
        moment, content = fetch_message(connection, uid)
        if moment < cutoff:
            continue
        name = f"{moment.strftime(STAMP_FORMAT)}-{validity}-{uid}.eml"
        write_atomically(arguments.target, name, content)
        added += 1
    connection.logout()

    removed = expire(arguments.target, cutoff)
    print(f"{folder}: {added} added, {removed} expired")


if __name__ == "__main__":
    main()
