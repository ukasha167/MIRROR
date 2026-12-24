#!/usr/bin/env python3
"""Checks link.json and writes the files made from it: the Swift and Java message types and the
golden frames that both test suites read.

    protocol/generate.py           write the files
    protocol/generate.py --check   exit 1 when a file is out of date, write nothing
"""

import json
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True

from generator import golden, java, swift  # noqa: E402

HERE = Path(__file__).resolve().parent
OUTPUTS = {
    HERE.parent / "macos/Sources/MirrorLink/Generated/LinkMessages.swift": swift.render,
    HERE / "java/dev/mirror/link/LinkMessages.java": java.render,
    HERE / "golden.txt": golden.render,
}

FIELD_TYPES = {"u8", "u16", "u32", "u64", "bool", "id", "string", "bytes"}
SIDES = {"mac", "phone"}
# A message with this channel travels on every connection.
ANY_CHANNEL = "any"


class SchemaError(Exception):
    pass


def require(condition, text):
    if not condition:
        raise SchemaError(text)


def unique_keys(pairs):
    """json.loads keeps the last of two equal keys without a word. This refuses them."""
    result = {}
    for key, value in pairs:
        require(key not in result, f'"{key}" appears twice in one object')
        result[key] = value
    return result


def is_int(value, low, high):
    return type(value) is int and low <= value <= high


def check_keys(where, value, expected):
    require(isinstance(value, dict), f"{where}: expected an object, got {value!r}")
    require(set(value) == expected, f"{where}: expected the keys {sorted(expected)}, got {sorted(value)}")


def check_name(where, name, pattern):
    require(isinstance(name, str) and re.fullmatch(pattern, name), f"{where}: {name!r} is not a valid name")


UPPER = r"[A-Z][A-Za-z0-9]*"
LOWER = r"[a-z][A-Za-z0-9]*"


def validate(schema):
    check_keys("link.json", schema, {"comment", "version", "limits", "enums", "messages"})
    check_keys("version", schema["version"], {"major", "minor"})
    for key, value in schema["version"].items():
        require(is_int(value, 0, 255), f"version {key}: expected 0 to 255, got {value!r}")

    enums = schema["enums"]
    require(isinstance(enums, dict) and "Channel" in enums, "enums: Channel is missing")
    for name, cases in enums.items():
        check_name("enums", name, UPPER)
        require(isinstance(cases, dict) and cases, f"enum {name}: expected at least one value")
        for case, value in cases.items():
            check_name(f"enum {name}", case, LOWER)
            require(is_int(value, 0, 255), f"enum {name}.{case}: expected 0 to 255, got {value!r}")
        require(len(set(cases.values())) == len(cases), f"enum {name}: two names share one value")

    channels = enums["Channel"]
    check_keys("limits", schema["limits"], {"beforeWelcome", *channels})
    for key, value in schema["limits"].items():
        require(is_int(value, 1, 2**31 - 9), f"limit {key}: expected 1 to 2^31 - 9, got {value!r}")

    minor = schema["version"]["minor"]
    names, types = set(), {}
    require(isinstance(schema["messages"], list), "messages: expected a list")
    for message in schema["messages"]:
        check_message(message, minor, enums, channels, names, types)


def check_message(message, minor, enums, channels, names, types):
    """A message without "since" exists since minor version 0."""
    check_keys("message", {"since": 0, **message}, {"name", "type", "since", "channel", "from", "fields"})
    name, number, since = message["name"], message["type"], message.get("since", 0)
    check_name("message", name, UPPER)
    require(name not in names, f"message {name}: the name is used twice")
    require(name not in enums, f"message {name}: an enum has the same name")
    names.add(name)
    require(is_int(number, 0, 65535), f"message {name}: type {number!r} is not a u16")
    require(number not in types, f"message {name}: type {number} belongs to {types.get(number)}")
    types[number] = name
    require(is_int(since, 0, minor), f"message {name}: since is {since!r}, expected a minor version of 0 to {minor}")
    require(message["channel"] in {ANY_CHANNEL, *channels}, f"message {name}: unknown channel {message['channel']!r}")
    require(message["from"] in SIDES, f"message {name}: unknown side {message['from']!r}")

    fields = set()
    for entry in message["fields"]:
        require(isinstance(entry, list) and len(entry) == 2, f"message {name}: expected [name, type], got {entry!r}")
        field, kind = entry
        check_name(f"message {name}", field, LOWER)
        require(field not in fields, f"message {name}: field {field} appears twice")
        fields.add(field)
        require(kind in FIELD_TYPES or kind in enums, f"message {name}.{field}: unknown field type {kind!r}")


def main(arguments):
    if arguments not in ([], ["--check"]):
        sys.exit(__doc__)
    try:
        schema = json.loads((HERE / "link.json").read_text("utf-8"), object_pairs_hook=unique_keys)
        validate(schema)
    except (SchemaError, ValueError) as error:
        sys.exit(f"link.json: {error}")

    stale = 0
    for path, render in OUTPUTS.items():
        text = render(schema)
        if path.exists() and path.read_text("utf-8") == text:
            continue
        if arguments:
            print(f"out of date, run protocol/generate.py: {path.relative_to(HERE.parent)}", file=sys.stderr)
            stale = 1
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, "utf-8")
            print(f"wrote {path.relative_to(HERE.parent)}")
    sys.exit(stale)


if __name__ == "__main__":
    main(sys.argv[1:])
