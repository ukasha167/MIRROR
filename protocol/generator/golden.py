"""Writes one sample frame per message. This encoder shares no code with the Swift and Java
codecs, so a mistake in one of those shows up as a difference.

Numbers and ids take their bytes from a counter that starts at 0x81 in each message. No two of
those bytes are equal, which shows a wrong byte order, and the top bit is set, which shows a
wrong sign.
"""

TEXT = "Pixel é 📱"
WIDTHS = {"u8": 1, "u16": 2, "u32": 4, "u64": 8, "id": 16}


def render(schema):
    lines = [
        "# Generated from protocol/link.json by protocol/generate.py. Do not edit.",
        "# One frame per message: its name, then the whole frame in hex.",
    ]
    for message in schema["messages"]:
        payload = sample(message, schema["enums"])
        flags = 1 if message.get("since", 0) > 0 else 0
        frame = message["type"].to_bytes(2, "big") + flags.to_bytes(2, "big") + len(payload).to_bytes(4, "big") + payload
        lines.append(f"{message['name']} {frame.hex()}")
    return "\n".join(lines) + "\n"


def sample(message, enums):
    payload = bytearray()
    counter = 0x81

    def count(size):
        nonlocal counter
        result = bytes((counter + i) % 256 for i in range(size))
        counter += size
        return result

    for _, kind in message["fields"]:
        if kind in WIDTHS:
            payload += count(WIDTHS[kind])
        elif kind == "bool":
            payload.append(1)
        elif kind == "string":
            text = TEXT.encode("utf-8")
            payload += len(text).to_bytes(2, "big") + text
        elif kind == "bytes":
            payload += (5).to_bytes(4, "big") + count(5)
        else:
            payload.append(max(enums[kind].values()))
    return bytes(payload)
