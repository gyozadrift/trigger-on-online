# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Protocol version 10 of match traffic: version 9's JSON deflated on a base the seat holds (view-wire-v10.md).

A datagram or world item carries the same JSON version 9 sent, as one zlib stream whose preset dictionary is earlier
JSON both sides hold. Reading never builds more than its limit (a world feed: no more than the room its caller has
left, plus one item), and a stream made on another base or damaged on the way is refused by zlib's dictionary id and
check, never read as other JSON.
"""
import json
import struct
import zlib

DATAGRAM_LIMIT = 1100       # rank_seat.DATAGRAM_LIMIT and rank_walk_session.FRAME_BYTES
FEED_REPLY = 1 << 20        # rank_walk_session.FEED_REPLY: the largest world item
LIMIT = 15 * 60 * 60 + 1    # rank_walk_session.LIMIT: the last tick
BACK_LIMIT = 16383
FX_PARTS = 6
WINDOW = 1 << 15            # Deflate reads only the last 32 KiB of a dictionary.
LEVEL = 6                   # On recorded matches level 6 made views and parts smaller than 9 and every deflate
                            # cheaper (14 against 18 us a view, 18 against 33 a desk page); desk pages 6% larger.

HEAD = struct.Struct("!cHHB")       # kind, tick, back, parts (a view) or part (a part)
PART_HEAD = struct.Struct("!cHHBB") # a part's: kind, tick, back, part, and the base parts it was built on
VIEW, PART, PLAIN = b"V", b"P", b"["
MOVE = struct.Struct("!BQ5hBBBB3hHHB")   # version 9's move, then seen and seen_parts
MOVE_TAG = 0x16
SEEN = struct.Struct("!cHB")
SEEN_TAG = b"S"
RECORD = struct.Struct("!IB")       # world record: length of what follows the form, and the form
PLACE = struct.Struct("!I")
LOOK_HEAD = struct.Struct("!IB")    # place and seat
FEED_LINE = 4000                    # rank_walk_session.FEED_LINE: characters of item text a line carries
SEATS = 16
LINE, DESK, LOOK = 0, 1, 2


class Refused(ValueError):
    """A datagram or world record a reader does not accept."""


class Unheld(Refused):
    """A datagram built on a base the reader does not hold: dropped, as a lost one would be."""


def dictionary(base):
    return base[-WINDOW:] if base else b""


def deflate(data, base=b""):
    writer = zlib.compressobj(LEVEL, zlib.DEFLATED, 15, zdict=dictionary(base)) if base else zlib.compressobj(LEVEL)
    return writer.compress(data) + writer.flush()


def inflate(data, base, limit):
    """The JSON a zlib stream holds: at most `limit` bytes, the whole stream and nothing after it, on this base."""
    reader = zlib.decompressobj(15, zdict=dictionary(base)) if base else zlib.decompressobj(15)
    try:
        out = reader.decompress(data, limit + 1)
    except zlib.error as error:
        raise Refused("Not a zlib stream on this base.") from error
    if len(out) > limit or not reader.eof or reader.unused_data or reader.unconsumed_tail:
        raise Refused("A zlib stream over its limit, cut short, or followed by more.")
    return out


def part_base(view, parts):
    """A part's dictionary: the base view's JSON, then the base parts it names, in part order."""
    return view + b"".join(parts[k] for k in sorted(parts))


def mask(parts):
    return sum(1 << (k - 1) for k in parts)


def check(data, tick, back, count, base, low):
    if not 0 <= tick <= LIMIT or not 0 <= back <= min(BACK_LIMIT, tick) or (back == 0) != (not base):
        raise ValueError("Tick or base out of range.")
    if not low <= count <= FX_PARTS:
        raise ValueError("Parts out of range.")
    if len(data) > DATAGRAM_LIMIT or data[:1] != PLAIN:
        raise ValueError("Version 9's datagram is over its limit.")


def view(data, tick, parts=0, back=0, base=b""):
    """A view datagram: version 9's view JSON `data`, deflated on the JSON `base` of the view of tick `tick - back`,
    or the plain JSON where that is not shorter (it fits the limit by `fit`)."""
    check(data, tick, back, parts, base, 0)
    packed = HEAD.pack(VIEW, tick, back, parts) + deflate(data, base)
    return packed if len(packed) < len(data) else data


def part(data, tick, index, back=0, base=b"", base_parts=None):
    """A part datagram: version 9's part JSON `data`, deflated on the base view's JSON `base` and the base parts
    `base_parts` (index: JSON) the seat holds, which its header names."""
    base_parts = base_parts or {}
    check(data, tick, back, index, base, 1)
    if any(not 1 <= k <= FX_PARTS for k in base_parts) or (base_parts and not back):
        raise ValueError("Base parts out of range.")
    packed = PART_HEAD.pack(PART, tick, back, index, mask(base_parts)) + deflate(data, part_base(base, base_parts))
    return packed if len(packed) < len(data) else data


def read(data, held):
    """A datagram as (kind, tick, back, count, json). `held(tick)` gives the view JSON and the parts (index: JSON) the
    reader holds for that tick, or None. Plain JSON comes back with kind `[` and no header; version 9's checks then
    apply to the JSON. Raises Unheld for a base it does not hold, Refused for anything else it does not accept."""
    if len(data) > DATAGRAM_LIMIT:
        raise Refused("Datagram over the limit.")
    if data[:1] == PLAIN:
        return PLAIN, None, 0, 0, data
    head = HEAD if data[:1] == VIEW else PART_HEAD if data[:1] == PART else None
    if head is None or len(data) < head.size:
        raise Refused("Not a view or part datagram.")
    kind, tick, back, count, *named = head.unpack_from(data)
    if tick > LIMIT or back > min(BACK_LIMIT, tick) or count > FX_PARTS or (kind == PART and count < 1):
        raise Refused("Header out of range.")
    if named and (named[0] >> FX_PARTS or (named[0] and not back)):
        raise Refused("Base parts out of range.")
    base = b""
    if back:
        found = held(tick - back)
        if found is None:
            raise Unheld("Base not held.")
        base, parts = found
        if named:
            wanted = [k for k in range(1, FX_PARTS + 1) if named[0] >> (k - 1) & 1]
            if any(k not in parts for k in wanted):
                raise Unheld("Base parts not held.")
            base = part_base(base, {k: parts[k] for k in wanted})
    out = inflate(data[head.size:], base, DATAGRAM_LIMIT)
    if out[:1] != PLAIN:
        raise Refused("Not version 9's JSON.")
    return kind, tick, back, count, out


def world_lines(place, data):
    """Version 9's lines of one world item whose canonical JSON is `data` (rank_walk_session.world_lines)."""
    text = data.decode("ascii")
    parts = [text[at:at + FEED_LINE] for at in range(0, len(text), FEED_LINE)]
    return [json.dumps([place, k, len(parts), part], ensure_ascii=True, separators=(",", ":")).encode("ascii") + b"\n"
            for k, part in enumerate(parts, 1)]


def record(form, payload):
    if len(payload) > FEED_REPLY:
        raise ValueError("World record over its limit.")
    return RECORD.pack(len(payload), form) + payload


class WorldWriter:
    """One seat's world stream: a desk page or look on the last of its kind written as form 1 or 2, else plain lines."""
    def __init__(self):
        self.desk, self.looks = b"", {}

    def encode(self, place, data):
        """The records for item JSON `data` at `place`, and what to call once they are written."""
        plain = b"".join(record(LINE, line[:-1]) for line in world_lines(place, data))
        # The worker's items are canonical JSON: only a desk page or a look is read, any other kind goes as it is.
        if not data.startswith((b'["desk",', b'["met",')):
            return plain, lambda: None
        kind = json.loads(data)
        if kind[0] == "desk":
            built = record(DESK, PLACE.pack(place) + deflate(data, self.desk))
            done = lambda: setattr(self, "desk", data)
        elif kind[0] == "met" and type(kind[1]) is int and 0 <= kind[1] < SEATS:
            seat = kind[1]
            built = record(LOOK, LOOK_HEAD.pack(place, seat) + deflate(data, self.looks.get(seat, b"")))
            done = lambda: self.looks.__setitem__(seat, data)
        else:
            return plain, lambda: None
        return (built, done) if len(built) < len(plain) else (plain, lambda: None)


class WorldReader:
    """The helper's side: records in, version 9's lines out, every bound checked before it is used."""
    def __init__(self):
        self.buffer, self.desk, self.looks, self.place = bytearray(), b"", {}, 0

    def feed(self, data, room=None):
        """The lines the records now whole stand for. Past `room` bytes of lines (newlines not counted, as the helper
        counts what waits) it refuses before reading another record: a 64 KiB window of deflated records could
        otherwise build some 60 MiB at once."""
        self.buffer += data
        out, built = [], 0
        while len(self.buffer) >= RECORD.size:
            if room is not None and built > room:
                raise Refused("World lines past the room the seat has left.")
            length, form = RECORD.unpack_from(self.buffer)
            if length > FEED_REPLY or form not in (LINE, DESK, LOOK):
                raise Refused("A world record over its limit or of another form.")
            if len(self.buffer) < RECORD.size + length:
                break
            payload = bytes(self.buffer[RECORD.size:RECORD.size + length])
            del self.buffer[:RECORD.size + length]
            lines = self.read(form, payload)
            built += sum(len(line) - 1 for line in lines)
            out += lines
        if room is not None and built > room:
            raise Refused("World lines past the room the seat has left.")
        return out

    def read(self, form, payload):
        if form == LINE:
            try:
                row = json.loads(payload)
            except ValueError as error:
                raise Refused("A world line that is not JSON.") from error
            # A line's place may repeat (the parts of one item), never fall.
            if type(row) is not list or not row or type(row[0]) is not int or not max(self.place, 1) <= row[0] < 1 << 32:
                raise Refused("A world line out of place.")
            self.place = row[0]
            return [payload + b"\n"]
        head = PLACE if form == DESK else LOOK_HEAD
        if len(payload) < head.size:
            raise Refused("A world record shorter than its header.")
        fields = head.unpack_from(payload)
        place = fields[0]
        if not self.place < place < 1 << 32:
            raise Refused("A world record out of place.")
        if form == LOOK and fields[1] >= SEATS:
            raise Refused("A look for a seat past the roster.")
        base = self.desk if form == DESK else self.looks.get(fields[1], b"")
        data = inflate(payload[head.size:], base, FEED_REPLY)
        if not data.isascii():
            raise Refused("A world item that is not ASCII JSON.")
        try:
            item = json.loads(data)
        except ValueError as error:
            raise Refused("A world item that is not JSON.") from error
        if type(item) is not list or len(item) < 2 or item[0] != ("desk" if form == DESK else "met") \
                or (form == LOOK and (type(item[1]) is not int or item[1] != fields[1])):
            raise Refused("A world item of another kind or seat.")
        if form == DESK:
            self.desk = data
        else:
            self.looks[fields[1]] = data
        self.place = place
        return world_lines(place, data)
