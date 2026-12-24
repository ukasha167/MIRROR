"""Writes LinkMessages.swift."""

TYPES = {
    "u8": "UInt8", "u16": "UInt16", "u32": "UInt32", "u64": "UInt64",
    "bool": "Bool", "id": "UUID", "string": "String", "bytes": "Data",
}


def lower_first(name):
    return name[0].lower() + name[1:]


def render(schema):
    parts = [
        "// Generated from protocol/link.json by protocol/generate.py. Do not edit.\n\nimport Foundation",
        constants(schema),
        *(enum(name, cases) for name, cases in schema["enums"].items()),
        message_type(schema["messages"]),
        message_enum(schema["messages"]),
        *(struct(message) for message in schema["messages"]),
    ]
    return "\n\n".join(parts) + "\n"


def constants(schema):
    limits = schema["limits"]
    lines = [
        "public enum LinkVersion {",
        f"    public static let major: UInt8 = {schema['version']['major']}",
        f"    public static let minor: UInt8 = {schema['version']['minor']}",
        "}",
        "",
        "/// The largest payload in bytes.",
        "public enum LinkLimit {",
        f"    public static let beforeWelcome = {limits['beforeWelcome']}",
        "",
        "    public static func open(_ channel: Channel) -> Int {",
        "        switch channel {",
        *(f"        case .{name}: {limits[name]}" for name in schema["enums"]["Channel"]),
        "        }",
        "    }",
        "}",
        "",
        "/// The side that sends a message.",
        "public enum LinkSide: Sendable {",
        "    case mac, phone",
        "}",
    ]
    return "\n".join(lines)


def enum(name, cases):
    lines = [f"public enum {name}: UInt8, CaseIterable, Sendable {{"]
    lines += [f"    case {case} = {value}" for case, value in cases.items()]
    return "\n".join(lines + ["}"])


def message_type(messages):
    lines = ["public enum LinkMessageType: UInt16, CaseIterable, Sendable {"]
    lines += [f"    case {lower_first(m['name'])} = {m['type']}" for m in messages]
    newer = [m for m in messages if m.get("since", 0) > 0]
    lines += [
        "", "    /// The minor version that added it. Above 0, an older reader may skip it.",
        "    public var since: UInt8 {", "        switch self {",
        *(f"        case .{lower_first(m['name'])}: {m['since']}" for m in newer),
        "        default: 0", "        }", "    }",
    ]
    lines += ["", "    public var sender: LinkSide {", "        switch self {"]
    lines += [f"        case .{lower_first(m['name'])}: .{m['from']}" for m in messages]
    lines += [
        "        }", "    }", "",
        "    /// Nil for a message that travels on every channel.",
        "    public var channel: Channel? {", "        switch self {",
    ]
    for m in messages:
        lines.append(f"        case .{lower_first(m['name'])}: {'nil' if m['channel'] == 'any' else '.' + m['channel']}")
    return "\n".join(lines + ["        }", "    }", "}"])


def message_enum(messages):
    lines = ["public enum LinkMessage: Sendable, Equatable {"]
    lines += [f"    case {lower_first(m['name'])}({m['name']})" for m in messages]
    lines += [
        "",
        "    public init(_ type: LinkMessageType, from reader: inout PayloadReader) throws(LinkError) {",
        "        switch type {",
    ]
    for m in messages:
        case = lower_first(m["name"])
        attempt = "try " if m["fields"] else ""
        lines.append(f"        case .{case}: self = .{case}({attempt}{m['name']}(from: &reader))")
    lines += ["        }", "    }", "", "    public var payload: any LinkPayload {", "        switch self {"]
    lines += [f"        case .{lower_first(m['name'])}(let payload): payload" for m in messages]
    return "\n".join(lines + ["        }", "    }", "}"])


def struct(message):
    fields = message["fields"]
    name = message["name"]
    lines = [
        f"public struct {name}: LinkPayload {{",
        f"    public static let type = LinkMessageType.{lower_first(name)}",
    ]
    lines += [f"    public var {field}: {TYPES.get(kind, kind)}" for field, kind in fields]
    if not fields:
        lines += [
            "", "    public init() {}",
            "", "    public init(from reader: inout PayloadReader) {}",
            "", "    public func write(to writer: inout PayloadWriter) {}", "}",
        ]
        return "\n".join(lines)

    parameters = ", ".join(f"{field}: {TYPES.get(kind, kind)}" for field, kind in fields)
    lines += ["", f"    public init({parameters}) {{"]
    lines += [f"        self.{field} = {field}" for field, _ in fields]
    lines += ["    }", "", "    public init(from reader: inout PayloadReader) throws(LinkError) {"]
    lines += [f'        {field} = try reader.{method(kind)}("{field}")' for field, kind in fields]
    lines += ["    }", "", "    public func write(to writer: inout PayloadWriter) throws(LinkError) {"]
    lines += [f'        try writer.{method(kind)}({field}, "{field}")' for field, kind in fields]
    return "\n".join(lines + ["    }", "}"])


def method(kind):
    return kind if kind in TYPES else "enumeration"
