"""Writes LinkMessages.java. Java 11, with no Android import and no library."""

import re

# A u32 is a long because int is signed. A u64 is a long that holds the same 64 bits.
TYPES = {
    "u8": "int", "u16": "int", "u32": "long", "u64": "long",
    "bool": "boolean", "id": "UUID", "string": "String", "bytes": "byte[]",
}
PRIMITIVES = {"int", "long", "boolean"}


def constant(name):
    return re.sub(r"(?<=[a-z0-9])(?=[A-Z])", "_", name).upper()


def render(schema):
    messages = schema["messages"]
    parts = [
        constants(schema),
        *(enum(name, cases, schema["limits"]) for name, cases in schema["enums"].items()),
        message_type(messages),
        read_method(messages),
        *(message_class(message) for message in messages),
    ]
    head = [
        "// Generated from protocol/link.json by protocol/generate.py. Do not edit.",
        "package dev.mirror.link;",
        "",
        "import java.util.Arrays;",
        "import java.util.Objects;",
        "import java.util.UUID;",
        "",
        "public final class LinkMessages {",
    ]
    body = "\n\n".join(parts)
    indented = "\n".join("    " + line if line else "" for line in body.split("\n"))
    return "\n".join(head) + "\n" + indented + "\n}\n"


def constants(schema):
    return "\n".join([
        f"public static final int MAJOR = {schema['version']['major']};",
        f"public static final int MINOR = {schema['version']['minor']};",
        "/** The largest payload before Welcome, in bytes. */",
        f"public static final int LIMIT_BEFORE_WELCOME = {schema['limits']['beforeWelcome']};",
        "",
        "private LinkMessages() {}",
        "",
        "/** The side that sends a message. */",
        "public enum Side { MAC, PHONE }",
    ])


def enum(name, cases, limits):
    is_channel = name == "Channel"
    rows = []
    for case, value in cases.items():
        extra = f", {limits[case]}" if is_channel else ""
        rows.append(f"    {constant(case)}({value}{extra})")
    lines = [f"public enum {name} {{", ",\n".join(rows) + ";", "", "    public final int value;"]
    if is_channel:
        lines += [
            "    /** The largest payload after Welcome, in bytes. */",
            "    public final int limit;",
            "",
            f"    {name}(int value, int limit) {{",
            "        this.value = value;",
            "        this.limit = limit;",
        ]
    else:
        lines += ["", f"    {name}(int value) {{", "        this.value = value;"]
    lines += [
        "    }",
        "",
        f"    static {name} read(PayloadReader reader, String field) throws LinkException {{",
        "        int value = reader.u8(field);",
        f"        for ({name} known : values()) {{",
        "            if (known.value == value) return known;",
        "        }",
        f'        throw reader.unknownValue("{name}", field, value);',
        "    }",
        "}",
    ]
    return "\n".join(lines)


def message_type(messages):
    rows = []
    for m in messages:
        channel = "null" if m["channel"] == "any" else "Channel." + constant(m["channel"])
        rows.append(f"    {constant(m['name'])}({m['type']}, {m.get('since', 0)}, Side.{constant(m['from'])}, {channel})")
    return "\n".join([
        "public enum Type {",
        ",\n".join(rows) + ";",
        "",
        "    public final int value;",
        "    /** The minor version that added it. Above 0, an older reader may skip it. */",
        "    public final int since;",
        "    public final Side sender;",
        "    /** Null for a message that travels on every channel. */",
        "    public final Channel channel;",
        "",
        "    Type(int value, int since, Side sender, Channel channel) {",
        "        this.value = value;",
        "        this.since = since;",
        "        this.sender = sender;",
        "        this.channel = channel;",
        "    }",
        "",
        "    /** Null when no message has this number. */",
        "    static Type of(int value) {",
        "        switch (value) {",
        *(f"            case {m['type']}: return {constant(m['name'])};" for m in messages),
        "            default: return null;",
        "        }",
        "    }",
        "}",
    ])


def read_method(messages):
    return "\n".join([
        "static LinkMessage read(Type type, PayloadReader reader) throws LinkException {",
        "    switch (type) {",
        *(f"        case {constant(m['name'])}: return new {m['name']}({'reader' if m['fields'] else ''});"
          for m in messages),
        '        default: throw new AssertionError("no reader for " + type);',
        "    }",
        "}",
    ])


def message_class(message):
    name, fields = message["name"], message["fields"]
    typed = [(field, kind, TYPES.get(kind, kind)) for field, kind in fields]
    lines = [f"public static final class {name} implements LinkMessage {{"]
    lines += [f"    public final {java} {field};" for field, _, java in typed]
    if fields:
        lines.append("")
    lines.append(f"    public {name}({', '.join(f'{java} {field}' for field, _, java in typed)}) {{")
    lines += [f"        this.{field} = {field};" for field, _, _ in typed]
    lines += ["    }", ""]
    if fields:
        lines.append(f"    {name}(PayloadReader reader) throws LinkException {{")
        for field, kind, _ in typed:
            call = f'reader.{kind}("{field}")' if kind in TYPES else f'{kind}.read(reader, "{field}")'
            lines.append(f"        {field} = {call};")
        lines += ["    }", ""]
    lines += [
        "    @Override public Type type() {",
        f"        return Type.{constant(name)};",
        "    }",
        "",
        "    @Override public void write(PayloadWriter writer)" + (" throws LinkException {" if fields else " {"),
    ]
    for field, kind, _ in typed:
        lines.append(f'        writer.{kind}({field}, "{field}");' if kind in TYPES
                     else f'        writer.u8({field}.value, "{field}");')
    lines += ["    }", "", "    @Override public boolean equals(Object object) {"]
    if fields:
        checks = "\n            && ".join(equal(field, java) for field, _, java in typed)
        lines += [
            f"        if (!(object instanceof {name})) return false;",
            f"        {name} other = ({name}) object;",
            f"        return {checks};",
        ]
    else:
        lines.append(f"        return object instanceof {name};")
    hashes = ", ".join(f"Arrays.hashCode({f})" if java == "byte[]" else f for f, _, java in typed)
    lines += [
        "    }",
        "",
        "    @Override public int hashCode() {",
        f"        return Objects.hash({', '.join(filter(None, [f'Type.{constant(name)}', hashes]))});",
        "    }",
        "}",
    ]
    return "\n".join(lines)


def equal(field, java):
    if java in PRIMITIVES:
        return f"{field} == other.{field}"
    if java == "byte[]":
        return f"Arrays.equals({field}, other.{field})"
    return f"Objects.equals({field}, other.{field})"
